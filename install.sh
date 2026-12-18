#!/bin/sh
# =============================================================================
# k2mods installer - Klipper macro mods for the Creality K2 Pro + CFS
#
# One line, on the printer (SSH as root):
#   sh -c "$(curl -fsSL https://raw.githubusercontent.com/paulorfo/k2pro-klipper-mods/main/install.sh)"
# or from a copy of the repo:
#   sh install.sh
#
# What it does: shows a menu, backs up the whole printer config folder,
# installs the modules you pick into config/k2mods/, adds ONE include line to
# printer.cfg, restarts Klipper and rolls back by itself if Klipper does not
# come back. It can also uninstall everything and restore any backup.
#
# Options (all optional):
#   --dry-run            show what would change, touch nothing
#   --action A           install | uninstall | restore | status (skips the menu)
#   --mods LIST          comma list of modules, or "all", or "tested"
#   --yes                do not ask for confirmation (non-interactive)
#   --force              install even when a stock macro does not match the
#                        version the mod was written for (NOT recommended)
#   --no-restart         do not restart Klipper at the end
#   --config-dir DIR     printer config folder (default /mnt/UDISK/printer_data/config)
#   --state-dir DIR      k2mods data + backups (default /mnt/UDISK/k2mods)
#   --backup FILE        with --action restore: which backup
# =============================================================================

K2MODS_VERSION="0.1.0"
REPO_OWNER="${K2MODS_OWNER:-paulorfo}"
REPO_NAME="k2pro-klipper-mods"
REPO_BRANCH="${K2MODS_BRANCH:-main}"
TESTED_FW="1.1.8.3"

CONFIG_DIR="/mnt/UDISK/printer_data/config"
STATE_DIR="/mnt/UDISK/k2mods"
MOONRAKER="${K2MODS_MOONRAKER:-http://127.0.0.1:7125}"
CRONTAB="${K2MODS_CRONTAB:-/etc/crontabs/root}"
# Moonraker components: updatable upstream Moonraker (Helper Script) or Creality's own
if [ -n "$K2MODS_MR_COMPONENTS" ]; then MOONRAKER_COMPONENTS="$K2MODS_MR_COMPONENTS"
elif [ -f /mnt/UDISK/moonraker/moonraker/components/timelapse.py ]; then MOONRAKER_COMPONENTS="/mnt/UDISK/moonraker/moonraker/components"
else MOONRAKER_COMPONENTS="/usr/share/moonraker/components"; fi
KLIPPER_EXTRAS="${K2MODS_KLIPPER_EXTRAS:-/usr/share/klipper/klippy/extras}"   # Creality's compiled CFS module lives here

DRY_RUN=0; YES=0; FORCE=0; NO_RESTART=0; ACTION=""; MODS_ARG=""; BACKUP_ARG=""

# Modules in menu order. Internal parts (_core, _variables, _end-print,
# _start-print, _tools) are added automatically.
ALL_MODS="chamber keep-filament resume-purge z-offset spoolman cfs-slots switch-slot ext-spool resume-guard purge-300 ext-unload wait-temp-fix timelapse"

# Stock macro fingerprints (md5 of the section without comments/blank lines),
# taken from a K2 Pro on firmware 1.1.8.3 (gcode_macro.cfg) + KAMP-K2.
FP_END_PRINT="9c3f0f1b617024858d4d376bac6a859c"
FP_RESUME_EXTERNAL="906933f6d353032ad7a745b239d431e2"
FP_START_PRINT_STOCK="4af70ef1de83a35102c136e299dca0e6"
FP_START_PRINT_KAMP="9eba0272da92533b6995f76d8806a455"
FP_RESUME="026233e7e4fc2de4d55c715ca790b747"
FP_QUIT_MATERIAL="f37b1aa7c009b2fe44ee3fc7848c8ff4"
FP_WAIT_TEMP="a7891d489446256af94dec53f0a4bb42"
FP_KAMP_G92="8cc1f11d8076992bfe91c22c7691ad75"
FP_EMPTY="d41d8cd98f00b204e9800998ecf8427e"

# ----------------------------------------------------------------------------- output
if [ -t 1 ]; then R="$(printf '\033[31m')"; G="$(printf '\033[32m')"; Y="$(printf '\033[33m')"; B="$(printf '\033[1m')"; N="$(printf '\033[0m')"; else R=""; G=""; Y=""; B=""; N=""; fi
say()  { printf '%s\n' "$*"; }
ok()   { printf '%s[ OK ]%s %s\n' "$G" "$N" "$*"; }
warn() { printf '%s[WARN]%s %s\n' "$Y" "$N" "$*"; }
err()  { printf '%s[FAIL]%s %s\n' "$R" "$N" "$*" >&2; }
die()  { err "$*"; exit 1; }
dry()  { printf '%s[DRY ]%s %s\n' "$Y" "$N" "$*"; }

# run a command, or only print it in dry-run mode
run() { if [ "$DRY_RUN" = 1 ]; then dry "$*"; else "$@"; fi; }

ask_yes() {   # ask_yes "question" -> 0 when the answer is yes
  [ "$YES" = 1 ] && return 0
  printf '%s [y/N] ' "$1"; read -r _a || return 1
  case "$_a" in y|Y|yes|YES|s|S|sim) return 0;; *) return 1;; esac
}

