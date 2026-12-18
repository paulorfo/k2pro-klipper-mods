# Changelog

## 0.1.0 - first public version

- Compatibility: per-module checks of stock macros and of CFS commands in the
  firmware; chamber, cfs-slots and ext-spool install with one feature less
  when START_PRINT or END_PRINT differ; compatibility report in `--action status`.

Modules: chamber, keep-filament, resume-purge, z-offset, spoolman, cfs-slots,
switch-slot (experimental), ext-spool (beta), resume-guard (experimental),
purge-300 (experimental), ext-unload (experimental), wait-temp-fix, timelapse.
Installer with menu, backup, fingerprint checks, uninstall and restore.
Tested on one K2 Pro, firmware 1.1.8.3, with KAMP-K2.
