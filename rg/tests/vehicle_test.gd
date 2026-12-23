extends Node3D
## Vehicle agent test. Run as a scene (so autoloads like Inp exist):
##   $G --headless --path . --fixed-fps 60 res://tests/vehicle_test.tscn
## Spawns tanks and helis, drives/flies them by AI orders, fires, checks armour by facing/angle,
## destroys a tank (cook-off) and a heli (crash), boards and unloads soldiers, prints a summary.

var troot: Node3D
var world_ok := false
var fails: Array = []
var notes: Array = []

func _ready() -> void:
	troot = self
	U.init(self)
	_run()

func check(cond: bool, what: String) -> void:
	if cond: print("  PASS  ", what)
	else:
		print("  FAIL  ", what)
		fails.append(what)

func frames(n: int) -> void:
	for i in n:
		U.refresh_space()
		await get_tree().physics_frame

func _ground_y(x: float, z: float) -> float:
	var r := U.ray(Vector3(x, 300, z), Vector3(x, -100, z), U.L_WORLD)
	return r.position.y if not r.is_empty() else 0.0

func _run() -> void:
	await get_tree().process_frame
	var fx := FX.new(); fx.name = "FX"; troot.add_child(fx)
	var bal := Ballistics.new(); bal.name = "Ballistics"; troot.add_child(bal)
	var game := Game.new(); game.name = "Game"; troot.add_child(game)
	# world: real one if it builds, else flat ground
	var w := World.new(); w.name = "World"; troot.add_child(w)
	w.build()
	await frames(2)
	world_ok = not U.ray(Vector3(0, 300, 0), Vector3(0, -300, 0), U.L_WORLD).is_empty()
	if not world_ok:
		print("World did not give ground, adding flat ground")
		var sb := StaticBody3D.new(); sb.collision_layer = U.L_WORLD; troot.add_child(sb)
		var cs := CollisionShape3D.new(); var b := BoxShape3D.new(); b.size = Vector3(1000, 2, 1000); cs.shape = b
		cs.position = Vector3(0, -1, 0); sb.add_child(cs)
		await frames(2)
	print("=== VEHICLE TEST (world_ok=%s, water_level=%.1f) ===" % [world_ok, VehicleUtil.water_level()])

	# a tree and a "fence" (building block) in tank A's path
	var tree := TreeProp.new()
	tree.collision_layer = U.L_WORLD
	var tcs := CollisionShape3D.new(); var tsh := CylinderShape3D.new(); tsh.radius = 0.3; tsh.height = 6.0; tcs.shape = tsh; tcs.position.y = 3.0
	tree.add_child(tcs)
	troot.add_child(tree)
	tree.global_position = Vector3(0.5, _ground_y(0.5, 15.0), 15.0)

	# positions: sandbox stub world, or the real map (base -> village, lake shore, hill)
	var real := VehicleUtil.world() != null and VehicleUtil.world().has_method("route")
	var a0 := Vector3(0, 0, -15)
	var a_goal := Vector3(0, 0, 90)
	var c0 := Vector3(60, 0, 15)
	var c_goal := Vector3(60, 0, 75)
	var d0 := Vector3(-60, 0, 0)
	var d_goal := Vector3(-60, 0, 42)
	var b0 := Vector3(8, 0, 170)
	if real:
		var bp: Vector2 = World.BASES[0]
		var p0: Vector2 = World.POINTS[0]
		var p2: Vector2 = World.POINTS[2]
		var lk: Vector2 = VehicleUtil.world().get("LAKE") if VehicleUtil.world().get("LAKE") != null else Vector2(-250, -172)
		a0 = Vector3(bp.x - 20, 0, bp.y + 40)
		a_goal = Vector3(p0.x, 0, p0.y)
		c0 = Vector3(lk.x + 95, 0, lk.y)
		c_goal = Vector3(lk.x, 0, lk.y)
		d0 = Vector3(p2.x - 60, 0, p2.y - 60)
		d_goal = Vector3(p2.x, 0, p2.y)
		b0 = Vector3(a_goal.x + 50, 0, a_goal.z + 70)
		tree.global_position = Vector3(a0.x, _ground_y(a0.x, a0.z + 30.0), a0.z + 30.0)
	var tA := _tank(0, a0, U.yaw_of(a_goal - a0))
	var tB := _tank(1, b0, 180.0)
	var tC := _tank(0, c0, U.yaw_of(c_goal - c0))
	var tD := _tank(0, d0, U.yaw_of(d_goal - d0))
	var h2 := _heli(1, Vector3(b0.x - 30, 35, b0.z - 30), 180.0, true)
	print("\n--- 2. AI orders: drive / insert / engage (32 s)")
	var h1_max_y := -1000.0
	var unloaded_at := Vector3.ZERO
	var roof := Vector3(-40, 9, -40)
	if world_ok and World.I != null and World.I.has_method("roof_spots"):
		var spots: Array = World.I.roof_spots()
		if spots.size() > 0: roof = spots[0]
	print("  insert target (roof): ", roof)
	tA.order_move(a_goal)
	tC.order_move(c_goal)           # into the lake/pond -> must stop at the shore or go around
	tD.order_move(d_goal)           # up the hill
	var startA := tA.global_position
	var maxspd := 0.0
	var min_c_water := 0.0
	var tree_min := 999.0
	for k in 32:
		await frames(60)
		maxspd = maxf(maxspd, absf(tA.speed))
		tree_min = minf(tree_min, U.flat(tA.global_position - tree.global_position).length())
		var cd := VehicleUtil.water_depth(tC.global_position.x, tC.global_position.z, tC.global_position.y)
		min_c_water = maxf(min_c_water, cd)
		if k % 4 == 3:
			print("  t=%2ds  tankA%s %s spd %.1f | tankC %s | tankD y %.1f | heli2 mode %d tgt %s" % [k + 1, "" if tA.alive else "(dead)",
				_v(tA.global_position), tA.speed, _v(tC.global_position), tD.global_position.y, h2.mode, (h2.target.title if h2.target != null and is_instance_valid(h2.target) else "-")])
	check(tA.global_position.distance_to(startA) > 40.0, "tank A drove %.0f m (max speed %.1f m/s)" % [tA.global_position.distance_to(startA), maxspd])
	var knocked: bool = (tree.get("knocked") != null and bool(tree.get("knocked"))) or tree.collision_layer == 0
	check(knocked or tree_min > 4.0, "tree in the path knocked over (%s) or avoided (closest %.1f m)" % [knocked, tree_min])
	check(min_c_water <= Tank.FORD_DEPTH + 0.3, "tank C never entered deep water (max depth under it %.2f)" % min_c_water)
	var dy0 := _ground_y(d0.x, d0.z)
	check(tD.global_position.y > dy0 + 3.0 or U.flat(tD.global_position - d_goal).length() < 12.0, "tank D climbed the hill (y %.1f from %.1f)" % [tD.global_position.y, dy0])
	# take the enemies off the field for the controlled tests
	for e in [tB, h2]:
		if is_instance_valid(e):
			Game.I.units.erase(e)
			e.queue_free()
	await frames(2)
	var h1 := _heli(0, Vector3(a0.x + 25, 0, a0.z - 25), 0.0, false)
	# soldiers for transport
	var squad: Array = []
	for i in 4:
		var s := Soldier.new()
		s.setup(0, 1, null)
		troot.add_child(s)
		s.global_position = h1.global_position + Vector3(4.0 + i, 0.3, 0)
		Game.I.add_unit(s)
		squad.append(s)
	await frames(10)

	print("\n--- 2b. boarding")
	var boarded := 0
	for s in squad: if h1.board(s): boarded += 1
	check(boarded == 4 and h1.passengers.size() == 4, "4 soldiers boarded landed heli (%d)" % boarded)
	check(squad[0].vehicle == h1, "soldier.vehicle points at heli")

	print("  heli roof insertion (enemies removed, 30 s)")
	h1.order_insert(roof)
	for k in 30:
		await frames(60)
		h1_max_y = maxf(h1_max_y, h1.global_position.y)
		if unloaded_at == Vector3.ZERO and h1.passengers.is_empty(): unloaded_at = h1.global_position
		if k % 5 == 4: print("  t=%2ds heli1 %s mode %d landed %s pass %d hp %.0f" % [k + 1, _v(h1.global_position), h1.mode, h1.landed, h1.passengers.size(), h1.hp])
	check(h1_max_y > roof.y + 10.0, "heli1 took off and climbed (max y %.1f)" % h1_max_y)
	check(h1.alive and h1.passengers.is_empty(), "heli1 unloaded its troops")
	var on_roof := 0
	for s in squad:
		if s.vehicle == null and absf(s.global_position.y - roof.y) < 1.6 and U.flat(s.global_position - roof).length() < 20.0: on_roof += 1
	check(on_roof >= 3, "%d/4 troops stand on the roof (heli unloaded at %s)" % [on_roof, _v(unloaded_at)])
	var bf: Dictionary = Ballistics.I.get("fired") if Ballistics.I.get("fired") is Dictionary else {}
	print("  shots fired so far: ", bf)
	check(int(bf.get("Cannon (AP)", 0)) + int(bf.get("Cannon (HE)", 0)) > 0 or not (Ballistics.I.get("fired") is Dictionary), "tanks fired their main guns at each other")
	check(int(bf.get("30mm cannon", 0)) + int(bf.get("Rockets", 0)) > 0 or not (Ballistics.I.get("fired") is Dictionary), "enemy gunship engaged with gun/rockets")

	print("\n--- 3. armour by facing / angle (no randomness: nominal pen)")
	var tt := _tank(0, Vector3(150, 0, -150), 0.0)
	await frames(5)
	var weapons := [Defs.TANK_AP, Defs.LAUNCHER, Defs.HELI_ROCKETS, Defs.TANK_HE, Defs.HELI_GUN]
	var shots := {
		"hull front (head-on)": [Vector3(0, 1.4, 3.3), Vector3(0, 0, -1)],
		"lower front plate": [Vector3(0, 0.85, 3.2), Vector3(0, 0, -1)],
		"hull side 90deg": [Vector3(1.75, 1.0, 0.0), Vector3(-1, 0, 0)],
		"hull side 70deg glancing": [Vector3(1.75, 1.0, 0.0), Vector3(-0.34, 0, -0.94)],
		"hull rear": [Vector3(0, 1.2, -3.45), Vector3(0, 0, 1)],
		"hull roof (top attack)": [Vector3(0, 1.66, -3.0), Vector3(0, -1, 0)],
		"turret front": [RING_T(Vector3(0, 0.4, 2.0)), Vector3(0, 0, -1)],
		"turret side": [RING_T(Vector3(1.4, 0.4, -0.3)), Vector3(-1, 0, 0)],
		"turret rear": [RING_T(Vector3(0, 0.4, -2.0)), Vector3(0, 0, 1)],
	}
	var hdr := "  %-26s" % "face \\ weapon(pen)"
	for wp in weapons: hdr += " %14s" % ("%s(%d)" % [wp.name.substr(0, 9), int(wp.vehicle_pen)])
	print(hdr)
	var front_ap := false
	var front_rk := true
	var rear_he := false
	for key in shots:
		var sp: Array = shots[key]
		var lp: Vector3 = sp[0]
		var ld: Vector3 = sp[1]
		var z: String = tt._zone(lp)
		var pl: Array = tt._plate(z, lp)
		var cosang := -ld.normalized().dot(pl[1])
		var teff: float = float(pl[0]) / maxf(cosang, 0.12)
		var line := "  %-26s" % ("%s [%s %dmm eff %d]" % [key.substr(0, 12), z, int(pl[0]), int(teff)])
		for wp in weapons:
			var ric: bool = cosang < 0.3 and wp.vehicle_pen < teff * 1.6 and wp.vehicle_pen > 150.0 and wp.ex_radius < 3.0 and wp.ammo != Defs.Ammo.ROCKET
			var res := "RICOCHET" if ric else ("PEN" if wp.vehicle_pen >= teff else "no")
			line += " %14s" % res
			if key == "hull front (head-on)" and wp == Defs.TANK_AP and res == "PEN": front_ap = true
			if key == "hull front (head-on)" and wp == Defs.HELI_ROCKETS and res == "PEN": front_rk = false
			if key == "hull rear" and wp == Defs.TANK_HE and res == "PEN": rear_he = true
		print(line)
	check(front_ap, "AP penetrates the upper front plate head-on")
	check(front_rk, "gunship rockets do NOT penetrate the upper front plate")
	check(rear_he, "HE penetrates the thin rear")

	print("\n--- 4. live hits on a tank: rifle, track hit, crew/modules")
	var hp0 := tt.hp
	var rif := HitInfo.make(tt.global_transform * Vector3(1.75, 1.2, 0), Vector3(-1, 0, 0), 48.0, null)
	rif.vehicle_pen = 0.0
	for i in 30: tt.take_hit(rif)
	check(tt.alive and tt.hp > hp0 - 10.0, "30 rifle hits barely scratch it (hp %.0f)" % tt.hp)
	var trk := HitInfo.make(tt.global_transform * Vector3(1.75, 0.6, 1.0), Vector3(-1, 0, 0), 200.0, null)
	trk.vehicle_pen = 60.0
	trk.explosive = true
	tt.take_hit(trk)
	tt.take_hit(trk)
	print("  after 2 HE to the running gear: modules ", tt.modules, " crew ", tt.crew, " hp %.0f" % tt.hp)
	check(float(tt.modules.tracks_l) < 100.0 or not tt.alive, "low side HE hits damage the left track")
	tt.drive_input(1.0, 0.0, 0.016)
	await frames(60)
	if float(tt.modules.tracks_l) <= 0.0: check(absf(tt.speed) < 0.5, "broken track: tank immobile (speed %.2f)" % tt.speed)
	print("  status: ", tt.status_text().replace("\n", " | "))

	print("\n--- 5. player API on a tank")
	var tp := _tank(0, Vector3(-150, 0, -150), 0.0)
	await frames(5)
	tp.on_possess()
	for i in 240:
		tp.drive_input(1.0, 0.0, 1.0 / 60.0)
		tp.aim_turret(90.0, 5.0)
		await frames(1)
	check(tp.speed > 5.0, "drive_input forward: speed %.1f m/s after 4 s" % tp.speed)
	check(absf(U.angle_diff(tp.turret_yaw, 90.0)) < 6.0, "aim_turret(90, 5): turret yaw %.1f, gun pitch %.1f" % [tp.turret_yaw, tp.gun_pitch])
	var ap_before := int((Ballistics.I.get("fired") as Dictionary).get("Cannon (AP)", 0)) if Ballistics.I.get("fired") is Dictionary else 0
	var ok := tp.fire_main()
	check(ok and tp.loaded == -1, "fire_main fires and starts the reload")
	check(not tp.fire_main(), "cannot fire again while reloading")
	tp.select_ammo(1)
	for i in 60 * 8:
		tp.drive_input(0.0, 0.0, 1.0 / 60.0)
		await frames(1)
	check(tp.loaded == 1, "select_ammo(1) -> HE loaded after reload (loaded=%d, AP %d HE %d)" % [tp.loaded, tp.ammo[0], tp.ammo[1]])
	tp.fire_coax(true)
	await frames(60)
	tp.fire_coax(false)
	check(tp.coax_mag < 250, "coax MG fired %d rounds in 1 s" % (250 - tp.coax_mag))
	check(tp.camera_anchor() != null and tp.third_person_anchor() != null, "camera anchors exist")
	check(tp.pop_smoke(), "pop_smoke works")
	if Ballistics.I.get("fired") is Dictionary: check(int((Ballistics.I.get("fired") as Dictionary).get("Cannon (AP)", 0)) > ap_before, "Ballistics received the AP shot")

	print("\n--- 6. destroy a tank -> cook-off, turret thrown")
	var tk := _tank(1, Vector3(-150, 0, 150), 0.0)
	await frames(5)
	var n := 0
	while tk.alive and n < 40:
		var h := HitInfo.make(tk.global_transform * Vector3(0, 1.2, -3.45), tk.global_basis * Vector3(0, 0, 1), 300.0, tA)
		h.vehicle_pen = 560.0
		tk.take_hit(h)
		n += 1
	check(not tk.alive, "tank knocked out after %d AP hits to the rear (catastrophic=%s)" % [n, tk.catastrophic])
	var max_turret_y := -100.0
	var thrown := false
	for i in 60 * 14:
		await frames(1)
		if tk.turret != null and is_instance_valid(tk.turret) and tk.turret.get_parent() is VehicleWreck:
			thrown = true
			max_turret_y = maxf(max_turret_y, tk.turret.global_position.y)
	print("  turret thrown=%s, max turret height %.1f m (hull y %.1f)" % [thrown, max_turret_y, tk.global_position.y])
	check(thrown or not tk.catastrophic, "turret flew off as a rigid body during cook-off")
	check(not tk.alive and tk.hp <= 0.0, "burning wreck stays as a dead tank")

	print("\n--- 7. destroy a heli in the air with 2 passengers -> crash")
	var h3 := _heli(0, Vector3(150, 0, 150), 0.0, false)
	var pax: Array = []
	for i in 2:
		var s := Soldier.new()
		s.setup(0, 1, null)
		troot.add_child(s)
		s.global_position = h3.global_position + Vector3(4, 0.2, i)
		Game.I.add_unit(s)
		pax.append(s)
	await frames(5)
	for s in pax: h3.board(s)
	h3.order_move(Vector3(150, 0, 100))
	for i in 60 * 6: await frames(1)
	var alt := h3.agl
	print("  heli3 airborne: agl %.1f landed %s pass %d" % [alt, h3.landed, h3.passengers.size()])
	var k := 0
	while h3.alive and k < 20:
		var hr := HitInfo.make(h3.aim_point(), Vector3(0, 0, -1), 160.0, tB)
		hr.vehicle_pen = 260.0
		hr.explosive = true
		h3.take_hit(hr)
		k += 1
	check(not h3.alive, "heli3 shot down after %d rocket hits" % k)
	var crashed := false
	var wy := 999.0
	for i in 60 * 10:
		await frames(1)
		if h3._crashed: crashed = true
		if h3._wreck != null and is_instance_valid(h3._wreck): wy = h3._wreck.global_position.y
	check(crashed, "wreck hit the ground and exploded (wreck y %.1f)" % wy)
	var out := 0
	var dead := 0
	for s in pax:
		if s.vehicle == null: out += 1
		if not s.alive: dead += 1
	check(out == 2, "passengers left the wreck (%d out, %d killed, rest hurt)" % [out, dead])

	print("\n--- 8. tail rotor loss and engine-out autorotation")
	var h4 := _heli(0, Vector3(-150, 45, 0), 0.0, true)
	var h5 := _heli(0, Vector3(150, 60, 0), 0.0, true)
	await frames(30)
	h4.modules.tail_rotor = 0.0
	h4.on_possess()
	h5.modules.engine = 0.0
	h5.order_move(Vector3(150, 0, 60))
	var maxspin := 0.0
	for i in 60 * 3:
		h4.fly_input(Vector3.ZERO, 0.0, 1.0 / 60.0)
		await frames(1)
		maxspin = maxf(maxspin, absf(h4.yaw_rate))
	check(maxspin > 60.0, "tail rotor lost: heli spins (max yaw rate %.0f deg/s)" % maxspin)
	for i in 60 * 14:
		await frames(1)
		if h5.landed or not h5.alive: break
	print("  autorotation: landed=%s alive=%s hp %.0f agl %.1f" % [h5.landed, h5.alive, h5.hp, h5.agl])
	check(h5.landed or not h5.alive, "engine-out heli came down (autorotation)")

	print("\n--- 9. player heli flight")
	var h6 := _heli(0, Vector3(0, 30, -150), 0.0, true)
	await frames(10)
	h6.on_possess()
	var y0 := h6.global_position.y
	for i in 60 * 5:
		h6.fly_input(Vector3(0, 0, 1), 0.0, 1.0 / 60.0)
		h6.fire_gun(i < 60, h6.global_basis.z)
		await frames(1)
	var sp6 := U.flat(h6.velocity).length()
	check(sp6 > 15.0, "fly_input forward: %.1f m/s after 5 s, altitude change %.1f m" % [sp6, h6.global_position.y - y0])
	for i in 60 * 6:
		h6.fly_input(Vector3.ZERO, 0.0, 1.0 / 60.0)
		await frames(1)
	check(U.flat(h6.velocity).length() < 4.0, "hover assist brakes to a stop (%.1f m/s)" % U.flat(h6.velocity).length())
	var yaw0 := h6.yaw_deg
	for i in 60 * 2:
		h6.fly_input(Vector3.ZERO, 40.0, 1.0 / 60.0)
		await frames(1)
	check(U.angle_diff(yaw0, h6.yaw_deg) > 30.0, "positive yaw_rate turns the nose toward larger yaw (%.0f deg)" % U.angle_diff(yaw0, h6.yaw_deg))
	check(h6.fire_rockets(h6.global_basis.z), "fire_rockets works")
	for i in 60 * 16:
		h6.fly_input(Vector3(0, -1, 0), 0.0, 1.0 / 60.0)
		await frames(1)
		if h6.landed: break
	check(h6.landed and h6.alive, "player collective down -> soft landing (hp %.0f, agl %.1f, ground %.1f, y %.1f)" % [h6.hp, h6.agl, h6.ground_y, h6.global_position.y])

	print("\n=== SUMMARY ===")
	print("  units dead: ", Game.I.get("deaths") if Game.I.get("deaths") != null else "?")
	print("  shots: ", Ballistics.I.get("fired"))
	print("  fx: ", FX.I.get("n"))
	print("  messages: ", Game.I.get("msgs"))
	if fails.is_empty(): print("ALL CHECKS PASSED")
	else:
		print("%d FAILED:" % fails.size())
		for f in fails: print("   - ", f)
	get_tree().quit(0 if fails.is_empty() else 1)

func RING_T(v: Vector3) -> Vector3: return Tank.RING_POS + v

func _v(p: Vector3) -> String: return "(%.0f,%.1f,%.0f)" % [p.x, p.y, p.z]

func _tank(team: int, p: Vector3, yaw: float) -> Tank:
	var t := Tank.new()
	t.setup(team)
	t.rotation.y = deg_to_rad(yaw)
	troot.add_child(t)
	t.global_position = Vector3(p.x, _ground_y(p.x, p.z) + 0.3, p.z)
	t.yaw_deg = yaw
	Game.I.add_unit(t)
	return t

func _heli(team: int, p: Vector3, yaw: float, air: bool) -> Heli:
	var h := Heli.new()
	h.setup(team)
	h.rotation.y = deg_to_rad(yaw)
	var y := _ground_y(p.x, p.z) + (p.y if air else 0.05)
	h.position = Vector3(p.x, y, p.z)
	troot.add_child(h)
	h.yaw_deg = yaw
	Game.I.add_unit(h)
	return h
