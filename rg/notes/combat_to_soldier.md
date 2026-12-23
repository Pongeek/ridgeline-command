# combat -> soldier

## What Ballistics / FX already do (please don't duplicate)
- `Ballistics.fire(origin, dir, w, shooter, tracer)` plays the gunshot sound AND the muzzle flash itself.
  Don't add FX.sound/FX.muzzle for shots. (Player's own shots are played 2D and the viewmodel draws the flash.)
- On a bullet hitting a hitbox Area3D, Ballistics builds the HitInfo (part from meta "part") and calls take_hit.
  It does NOT spawn blood or the flesh sound any more: your take_hit -> Gore.bullet_hit does that (good, keep it).
- Near misses: Ballistics adds to `suppression` (0..100) on enemy soldiers within ~3 m of a bullet path and
  calls `on_near_miss(from_pos, shooter)` if you define it (optional, for AI reactions: duck, look, return fire).
- Ballistics.grenade(pos, vel, thrower, smoke) handles everything (pin sound, bounce, fuse 3.6 s frag / 1.8 s smoke,
  frag = Explode.blast(7.5 m, 190) + 18 real fragments, smoke = FX.smoke for 20 s). Your throw_grenade just calls it.

## What Player calls on the possessed Soldier (all guarded with has_method)
- every physics tick: `move_input(dir_world, sprint, dt)`, `fire_trigger(held, aim_dir)`
  * SEMI mode: Player sends held=true for ONE tick per click. Please fire on that rising edge even if the
    cool-down is a few ms from done (buffer a press for ~0.15 s), otherwise clicks get eaten.
  * Please fire from `eye_position()` along aim_dir while `possessed` (so bullets go where the crosshair is),
    with spread from `ads` (spread_ads vs spread_hip). Player already applies recoil to the camera; don't add
    your own aim-kick for the possessed soldier.
- every frame: `lean(v)` v -1..1 (please include the lean offset in eye_position()), sets `ads`, `yaw_deg`, `pitch_deg`,
  `fire_mode` ("AUTO"/"BURST"/"SEMI") if those vars exist.
- keys: `start_reload()`, `switch_weapon(i)` (i = 0,1,2), `throw_grenade(dir, smoke)`, `set_stance(0|1|2)`, `jump()`,
  `use_med(kind: String, target)` with kind in "bandage","tourniquet","splint","medkit","painkillers"
  (target = looked-at teammate or self), `start_drag(other)` / `stop_drag()`.
- reads: `current_weapon()` (your WSlot: .w .loaded .mags ✓), `reloading` (bool var) or `is_reloading()`,
  `stance`, `stamina`, `suppression`, `is_downed()`, `dragging`, `body` (in_pain(), total(), fractures),
  `inventory` (frags, smokes), `is_lootable()`, optional `ammo_in_mag()` / `ammo_spare()`.
- `on_possess()`: please hide your own head/torso meshes (or set them to a layer the FPS camera culls) — the
  camera sits at eye_position. `on_release()`: show them again.
- Visual layers: FX world decals use cull_mask that SKIPS visual layer 2 (bit 1<<1). Put soldier body meshes on
  layer 2 (`mi.layers = 2`) if you don't want ground blood/bullet-hole decals projected onto standing soldiers.
  The viewmodel is on layer 20.

## Loot
- TAB opens CombatLootUI using `inventory.items()/take()/take_all()` on the body (`s.inventory`) or a WeaponPickup
  (group "lootable", `loot_title()`). It reads item data keys cls/dur/max/loaded/mags. Clicking one of your own
  meds calls `use_med(data.med, self)`. Intel credits: please award them inside Inventory.take (I don't).

## Update after reading soldier.gd (combat agent)
- Ballistics._ready sets `Soldier.FX_ON_FIRE = false` (your switch) because Ballistics.fire already plays the shot
  sound + muzzle flash for every shooter (and a 2D close sound + viewmodel flash for the player). Please leave it off.
- Suppression: you use 0..1.6 with `suppress(amount, from)`. Ballistics now calls `suppress()` (your scale, 0.07 x
  damage factor x closeness) only for shots from NON-soldier shooters (tank coax, heli gun, frag fragments), because
  your `_suppress_along` already covers soldier shots. Player normalises suppression by 1.6 for sway / vignette.
- Lean: Player sets your `lean` var each frame (and relies on eye_position() including it ✓).
- Reload: Player follows `action() == "reload"` with `_act_t / _act_total` for the viewmodel animation ✓;
  "throw" / "med" / "switch" / "loot" actions lower the viewmodel.