# ----------------------------------------------------------------------------- module info
mod_desc() {
  case "$1" in
    chamber)        echo "Rear fan never fights the chamber heater; extracts heat after hot prints";;
    keep-filament)  echo "Leave the filament in the nozzle at the end/cancel (no cut, no reload)";;
    resume-purge)   echo "Purge 42 mm instead of 82 mm when a paused print resumes";;
    z-offset)       echo "Remember your fine Z offset between prints (needs KAMP-K2)";;
    spoolman)       echo "Spoolman active spool follows the CFS slot really used";;
    cfs-slots)      echo "LOAD_SLOT_n, PRINT_FROM_SLOT_n, MAP_SLOT: choose the CFS slot yourself";;
    switch-slot)    echo "SWITCH_SLOT_n: change to another CFS slot in the middle of a print";;
    ext-spool)      echo "USE_EXTERNAL_SPOOL / USE_CFS; T0-T3 skip the CFS when it is off";;
    resume-guard)   echo "Refuse RESUME when the head has filament the CFS does not know";;
    purge-300)      echo "Minimum purge on material type change 370 -> 300 mm";;
    ext-unload)     echo "Cleaner external spool unload (right temp, cut over the chute, cool)";;
    wait-temp-fix)  echo "Part fan no longer stuck on when you preheat right after a print";;
    timelapse)      echo "Creality's own timelapses listed in Fluidd (needs moonraker-timelapse)";;
  esac
}
mod_status() {
  case "$1" in
    switch-slot|resume-guard|purge-300|ext-unload) echo "EXPERIMENTAL";;
    cfs-slots) echo "tested, screen-start part EXPERIMENTAL";;
    ext-spool) echo "beta";;
    wait-temp-fix) echo "tested offline";;
    timelapse) echo "tested on 1 printer";;
    *) echo "tested";;
  esac
}
is_experimental() { [ "$(mod_status "$1")" = "EXPERIMENTAL" ]; }
mod_parts() {   # internal parts each module cannot work without
  case "$1" in
    keep-filament) echo "_end-print";;
    z-offset)    echo "_end-print _variables";;
    spoolman)    echo "_tools _variables";;
    switch-slot) echo "_tools";;
    ext-spool)   echo "_tools";;
    ext-unload)  echo "_variables";;
  esac
}
mod_opt_parts() {   # internal parts that only add one feature: the module still installs without them
  case "$1" in
    chamber)   echo "_end-print";;
    cfs-slots) echo "_start-print";;
    ext-spool) echo "_start-print";;
  esac
}
opt_part_desc() {   # opt_part_desc MODULE PART -> what is lost without the part
  case "$1:$2" in
    chamber:_end-print)     echo "the heat extraction after a hot-chamber print (CHAMBER_GUARD and CHAMBER_COOL still work)";;
    cfs-slots:_start-print) echo "keeping your slot choice when a print is started from the printer screen (starts from Fluidd/Mainsail/slicer keep it)";;
    ext-spool:_start-print) echo "switching the CFS off by itself when it is unplugged at print start";;
  esac
}
mod_needs() {   # other modules each module needs
  case "$1" in switch-slot) echo "cfs-slots";; esac
}

# ----------------------------------------------------------------------------- args
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1;;
    --yes|-y) YES=1;;
    --force) FORCE=1;;
    --no-restart) NO_RESTART=1;;
    --action) shift; ACTION="$1";;
    --mods) shift; MODS_ARG="$1";;
    --config-dir) shift; CONFIG_DIR="$1";;
    --state-dir) shift; STATE_DIR="$1";;
    --backup) shift; BACKUP_ARG="$1";;
    -h|--help) sed -n '2,30p' "$0" 2>/dev/null; exit 0;;
    *) die "unknown option: $1 (try --help)";;
  esac
  shift
done

PRINTER_CFG="$CONFIG_DIR/printer.cfg"
MACRO_CFG="$CONFIG_DIR/gcode_macro.cfg"
KAMP_PURGE_CFG="$CONFIG_DIR/KAMP/Line_Purge.cfg"
MOD_DIR="$CONFIG_DIR/k2mods"
MAIN_CFG="$CONFIG_DIR/k2mods.cfg"
INCLUDE_LINE="[include k2mods.cfg]   # k2mods: keep this the LAST include (before SAVE_CONFIG)"
BACKUP_DIR="$STATE_DIR/backups"

# ----------------------------------------------------------------------------- helpers
http_get() {   # http_get URL -> body on stdout
  if command -v curl >/dev/null 2>&1; then curl -s -m 10 "$1"
  elif command -v wget >/dev/null 2>&1; then wget -q -T 10 -O - "$1"
  else return 1; fi
}
http_post() {
  if command -v curl >/dev/null 2>&1; then curl -s -m 20 -X POST "$1"
  elif command -v wget >/dev/null 2>&1; then wget -q -T 20 -O - --post-data='' "$1"
  else return 1; fi
}
json_field() {  # json_field NAME < json -> first string value of "NAME"
  sed -n "s/.*\"$1\": *\"\\([^\"]*\\)\".*/\\1/p" | head -n 1
}
print_state()  { http_get "$MOONRAKER/printer/objects/query?print_stats=state" 2>/dev/null | json_field state; }
klippy_state() { http_get "$MOONRAKER/printer/info" 2>/dev/null | json_field state; }
klippy_message() { http_get "$MOONRAKER/printer/info" 2>/dev/null | json_field state_message; }

firmware_version() {
  _v=""
  command -v fw_printenv >/dev/null 2>&1 && _v="$(fw_printenv -n version 2>/dev/null)"
  [ -n "$_v" ] && echo "$_v" || echo "unknown"
}

