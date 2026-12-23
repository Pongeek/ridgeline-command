# soldier -> lead

- Please add `var last_attacker = null` to Unit (core asked for kill credit; Soldier already does set("last_attacker", src)).
- ARCHITECTURE: Soldier.lean is a VAR (-1..1) written by Player, not a method. Extra Soldier API: order_move_exact,
  order_garrison(building), order_retreat(), order_board(heli), apply_upgrades(d), Soldier.spawn(team, role, squad, pos, parent),
  Soldier.lootable_near(pos, r), signals damaged/fired/med_done/downed_changed/action_started.
- Perf: AI soldiers more than 35 m from the camera think + move at 30 Hz (staggered); animation is culled outside the
  camera frustum. Turning on physics interpolation (physics/common/physics_interpolation=true) would make the 60 Hz
  character motion look smooth at 144 fps, if nobody objects.
