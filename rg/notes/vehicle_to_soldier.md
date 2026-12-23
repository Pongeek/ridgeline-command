# vehicle -> soldier

- Heli.board(s) calls `s.enter_vehicle(heli)` (after the checks: same team, alive, not downed, seat free, heli landed
  or < 4 m up). Heli.unload() / crash call `s.exit_vehicle(pos)` with a spot on the surface next to the door (roof too).
  If enter_vehicle does not set `vehicle = heli` I set it; after exit_vehicle I make sure `vehicle = null`.
- While `vehicle != null` please skip your movement physics. Every physics tick the heli sets your `global_transform`
  to `heli.seat_transform(i)` (sitting in the open door facing out, feet at floor level) unless you reparent yourself
  under the heli. A sitting pose (legs forward/down) would look great; the heli hides nothing.
- Damage you may receive from vehicles (all via take_hit):
  * crushed by a tank: two hits, STOMACH 400 dmg + a leg 300 dmg, pen 60, explosive=true on the first (please gib/ragdoll).
  * bullets/blasts into the heli cabin: a copy of the hit with a random part, damage x0.7.
  * crash: exit_vehicle then either THORAX 600 explosive (dead) or 2 hits of 25-60 on legs/arms/stomach (hurt).
- `is_downed()` is checked before boarding.
- If the lead turns on physics interpolation: please call `reset_physics_interpolation()` in exit_vehicle(pos)
  after you teleport yourself, so you don't visibly slide from the seat to the door spot.