md5_of_stdin() {
  if command -v md5sum >/dev/null 2>&1; then md5sum | cut -c1-32; else echo "no-md5sum"; fi
}
# section_fp FILE "[section header]" -> md5 of the section body, comments and blank lines removed
section_fp() {
  [ -f "$1" ] || { echo "$FP_EMPTY"; return; }
  awk -v h="$2" '
    { c = $0; sub(/\r$/, "", c); sub(/#.*/, "", c); gsub(/^[ \t]+|[ \t]+$/, "", c) }
    substr(c, 1, 1) == "[" { if (inside) exit; if (c == h) inside = 1; next }
    inside && c != "" { print c }
  ' "$1" | md5_of_stdin
}

CFG_FILES=""
list_cfg_files() {   # every .cfg of the config except k2mods files and backups (paths without spaces)
  CFG_FILES="$(find "$CONFIG_DIR" -name '*.cfg' ! -path "$MOD_DIR/*" ! -path '*/backups/*' ! -name 'k2mods.cfg' 2>/dev/null | tr '\n' ' ')"
}
cfg_files_with() {   # cfg_files_with "[exact line]" -> files that contain that exact line
  [ -n "$CFG_FILES" ] || return 0
  grep -lxF "$1" $CFG_FILES 2>/dev/null
}
cfg_has_section() {   # cfg_has_section "[name]" -> 0 when any .cfg of the config (not k2mods) has it
  [ -n "$CFG_FILES" ] || return 1
  grep -qF "$1" $CFG_FILES 2>/dev/null
}

installed_mods() {    # modules listed in k2mods.cfg
  [ -f "$MAIN_CFG" ] || return 0
  sed -n 's/^\[include k2mods\/\([a-z0-9-]*\)\.cfg\].*/\1/p' "$MAIN_CFG" | grep -v -e '^core$' -e '^user_settings$' -e '^_' | tr '\n' ' '
  grep -q '^# timelapse: installed' "$MAIN_CFG" 2>/dev/null && printf 'timelapse '
}

in_list() { case " $2 " in *" $1 "*) return 0;; *) return 1;; esac; }

