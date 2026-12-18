# k2pro-klipper-mods

Klipper macro mods for the **Creality K2 series with CFS** (written on a K2 Pro),
collected on one printer over weeks of daily use:

- the rear fan stops fighting the chamber heater, and cools the chamber after hot prints
- the filament stays in the nozzle between prints (no cut + reload + 150 mm purge every time)
- your fine Z offset survives to the next print
- Spoolman counts filament on the spool of the slot really used
- choose the CFS slot yourself, even switch slots in the middle of a print
- a few fixes for stock firmware annoyances

> **New to this? Start with the step-by-step guide: [docs/GUIDE.md](docs/GUIDE.md)**
> (from a stock K2: root access, Helper Script, install, slicer, bed mesh, tests).

Everything is a module: install only what you want, uninstall at any time.
The installer backs up your whole config folder before it changes anything.

> [!WARNING]
> **Read this before you install.**
>
> - **Use at your own risk.** These mods change how the printer purges, heats,
>   cuts and loads filament. A mistake can waste filament, drip on the bed or
>   stop a print. Nobody here can be responsible for your printer.
> - **Fully tested on ONE printer only:** a K2 Pro with CFS, firmware
>   **1.1.8.3**, with **KAMP-K2** from the K2 Helper Script. See
>   [Compatibility](#compatibility) for other models and firmware.
> - Modules marked **EXPERIMENTAL** have not run on a real print yet, or only
>   partly. They are not selected by default. If you install one, stay next to
>   the printer the first time it runs.
> - **After every Creality firmware update, run the installer again.** An
>   update can replace `printer.cfg` (the mods then silently stop working) or
>   change the stock macros the mods are built on. The installer checks again
>   and turns off whatever no longer fits.
> - Your own edits to Creality's `gcode_macro.cfg` make the installer skip the
>   modules that override those macros. That is on purpose.

## Before you start

You need, on your side:

1. **Root access over SSH.** Enable root in the printer screen settings
   (look for "Root account"; the screen shows the password), then from a
   computer: `ssh root@<printer-ip>`. The
   [K2 Helper Script](https://github.com/bbraeu/Creality-Helper-Script-K2)
   page explains it step by step.
2. **Fluidd or Mainsail** to see the macro buttons and messages (usually
   `http://<printer-ip>:4408`; the K2 Helper Script can install them).
3. **The printer idle**: no print running or paused. The installer refuses
   otherwise, and it restarts Klipper at the end (the screen reconnects after
   a few seconds).
4. Per module, only if you want that module:

| Module | Needs |
|---|---|
| `z-offset` | **KAMP-K2** from the [K2 Helper Script](https://github.com/bbraeu/Creality-Helper-Script-K2) (the installer skips the module without it) |
| `spoolman` | a [Spoolman](https://github.com/Donkie/Spoolman) server and Moonraker's `[spoolman]` section in `moonraker.conf` |
| `timelapse` | the [moonraker-timelapse](https://github.com/mainsail-crew/moonraker-timelapse) component installed first, with `[timelapse]` in `moonraker.conf` |
| `chamber` | a chamber heater (K2 Pro / K2 Plus); skipped on printers without one |
| CFS modules | a CFS connected and set up |

You do **not** need to change your slicer, but `slicer/` has matching
OrcaSlicer start/end G-code (optional).

## Install

On the printer, over SSH, one of these:

```sh
sh -c "$(curl -fsSL https://raw.githubusercontent.com/paulorfo/k2pro-klipper-mods/main/install.sh)"
```

```sh
wget -O /tmp/k2mods-install.sh https://raw.githubusercontent.com/paulorfo/k2pro-klipper-mods/main/install.sh && sh /tmp/k2mods-install.sh
```

If neither works (no `curl`/`wget`, no HTTPS, or no internet on the printer),
download the repo on your computer (green **Code** button > Download ZIP),
unzip it, and copy it over:

```sh
scp -r k2pro-klipper-mods root@<printer-ip>:/tmp/
ssh root@<printer-ip> sh /tmp/k2pro-klipper-mods/install.sh
```

**First time? Start with a dry run.** It shows what it would do, including
the exact change to `printer.cfg`, and changes nothing in your config:

```sh
sh /tmp/k2mods-install.sh --dry-run
```

### The menu

```
k2mods 0.1.0 - Klipper mods for the Creality K2 Pro + CFS
firmware: 1.1.8.3 (tested: 1.1.8.3)   printer: ready   installed: none

  1) [ ] chamber        Rear fan never fights the chamber heater; extracts heat after hot prints (tested)
  2) [ ] keep-filament  Leave the filament in the nozzle at the end/cancel (no cut, no reload) (tested)
  ...
  7) [ ] switch-slot    SWITCH_SLOT_n: change to another CFS slot in the middle of a print (EXPERIMENTAL)
  ...
 13) [ ] timelapse      Creality's own timelapses listed in Fluidd (needs moonraker-timelapse) (tested on 1 printer)

  numbers = select/unselect (e.g. 1 2 5)   t = all tested   a = everything (incl. EXPERIMENTAL)   n = none
  i = install/update selected   u = uninstall all   r = restore a backup   s = status   q = quit
```

Type `t` (all tested modules), `a` (everything, as on the original printer, EXPERIMENTAL included) or the numbers you want, then `i`.

### What install does, step by step

1. Refuses to run while a print is running or paused.
2. Checks every selected module against **your** printer: needed hardware and
   config sections, KAMP, the CFS commands in your firmware, and a fingerprint
   of every stock macro the module changes. A module that does not fit is
   **skipped** and the reason is printed. Some modules install with one
   feature less (printed too).
3. Shows the plan and asks for confirmation.
4. Backs up the whole config folder to
   `/mnt/UDISK/k2mods/backups/config-<date>.tar.gz`.
5. Copies the modules to `config/k2mods/`, writes `config/k2mods.cfg`, and
   adds **one** line to `printer.cfg`, just above the `SAVE_CONFIG` block:
   `[include k2mods.cfg]`. Nothing else in your files is edited.
6. Restarts Klipper (`FIRMWARE_RESTART`) and waits for it. If Klipper does
   not come back `ready`, it offers to put the backup back.

After install, run the macro `K2MODS_STATUS` in Fluidd / Mainsail: it lists
the active modules.

### Update, uninstall, restore

- **Update / change modules:** run the installer again and select the new
  list. It replaces the module files; your `k2mods/user_settings.cfg` is
  never overwritten.
- **Uninstall:** menu `u` (or `--action uninstall`). Removes the include line,
  `k2mods.cfg`, the `k2mods/` folder and the timelapse cron job, after a new
  backup. Keeps `k2mods_variables.cfg` (saved Z offset, spool table) and the
  backups. Your printer is back to stock macros after the restart.
- **Restore:** menu `r` (or `--action restore --backup FILE`) puts any backup
  back exactly as it was, then restarts Klipper.
- **Something is wrong and Klipper does not start?** From SSH:
  `sh /tmp/k2mods-install.sh --action uninstall --yes`, or restore the last
  backup by hand:
  `tar -xzf /mnt/UDISK/k2mods/backups/<newest>.tar.gz -C /mnt/UDISK/printer_data/config`
  then restart the printer.

### Command-line options

```sh
sh install.sh --dry-run                                   # show, change nothing
sh install.sh --action install --mods tested --yes         # all tested modules, no questions
sh install.sh --action install --mods chamber,keep-filament,z-offset --yes
sh install.sh --action status                              # what is installed + compatibility report
sh install.sh --action uninstall --yes
sh install.sh --action restore --backup /mnt/UDISK/k2mods/backups/config-20261218-110302.tar.gz
sh install.sh --no-restart ...                             # do not restart Klipper at the end
```

`--force` installs a module even when your stock macro differs from the one
it was written for. **Do not use it** unless you compared the macros yourself:
the module would replace your macro with the 1.1.8.3 version.

## Modules

| Module | What it does | Status |
|---|---|---|
| `chamber` | The rear fan (`chamber_fan`) and the chamber heater share one sensor and fight on stock firmware (fan starts at 35 C while the heater aims for 60 C). `CHAMBER_GUARD` keeps the fan target above the heater target and resets it when idle; after a hot-chamber print the fan keeps extracting heat at max 50 % until the chamber is below 36 C. Better `CHAMBER_COOL`. | tested |
| `keep-filament` | Finished and cancelled prints leave the filament in the nozzle (no cut, no retract into the CFS). The next print on the same slot skips cut + reload + 150 mm purge: ~90 s and 150 mm saved. Another slot still does its normal swap. `END_PRINT KEEP_FILAMENT=0` for one print. | tested |
| `resume-purge` | Resume after a pause pushes 42 mm instead of 82 mm (`resume_purge_mm`). | tested |
| `z-offset` | Your fine Z offset (Tune page) is saved at the end of a print and applied at the next one, instead of being reset to 0. Only values within +-0.30 mm. **Needs KAMP-K2.** | tested |
| `spoolman` | Every tool change makes the Spoolman spool of the slot really used the active one (also after a CFS auto-refill or a slot remap). Link spools with `SET_SLOT_SPOOL SLOT=2 ID=7`, show with `SLOT_SPOOLS`. | tested |
| `cfs-slots` | Choose the slot yourself: `LOAD_SLOT_1..4`, `PRINT_FROM_SLOT_1..4`, `MAP_SLOT FILE=2 SLOT=4`, `SLOTS_NORMAL`, `SHOW_SLOT_MAP`. No material/colour matching: you decide, so only force materials that print at similar settings. | tested; keeping the choice on a start **from the printer screen** is EXPERIMENTAL |
| `switch-slot` | `SWITCH_SLOT_1..4` during a print: pause, switch to that slot (cut, load, purge), check it loaded, resume. If the slot did not load, the print stays paused. | **EXPERIMENTAL** |
| `ext-spool` | `USE_EXTERNAL_SPOOL` / `USE_CFS`. With the CFS off, T0-T3 skip the CFS load. START_PRINT switches the CFS off by itself when it is unplugged. | beta |
| `resume-guard` | Refuses RESUME when the head sees filament but the CFS does not know any loaded slot (a loose piece between head and hub would be printed). | **EXPERIMENTAL** |
| `purge-300` | Minimum purge on a material type change 370 -> 300 mm (the firmware refuses less). | **EXPERIMENTAL** |
| `ext-unload` | Cleaner external spool unload: the right temperature (`EXT_SPOOL_TEMP TEMP=220`), purge and cut over the chute, cool down, shake off the string, park over the chute. | **EXPERIMENTAL** |
| `wait-temp-fix` | The part fan no longer stays on forever when you preheat right after a print. | tested offline |
| `timelapse` | Lists the K2's own timelapse videos (recorded for every print; the Creality app only shows cloud uploads) in Fluidd / Mainsail / Mobileraker, using hard links (no extra space). | tested on 1 printer |

`t` in the menu, or `--mods tested`, selects every module not marked EXPERIMENTAL.
Each file in `mods/` starts with a longer explanation of what it changes.

### Things to know

- **keep-filament + power off:** after a Klipper restart or a power cycle the
  CFS forgets which slot is in the nozzle, while the filament is still there.
  The next print handles it, but a resume after a pause could print from that
  piece: install `resume-guard` too if you switch slots often.
- **cfs-slots:** the slot choice stays until `SLOTS_NORMAL` or a Klipper
  restart. Check `SHOW_SLOT_MAP` before a print if you are not sure.
- **T100-T103 in Fluidd:** the mods keep Creality's T0-T3 commands under those
  names. Fluidd shows them in its tool card: cosmetic, ignore them.
- **Settings:** `config/k2mods/user_settings.cfg` lists every setting,
  commented out. Remove the `#`, change the value, `FIRMWARE_RESTART`.
  For one session only:
  `SET_GCODE_VARIABLE MACRO=_K2MODS_SETTINGS VARIABLE=keep_filament VALUE=0`

## Compatibility

The installer does not trust model names or version numbers. It checks each
module against what is really on your printer, and skips or reduces what does
not match:

| Check | What happens if it fails |
|---|---|
| Stock macro fingerprint (END_PRINT, START_PRINT, RESUME, RESUME_EXTERNAL, QUIT_MATERIAL, wait_temp, KAMP G92) | modules that replace that macro are skipped |
| START_PRINT / END_PRINT differ | `chamber`, `cfs-slots`, `ext-spool` still install, **without** the part that needs that macro (printed) |
| CFS command missing in your firmware (`BOX_MODIFY_TN`, `BOX_ENABLE_CFS_PRINT`, ...) | that module is skipped |
| `purge-300` option unknown to your firmware | skipped (an unknown option would stop Klipper) |
| No chamber heater, no CFS, no KAMP, no moonraker-timelapse | that module is skipped |

What that means in practice:

| Printer | Expected |
|---|---|
| K2 Pro, firmware 1.1.8.3 | everything (this is the tested printer) |
| K2 Plus / K2, same firmware generation | most likely the same as the K2 Pro: Creality uses the same macro file across the K2 models. **Not tested.** |
| Older firmware (e.g. Creality's open-source snapshot, V1.1.3.x) | checked offline: `chamber`, `spoolman`, `cfs-slots`, `switch-slot`, `ext-spool`, `resume-guard`, `wait-temp-fix` install, some with one feature less; `keep-filament`, `resume-purge`, `z-offset`, `purge-300`, `ext-unload` are skipped |
| Newer firmware | whatever still matches installs; the rest is skipped until the mods are updated |

**Help add your printer:** run `sh install.sh --action status` and paste the
"Compatibility report" part in a
[GitHub issue](https://github.com/paulorfo/k2pro-klipper-mods/issues), with
your model and firmware version (printer screen > Settings > About). It
contains no personal data: model code, firmware, and checksums of the stock
macros.

## Optional extras

- **Slicer:** `slicer/` has OrcaSlicer machine start/end G-code (chamber
  target by material, KAMP `LINE_PURGE`). See [slicer/README.md](slicer/README.md).
- **Home Assistant:** `home-assistant/` has a Spoolman package and three
  blueprints (spool locations to the printer, external spool temperature from
  Spoolman, Spoolman follows a CFS auto-refill). See
  [home-assistant/README.md](home-assistant/README.md).

## Files on the printer

| Path | What |
|---|---|
| `config/k2mods.cfg` | generated list of includes (do not edit) |
| `config/k2mods/*.cfg` | the modules (replaced on update) |
| `config/k2mods/user_settings.cfg` | your settings (never overwritten) |
| `config/k2mods_variables.cfg` | saved values (Z offset, spool table, Ext temperature); your own `[save_variables]` file is used instead if you already have one |
| `/mnt/UDISK/k2mods/backups/` | backups made by the installer (delete old ones by hand when you need the space) |
| `/mnt/UDISK/k2mods/k2mods_timelapse_sync.py` | timelapse sync (cron, every 5 minutes) |

## Known conflicts

- If another file defines the same macro (END_PRINT, T0, RESUME, ...) and is
  included **after** `k2mods.cfg`, that file wins. The installer warns when it
  finds the same macro elsewhere in your config. Keep `[include k2mods.cfg]`
  as the last include.
- Other macro packs that also change END_PRINT / START_PRINT: install one or
  the other, not both.
- Creality's firmware cuts G-code lines at `#`, even inside macro text. If you
  edit the modules, never put `#` right after text on a G-code line.

## For developers

`tools/validate.py` checks the modules without a printer: parses them like
Klipper, renders every macro with many printer states, and compares the
overrides with the stock macros.

```sh
pip install jinja2
python tools/validate.py --stock path/to/stock/config
```

## Credits and license

Built on Creality's K2 firmware macros (GPL-3.0), the
[K2 Helper Script](https://github.com/bbraeu/Creality-Helper-Script-K2) /
KAMP-K2, and mainsail-crew's moonraker-timelapse. Not affiliated with Creality.

Released under the [GPL-3.0](LICENSE) license.
