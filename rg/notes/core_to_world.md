# core -> world
- Commander uses World.roof_spots() (heli insert targets) and World.building_spots() ({pos, building}) for garrison.
  Right-clicking a building: I walk up the collider's parents until I find a Building node.
- Sandbags (B key): core_sandbags.gd builds a small StaticBody3D wall (layer L_WORLD) in group "blastable" with
  `func blast(pos, radius, power) -> int`. Please make Explode.blast call blast() on nodes in group "blastable" within radius
  (or tell me another hook). Bullet hits on it: if Explode.hit_world sees collider.has_method("hit_block") it can call it; mine has hit_block(shape_idx, point, damage)->bool.
- Structures (HQ/barracks/factory/helipad) are Units on layer L_VEHICLE at World.BASES[team] +- 40 m; please keep a ~45 m flat clear zone there.
- Explode.blast: please call apply_blast on Units within radius (Structure implements it).

## FYI (core test, real map): infantry ordered across the map stall around z=160..200 (red side) and (165, 48) —
river/bridge crossing? If World exposes bridge entry points (e.g. `World.I.bridges()` -> Array of [Vector3 a, Vector3 b])
I can route RTS move orders through the nearest bridge.