# ----------------------------------------------------------------------------- source files
SCRIPT_DIR=""
case "$0" in */install.sh|install.sh) SCRIPT_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd)";; esac
SRC=""
get_source() {
  if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/mods/core.cfg" ]; then SRC="$SCRIPT_DIR"; return 0; fi
  [ "$REPO_OWNER" = "OWNER" ] && die "No local copy of the repo and no download address set. Run install.sh from a copy of the repo."
  _url="https://github.com/$REPO_OWNER/$REPO_NAME/archive/refs/heads/$REPO_BRANCH.tar.gz"
  _tmp="$STATE_DIR/src"
  say "Downloading $_url"
  mkdir -p "$_tmp" || die "cannot create $_tmp"
  rm -rf "${_tmp:?}"/*
  if command -v curl >/dev/null 2>&1; then curl -fsSL "$_url" -o "$_tmp/src.tar.gz"
  else wget -q -O "$_tmp/src.tar.gz" "$_url"; fi || die "download failed (no internet, or no https support: copy the repo to the printer and run sh install.sh)"
  tar -xzf "$_tmp/src.tar.gz" -C "$_tmp" || die "cannot unpack the download"
  SRC="$(find "$_tmp" -maxdepth 2 -name mods -type d | head -n 1)"; SRC="${SRC%/mods}"
  [ -f "$SRC/mods/core.cfg" ] || die "download does not look like k2mods"
}

# ----------------------------------------------------------------------------- checks
FW=""; PSTATE=""; KAMP_START=1; CHECK_MSG=""
environment() {
  [ -f "$PRINTER_CFG" ] || die "printer.cfg not found in $CONFIG_DIR (use --config-dir)"
  FW="$(firmware_version)"
  list_cfg_files
  PSTATE="$(print_state)"; [ -n "$PSTATE" ] || PSTATE="unknown (Moonraker not reachable)"
}

# check_mod NAME -> 0 = can install; CHECK_MSG = reason when not
check_mod() {
  CHECK_MSG=""
  case "$1" in
    chamber)
      cfg_has_section "[heater_generic chamber_heater]" || { CHECK_MSG="no [heater_generic chamber_heater] (printer without chamber heater?)"; return 1; }
      cfg_has_section "[temperature_fan chamber_fan]" || { CHECK_MSG="no [temperature_fan chamber_fan]"; return 1; } ;;
    cfs-slots|switch-slot|spoolman|ext-spool|resume-guard|purge-300)
      cfg_has_section "[box]" || { CHECK_MSG="no CFS ([box] section) found"; return 1; } ;;
  esac
  # CFS commands/options must exist in YOUR firmware's compiled box module
  case "$1" in
    purge-300)   fw_has diff_material_type_min_flush_len strict || { CHECK_MSG="$FW_MSG"; return 1; } ;;
    cfs-slots)   fw_has BOX_MODIFY_TN || { CHECK_MSG="$FW_MSG"; return 1; } ;;
    switch-slot) fw_has BOX_MODIFY_TN && fw_has BOX_ERROR_CLEAR || { CHECK_MSG="$FW_MSG"; return 1; } ;;
    ext-spool)   fw_has BOX_ENABLE_CFS_PRINT || { CHECK_MSG="$FW_MSG"; return 1; } ;;
  esac
  case "$1" in
    z-offset)
      cfg_has_section "[gcode_macro _KAMP_State]" || { CHECK_MSG="needs KAMP-K2 (Helper Script); _KAMP_State not found"; return 1; }
      fp_ok "$KAMP_PURGE_CFG" "[gcode_macro G92]" "$FP_KAMP_G92" || { CHECK_MSG="KAMP-K2 G92 differs from the tested version"; return 1; } ;;
    timelapse)
      [ -f "$MOONRAKER_COMPONENTS/timelapse.py" ] || { CHECK_MSG="moonraker-timelapse component not installed (K2 Helper Script option 10 installs it)"; return 1; }
      grep -q '^\[timelapse\]' "$CONFIG_DIR/moonraker.conf" 2>/dev/null || { CHECK_MSG="no [timelapse] section in moonraker.conf"; return 1; }
      command -v python3 >/dev/null 2>&1 || { CHECK_MSG="python3 not found"; return 1; } ;;
  esac
  case "$1" in
    resume-purge)  fp_ok "$MACRO_CFG" "[gcode_macro RESUME_EXTERNAL]" "$FP_RESUME_EXTERNAL" || { CHECK_MSG="your RESUME_EXTERNAL differs from firmware $TESTED_FW"; return 1; } ;;
    resume-guard)  fp_ok "$MACRO_CFG" "[gcode_macro RESUME]" "$FP_RESUME" || { CHECK_MSG="your RESUME differs from firmware $TESTED_FW"; return 1; } ;;
    ext-unload)    fp_ok "$MACRO_CFG" "[gcode_macro QUIT_MATERIAL]" "$FP_QUIT_MATERIAL" || { CHECK_MSG="your QUIT_MATERIAL differs from firmware $TESTED_FW"; return 1; } ;;
    wait-temp-fix) fp_ok "$MACRO_CFG" "[delayed_gcode wait_temp]" "$FP_WAIT_TEMP" || { CHECK_MSG="your wait_temp differs from firmware $TESTED_FW"; return 1; } ;;
  esac
  for _p in $(mod_parts "$1"); do part_ok "$_p" || return 1; done
  return 0
}
FW_MSG=""
fw_has() {   # fw_has WORD [strict] -> 0 when Creality's box module knows WORD. Module not found: ok, unless strict
  _so="$(ls "$KLIPPER_EXTRAS"/box_wrapper*.so 2>/dev/null | head -n 1)"
  if [ -z "$_so" ]; then
    FW_MSG="cannot find Creality's box module in $KLIPPER_EXTRAS to check that your firmware supports $1"
    [ "$2" = strict ] && return 1 || return 0
  fi
  grep -q "$1" "$_so" 2>/dev/null && return 0
  FW_MSG="your firmware does not have $1 (older firmware?)"; return 1
}
part_ok() {   # part_ok PART -> 0 when the stock macro it overrides is the tested one; CHECK_MSG = reason
  case "$1" in
    _end-print) fp_ok "$MACRO_CFG" "[gcode_macro END_PRINT]" "$FP_END_PRINT" || { CHECK_MSG="your END_PRINT differs from firmware $TESTED_FW"; return 1; } ;;
    _start-print) start_print_kind || { CHECK_MSG="your START_PRINT differs from firmware $TESTED_FW (with or without KAMP-K2)"; return 1; } ;;
  esac
  return 0
}
fp_ok() {   # fp_ok FILE HEADER EXPECTED
  _fp="$(section_fp "$1" "$2")"
  [ "$_fp" = "$3" ] && return 0
  [ "$FORCE" = 1 ] && [ "$_fp" != "$FP_EMPTY" ] && { warn "$2 in $(basename "$1") differs from the tested version, installing anyway (--force)"; return 0; }
  return 1
}
start_print_kind() {   # sets KAMP_START 1/0
  _fp="$(section_fp "$MACRO_CFG" "[gcode_macro START_PRINT]")"
  if [ "$_fp" = "$FP_START_PRINT_KAMP" ]; then KAMP_START=1; return 0; fi
  if [ "$_fp" = "$FP_START_PRINT_STOCK" ]; then KAMP_START=0; return 0; fi
  if [ "$FORCE" = 1 ] && [ "$_fp" != "$FP_EMPTY" ]; then
    if cfg_has_section "[gcode_macro _KAMP_State]"; then KAMP_START=1; else KAMP_START=0; fi
    warn "START_PRINT differs from the tested version, installing anyway (--force), KAMP block = $KAMP_START"; return 0
  fi
  return 1
}

# other files that define a section k2mods also defines (e.g. an older custom macro file)
overlap_warnings() {
  for _f in "$@"; do
    grep -h '^\[' "$SRC/mods/$_f.cfg" 2>/dev/null
  done | sort -u | grep -v '^\[gcode_macro _K2MODS_SETTINGS\]' | while read -r _h; do
    _hits="$(cfg_files_with "$_h" | while read -r f; do basename "$f"; done | tr '\n' ' ')"
    case "$_h" in
      "[gcode_macro END_PRINT]"|"[gcode_macro START_PRINT]"|"[gcode_macro RESUME]"|"[gcode_macro RESUME_EXTERNAL]"|"[gcode_macro QUIT_MATERIAL]"|"[delayed_gcode wait_temp]") _hits="$(echo "$_hits" | sed 's/gcode_macro\.cfg//')";;
      "[gcode_macro G92]") _hits="$(echo "$_hits" | sed 's/Line_Purge\.cfg//')";;
      "[box]") _hits="$(echo "$_hits" | sed 's/box\.cfg//')";;
      "[gcode_macro CHAMBER_COOL]") _hits="$(echo "$_hits" | sed 's/fans_control\.cfg//; s/useful_macros\.cfg//')";;
    esac
    _hits="$(echo "$_hits" | tr -s ' ' | sed 's/^ //; s/ $//')"
    [ -n "$_hits" ] && warn "$_h is also defined in: $_hits (k2mods is included last and wins; check that file)"
  done
}

# ----------------------------------------------------------------------------- backup / restore
LAST_BACKUP=""
make_backup() {
  _ts="$(date +%Y%m%d-%H%M%S)"
  LAST_BACKUP="$BACKUP_DIR/config-$_ts.tar.gz"
  if [ "$DRY_RUN" = 1 ]; then dry "backup $CONFIG_DIR -> $LAST_BACKUP"; return 0; fi
  mkdir -p "$BACKUP_DIR" || die "cannot create $BACKUP_DIR"
  tar -czf "$LAST_BACKUP" -C "$CONFIG_DIR" --exclude './backups' . 2>/dev/null || tar -czf "$LAST_BACKUP" -C "$CONFIG_DIR" . || die "backup failed, nothing changed"
  [ -f "$CRONTAB" ] && cp "$CRONTAB" "$BACKUP_DIR/crontab-$_ts" 2>/dev/null
  ok "Backup: $LAST_BACKUP"
}
restore_backup() {   # restore_backup FILE
  [ -f "$1" ] || die "backup not found: $1"
  if [ "$DRY_RUN" = 1 ]; then dry "remove k2mods files, then unpack $1 into $CONFIG_DIR"; return 0; fi
  rm -rf "$MOD_DIR" "$MAIN_CFG"
  tar -xzf "$1" -C "$CONFIG_DIR" || die "restore failed"
  _cron="$(echo "$1" | sed 's/config-\(.*\)\.tar\.gz$/crontab-\1/')"
  if [ -f "$_cron" ] && [ -f "$CRONTAB" ]; then cp "$_cron" "$CRONTAB"; fi
  ok "Restored $1"
}

# ----------------------------------------------------------------------------- restart
restart_klipper() {   # restart_klipper ROLLBACK_FILE
  [ "$NO_RESTART" = 1 ] && { say "Not restarted (--no-restart). Run FIRMWARE_RESTART when the printer is idle."; return 0; }
  if [ "$DRY_RUN" = 1 ]; then dry "FIRMWARE_RESTART and wait for Klipper ready (rollback to the backup if it fails)"; return 0; fi
  http_post "$MOONRAKER/printer/firmware_restart" >/dev/null 2>&1 || { warn "Moonraker not reachable: run FIRMWARE_RESTART yourself"; return 0; }
  say "Restarting Klipper..."
  _i=0
  while [ $_i -lt 40 ]; do
    sleep 3; _i=$((_i + 1))
    [ "$(klippy_state)" = "ready" ] && { ok "Klipper is ready"; return 0; }
  done
  err "Klipper did not come back: $(klippy_message)"
  if [ -n "$1" ] && ask_yes "Restore the backup taken before this change and restart again?"; then
    restore_backup "$1"
    http_post "$MOONRAKER/printer/firmware_restart" >/dev/null 2>&1
    say "Rolled back. Check Klipper in Fluidd."
  fi
  return 1
}

busy_guard() {
  case "$PSTATE" in printing|paused)
    [ "$DRY_RUN" = 1 ] && { warn "printer is $PSTATE (dry-run continues)"; return 0; }
    die "the printer is $PSTATE: try again when it is idle";;
  esac
}

# ----------------------------------------------------------------------------- install
resolve_selection() {   # $1 = wanted modules -> SEL (with needed modules), PARTS, SKIPPED
  SEL=""; SKIPPED=""
  _want="$1"
  for _m in $_want; do for _n in $(mod_needs "$_m"); do in_list "$_n" "$_want" || { _want="$_want $_n"; say "  $_m needs $_n: added"; }; done; done
  for _m in $ALL_MODS; do
    in_list "$_m" "$_want" || continue
    if check_mod "$_m"; then SEL="$SEL $_m"; else SKIPPED="$SKIPPED $_m"; warn "skip $_m: $CHECK_MSG"; fi
  done
  for _m in $SEL; do for _n in $(mod_needs "$_m"); do
    in_list "$_n" "$SEL" || { SEL="$(echo " $SEL " | sed "s/ $_m / /")"; warn "skip $_m: $_n cannot be installed"; }
  done; done
  PARTS="core"; LIMITED=""
  for _p in _variables _end-print _start-print _tools; do
    for _m in $SEL; do in_list "$_p" "$(mod_parts "$_m")" && { PARTS="$PARTS $_p"; break; }; done
  done
  for _m in $SEL; do for _p in $(mod_opt_parts "$_m"); do
    in_list "$_p" "$PARTS" && continue
    if part_ok "$_p"; then PARTS="$PARTS $_p"
    else LIMITED="$LIMITED $_m"; warn "$_m: installed WITHOUT $(opt_part_desc "$_m" "$_p"). Reason: $CHECK_MSG"; fi
  done; done
  _ordered="core"; for _p in _variables _end-print _start-print _tools; do in_list "$_p" "$PARTS" && _ordered="$_ordered $_p"; done
  PARTS="$_ordered"; SEL="$(echo $SEL)"
}

has_save_variables_elsewhere() {
  [ -n "$CFG_FILES" ] || return 0
  grep -l '^\[save_variables\]' $CFG_FILES 2>/dev/null | head -n 1
}

do_install() {
  get_source
  busy_guard
  say ""; say "${B}Checking the modules against your printer${N}"
  resolve_selection "$1"
  [ -n "$SEL" ] || { warn "nothing to install"; return 1; }
  _cfgmods="$(echo " $SEL " | sed 's/ timelapse / /')"; _cfgmods="$(echo $_cfgmods)"
  _sv="$(has_save_variables_elsewhere)"
  if in_list _variables "$PARTS" && [ -n "$_sv" ]; then
    PARTS="$(echo " $PARTS " | sed 's/ _variables / /')"; PARTS="$(echo $PARTS)"
    warn "your config already has [save_variables] ($(basename "$_sv")): k2mods uses that file"
  fi
  overlap_warnings $PARTS $_cfgmods
  if in_list spoolman "$SEL" && ! grep -q '^\[spoolman\]' "$CONFIG_DIR/moonraker.conf" 2>/dev/null; then
    warn "spoolman: moonraker.conf has no [spoolman] section yet. The module installs, but nothing is counted until you add it (see docs/GUIDE.md)"
  fi
  say ""; say "${B}Plan${N}"
  say "  modules: $SEL"
  say "  internal parts: $PARTS"
  [ -n "$SKIPPED" ] && say "  skipped: $SKIPPED"
  [ -n "$LIMITED" ] && say "  installed with one feature less (see above):$LIMITED"
  _exp=""; for _m in $SEL; do is_experimental "$_m" && _exp="$_exp $_m"; done
  [ -n "$_exp" ] && warn "EXPERIMENTAL modules selected:$_exp. Not fully tested on a printer: stay next to the printer the first time."
  [ "$FW" != "$TESTED_FW" ] && warn "firmware is $FW, k2mods was tested on $TESTED_FW. Only modules whose checks passed are installed (see above)."
  [ "$DRY_RUN" = 1 ] || ask_yes "Back up the config and install?" || { say "Nothing changed."; return 1; }

  # build everything in a staging folder first
  _stage="${TMPDIR:-/tmp}/k2mods-stage.$$"
  rm -rf "$_stage"; mkdir -p "$_stage/k2mods" || die "cannot create $_stage"
  for _f in $PARTS $_cfgmods; do cp "$SRC/mods/$_f.cfg" "$_stage/k2mods/$_f.cfg" || die "missing mods/$_f.cfg"; done
  sed -i "s/^variable_version: .*/variable_version: '$K2MODS_VERSION'           # k2mods version (set by the installer)/" "$_stage/k2mods/core.cfg"
  [ -f "$_stage/k2mods/_start-print.cfg" ] && [ "$KAMP_START" = 0 ] && sed -i 's/^variable_kamp_start: 1 /variable_kamp_start: 0 /' "$_stage/k2mods/_start-print.cfg"
  {
    echo "# k2mods $K2MODS_VERSION - generated by install.sh on $(date '+%Y-%m-%d %H:%M'). Do not edit: run the installer again."
    echo "# Your own values go in k2mods/user_settings.cfg (kept on reinstall)."
    for _f in $PARTS $_cfgmods; do echo "[include k2mods/$_f.cfg]"; done
    echo "[include k2mods/user_settings.cfg]"
    in_list timelapse "$SEL" && echo "# timelapse: installed (cron job, not a Klipper file)"
  } > "$_stage/k2mods.cfg"
  if grep -qF '[include k2mods.cfg]' "$PRINTER_CFG"; then
    cp "$PRINTER_CFG" "$_stage/printer.cfg"
  else
    awk -v inc="$INCLUDE_LINE" '
      !done && /^#\*# <-+ SAVE_CONFIG -+>/ { print inc; print ""; done = 1 }
      { print }
      END { if (!done) print inc }' "$PRINTER_CFG" > "$_stage/printer.cfg"
  fi

  if [ "$DRY_RUN" = 1 ]; then
    dry "would write $MAIN_CFG:"; sed 's/^/        /' "$_stage/k2mods.cfg"
    dry "would copy into $MOD_DIR/: $(ls "$_stage/k2mods" | tr '\n' ' ')"
    [ -f "$MOD_DIR/user_settings.cfg" ] || dry "would create $MOD_DIR/user_settings.cfg"
    if cmp -s "$PRINTER_CFG" "$_stage/printer.cfg"; then dry "printer.cfg: include already there, unchanged"
    else dry "printer.cfg change:"; diff -u "$PRINTER_CFG" "$_stage/printer.cfg" | sed 's/^/        /'; fi
    in_list timelapse "$SEL" && dry "would install the timelapse sync script + cron job"
    make_backup; restart_klipper ""
    rm -rf "$_stage"; return 0
  fi

  make_backup
  mkdir -p "$MOD_DIR" || die "cannot create $MOD_DIR"
  for _old in "$MOD_DIR"/*.cfg; do [ -f "$_old" ] && [ "$(basename "$_old")" != user_settings.cfg ] && rm -f "$_old"; done
  cp "$_stage"/k2mods/*.cfg "$MOD_DIR/"
  [ -f "$MOD_DIR/user_settings.cfg" ] || cp "$SRC/mods/user_settings.cfg" "$MOD_DIR/user_settings.cfg"
  cp "$_stage/k2mods.cfg" "$MAIN_CFG"
  cmp -s "$PRINTER_CFG" "$_stage/printer.cfg" || cp "$_stage/printer.cfg" "$PRINTER_CFG"
  rm -rf "$_stage"
  if in_list timelapse "$SEL"; then install_timelapse; else remove_timelapse; fi
  mkdir -p "$STATE_DIR" && echo "$SEL" > "$STATE_DIR/installed"
  ok "Installed: $SEL"
  restart_klipper "$LAST_BACKUP"
}

install_timelapse() {
  mkdir -p "$STATE_DIR"
  cp "$SRC/extras/timelapse/k2mods_timelapse_sync.py" "$STATE_DIR/" || die "missing timelapse script"
  _py="$(command -v python3)"
  _line="*/5 * * * * $_py $STATE_DIR/k2mods_timelapse_sync.py --max-gb 0 >/dev/null 2>&1   # k2mods"
  touch "$CRONTAB"
  grep -q '# k2mods$' "$CRONTAB" || echo "$_line" >> "$CRONTAB"
  if [ -x /etc/init.d/cron ]; then /etc/init.d/cron enable >/dev/null 2>&1; /etc/init.d/cron restart >/dev/null 2>&1; fi
  ok "Timelapse sync: cron every 5 min (old videos are never deleted; see README for --max-gb)"
}
remove_timelapse() {
  [ -f "$CRONTAB" ] && grep -q '# k2mods$' "$CRONTAB" || return 0
  if [ "$DRY_RUN" = 1 ]; then dry "remove the k2mods cron line"; return 0; fi
  grep -v '# k2mods$' "$CRONTAB" > "$CRONTAB.k2mods.tmp" && cat "$CRONTAB.k2mods.tmp" > "$CRONTAB" && rm -f "$CRONTAB.k2mods.tmp"
  rm -f "$STATE_DIR/k2mods_timelapse_sync.py"
  [ -x /etc/init.d/cron ] && /etc/init.d/cron restart >/dev/null 2>&1
  ok "Timelapse sync removed (published videos stay in the timelapse folder)"
}

