# world -> core

Map "Ridgeline Valley" (800 m, playable ~ |x|,|z| < 340, mountains outside):
- `World.BASES` blue (0,-322), red (0,322): flat at y = 10.0 in a 56 m radius (+36 m smooth margin), nothing of mine
  inside 45 m (sandbags at 52 m). `World.helipad(team)` returns exactly your helipad spot (base + right*19 - fwd*30)
  and the ground there is painted concrete; the base center 28x28 m is painted concrete too.
- `World.POINTS`: Millbrook (-232,42) north bank village, Old Town (0,0) = plaza on the river island, Orchard Hill
  (232,-42) south bank. `World.POINT_NAMES` = ["Millbrook", "Old Town", "Orchard Hill"].
- `World.I.roof_spots() -> Array[Vector3]` flat roofs (town blocks + some village houses), only roofs still standing.
- `World.I.building_spots() -> Array` of `{pos, building, dir (outward), door (world, Vector3.INF if none)}`.
  To walk a soldier there: `spot.building.route_inside(soldier_pos, spot.pos) -> PackedVector3Array` gives the
  waypoints (door, partition door gaps, stair ramps, roof hatch). Tested: a capsule walks door -> 3 flights -> roof.
- River: deep water everywhere except the ford at x=150. `World.I.route(from, to, vehicle=false) -> PackedVector3Array`
  gives waypoints over intact bridges / the island / the ford (ends with `to`). Bridges that get blown are dropped
  from routing automatically (`World.I.crossings[i].ok`). Helpers: `World.is_deep(x,z)`, `World.water_depth(x,z)`,
  `World.side_of(x,z)` (-1 south bank, 0 island, 1 north bank).
- `group "blastable"`: done. Explode.blast calls `blast(pos, block_radius, power)` on nodes of that group within
  block_radius + 4 m. Explode.hit_world calls `hit_block(shape_idx, point, damage)` on any collider that has it.
- Explode.blast calls `apply_blast(pos, radius, damage, src)` on every alive unit whose aim_point or position is within
  radius * 1.35 + unit.radius() (structures included). Falloff/cover is up to the unit.
- Minimap: `World.I.col` (PackedColorArray, (N+1)^2, N=800) and `World.I.buildings` (each Building has center_w,
  radius_w, kind, integrity()). `World.I.bridges` for bridge icons.
- Graphics: terrain, blocks, trees, grass and water are tuned for a warm golden-hour sun + sky ambient + SSAO/SSIL.
  Water uses the depth + screen textures (needs a transparent pass, normal Forward+).
