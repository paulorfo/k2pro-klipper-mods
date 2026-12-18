#!/usr/bin/env python3
"""Offline checks for k2mods (no printer needed).

1. Every mods/*.cfg parses the way Klipper parses it, the merged config has
   one [gcode_macro _K2MODS_SETTINGS] with every variable, and every gcode
   template compiles with Klipper's Jinja settings.
2. Lint: no CRLF, no '#' glued to text in a gcode line (Creality's Klipper
   cuts the line there), no tab characters.
3. With --stock DIR (a copy of the printer config folder: gcode_macro.cfg,
   gcode_macro.cfg.pre_kamp optional, KAMP/Line_Purge.cfg optional):
   every override, with its module "off" or at stock values, renders the SAME
   commands as the stock macro, in many printer states.
4. With --reference FILE (a known-good custom macro file, e.g. the one the
   mods came from): with all modules on, every macro both files define renders
   the same commands. Names that were made generic are mapped first.

Usage:
  python tools/validate.py
  python tools/validate.py --stock path/to/config --reference path/to/ortega.cfg
"""
import argparse, ast, configparser, copy, glob, hashlib, itertools, os, re, sys

try:
    import jinja2
except ImportError:
    sys.exit("pip install jinja2")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODS = os.path.join(ROOT, "mods")
ORDER = ["core", "_variables", "_end-print", "_start-print", "_tools", "chamber", "keep-filament",
         "resume-purge", "z-offset", "spoolman", "cfs-slots", "switch-slot", "ext-spool",
         "resume-guard", "purge-300", "ext-unload", "wait-temp-fix", "user_settings"]
FAILS = []


def fail(msg):
    FAILS.append(msg)
    print("FAIL", msg)


def parser():
    return configparser.RawConfigParser(strict=False, inline_comment_prefixes=(";", "#"))


def read_cfg(paths):
    p = parser()
    for path in paths:
        with open(path, encoding="utf-8") as f:
            p.read_string(f.read(), source=path)
    return p


def env():
    return jinja2.Environment("{%", "%}", "{", "}")


# ----------------------------------------------------------------------------- 1 + 2
def static_checks():
    files = [os.path.join(MODS, n + ".cfg") for n in ORDER]
    missing = [f for f in files if not os.path.exists(f)]
    extra = sorted(set(glob.glob(os.path.join(MODS, "*.cfg"))) - set(files))
    for f in missing:
        fail("missing " + f)
    for f in extra:
        fail("mods file not in ORDER: " + f)
    e = env()
    for f in files:
        raw = open(f, "rb").read()
        if b"\r" in raw:
            fail("%s has CRLF line endings" % os.path.basename(f))
        if b"\t" in raw:
            fail("%s has tab characters" % os.path.basename(f))
        p = read_cfg([f])
        for sec in p.sections():
            for opt, val in p.items(sec):
                if opt == "gcode":
                    try:
                        e.from_string(val)
                    except jinja2.TemplateSyntaxError as ex:
                        fail("%s [%s]: %s" % (os.path.basename(f), sec, ex))
        in_gcode = False
        for n, line in enumerate(raw.decode("utf-8").split("\n"), 1):
            if re.match(r"^\S", line):
                in_gcode = line.startswith("gcode:")
                continue
            if in_gcode and re.search(r"\S#", line):
                fail("%s:%d '#' glued to text (Creality cuts the line there)" % (os.path.basename(f), n))
    merged = read_cfg(files)
    s = dict(merged.items("gcode_macro _K2MODS_SETTINGS"))
    flags = [k for k in s if k.startswith("variable_mod_")]
    if len(flags) != 12:
        fail("expected 12 mod flags, found %d" % len(flags))
    if any(s[k].strip() != "1" for k in flags):
        fail("with every module merged, every mod flag must be 1: %s" % {k: s[k] for k in flags})
    core = dict(read_cfg([os.path.join(MODS, "core.cfg")]).items("gcode_macro _K2MODS_SETTINGS"))
    if any(core[k].strip() != "0" for k in flags):
        fail("core.cfg must default every mod flag to 0")
    if "gcode" not in s:
        fail("_K2MODS_SETTINGS has no gcode")
    print("static: %d files, %d sections merged" % (len(files), len(merged.sections())))
    return merged