# ----------------------------------------------------------------------------- uninstall
do_uninstall() {
  busy_guard
  if [ ! -f "$MAIN_CFG" ] && ! grep -qF '[include k2mods.cfg]' "$PRINTER_CFG"; then warn "k2mods is not installed"; return 0; fi
  say "This removes: the include line in printer.cfg, k2mods.cfg, the k2mods/ folder (your user_settings.cfg is kept in the backup), the timelapse cron job."
  say "Kept: k2mods_variables.cfg (saved Z offset, spool table) and the backups."
  [ "$DRY_RUN" = 1 ] || ask_yes "Back up the config and uninstall k2mods?" || { say "Nothing changed."; return 1; }
  make_backup
  if [ "$DRY_RUN" = 1 ]; then
    dry "remove '[include k2mods.cfg]' from printer.cfg, delete $MAIN_CFG and $MOD_DIR"
  else
    # drop the include line and the blank line the installer put after it
    awk 'index($0, "[include k2mods.cfg]") == 1 { drop = 1; next }
         drop && $0 == "" { drop = 0; next }
         { drop = 0; print }' "$PRINTER_CFG" > "$PRINTER_CFG.k2mods.tmp" && cat "$PRINTER_CFG.k2mods.tmp" > "$PRINTER_CFG" && rm -f "$PRINTER_CFG.k2mods.tmp"
    rm -rf "$MOD_DIR" "$MAIN_CFG" "$STATE_DIR/installed"
  fi
  remove_timelapse
  ok "k2mods removed"
  restart_klipper "$LAST_BACKUP"
}

