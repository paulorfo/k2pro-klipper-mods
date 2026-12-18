# k2pro-klipper-mods

Klipper macro mods for the **Creality K2 Pro with CFS**, collected on one
printer over a few weeks of daily use: a quieter, smarter chamber fan, filament
kept in the nozzle between prints, a Z offset that survives, Spoolman counting
on the right spool, choosing the CFS slot yourself, and a few fixes for stock
firmware annoyances.

Everything is a module: install only what you want, uninstall at any time,
and the installer backs up your whole config folder first.

> **Read this first**
>
> - Written and tested on **one K2 Pro, firmware 1.1.8.3**, with
>   **KAMP-K2 from the K2 Helper Script** installed. Other firmware versions,
>   the K2 Plus or K2 Base were **not** tested.
> - Several mods override Creality macros (END_PRINT, START_PRINT, RESUME,
>   T0-T3...). Before it installs one, the installer compares your stock macro
>   with the one the mod was written against (fingerprint). If yours differs
>   (other firmware, your own edits), that module is **skipped**. `--force`
>   exists, but then you are on your own.
> - A **Creality firmware update** can replace `printer.cfg` and drop the
>   include line, or change the stock macros. After any firmware update, run
>   the installer again: it re-checks the fingerprints and re-adds the include.
> - Modules marked **EXPERIMENTAL** have not run on a real print yet (or only
>   partly). Stay next to the printer the first time you use them.
> - You use this at your own risk. It touches the purge, heaters and filament
>   path of an expensive printer. Keep the backup the installer makes.

## Install

You need root SSH on the printer (Creality's "root" switch in the screen
settings; the K2 Helper Script guide explains it). Then, on the printer:

```sh
sh -c "$(curl -fsSL https://raw.githubusercontent.com/paulorfo/k2pro-klipper-mods/main/install.sh)"
```

No internet on the printer? Copy the repo over and run it locally:

```sh
scp -r k2pro-klipper-mods root@<printer-ip>:/tmp/
ssh root@<printer-ip> sh /tmp/k2pro-klipper-mods/install.sh
```

The menu:

```
k2mods 0.1.0 - Klipper mods for the Creality K2 Pro + CFS
firmware: 1.1.8.3 (tested: 1.1.8.3)   printer: ready   installed: none

  1) [ ] chamber        Rear fan never fights the chamber heater; extracts heat after hot prints (tested)
  2) [ ] keep-filament  Leave the filament in the nozzle at the end/cancel (no cut, no reload) (tested)
  ...
  7) [ ] switch-slot    SWITCH_SLOT_n: change to another CFS slot in the middle of a print (EXPERIMENTAL)
  ...
 13) [ ] timelapse      Creality's own timelapses listed in Fluidd (needs moonraker-timelapse) (tested on 1 printer)

  numbers = select/unselect (e.g. 1 2 5)   t = all tested   n = none
  i = install/update selected   u = uninstall all   r = restore a backup   s = status   q = quit
```

What **install** does, in this order:

1. Refuses to run while a print is running or paused.
2. Checks every selected module against your printer (needed sections, KAMP,
   stock macro fingerprints). Modules that do not fit are skipped and listed.
3. Backs up the whole config folder to
   `/mnt/UDISK/k2mods/backups/config-<date>.tar.gz`.
4. Copies the modules to `config/k2mods/`, writes `config/k2mods.cfg`, and
   adds **one** line to `printer.cfg`, just above the `SAVE_CONFIG` block:
   `[include k2mods.cfg]`.
5. Runs `FIRMWARE_RESTART` and waits for Klipper. If Klipper does not come
   back `ready`, it offers to put the backup back.

Try it without changing anything: `sh install.sh --dry-run` (shows the files
it would write and the exact `printer.cfg` diff).

Non-interactive:

```sh
sh install.sh --action install --mods tested --yes
sh install.sh --action install --mods chamber,keep-filament,z-offset --yes
sh install.sh --action status
sh install.sh --action uninstall --yes
sh install.sh --action restore --backup /mnt/UDISK/k2mods/backups/config-20261218-110302.tar.gz
```

Running install again with another selection replaces the module list
(add or remove modules that way). Your `k2mods/user_settings.cfg` is never
overwritten.

**Uninstall** removes the include line, `k2mods.cfg`, the `k2mods/` folder and
the timelapse cron job, after a new backup. It keeps
`k2mods_variables.cfg` (saved Z offset, spool table) and all backups.
**Restore** puts any backup back as it was.

## Modules

