# Home Assistant (optional)

Uses the [Moonraker integration](https://github.com/marcolivierarsenault/moonraker-home-assistant)
(service `moonraker.send_gcode`) and Spoolman.

| File | What |
|---|---|
| `packages/k2mods_spoolman.yaml` | REST sensors: spools per slot (from the Spoolman location), slot labels, CFS slot map. Replace `SPOOLMAN_URL` and `PRINTER_IP` first. |
| `blueprints/automation/k2mods/spoolman_slots_sync.yaml` | Sends the slot -> spool table to the printer (`SET_SLOT_SPOOLS`). Module `spoolman`. |
| `blueprints/automation/k2mods/spoolman_follow_cfs_swap.yaml` | After a CFS auto-refill, counts filament on the new slot's spool. Module `spoolman`. |
| `blueprints/automation/k2mods/ext_spool_temperature.yaml` | Sets the external spool temperature from its Spoolman material (`EXT_SPOOL_TEMP`). Module `ext-unload` (EXPERIMENTAL). |

## Setup

1. In Spoolman, set the **Location** of each loaded spool to `Slot 1` ..
   `Slot 4` (CFS, left to right) or `Ext` (external spool). Spools elsewhere
   get any other location.
2. Copy the package to `/config/packages/`, replace the two placeholders,
   check the configuration and restart Home Assistant.
3. Copy the `blueprints/automation/k2mods/` folder to
   `/config/blueprints/automation/`, reload automations, and create one
   automation from each blueprint you want (Settings > Automations >
   Blueprints).

Without Home Assistant, the same table can be set by hand on the printer:
`SET_SLOT_SPOOL SLOT=1 ID=12`, and `EXT_SPOOL_TEMP TEMP=220`.

The blueprints were written from automations that run on one K2 Pro, but
were not tested as blueprints on a second Home Assistant yet.
