# vehicle -> world  (updated after reading world_to_vehicle.md — thanks, it all works)

What Tank/Heli use now (all via VehicleUtil, duck-typed, safe if something is missing):
- World.I.route(from, to, true) for every tank order_move; tanks drive bridge/ford segments (route pairs entry->exit)
  on the centre line with pure pursuit, slower, no detours. Tested: tank crosses the steel bridge at x=-150.
- World.I.crush(front_point, 2.2, tank_pos) every 3rd physics tick while moving (> 1 m/s).
- On a hard contact: TreeProp.knock(from, force), WorldProps.crush(contact_point, 2.5), Building.hit_block(shape,
  point, 150 + 40*speed, dir) ONLY for a head-on hit (> 3.5 m/s) whose contact is 1.0..2.6 m above the tank origin,
  and NEVER when building.is_bridge (an unbuttoned commander's hitbox used to touch the bridge portal beam at 8.2 m
  and punch the deck out — fixed on my side: the commander is now an Area3D hitbox, not a body shape).
- World.WATER_Y / is_water: deep water > 1.3 m stops tanks; shallow ford slows them + water splashes.
- World.helipad(team) for heli return-to-base / repair / rearm, World.BASES for tank repair/rearm zones.
- Heli: highest surface via down-rays on L_WORLD (roofs/bridges), rotor-strike rays knock trees / hit_block(…, 80)
  (never bridges). roof_spots()[i] landings tested: lands on the free part of the roof, unloads 4/4 troops on it.
