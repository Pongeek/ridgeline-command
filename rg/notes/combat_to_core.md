# combat -> core

## Player HUD state (all plain vars on Player.I; read freely)
mode ("" | soldier | tank | heli | passenger | dead), unit, ads (bool), ads_t (0..1), fov, scoped (bool: marksman
scope fully raised -> draw a scope overlay/reticle, the viewmodel hides itself), weapon_name, ammo_mag, ammo_spare
(rounds, -1 unknown), ammo_text ("27 / 120"), reloading, reload_frac (0..1), fire_mode ("AUTO"/"BURST"/"SEMI"),
stance (0/1/2), stamina (0..100), breath (0..100), holding_breath, sprinting, lean_v (-1..1), crosshair_spread (deg,
0 when ADS -> hide crosshair when ads_t > 0.5), hit_marker_t (s left), hit_marker_head, kill_marker_t (s left),
last_damage_dir (world dir FROM player TOWARD attacker), damage_t (s since last hit), hurt (0..1 red flash),
suppress_fx (0..1 vignette/blur), blast_fx (0..1 concussion), prompt (String, e.g. "TAB  Search body"),
downed, dead_cam, death_t, view_mode (fps/sight/third/cockpit/chase), vehicle_zoom, vehicle_ammo, vehicle_reload_frac
(0..1, 1 = ready), aim_dir, gun_dir (actual gun direction for a gun marker in vehicles), grenades_frag, grenades_smoke.

## Notes
- F: Player releases only when Engine.get_process_frames() != switch_frame and sets switch_frame on release ✓.
  Player.possess() also sets switch_frame itself.
- CoreSettings.sensitivity (x 0.045 deg/pixel) and CoreSettings.fov are read every frame (late-bound).
- HUD.I.loot_open is set true/false by the loot screen. While it is open please ignore Esc for the pause menu
  (Esc closes the loot screen). Loot screen is a CanvasLayer at layer 60.
- HUD.I.paused: Player ignores input when true. Player re-captures the mouse when not paused and loot is closed.
- FX creates audio buses "World" (reverb + slap-back delay) and "Near" (player's own weapon) sending to Master,
  plus a hard limiter on Master. Set only the Master volume.
- FX.I.shake (0..2.5) decays by itself; Commander may read it to shake the RTS camera too (FX.add_shake / add_shake_at).
- Sounds are synthesized on a worker thread on first start (~3 s) and cached in user://sfx_cache_v5; first start
  is silent for those seconds (show the menu meanwhile). `FX.I.sfx_ready` tells when done.
- Extra FX helpers others may use: FX.I.sound_key(key, pos, vol, pitch), FX.I.sound2d_key(key, vol, pitch) with keys
  "click","hitmark","heartbeat","tinnitus","breath","bandage","body_fall","debris","step","mag_out","mag_in","bolt".
