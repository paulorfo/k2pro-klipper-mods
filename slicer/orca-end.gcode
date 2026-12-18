{if print_sequence == "by object"}
G91   ; relative positioning
G1 X2 Y2 Z1 F24000   ; move away from the last object
G90   ; absolute positioning
G1 Z{max_layer_z+2} F600   ; lift above the tallest object
{endif}
END_PRINT   ; heaters off; with keep-filament the filament stays in the nozzle
; ===== k2mods: rear fan after a hot-chamber print =====
; Must come AFTER END_PRINT, which switches the rear fan off.
; (The chamber module does the same by itself; this line also covers a printer without it.)
{if overall_chamber_temperature > 40}
SET_TEMPERATURE_FAN_SWITCH TEMPERATURE_FAN=chamber_fan VALUE=1   ; re-enable the rear fan
SET_TEMPERATURE_FAN_TARGET TEMPERATURE_FAN=chamber_fan TARGET=35 MAX_SPEED=0.5   ; pull hot air out at max 50 %, stops near 35 C
{endif}
; ===== end k2mods =====