# ----------------------------------------------------------------------------- restore
do_restore() {
  busy_guard
  _b="$BACKUP_ARG"
  if [ -z "$_b" ]; then
    _list="$(ls -1t "$BACKUP_DIR"/config-*.tar.gz 2>/dev/null)"
    [ -n "$_list" ] || die "no backups in $BACKUP_DIR"
    say "Backups (newest first):"; echo "$_list" | awk '{ printf "  %d) %s\n", NR, $0 }'
    [ "$YES" = 1 ] && die "--yes needs --backup FILE"
    printf 'Number to restore (empty = cancel): '; read -r _n || return 1
    [ -n "$_n" ] || return 1
    _b="$(echo "$_list" | sed -n "${_n}p")"; [ -n "$_b" ] || die "no such backup"
  fi
  say "Restore puts back every file of $(basename "$_b") in $CONFIG_DIR (files added later stay, except k2mods ones)."
  [ "$DRY_RUN" = 1 ] || ask_yes "Restore it now? (a backup of the current state is taken first)" || return 1
  make_backup
  restore_backup "$_b"
  restart_klipper ""
}

do_status() {
  say "k2mods $K2MODS_VERSION   firmware: $FW (tested: $TESTED_FW)   printer: $PSTATE"
  _i="$(installed_mods)"
  say "installed: ${_i:-none}"
  grep -qF '[include k2mods.cfg]' "$PRINTER_CFG" && say "printer.cfg include: yes" || say "printer.cfg include: no"
  _n="$(ls -1 "$BACKUP_DIR"/config-*.tar.gz 2>/dev/null | wc -l)"; say "backups: $_n in $BACKUP_DIR"
  say ""
  say "${B}Compatibility report${N} (paste this in a GitHub issue to ask for support of your printer)"
  say "  model: $(printer_model)   firmware: $FW   KAMP-K2: $(cfg_has_section "[gcode_macro _KAMP_State]" && echo yes || echo no)   CFS: $(cfg_has_section "[box]" && echo yes || echo no)   chamber heater: $(cfg_has_section "[heater_generic chamber_heater]" && echo yes || echo no)"
  _caps=""; for _w in BOX_MODIFY_TN BOX_ERROR_CLEAR BOX_ENABLE_CFS_PRINT diff_material_type_min_flush_len; do
    if fw_has "$_w" strict; then _caps="$_caps $_w=yes"; else case "$FW_MSG" in cannot*) _caps="$_caps $_w=?";; *) _caps="$_caps $_w=no";; esac; fi
  done
  say "  CFS firmware:$_caps"
  for _x in "END_PRINT|[gcode_macro END_PRINT]|$FP_END_PRINT|$MACRO_CFG" \
            "START_PRINT|[gcode_macro START_PRINT]|$FP_START_PRINT_KAMP $FP_START_PRINT_STOCK|$MACRO_CFG" \
            "RESUME|[gcode_macro RESUME]|$FP_RESUME|$MACRO_CFG" \
            "RESUME_EXTERNAL|[gcode_macro RESUME_EXTERNAL]|$FP_RESUME_EXTERNAL|$MACRO_CFG" \
            "QUIT_MATERIAL|[gcode_macro QUIT_MATERIAL]|$FP_QUIT_MATERIAL|$MACRO_CFG" \
            "wait_temp|[delayed_gcode wait_temp]|$FP_WAIT_TEMP|$MACRO_CFG" \
            "KAMP G92|[gcode_macro G92]|$FP_KAMP_G92|$KAMP_PURGE_CFG"; do
    _name="${_x%%|*}"; _r="${_x#*|}"; _hdr="${_r%%|*}"; _r="${_r#*|}"; _exp="${_r%%|*}"; _file="${_r#*|}"
    _fp="$(section_fp "$_file" "$_hdr")"
    if [ "$_fp" = "$FP_EMPTY" ]; then _res="not found"; elif in_list "$_fp" "$_exp"; then _res="same as tested"; else _res="DIFFERENT"; fi
    printf '  %-16s %-15s %s\n' "$_name" "$_res" "$_fp"
  done
}
printer_model() {   # model code + size from the first lines of printer.cfg (e.g. "F012 300*300*300")
  _code="$(sed -n '1,5p' "$PRINTER_CFG" | sed -n 's/^# *\(F0[0-9][0-9]\).*/\1/p' | head -n 1)"
  _size="$(sed -n '1,5p' "$PRINTER_CFG" | sed -n 's/^# *Printer_size: *//p' | head -n 1)"
  case "$_code" in F012) _name="K2 Pro";; F008) _name="K2 Plus";; F021) _name="K2";; *) _name="";; esac
  echo "${_code:-unknown}${_name:+ ($_name)} ${_size}"
}

