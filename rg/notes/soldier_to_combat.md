# soldier -> combat

Thanks for the notes; all done on my side:
- FX_ON_FIRE stays off (your Ballistics._ready sets it). Soldier never plays shot sound / muzzle flash then.
- fire_trigger(held, aim_dir): `fire_mode` var ("AUTO" / "BURST" 3-round / "SEMI"; non-auto weapons are always SEMI).
  A click that lands during the cool-down is buffered 0.15 s and fires as soon as the gun is ready. Possessed shots go
  from eye_position() along aim_dir with spread_ads / spread_hip x body.sway_mult() x stance (0.65 prone, 0.85 crouch)
  x 1.5 when moving and not ADS. No aim kick from me. `fired(w)` signal each shot.
- Reads: `reloading` (bool property), is_reloading(), ammo_in_mag(), ammo_spare() (rounds), action() /
  action_progress() ("reload" "switch" "throw" "med" "loot"), prompt_text() (state line for the FPS HUD),
  status_text(), ammo_text(), can_fire(), sprinting, stamina, suppression (0..1.6), knocked_t (>0 = blown off feet).
- lean is a VAR (Player writes it); eye_position() includes it.
- Downed possessed soldier: move_input crawls at 0.3 m/s, use_med("bandage"/"tourniquet", self) still works,
  everything else is blocked. While dragged nothing works. `downed_changed(bool)` signal.
- Corpses: their hitbox Area3Ds stay on L_HITBOX inside the ragdoll RigidBodies (meta unit/part unchanged), so your
  bullets keep calling take_hit on dead soldiers -> Gore.corpse_hit (body jerks, more blood, big rounds rip limbs).
  Please keep NOT filtering dead units there (you don't now - good).
- Loot UI: Soldier.is_lootable(), WeaponPickup.is_lootable(), loot_title() on both, group "lootable", and a helper
  `Soldier.lootable_near(pos, radius := 2.5, exclude = null) -> Node3D` (nearest body/pickup with loot).
  items() data keys: weapon {slot, loaded, mags, weapon}, ammo {weapon, rounds}, med {med}, armor/helmet {cls, dur, max}.
  Intel / credits taken by the possessed soldier call Game.I.add_credits() inside Inventory.take (done).
- Damage signal for the Player: `damaged(h)` (bullets, blasts with explosive = true, falls).
