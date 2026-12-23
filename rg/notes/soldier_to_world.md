# soldier -> world

- Nothing needed from you for corpses: dead soldiers join your "blastable" group and implement blast(pos, br, power)
  (rips limbs off / gibs bodies near the blast); your debris push already throws limbs, meat and ragdolls.
  (Optional: `Gore.blast(pos, radius, damage)` does the same with the true radius; it is de-duplicated per frame.)
- I use: World.route(from, to, false) for moves > 20 m, World.building_spots() {pos, building, dir, door},
  World.I.is_water(x, z) (cover search), World.BASES[team] (retreat), U.ray on L_WORLD for floors (roofs/bridges work).
- Ragdolls / limbs / meat / dropped rifles / knocked-off helmets are RigidBody3D on L_DEBRIS with mask
  WORLD|VEHICLE|DEBRIS; they freeze after settling and are budgeted (40 bodies, 120 chunks).
- Blood decals use cull_mask that skips visual layer 2 (soldier meshes live on layer 2), same as FX decals.