# ----------------------------------------------------------------------------- render helpers
class Obj(dict):
    """dict with attribute access, like Klipper's status wrapper."""
    def __getattr__(self, k):
        try:
            return self[k]
        except KeyError:
            return jinja2.Undefined(name=k)


def wrap(x):
    if isinstance(x, dict):
        return Obj({k: wrap(v) for k, v in x.items()})
    if isinstance(x, list):
        return [wrap(v) for v in x]
    return x


_VARS = {}
_TPL = {}
_BASE = {}


def macro_vars(p, sec):
    key = (id(p), sec)
    if key not in _VARS:
        _VARS[key] = _macro_vars(p, sec)
    return copy.deepcopy(_VARS[key])


def _macro_vars(p, sec):
    out = {}
    if p.has_section(sec):
        for k, v in p.items(sec):
            if k.startswith("variable_"):
                try:
                    out[k[9:]] = ast.literal_eval(v.strip())
                except Exception:
                    out[k[9:]] = v.strip()
    return out


class Raised(Exception):
    pass


def render(p, sec, state, params=None, rawparams=""):
    out = []

    def info(msg):
        out.append("INFO " + str(msg))
        return ""

    def raise_error(msg):
        raise Raised(msg)

    def remote(name, **kw):
        out.append("REMOTE %s %s" % (name, kw))
        return ""

    ctx = dict(printer=wrap(state), params=Obj(params or {}), rawparams=rawparams,
               action_respond_info=info, action_raise_error=raise_error,
               action_call_remote_method=remote)
    ctx.update(macro_vars(p, sec))
    try:
        key = (id(p), sec)
        if key not in _TPL:
            _TPL[key] = env().from_string(p.get(sec, "gcode"))
        text = _TPL[key].render(ctx)
    except Raised as ex:
        out.append("ERROR " + str(ex))
        return out
    for line in text.split("\n"):
        line = line.strip()
        if line:
            out.append(line)
    return out


def commands(lines, mapping=()):
    res = []
    for l in lines:
        if l.startswith("INFO "):
            continue
        for a, b in mapping:
            l = l.replace(a, b)
        res.append(re.sub(r"\s+", " ", l))
    return res


def base_state(p):
    """A plausible K2 Pro status; macro variables come from the config p."""
    if id(p) not in _BASE:
        _BASE[id(p)] = _base_state(p)
    return copy.deepcopy(_BASE[id(p)])


def _base_state(p):
    st = {
        "print_stats": {"state": "standby"},
        "heater_generic chamber_heater": {"target": 0.0, "temperature": 30.0},
        "temperature_fan chamber_fan": {"target": 35.0, "temperature": 30.0, "speed": 0.0},
        "extruder": {"temperature": 30.0, "target": 0.0, "can_extrude": False},
        "gcode_move": {"homing_origin": {"z": 0.0}},
        "system_stats": {"monotonic": 1000.0},
        "save_variables": {"variables": {}},
        "box": {"enable": 1, "state": "connect", "map": {"T1A": "T1A", "T1B": "T1B", "T1C": "T1C", "T1D": "T1D"},
                "T1": {"filament": "A", "material_type": ["101", "102", "-1", "104"]}},
        "filament_switch_sensor filament_sensor": {"filament_detected": True, "enabled": False},
        "pause_resume": {"resume_err": None},
        "filament_rack": {"remain_material_velocity": 300.0},
        "custom_macro": {"g28_ext_temp": 140, "default_bed_temp": 60, "default_extruder_temp": 220},
        "configfile": {"settings": {"box": {"clean_left_pos_x": 138.0, "clean_left_pos_y": 329.0,
                                            "clean_right_pos_x": 149.0, "clean_right_pos_y": 329.0,
                                            "clean_velocity": 12000}}},
    }
    for sec in p.sections():
        if sec.startswith("gcode_macro "):
            st[sec] = macro_vars(p, sec)
    st.setdefault("gcode_macro PRINTER_PARAM", {})
    st["gcode_macro PRINTER_PARAM"].update({"hotend_temp": 250, "fan2_speed": 0.5, "fan2_min": 20,
                                            "fan0_speed": 0.4, "fan0_min": 20, "z_safe_pause": 5})
    st.setdefault("gcode_macro PAUSE", {})["extrude"] = 2.0
    st.setdefault("gcode_macro START_PRINT", {})["prepare"] = 0
    st.setdefault("gcode_macro _KAMP_State", {})["offset_armed"] = True
    return st


