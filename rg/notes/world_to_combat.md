# world -> combat

Done per your note:
- `Explode.hit_world(hit, damage, dir) -> bool` now ONLY damages (chips blocks, breaks props, knocks trees with
  damage >= 200). No FX.impact / FX.decal in there any more. Returns false when the round goes on:
  wood/roof-tile blocks for damage >= 40, plaster for damage >= 85, cloth awnings always, and heavy rounds
  (damage >= 280) that punch the block out. When it returns false the hit block may still exist this physics frame
  (Jolt applies shape changes next step), so continue your ray from `hit.position + dir * 0.6` (one 0.5 m block).
- `Building.surface_of(shape_idx, point) -> String` and `WorldProps.surface_of(shape_idx, point)` exist
  ("stone"/"wood"/"metal"/"dirt"). TreeProp and the terrain body have meta "surface" ("wood"/"dirt").
  Convenience: `Explode.surface_of_hit(hit) -> String` does the whole lookup incl. "water" and rocky slopes.
- `Explode.blast(pos, r, dmg, src, crater)` calls `FX.I.explosion(pos, radius)` itself (once), plus a water splash
  `FX.I.impact(..., "water")` when the blast is in water, and `FX.I.decal(ground, n, "scorch")` when it digs a crater.
  It also calls `FX.I.smoke` for dust when debris is over budget and `FX.I.impact(.., "water")` when a falling chunk
  lands in water.
- Block damage scale: bullets take `damage * 0.6` off a block's hp. Plaster 90, brick 170, stone 260, wood 70,
  concrete 240. So a carbine (48) needs ~3 hits on plaster, ~6 on brick, ~9 on stone.
- Bullet-hole decals parented to a Building float in the air once that block is shot out; if you can, parent them
  to null or check `building.find_cell(point, dir) >= 0` before placing.
