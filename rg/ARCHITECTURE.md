# Ridgeline Command — Godot 4.5.1 rebuild (team contract)

Original military RTS where you command from above and can jump into ANY of your units in first person
(soldier, tank, transport/gunship heli), with Teardown-style block destruction, heavy gore and a
Tarkov-like body health system. Inspiration only from RTS games: NEVER copy names, factions, units,
maps, UI, art, audio or text from any real game. Everything is procedural (no downloaded assets).

Player: Windows 11, RTX 5080, Ryzen 7 9800X3D, keyboard + mouse only, wants raw 1:1 mouse aim,
performance first (target 144+ fps), likes slow, heavy, impactful fights (not twitchy), lots of
blood and dismemberment, realistic-looking as far as procedural art allows (Teardown look).

Engine: Godot 4.5.1, GDScript only, Forward+ renderer, Jolt physics. Godot binary:
  G=/home/user/godot/Godot_v4.5.1-stable_linux.x86_64
Project: /home/user/rg   (scripts in /home/user/rg/scripts, all built from code; main.tscn is just Node3D+main.gd)

## How to check your code
  cd /home/user/rg
  timeout 120 $G --headless --path . --import          # after ADDING a new class_name file
  timeout 180 $G --headless --path . --quit-after 600 2>&1 | grep -E "ERROR|error|Parse|Invalid|null" | head -40