def variations():
    """(name, function(state)) printer situations to render every macro in."""
    def v(**kw):
        def f(st):
            for path, val in kw.items():
                keys = path.split("__")
                d = st
                for k in keys[:-1]:
                    d = d[k.replace("_SP_", " ")]
                d[keys[-1]] = val
        return f
    return [
        ("idle", v()),
        ("printing", v(print_stats__state="printing")),
        ("paused", v(print_stats__state="paused")),
        ("hot chamber", v(**{"heater_generic_SP_chamber_heater__target": 60.0, "temperature_fan_SP_chamber_fan__temperature": 48.0})),
        ("cooldown fan stopped", lambda st: (st["temperature_fan chamber_fan"].update(temperature=45.0, speed=0.0, target=35.0))),
        ("cfs off", v(box__enable=0)),
        ("cfs unplugged", v(box__state="disconnect")),
        ("head empty", lambda st: st["filament_switch_sensor filament_sensor"].update(filament_detected=False)),
        ("unknown slot", lambda st: st["box"]["T1"].update(filament=None)),
        ("remap B>D", lambda st: st["box"]["map"].update(T1B="T1D")),
        ("prepared", lambda st: st["gcode_macro START_PRINT"].update(prepare=1)),
        ("nozzle target", lambda st: st["extruder"].update(target=140.0, temperature=150.0)),
        ("nozzle cold", lambda st: st["extruder"].update(temperature=35.0, can_extrude=False)),
        ("hot nozzle", lambda st: st["extruder"].update(temperature=240.0, can_extrude=True)),
        ("z offset", lambda st: st["gcode_move"]["homing_origin"].update(z=0.05)),
        ("saved vars", lambda st: st["save_variables"].update(variables={"ortega_z_offset": 0.04, "k2mods_z_offset": 0.04,
                                                                         "ortega_ext_temp": 220, "k2mods_ext_temp": 220,
                                                                         "spool_t1a": 3, "spool_t1d": 5, "spool_ext": 7})),
    ]


def set_settings(st, name, **kw):
    st["gcode_macro " + name].update(kw)


PARAM_SETS = [{}, {"SLOT": "2"}, {"SLOT": "3"}, {"SLOT": "4"}, {"SLOT": "EXT", "ID": "5"}, {"ID": "4"},
              {"INDEX": "1"}, {"INDEX": "3"}, {"FILE": "2", "SLOT": "4"}, {"KEEP_FILAMENT": "0"},
              {"EXTRUDER_TEMP": "250", "BED_TEMP": "100"}, {"TEMP": "230"}, {"S1": "1", "S4": "5", "EXT": "0"}]


