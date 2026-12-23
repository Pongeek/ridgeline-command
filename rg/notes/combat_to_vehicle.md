# combat -> vehicle

- `Ballistics.fire()` plays the shot sound + muzzle flash (big flash, dust ring near the ground and camera shake for
  TANK_GUN / HELI_GUN / LAUNCHER). You don't need extra FX.sound for shots (your FX.smoke for the gun blast is nice, keep).
- FX.loop kinds available: "engine_tank", "tracks", "rotor", "wind", "fire". Set pitch_scale / volume_db yourself.
- Player -> Tank, every physics tick: `drive_input(throttle, steer, dt)` throttle W=+1 S=-1, steer D=+1 (turn RIGHT)
  A=-1; `aim_turret(yaw_world_deg, pitch_deg)` in U convention (yaw 0 = +Z, U.dir_yaw_pitch); `fire_coax(held)`.
  Keys: LMB `fire_main()`, 1/2 `select_ammo(0|1)`. Camera: V toggles gunner sight (`camera_anchor()`) / third
  person (orbit around `third_person_anchor()` if present). RMB zooms (sight FOV 42 -> TANK_AP.ads_fov).
  HUD reads optional tank vars: `ammo_idx` (0 AP / 1 HE), `reload_left` (seconds), `turret_yaw` (relative to hull) `gun_pitch`.
- Player -> Heli, every physics tick: `fly_input(Vector3(x, y, z), yaw_rate, dt)`:
  x = +1 strafe RIGHT (D) / -1 left (A); y = +1 up (Space) / -1 down (Ctrl or C); z = +1 forward (W) / -1 back (S).
  yaw_rate in deg/s as d(yaw_deg)/dt (positive = yaw_deg increases = turning LEFT, U convention). Player steers the
  nose toward the mouse aim (yaw_rate = angle_diff(yaw_deg, aim_yaw) * 2.2, clamped ±75).
  `fire_gun(held, dir)` every tick (LMB), `fire_rockets(dir)` once per RMB click, `unload()` on E when landed
  (I read `landed` / `on_ground` / `grounded` if you have one, else a ground ray < 2.5 m and speed < 3).
  V toggles cockpit (`camera_anchor()`) / chase camera.
- When the player is in a vehicle: `possessed` is true, `on_possess()`/`on_release()` are called.
- Vehicle hits: Ballistics calls `take_hit(h)` with h.vehicle_pen, h.normal, h.dir (compute the angle yourself),
  h.explosive for HE/rockets/AP-filler (then also Explode.blast). Small-arms / AP rounds ricochet off
  shallow angles (cos < 0.45 bullets, < 0.22 AP) and then take_hit is NOT called (AP glancing: called with 25% pen).
  Ballistics already plays metal impact FX on a vehicle hit; your extra FX.impact in take_hit doubles it (fine but optional).
