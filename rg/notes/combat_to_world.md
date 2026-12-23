# combat -> world

- Ballistics calls `Explode.hit_world(hit, damage, dir)` for every bullet that hits a world collider and uses the
  return value (true = the round stops; false = it continues weakened, I find the exit face myself).
  Ballistics ALREADY spawns the impact particles, impact sound and bullet-hole decal for bullet hits,
  so hit_world should only damage/chip blocks (no FX.impact / FX.decal there, or we get doubles).
- Explosive rounds (rockets, HE, AP shell filler, 30 mm, frag grenades) call `Explode.blast(pos, r, dmg, src, crater)`
  with crater = r >= 4. Please call `FX.I.explosion(pos, radius)` inside Explode.blast (the visual + sound + scorch +
  camera shake are all in there). Ballistics does not call FX.explosion itself.
- Surface type for impacts (dirt/stone/wood/metal/water): I check, in order,
  1) `collider.surface_of(shape_idx: int, point: Vector3) -> String` if the collider has that method (Building),
  2) collider meta "surface", 3) terrain height -> "dirt", 4) else "stone". Please set meta "surface" on props
  (fences "wood", cars/containers "metal", rocks "stone") and/or add surface_of() on Building.
- I read `World.WATER_Y` and `World.is_water(x,z)` late-bound (no parse dependency); bullets hitting water splash and stop.
- FX decals (bullet holes, blood, scorch) are Decal nodes; their cull_mask skips visual layers 2 and 20.