Other agents edit other files at the same time; if an error is in a file you don't own, ignore it
(or wait a minute and retry). Headless mode has no renderer, but all scripts and physics run.
Write a small test script under /home/user/rg/tests/<you>_*.gd if useful (run with $G --headless --path . -s res://tests/x.gd).

## Ownership (edit ONLY your files; ask others via /home/user/rg/notes/<you>_to_<owner>.md)
- lead (integrator): inp.gd defs.gd u.gd unit.gd hitinfo.gd squad.gd project.godot ARCHITECTURE.md
- world:   world.gd building.gd tree_prop.gd explode.gd (+ any new world_*.gd e.g. water, bridge, props, debris)
- soldier: soldier.gd health.gd gore.gd (+ soldier_*.gd)
- vehicle: tank.gd heli.gd (+ vehicle_*.gd)
- core:    main.gd game.gd capture.gd structure.gd commander.gd hud.gd (+ core_*.gd)
- combat:  ballistics.gd fx.gd player.gd (+ combat_*.gd, sfx_*.gd)
You may add new files with your prefix. Keep every public name in this document stable.

## Conventions
- Units: model faces local +Z. yaw (degrees) 0 = world +Z. U.dir_yaw(yaw), U.yaw_of(v). node.rotation.y = deg_to_rad(yaw).
- Cameras look down -Z: use U.look_dir(cam, dir) or look_at.
- Collision layers (U.*): L_WORLD=1 terrain/buildings/props/bridges, L_UNIT=2 soldier movement bodies,
  L_HITBOX=4 soldier body-part Area3Ds, L_DEBRIS=8 loose rigid pieces/ragdolls, L_VEHICLE=16 tank/heli bodies.
  Bullets ray-cast with U.SHOT_MASK (=1|4|16) and collide_with_areas=true.
  Soldier CharacterBody3D: layer L_UNIT, mask L_WORLD|L_VEHICLE. Vehicles: layer L_VEHICLE, mask L_WORLD|L_VEHICLE.
- Hitbox Area3D (soldier body parts): meta "unit" -> Soldier, meta "part" -> HitInfo.Part.
- Vehicle bodies are the Unit itself (collider == unit).
- Input: use the Inp autoload: Inp.pressed(KEY_F) (this frame), Inp.held(KEY_W), Inp.clicked(MOUSE_BUTTON_LEFT),
  Inp.released(..), Inp.down(..), Inp.mouse_delta (raw pixels this frame), Inp.wheel. Physical key codes (KEY_*).
- Rays: U.ray(from,to,mask,exclude,areas) -> Dictionary (collider, position, normal, shape). U.space refreshed each physics frame.
- Materials: U.mat(color,rough,metal), U.glow(c,energy), U.additive(c,billboard), U.vcol_mat(). Simple meshes U.box/cyl/sphere/pivot.
- Weapons: Defs.Weapon objects (Defs.CARBINE ...). Sounds: Defs.Snd enum. Roles: Defs.Role.

## Contracts (signatures others call — keep them)
Unit (unit.gd, base of Soldier/Tank/Heli/Structure):
  vars kind team alive possessed selected spotted title squad vehicle target move_goal has_goal
  is_active() aim_point() radius() take_hit(h: HitInfo) apply_blast(pos, radius, damage, src)
  die() -> emits died, calls Game.I.on_unit_died(u)
  order_move(p) order_attack(u) order_stop() on_possess() on_release() set_selected(b)
HitInfo: point dir normal damage pen vehicle_pen part explosive weapon source team; HitInfo.make(p,d,dmg,src)
Squad: id team members alive_members() leader()

World (world.gd) static I:  World.height(x,z) terrain only; World.ground(x,z)->Vector3; World.normal_at(x,z);
  World.surface_y(x,z)->float highest walkable surface (terrain, roofs, floors, bridges) via down ray;
  World.POINTS (Array[Vector2] capture points), World.POINT_NAMES, World.BASES (Array[Vector2], 0 blue,1 red),
  World.WATER_Y, World.is_water(x,z)->bool, World.HALF (map half size);
  build(); crater(at, radius, depth); roof_spots()->Array[Vector3] flat roofs a heli can land on;
  building_spots()->Array of {pos:Vector3, building:Building} positions inside buildings soldiers can garrison (windows).
Explode (static): Explode.blast(pos, radius, damage, src=null, crater=true, safe_team=-1); Explode.hit_world(hit: Dictionary, damage, dir)->bool stops?
Building: hit_block(shape_idx, point, damage)->bool, blast(pos, radius, power)->int ; TreeProp: knock(from, force)

Soldier (soldier.gd): setup(team, role, squad); vars role body(BodyHealth) yaw_deg pitch_deg stance suppression weapons weapon_idx
  dragging (Soldier or null) dragged_by; current_weapon()->Defs.Weapon-ish slot object; 
  player-control API used by Player: move_input(dir_world: Vector3, sprint: bool, dt), jump(), set_stance(s),
  fire_trigger(held: bool, aim_dir: Vector3) (fires through Ballistics), start_reload(), switch_weapon(i),
  throw_grenade(dir, smoke), use_med(kind, target_soldier), start_drag(other)/stop_drag(), eye_position()->Vector3,
  ads (bool) set by Player, lean(-1..1), stamina 0..100, is_downed(); enter_vehicle(heli) exit_vehicle(pos)
BodyHealth (health.gd): parts hp/max, bleeding, fractures, armor; total() in_pain() downed dead; apply(h: HitInfo)->String result
Gore (static): Gore.ragdoll(soldier, impulse_dir, force), Gore.sever(...), Gore.blood_pool(pos) etc. (soldier agent decides)

Tank (tank.gd): setup(team); turret_yaw gun_pitch; player API: drive_input(throttle -1..1, steer -1..1, dt), aim_turret(yaw_world, pitch),
  fire_main(), fire_coax(held), select_ammo(i), camera_anchor()->Node3D (gunner sight), third_person_anchor()->Node3D
Heli (heli.gd): setup(team); SEATS=6; passengers; board(soldier)->bool; unload() (drops passengers at its feet, on roofs too);
  player API: fly_input(move: Vector3 local (x strafe, y lift, z fwd), yaw_rate, dt), fire_gun(held, dir), fire_rockets(dir),
  camera_anchor()->Node3D; AI: order_move(p) flies there; order_land(p) lands at p (ground or roof) ; order_insert(p) land, unload, take off.
Structure (structure.gd): base buildings (HQ etc.), Unit subclass.

Game (game.gd) static I: units points started over winner supply[2] tickets[2]; add_unit(u) on_unit_died(u) msg(text)
  enemies_of(team) spawn_squad(team,pos)->Squad spawn_tank(team,pos) spawn_heli(team,pos) start_battle(...)
Commander (commander.gd) static I: cam selection focus active()
Player (player.gd) static I: unit cam active() possess(u) release() switch_frame
HUD (hud.gd) static I: paused mouse_over_ui()
Ballistics static I: fire(origin, dir, weapon, shooter, tracer) grenade(pos, vel, thrower, smoke)
FX static I: shake sound(id,pos,vol,pitch) sound2d(id,vol,pitch) loop(kind_string, parent)->AudioStreamPlayer3D
  muzzle(pos,dir,big) tracer(from,to,color) impact(pos,normal,surface) blood(pos,dir,amount) explosion(pos,radius)
  smoke(pos,radius,time) fire_at(pos,time,size) decal(pos,normal,kind,parent)
  loop kinds: "engine_tank" "rotor" "wind" "fire".  surfaces: "dirt" "stone" "wood" "metal" "flesh" "water"
  decal kinds: "bullet_hole" "blood" "scorch"

## GDScript 4.5 pitfalls (these break parsing)
- `var x := some_dict["k"]` or from untyped/Variant -> "Cannot infer the type". Use `var x = ...` or `var x: float = ...`.
- No `class_name` that clashes with built-ins (Tree, Timer, Camera, Light, Area, Path ...).
- Inner classes can't use outer non-static members. Static funcs can't use self.
- Integer division warnings are fine. Use `is_instance_valid(x)` before touching freed nodes.
- Signals: `sig.connect(callable)`. Lambdas: `func(a): return a`.
- Avoid huge per-frame allocations; pool particles/tracers/decals/audio players.

## Gameplay feature list (owner in brackets) — make them real and fun
Map [world]: ONE medium/big map (~800 m playable): river + a lake, 2-3 bridges (destructible, a blown bridge cuts the road),
  3 villages + a small town center with multi-floor enterable buildings (doors, stairs, rooms, windows, flat walkable
  roofs a heli can land on), farms, fences, walls, sandbag spots, forests, rocks, roads. Teardown-style colored blocks
  with per-block color variation; everything breakable by explosives; bullets chip blocks; floors/roofs collapse
  when unsupported; debris rigid bodies with budget. Water plane with nice look. Craters deform terrain.
Soldiers [soldier]: procedural articulated body (head, torso, arms, legs, rifle) with walk/run/crouch/prone animation,
  Tarkov-like health (7 parts, light/heavy bleeds, fractures, pain, armor classes with durability, downed state,
  bleed-out), meds (bandage, tourniquet, splint, medkit, painkillers), medic AI revives, DRAG downed teammates (player and AI),
  stamina (sprint, aim sway), suppression (pinned, accuracy down), cover seeking, GARRISON buildings (stand at windows),
  smart AI fire teams; GORE: blood sprays, blood pools, wound decals on body, limbs/heads blown off by explosions
  and big-caliber hits, ragdolls with joints, gibs from heavy explosions. Bodies stay a while.
Vehicles [vehicle]: tank with angled armor by facing, modules (engine, tracks, turret ring, gun), crew,
  cook-off (turret flies off), HE/AP/coax; heli transport-gunship: carries 6 soldiers, lands on ground or ROOFS,
  inserts troops, gun + rockets, inertia flight, tail rotor damage spin, crashes physically. Engine/rotor sound loops.
Core [core]: graphics (SDFGI or SSIL+SSAO, volumetric fog, glow, AgX/ACES tonemap, sun shadows 4 cascades, procedural sky,
  golden-hour look), menus, battle flow (tickets, 3 capture points, supply income, buy squads/tanks/helis, off-map powers:
  artillery, airstrike, smoke, recon), enemy AI commander, RTS camera (WASD, Q/E rotate, wheel zoom, middle tilt),
  select (click/box/double-click), orders (move, attack, garrison building, board heli, heli insert on roof, retreat),
  control groups, veterancy ranks, minimap, unit cards; simple campaign progress saved to user://; settings
  (sensitivity, FOV, volume). F rides the selected (or nearest) unit; F again returns.
Combat [combat]: projectile ballistics (drop, drag, penetration through thin blocks, ricochet), tracers, near-miss
  supersonic cracks, impact FX per surface, bullet-hole decals, blood FX, explosions (flash light, fireball,
  smoke column, shockwave dust, debris), procedural audio for every weapon (distance delay + echo/reverb bus),
  first-person player: raw 1:1 mouse look, ADS with real FOV change, recoil + recovery, weapon sway with stamina,
  breath hold, lean, viewmodel with reload animation, camera shake, hit markers; tank gunner sight with zoom;
  heli cockpit/chase camera; death cam then back to command.

## Looting and inventory (added by user request)
[soldier] Soldier has `inventory: Inventory` (soldier_inventory.gd, class_name Inventory): weapon slots (primary, secondary/pistol,
  launcher), ammo per weapon (loaded mag + spare mags), grenades (frag, smoke), meds (bandage, tourniquet, splint,
  medkit, painkillers), body armor (class 0-6 + durability), helmet (class + durability), credits/intel items.
  Dead soldiers keep their inventory: `Soldier.is_lootable()`, `Inventory.items() -> Array[Dictionary]`
  ({id, name, kind, count, data}), `Inventory.take(id, to: Inventory) -> bool`, `Inventory.take_all(to)`.
  Taking armor/helmet from a body equips it (keeps its damaged durability). Taking a weapon swaps into the slot
  (your old one drops on the ground as a pickup: `Soldier.drop_weapon_pickup(w)` -> WeaponPickup node, lootable too).
  Loot also restores ammo for matching weapons. AI soldiers low on ammo loot nearby bodies too.
[combat] Player: look at a dead body or pickup within 2.5 m and press TAB to open the loot screen (combat_loot_ui.gd,
  own CanvasLayer): two columns (yours | body), click item to take, "Take all" button, TAB/Esc closes; the game
  keeps running (danger!). Prompt "TAB  Search body" shown in FPS HUD. Without a body nearby, TAB shows your own inventory.
[core] Veterancy and credits: kills earn credits for the campaign; looted intel items give bonus credits.

## Extra RTS ideas to build (lead's picks, all original)
- Garrison: squads enter buildings and fight from windows; buildings give cover until blown apart. [core orders, soldier AI, world spots]
- Cover and suppression: soldiers seek cover near walls/rocks/sandbags; heavy fire pins them (crawl, inaccurate). [soldier]
- Retreat order: squad runs back to base, takes less suppression while retreating. [core + soldier]
- Veterancy: units rank up with kills (better accuracy/armor), shown as chevrons. [core + soldier/vehicle read a `rank` var on Unit]
- Destructible bridges: blowing a bridge cuts the road; tanks must ford shallow river parts or take the other bridge. [world]
- Heli insertion on rooftops: select a squad, right click a roof with a heli selected -> heli picks up squad and drops it on the roof. [core + vehicle]
- Time of day: start at golden hour by default; settings offer noon / golden hour / dusk. [core]
- Field engineering: squads can build sandbags in front of them (B key in command mode, costs supply). [core + world]
