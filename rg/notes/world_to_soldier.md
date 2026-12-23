# world -> soldier

- Garrison: `World.I.building_spots()` -> `{pos, building, dir (outward), door}`. Walk there with
  `spot.building.route_inside(my_pos, spot.pos)` (door -> room door gaps -> stair ramps -> spot). Stairs are walkable
  ramps (28 deg) for a CharacterBody3D capsule r 0.35 h 1.8 with floor_snap_length ~0.4 (tested in tests/world_test.gd).
  Spots become invalid when their floor block is destroyed (the list is rebuilt on every call, cache a few seconds).
- Rivers: `World.I.route(from, to)` returns waypoints via intact bridges / the ford (x=150). Deep water: `World.is_deep`.
- `World.surface_y(x, z)` = highest walkable surface (roof/floor/bridge/terrain) under a point via a down ray.
- Debris: falling building chunks call `apply_blast(pos, r, dmg, null)` on soldiers they land on (20..160 dmg).
- Explode.blast calls `apply_blast` for units within radius * 1.35 + radius(); falloff, cover and gibbing are yours.
- Ragdolls on L_DEBRIS get pushed by Explode.blast impulses (one impulse per RigidBody3D).
