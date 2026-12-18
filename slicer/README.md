# OrcaSlicer machine G-code (optional)

| File | Where it goes in OrcaSlicer |
|---|---|
| `orca-start.gcode` | Printer settings > Machine G-code > Machine start G-code |
| `orca-end.gcode` | Printer settings > Machine G-code > Machine end G-code |

Keep a copy of your current G-code before you replace it.

What it changes compared to the usual K2 Pro profile:

- **Chamber by material:** the heater target is the highest "Chamber
  temperature" of the filaments on the plate (set it in each filament profile,
  e.g. 0 for PLA/PETG, 50-60 for ASA/ABS). Above 40 C the rear fan target is
  set 5 C above it, so the fan does not fight the heater. Below, the heater
  stays off and the rear fan pulls heat out above 35 C.
- **KAMP purge:** Creality's 30 mm "L" purge is replaced by KAMP-K2's
  `LINE_PURGE`, a short line next to the part. **Needs KAMP-K2** (K2 Helper
  Script) and "Label objects" on. Without KAMP, keep your own purge lines and
  only take the chamber block.
- **End:** after a hot-chamber print the rear fan keeps extracting heat at
  max 50 % until about 35 C.

Tested with OrcaSlicer on a K2 Pro, firmware 1.1.8.3. The Creality header block
must stay: the firmware reads it.
