# From a stock K2 to this setup, step by step

This guide takes a K2 with CFS from the factory state to the setup these mods
come from. Allow about **2 hours**, with the printer idle the whole time.

You will:

1. get root access over SSH
2. install the base tools with the K2 Helper Script (Fluidd, KAMP, ...)
3. install k2mods (this repo)
4. set up OrcaSlicer
5. make a fresh bed mesh
6. test
7. optionally: Spoolman, Home Assistant, remote monitoring

> [!WARNING]
> Root access and custom macros are at your own risk. Creality support may
> refuse help on a modified printer. Everything here can be undone
> ([Undo](#undo)), but do not use a factory reset to undo: it also removes
> everything from step 2.

## 0. Check your printer

| Check | Where | Needed |
|---|---|---|
| Model | box / printer screen | K2 Pro or K2 Plus for every module; a K2 (base) has no chamber heater, so `chamber` is skipped |
| Firmware | printer screen, settings, about | **1.1.8.3** is the tested one. Others: the installer only installs what still fits (see [Compatibility](../README.md#compatibility)) |
| CFS | connected and loading filament from the screen | for the CFS modules |
| Network | printer on your Wi-Fi/LAN, you know its IP address | always |

Below, `PRINTER_IP` means your printer's address, e.g. `192.168.1.30`.

## 1. Root access over SSH

1. On the printer screen, open the settings and enable **root** access. The
   screen shows the password (often `creality_2024`). Write it down.
2. From a computer (Windows: PowerShell or Terminal; macOS/Linux: Terminal):

   ```sh
   ssh root@PRINTER_IP
   ```

   Accept the key the first time, type the password. You are in when you see
   a `root@...` prompt.

## 2. Base tools: K2 Helper Script

The [K2 Helper Script](https://github.com/bbraeu/Creality-Helper-Script-K2)
is a menu that installs community tools on the K2. Install it with the
commands from its own page (copy them from there, they may change), then
start it with `sh /mnt/UDISK/helper-script/helper.sh`.

**First, back up** with the helper's backup options (Klipper configuration
and Moonraker database).

Then install, in this order. Menu numbers change between versions: follow
the names.

| Order | Helper menu item | For this setup |
|---|---|---|
| 1 | Entware Package Manager | **yes** |
| 2 | Moonraker, then "Updatable upstream Moonraker" (slow, be patient) | **yes** |
| 3 | Fans Control Macros | **yes** |
| 4 | KAMP-K2 | **yes** (adaptive mesh + purge line; needed by the `z-offset` module and the Orca G-code) |
| 5 | Fluidd | **yes** (the web panel: `http://PRINTER_IP:4408`) |
| 6 | Moonraker Timelapse | only for the `timelapse` module |
| 7 | Camera Support | optional (camera in Fluidd / Mobileraker) |
| 8 | Mainsail | optional (second web panel, port 4409) |
| 9 | Mobileraker Companion | optional (phone app with notifications) |
| 10 | Auto Power Off | optional (switches the printer off with a smart plug after it cools down) |
| - | Useful Macros, Save Z-Offset Macros, M600, Improved Shapers | optional, not needed here. **Do not** use "Save Z-Offset Macros" together with the k2mods `z-offset` module: pick one. |

**Check:** `http://PRINTER_IP:4408` opens Fluidd and the printer shows
**Ready**.

## 3. Install k2mods

In the SSH window:

```sh
sh -c "$(curl -fsSL https://raw.githubusercontent.com/paulorfo/k2pro-klipper-mods/main/install.sh)"
```

(Other ways to start it, and a dry run first: see the
[README](../README.md#install).)

In the menu:

- `t` selects every **tested** module. Recommended for a first install.
- `a` selects **everything**, the same set as the printer these mods come
  from, including the EXPERIMENTAL modules. Only if you will watch the first
  prints closely.
- Then `i` to install. Read the warnings it prints: skipped modules and the
  reason.

**Check:** no red error in Fluidd, and the macro `K2MODS_STATUS` lists the
modules.

## 4. OrcaSlicer

1. Printer settings > Machine G-code: paste
   [`slicer/orca-start.gcode`](../slicer/orca-start.gcode) and
   [`slicer/orca-end.gcode`](../slicer/orca-end.gcode) (keep a copy of yours).
2. Printer settings: turn on **Support control chamber temperature**.
3. Filament settings: chamber **50 C for ASA and ABS**, **0 for PLA and PETG**.
   Leave "Activate temperature control" off.
4. Print settings: turn on **Label objects** (KAMP needs it).
5. Printer > Connection: Moonraker / Klipper at `PRINTER_IP` (Fluidd port 4408
   or 7125), so you can send prints from Orca.

Starting values that worked for ASA on the original printer: nozzle 260 C,
bed 105 C, flow 0.94, max 12 mm3/s, first layer 40 to 50 mm/s. Tune them for
your filament.

**Start prints from Fluidd, Orca or Mobileraker rather than from the printer
screen:** it skips about 90 seconds of extra preparation.

## 5. Fresh full bed mesh

With KAMP each print probes only the area it uses, on top of a full mesh.
Make that full mesh once now. Printer idle, plate seated, nozzle clean (no
filament string or drop). In the Fluidd console, one line at a time:

```
M190 S100                            ; heat the bed to 100 C and wait
G28                                  ; home all axes
M109 S140                            ; nozzle at probing temperature, no ooze
NOZZLE_CLEAR                         ; scrub the nozzle
BED_MESH_CALIBRATE PROFILE=default   ; full mesh
CXSAVE_CONFIG                        ; save without restarting Klipper
```

Do not use the screen's bed leveling button for this: it probes at 150 C
without cleaning the nozzle, and gave a reading 5 mm off in one corner.

## 6. Test

A small part (10 to 15 minutes), started from Fluidd. Stay near the printer.
Only test what you installed.

| Test | Pass when | Module |
|---|---|---|
| A. Print a part | at the end: heaters off, filament stays in the nozzle (no cut) | keep-filament |
| B. Same part, same slot again | no cut, no reload, only the short purge line | keep-filament |
| C. Cancel on layer 3 | filament stays in, heaters off, no CFS error | keep-filament |
| D. Print from another slot | cuts, pulls back, loads the new slot | (stock behaviour kept) |
| E. Pause, then resume | short purge (42 mm), no gap in the part | resume-purge |
| F. Change Z offset by 0.02 during a print, print again | console shows the Z offset restored | z-offset |
| G. ASA or ABS print | rear fan runs after the print and stops below 36 C | chamber |
| H. `LOAD_SLOT_2`, then `PRINT_FROM_SLOT_2` and print | loads Slot 2; the print uses Slot 2 | cfs-slots |

Something wrong? See [Undo](#undo), and open an
[issue](https://github.com/paulorfo/k2pro-klipper-mods/issues) with the output
of `sh install.sh --action status`.

## 7. Optional extras

### Spoolman (filament inventory)

1. Run a Spoolman server on a computer that is always on (Raspberry Pi, NAS,
   Home Assistant add-on...): see the
   [Spoolman installation wiki](https://github.com/Donkie/Spoolman/wiki/Installation).
   Default port 7912.
2. Allow Fluidd to reach it: set `SPOOLMAN_CORS_ORIGIN=http://PRINTER_IP:4408`
   (add `,http://PRINTER_IP:4409` for Mainsail) in Spoolman's settings, restart it.
3. Fluidd > Configuration > `moonraker.conf`, add at the end:

   ```ini
   [spoolman]
   server: http://SPOOLMAN_IP:7912
   sync_rate: 5
   ```

   Save and restart Moonraker.
4. Install the k2mods `spoolman` module (run the installer again and add it).
5. Tell the printer which spool is in which slot, in the Fluidd console:
   `SET_SLOT_SPOOL SLOT=1 ID=12` (Spoolman spool id; `SLOT=EXT` for the
   external spool). `SLOT_SPOOLS` shows the table.
   With Home Assistant this can follow the spool Location in Spoolman by
   itself: see [home-assistant/](../home-assistant/README.md).

### Home Assistant

Install the [Moonraker integration](https://github.com/marcolivierarsenault/moonraker-home-assistant)
(HACS), then see [home-assistant/README.md](../home-assistant/README.md) for
the Spoolman sensors and blueprints.

### Remote monitoring

Mobileraker (Helper Script) gives phone notifications and control.
[Obico](https://www.obico.io/) adds failure detection; install it with its
own instructions for Klipper printers.

## Undo

| What | How |
|---|---|
| k2mods | `sh install.sh --action uninstall` (or the menu, `u`). Back to stock macros. |
| One module | run the installer again without it |
| Orca | paste your old start/end G-code back |
| Helper Script tools | the helper menu removes each one; its backups restore the config |
| Everything k2mods ever changed | `sh install.sh --action restore` and pick the backup from before the first install |

## What the original printer has that this package does not

These depend on the owner's own home and devices, so they are not included:

- Home Assistant dashboards and cards, phone notifications in the owner's
  words, a "power off" flow tied to one smart plug (the Helper Script's Auto
  Power Off is the generic replacement), a room fan, and the owner's network
  addresses and Spoolman data.
- A camera relay for Home Assistant (depends on the HA setup).

Nothing in `mods/` needs any of it.