# ----------------------------------------------------------------------------- menu
expand_mods() {   # "all" | "tested" | comma list -> space list
  case "$1" in
    all) echo "$ALL_MODS";;
    tested) for _m in $ALL_MODS; do is_experimental "$_m" || printf '%s ' "$_m"; done;;
    *) echo "$1" | tr ',' ' ';;
  esac
}

menu() {
  _sel="$(installed_mods)"
  while :; do
    say ""
    _inst="$(installed_mods)"
    say "${B}k2mods $K2MODS_VERSION${N} - Klipper mods for the Creality K2 Pro + CFS"
    say "firmware: $FW (tested: $TESTED_FW)   printer: $PSTATE   installed: ${_inst:-none}"
    [ "$DRY_RUN" = 1 ] && say "${Y}DRY RUN: nothing will be changed${N}"
    say ""
    _i=0
    for _m in $ALL_MODS; do
      _i=$((_i + 1))
      in_list "$_m" "$_sel" && _x="x" || _x=" "
      _st="$(mod_status "$_m")"; is_experimental "$_m" && _st="${R}${_st}${N}"
      printf ' %2d) [%s] %-14s %s (%s)\n' "$_i" "$_x" "$_m" "$(mod_desc "$_m")" "$_st"
    done
    say ""
    say "  numbers = select/unselect (e.g. 1 2 5)   t = all tested   a = everything (incl. EXPERIMENTAL)   n = none"
    say "  i = install/update selected   u = uninstall all   r = restore a backup   s = status   q = quit"
    printf 'Choice: '; read -r _c || exit 0
    case "$_c" in
      q|Q) exit 0;;
      n|N) _sel="";;
      t|T) _sel="$(expand_mods tested)";;
      a|A) _sel="$(expand_mods all)";;
      s|S) do_status;;
      i|I) [ -n "$(echo $_sel)" ] || { warn "select at least one module"; continue; }; do_install "$_sel"; exit $?;;
      u|U) do_uninstall; exit $?;;
      r|R) do_restore; exit $?;;
      *) for _k in $_c; do
           _m="$(echo $ALL_MODS | tr ' ' '\n' | sed -n "${_k}p" 2>/dev/null)"
           [ -n "$_m" ] || { warn "no option $_k"; continue; }
           if in_list "$_m" "$_sel"; then _sel="$(echo " $_sel " | sed "s/ $_m / /")"; else _sel="$_sel $_m"; fi
         done;;
    esac
  done
}

# ----------------------------------------------------------------------------- main
[ "$(id -u 2>/dev/null)" = 0 ] || [ "$DRY_RUN" = 1 ] || [ "$CONFIG_DIR" != "/mnt/UDISK/printer_data/config" ] || die "run as root on the printer"
environment
case "$ACTION" in
  "") menu;;
  install) [ -n "$MODS_ARG" ] || die "--action install needs --mods"; do_install "$(expand_mods "$MODS_ARG")";;
  uninstall) do_uninstall;;
  restore) do_restore;;
  status) do_status;;
  *) die "unknown action: $ACTION";;
esac
