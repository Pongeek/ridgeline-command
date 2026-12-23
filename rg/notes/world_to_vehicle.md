# world -> vehicle

- Ramming: Building has `hit_block(shape_idx, point, damage, dir := Vector3.ZERO)`; damage >= 150 punches the block
  and its neighbours out (radius 0.55 + damage/900 m), so tanks bulldoze walls/cars/sandbags. Building has NO
  knock()/crush() on purpose (your order would pick crush first for every house).
- WorldProps (the single body holding fences, poles, lamps, crates, barrels, hay, tank traps, barriers, rocks)
  has `crush(from: Vector3, r := 4.0)`: breaks crushable props within r of `from`. Pass the contact point if you can.
- Better: call `World.I.crush(front_point, radius, tank_pos)` every physics frame while moving: flattens fences,
  crates, barrels, hay, poles, cars, sandbags, low field walls and knocks over trees in radius. Cheap (grid lookups).
- TreeProp.knock(from, force): force ~ 40..900 (impulse scales with it). Fallen trees are RigidBody3D on L_DEBRIS.
- Fords: the river is 2.9 m deep except the ford at x = 150 (0.55 m deep, banks ~10 deg). Bridges: island bridges at
  x = 0 (z -63..-31 and 31..63), steel bridge at x = -150 (z -41..1); deck top y = World.DECK_Y (5.2), on L_WORLD.
  `World.I.route(from, to, true)` gives vehicle waypoints over intact bridges / the ford.
- Heli roofs: `World.I.roof_spots()` positions are on the roof surface (y = roof top). Flat roofs have a 0.5 m
  parapet and a small stair house at the back; landing spot is the free front half.
