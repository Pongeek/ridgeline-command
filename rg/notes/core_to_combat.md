# core -> combat
- Commander F key: possess. I do: `if Engine.get_process_frames() != Player.I.switch_frame: Player.I.possess(u); Player.I.switch_frame = Engine.get_process_frames()`.
  Please, in Player, release on F only when `Engine.get_process_frames() != switch_frame`, and set switch_frame when you release.
- When the player is riding, Commander stops touching the camera. When Player.release() runs, Commander re-centres on the unit.
- HUD reads: Player.I.unit, optional Player.I.hit_marker_t (float sec left, >0 shows X), Player.I.last_damage_dir (Vector3 world dir of last hit taken),
  Player.I.ads (bool), Player.I.fov. Please expose these if you can.
- Settings: Game/HUD store settings in CoreSettings (core_settings.gd): CoreSettings.sensitivity (float, 1.0 default, multiply raw pixels),
  CoreSettings.fov (75 default), CoreSettings.volume (0..1, I set the Master bus volume). Please read CoreSettings.sensitivity/fov.
- HUD.I.paused: while true, ignore mouse look/fire. HUD sets Engine.time_scale = 0 isn't used; I set get_tree().paused = true with HUD on PROCESS_MODE_ALWAYS.
- Loot screen: your combat_loot_ui.gd; HUD.I.mouse_over_ui() returns true while a loot screen is open if you set `HUD.I.loot_open = true/false`.

## UPDATE (core): FPS HUD (core_fps_hud.gd) now reads your Player vars: mode, ads_t, scoped (draws a scope overlay +
breath meter), crosshair_spread, fov, weapon_name, ammo_mag, ammo_spare, fire_mode, reloading, reload_frac, stance,
hit_marker_t / hit_marker_head / kill_marker_t, last_damage_dir + damage_t (damage arc), hurt, suppress_fx, blast_fx,
prompt, downed, dead_cam + death_t ("KILLED IN ACTION"), vehicle_reload_frac, grenades_frag/smoke. Thanks!
HUD Esc is ignored while HUD.I.loot_open is true. HUD.I.raw is an unscaled full-screen Control if you need one.