| Module | What it does | Status |
|---|---|---|
| `chamber` | The rear fan (`chamber_fan`) and the chamber heater share one sensor and fight on stock firmware (fan starts at 35 C while the heater aims for 60 C). `CHAMBER_GUARD` keeps the fan target above the heater target, resets it when idle, and after a hot-chamber print keeps extracting heat at max 50 % until the chamber is below 36 C. Better `CHAMBER_COOL`. | tested |
| `keep-filament` | Finished and cancelled prints leave the filament in the nozzle (no cut, no retract into the CFS). The next print on the same slot skips cut + reload + 150 mm purge: ~90 s and 150 mm saved. `END_PRINT KEEP_FILAMENT=0` for one print. | tested |
| `resume-purge` | Resume after a pause pushes 42 mm instead of 82 mm (`resume_purge_mm`). | tested |
| `z-offset` | Your fine Z offset (Tune page) is saved at the end of a print and applied at the next one, instead of being reset to 0. Range limited to +-0.30 mm. **Needs KAMP-K2.** | tested |
| `spoolman` | Every tool change activates the Spoolman spool of the slot really used (after CFS auto-refill or a slot remap too). `SET_SLOT_SPOOL SLOT=2 ID=7`, `SLOT_SPOOLS`. Needs Moonraker's `[spoolman]` section. | tested |
| `cfs-slots` | Choose the slot yourself: `LOAD_SLOT_1..4`, `PRINT_FROM_SLOT_1..4`, `MAP_SLOT FILE=2 SLOT=4`, `SLOTS_NORMAL`, `SHOW_SLOT_MAP`. No material/colour matching, you decide. | tested; keeping the choice on a start **from the printer screen** is EXPERIMENTAL |
| `switch-slot` | `SWITCH_SLOT_1..4` during a print: pause, switch to that slot (cut, load, purge), check it loaded, resume. | **EXPERIMENTAL** |
| `ext-spool` | `USE_EXTERNAL_SPOOL` / `USE_CFS`. With the CFS off, T0-T3 skip the CFS load. START_PRINT switches the CFS off by itself when it is unplugged. | beta |
| `resume-guard` | Refuses RESUME when the head sees filament but the CFS does not know any loaded slot (a loose piece between head and hub). | **EXPERIMENTAL** |
| `purge-300` | Minimum purge on a material type change 370 -> 300 mm (the firmware refuses less). | **EXPERIMENTAL** |
| `ext-unload` | Cleaner external spool unload: the right temperature (`EXT_SPOOL_TEMP TEMP=220`), purge and cut over the chute, cool down, shake off the string, park over the chute. | **EXPERIMENTAL** |
| `wait-temp-fix` | The part fan no longer stays on forever when you preheat right after a print. | tested offline |
| `timelapse` | Lists the K2's own timelapse videos (recorded for every print, the Creality app only shows cloud uploads) in Fluidd / Mainsail / Mobileraker, using hard links (no extra space). Needs the `moonraker-timelapse` component installed first. | tested on 1 printer |

`--mods tested` = every module not marked EXPERIMENTAL.
Each file in `mods/` starts with a longer explanation of what it changes.

### How modules share the stock macros

Some stock macros are needed by several modules (END_PRINT by chamber,
keep-filament and z-offset; T0-T3 by spoolman, switch-slot and ext-spool).
Each is overridden **once**, in an internal file (`_end-print.cfg`,
`_start-print.cfg`, `_tools.cfg`), and every added step only runs when its
module is installed. With none of them, the override does exactly what the
stock macro does (checked by `tools/validate.py`).

T0-T3 keep Creality's commands as `T100`-`T103`. Fluidd shows those in its
tool card: cosmetic, ignore them.

### Settings

`config/k2mods/user_settings.cfg` lists every setting, commented out.
Remove the `#`, change the value, `FIRMWARE_RESTART`. For one session only:

```
SET_GCODE_VARIABLE MACRO=_K2MODS_SETTINGS VARIABLE=keep_filament VALUE=0
```

`K2MODS_STATUS` (a macro in Fluidd / Mainsail) prints the active modules.

### keep-filament and resume-guard

After a Klipper restart or a power cycle, the CFS forgets which slot is in the
nozzle while the filament is still there. The next print then starts with an
"unknown" slot. Installing `resume-guard` next to `keep-filament` stops a
resume from printing out of that piece. Not needed if you always print with
the same slot.

## Slicer (optional)

`slicer/` has an OrcaSlicer machine start and end G-code that goes with these
mods (chamber targets per material, KAMP `LINE_PURGE`). See
[slicer/README.md](slicer/README.md). The mods also work with your current
slicer G-code.

## Home Assistant (optional)

`home-assistant/` has a Spoolman package and three blueprints: copy spool
locations to the printer, set the external spool temperature from Spoolman,
and keep Spoolman on the right spool after a CFS auto-refill. See
[home-assistant/README.md](home-assistant/README.md).

## Files on the printer

| Path | What |
|---|---|
| `config/k2mods.cfg` | generated list of includes (do not edit) |
| `config/k2mods/*.cfg` | the modules |
| `config/k2mods/user_settings.cfg` | your settings (kept) |
| `config/k2mods_variables.cfg` | saved values (Z offset, spool table, Ext temperature); uses your own `[save_variables]` file instead if you have one |
| `/mnt/UDISK/k2mods/backups/` | backups made by the installer |
| `/mnt/UDISK/k2mods/k2mods_timelapse_sync.py` | timelapse sync (cron, every 5 min) |

## Known conflicts

- Another `[gcode_macro END_PRINT]` (or T0, RESUME...) in a file included
  after `k2mods.cfg` wins over k2mods. The installer warns when it finds the
  same macro elsewhere in your config. Keep `[include k2mods.cfg]` last.
- Creality's firmware cuts G-code lines at `#`, even inside macro text. If you
  edit the modules, never put `#` right after text on a G-code line.

## For developers

`tools/validate.py` checks the modules without a printer: parses them like
Klipper, renders every macro with many printer states, and compares the
overrides with the stock macros (`--stock <config backup>`).

```sh
pip install jinja2
python tools/validate.py --stock path/to/stock/config
```

## Credits and license

Built on Creality's K2 firmware macros (GPL-3.0) and the K2 Helper Script /
KAMP-K2. The timelapse module needs mainsail-crew's moonraker-timelapse.
This project is released under the GPL-3.0 license.