def compare(name, pa, sa, prep_a, pb, sb, prep_b, mapping, extra_vars=()):
    """Render section sa of pa and sb of pb in every variation x params; report differences."""
    bad = 0
    total = 0
    for (vn, vf), params in itertools.product(variations(), PARAM_SETS):
        for xv in (extra_vars or [lambda st: None]):
            a_state = base_state(pa); vf(a_state); prep_a(a_state); xv(a_state)
            b_state = base_state(pb); vf(b_state); prep_b(b_state); xv(b_state)
            try:
                ra = commands(render(pa, sa, a_state, params, " ".join("%s=%s" % kv for kv in params.items())), mapping)
            except Exception as ex:
                ra = ["EXC %s" % ex]
            try:
                rb = commands(render(pb, sb, b_state, params, " ".join("%s=%s" % kv for kv in params.items())), mapping)
            except Exception as ex:
                rb = ["EXC %s" % ex]
            total += 1
            if ra != rb:
                bad += 1
                if bad <= 2:
                    fail("%s differs [%s, %s]\n    A: %s\n    B: %s" % (name, vn, params, ra, rb))
    if bad == 0:
        print("same  %-48s %4d cases" % (name, total))
    elif bad > 2:
        print("      ... %s: %d of %d cases differ" % (name, bad, total))


# ----------------------------------------------------------------------------- 3: stock equivalence
def stock_checks(merged, stock_dir):
    gm = os.path.join(stock_dir, "gcode_macro.cfg")
    stock = read_cfg([gm])
    flags_off = lambda st: st["gcode_macro _K2MODS_SETTINGS"].update(
        {k: 0 for k in list(st["gcode_macro _K2MODS_SETTINGS"]) if k.startswith("mod_")})
    nothing = lambda st: None
    compare("END_PRINT (modules off) = stock", merged, "gcode_macro END_PRINT", flags_off, stock, "gcode_macro END_PRINT", nothing, ())
    compare("END_PRINT (keep_filament=0, no chamber/z) = stock", merged, "gcode_macro END_PRINT",
            lambda st: st["gcode_macro _K2MODS_SETTINGS"].update(keep_filament=0, mod_chamber=0, mod_z_offset=0),
            stock, "gcode_macro END_PRINT", nothing, ())
    compare("RESUME_EXTERNAL (purge 80) = stock", merged, "gcode_macro RESUME_EXTERNAL",
            lambda st: st["gcode_macro _K2MODS_SETTINGS"].update(resume_purge_mm=80), stock, "gcode_macro RESUME_EXTERNAL", nothing, ())
    compare("START_PRINT (KAMP, modules off) = stock+KAMP", merged, "gcode_macro START_PRINT",
            lambda st: (flags_off(st), st["gcode_macro _K2MODS_SETTINGS"].update(kamp_start=1)), stock, "gcode_macro START_PRINT", nothing, ())
    pre = os.path.join(stock_dir, "gcode_macro.cfg.pre_kamp")
    if os.path.exists(pre):
        pk = read_cfg([pre])
        compare("START_PRINT (no KAMP, modules off) = stock", merged, "gcode_macro START_PRINT",
                lambda st: (flags_off(st), st["gcode_macro _K2MODS_SETTINGS"].update(kamp_start=0)), pk, "gcode_macro START_PRINT", nothing, ())
    guard_pass = lambda st: st["filament_switch_sensor filament_sensor"].update(filament_detected=False)
    compare("RESUME (guard not triggered) = stock", merged, "gcode_macro RESUME", guard_pass, stock, "gcode_macro RESUME", guard_pass, ())
    compare("wait_temp (no nozzle target) = stock", merged, "delayed_gcode wait_temp",
            lambda st: st["extruder"].update(target=0.0), stock, "delayed_gcode wait_temp", lambda st: st["extruder"].update(target=0.0), ())
    for t in range(4):
        compare("T%d (modules off) = T10%d passthrough" % (t, t), merged, "gcode_macro T%d" % t, flags_off,
                _fake("gcode_macro T%d" % t, "T10%d {rawparams}" % t), "gcode_macro T%d" % t, nothing, ())
    lp = os.path.join(stock_dir, "KAMP", "Line_Purge.cfg")
    if os.path.exists(lp):
        kamp = read_cfg([lp])
        compare("G92 (remember off) = KAMP-K2", merged, "gcode_macro G92",
                lambda st: st["gcode_macro _K2MODS_SETTINGS"].update(remember_z_offset=0), kamp, "gcode_macro G92", nothing, ())
    # fingerprints: python version of install.sh section_fp
    fps = {}
    for label, path, hdr in [("END_PRINT", gm, "[gcode_macro END_PRINT]"), ("RESUME_EXTERNAL", gm, "[gcode_macro RESUME_EXTERNAL]"),
                             ("START_PRINT_KAMP", gm, "[gcode_macro START_PRINT]"), ("RESUME", gm, "[gcode_macro RESUME]"),
                             ("QUIT_MATERIAL", gm, "[gcode_macro QUIT_MATERIAL]"), ("WAIT_TEMP", gm, "[delayed_gcode wait_temp]"),
                             ("START_PRINT_STOCK", pre, "[gcode_macro START_PRINT]"), ("KAMP_G92", lp, "[gcode_macro G92]")]:
        if os.path.exists(path):
            fps[label] = section_fp(path, hdr)
    inst = open(os.path.join(ROOT, "install.sh"), encoding="utf-8").read()
    for label, fp in fps.items():
        m = re.search(r'^FP_%s="([0-9a-f]+)"' % label, inst, re.M)
        if not m or m.group(1) != fp:
            fail("install.sh FP_%s does not match the stock file (%s)" % (label, fp))
    print("fingerprints: %d checked against install.sh" % len(fps))


