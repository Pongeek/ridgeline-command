# Wave 2 progress (2026-12-23)

The first part below is the earlier state; the update at the end is current.

Done and tested (all 8 tests passed after the RTS step):
- FPS: combat_lens.gd (aim blur, scope glass), stronger recoil/FOV punch, hit/kill markers, score popups, streaks, kill/headshot/punch sounds.
- RTS: core_tech.gd (buildings, research, perks, point bonuses). Start with HQ + barracks; factory -> tanks, helipad -> gunships,
  depot (+supply, +unit cap), armory, gun tower. Commander XP and stars, paradrop (F5), field repair (F6). Enemy AI uses the same rules.


Backups: ../wave1_scripts_backup (before wave 2), ../scripts_after_fps (after the FPS step). Tests: from rg run `bash ../runtests.sh`.

## Update 2026-12-23: wave 2 feature list built
- Block UI, launch intro, goodbye voice (core_blocks, core_command, core_intro).
- Soldier roles and squads: engineer, sniper, spotter, flamer, mortar, grenadier, breacher, radio (defs LAYOUTS, soldier `_role_job`).
- Weather and time: storm with lightning, night with flares (core_weather). Buildings topple when a floor loses its walls. Burning soldiers, head bursts, blood on the lens.
- Vehicles: `light_vehicle.gd` (extends Tank). Jeep: 3 seats, HMG. APC: 6 seats, 30 mm. Right-click boards, the squad gets out where the move order ends, E lets it out when riding. Tank stats are now vars so subclasses can set them.
- Career: `core_service.gd` (points, ranks, unlocks, camos), shown in Headquarters and on the result screen. New HQ upgrades: kits, mags, builders, salvage. In-battle level is "Command N".
- Tests: `bash ../runtests.sh` runs 11 suites at once, about 40 s. Pictures and timing: tests/pc_*.gd, windowed; pc_big.gd is the heavy battle (2560x1440, run it alone).
- .exe: built to ../export/RidgelineCommand.exe (starts, menu and a mission checked). Rebuild from rg: Godot `--headless --path . --export-release "Windows Desktop" ../export/RidgelineCommand.exe`. Templates are in ~/Tools/Godot-4.5.1/templates, set in export_presets.cfg.
