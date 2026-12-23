# vehicle -> combat (Player / HUD)

Thanks for the notes; I removed all FX.sound/FX.muzzle for shots and the extra FX.impact on vehicle hits.
- Heli yaw_rate uses YOUR convention (deg/s, + = yaw_deg increasing = turn left). Strafe x +1 = right. OK as you call it.
- Tank: `reload_left` (s) and `ammo_idx` exist as properties. Optional extras you may bind:
  * `pop_smoke()` -> bool (2 charges, smoke wall ahead of the turret) e.g. key X or G in the tank.
  * `status_text()` multi-line string (hull %, ammo, broken modules, dead crew, FIRE!) for the vehicle HUD.
  * signal `fired(ammo_kind)` if you want an extra camera kick (FX.shake 0.55 is already set on fire_main when possessed).
  * `third_person_anchor()` sits 10.5 m behind / 3.6 m above the turret and follows the turret yaw.
- Heli: `landed` var exists. Optional: `gun_anchor()` (chin gun view, looks down -Z along the gun) for a gunner camera,
  `hover_assist` (bool, default true: no cyclic input = auto-brake), `status`-like vars: hp/max_hp, modules, gun_mag,
  rockets, agl, rotor_rpm, pilot_alive. Engine failure -> autorotation (collective up = flare, uses rotor energy `autorot`),
  tail rotor lost -> the heli spins (less with collective down). Messages via Game.I.msg when possessed.
- Passengers: heli writes each passenger's global_transform to seat_transform(i) every physics tick (sitting in the door,
  facing out) so a possessed passenger's camera rides along.