def _fake(sec, gcode):
    p = parser()
    p.read_string("[%s]\ngcode:\n  %s\n" % (sec, gcode))
    return p


def section_fp(path, header):
    lines, inside = [], False
    for line in open(path, encoding="utf-8", errors="replace").read().split("\n"):
        c = line.rstrip("\r").split("#", 1)[0].strip()
        if c.startswith("["):
            if inside:
                break
            inside = c == header
            continue
        if inside and c:
            lines.append(c)
    data = "".join(l + "\n" for l in lines).encode("utf-8")
    return hashlib.md5(data).hexdigest()


# ----------------------------------------------------------------------------- 4: reference equivalence
def reference_checks(merged, ref_path):
    ref = read_cfg([ref_path])
    mapping = [("_ORTEGA_SETTINGS", "_K2MODS_SETTINGS"), ("ortega_z_offset", "k2mods_z_offset"), ("ortega_ext_temp", "k2mods_ext_temp")]

    def same_settings(st):   # give the reference the same tunables as k2mods defaults
        st["gcode_macro _ORTEGA_SETTINGS"].update(lean_start=0, clean_min_interval_s=0)
    k2 = lambda st: None
    both = [s for s in merged.sections() if ref.has_section(s) and merged.has_option(s, "gcode") and ref.has_option(s, "gcode")]
    for sec in sorted(both):
        if sec in ("gcode_macro _K2MODS_SETTINGS",):
            continue
        compare("%s = reference" % sec, merged, sec, k2, ref, sec, same_settings, mapping)
    only_ref = sorted(s for s in ref.sections() if not merged.has_section(s))
    print("in the reference only (left out on purpose): %s" % ", ".join(only_ref))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--stock", help="printer config folder with the stock gcode_macro.cfg")
    ap.add_argument("--reference", help="known-good custom macro file to compare with")
    a = ap.parse_args()
    merged = static_checks()
    if a.stock:
        stock_checks(merged, a.stock)
    if a.reference:
        reference_checks(merged, a.reference)
    print("\n%s: %d failure(s)" % ("PASS" if not FAILS else "FAIL", len(FAILS)))
    sys.exit(1 if FAILS else 0)


if __name__ == "__main__":
    main()
