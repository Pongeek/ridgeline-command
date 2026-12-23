extends Node3D
## World agent test: builds the map headless, checks queries, destruction and timings.
## Run: $G --headless --path . res://tests/world_test.tscn

var troot: Node3D

func _ready() -> void:
	_run()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
	U.refresh_space()

func quit() -> void:
	get_tree().quit()

func _run() -> void:
	troot = self
	U.init(troot)
	var fx := FX.new(); fx.name = "FX"; troot.add_child(fx)
	var game := Game.new(); game.name = "Game"; troot.add_child(game)
	var w := World.new(); w.name = "World"; troot.add_child(w)
	var t0 := Time.get_ticks_msec()
	w.build()
	print("TEST build_ms=", Time.get_ticks_msec() - t0)
	await _frames(3)
	var blocks := 0
	for b in w.buildings: blocks += b.total_cells
	print("TEST buildings=%d blocks=%d trees=%d props=%d bridges=%d" % [w.buildings.size(), blocks, w.trees.size(), w.props.items.size(), w.bridges.size()])
	print("TEST node_count=", _count(troot))
	# --- queries
	var roofs := w.roof_spots()
	var spots := w.building_spots()
	print("TEST roof_spots=%d garrison_spots=%d" % [roofs.size(), spots.size()])
	if roofs.size() > 0:
		var r0: Vector3 = roofs[0]
		print("TEST roof %s surface_y=%.2f terrain=%.2f" % [r0, World.surface_y(r0.x, r0.z), World.height(r0.x, r0.z)])
	for p in [Vector2(0, -47), Vector2(0, 47), Vector2(-150, -20), Vector2(0, 0), Vector2(150, 20)]:
		print("TEST surface_y(%s)=%.2f terrain=%.2f water=%s deep=%s side=%d" % [p, World.surface_y(p.x, p.y), World.height(p.x, p.y), World.is_water(p.x, p.y), World.is_deep(p.x, p.y), World.side_of(p.x, p.y)])
	for i in 2: print("TEST base%d=%s helipad=%s" % [i, World.ground2(World.BASES[i]), World.helipad(i)])
	for i in 3: print("TEST point %s %s y=%.2f" % [World.POINT_NAMES[i], World.POINTS[i], World.height(World.POINTS[i].x, World.POINTS[i].y)])
	print("TEST route S->N: ", w.route(Vector3(0, 10, -200), Vector3(10, 10, 200)))
	print("TEST route base->Mill: ", w.route(World.ground2(World.BASES[0]), World.ground2(World.POINTS[0]), true))
	# terrain ray vs height() agreement
	var maxerr := 0.0
	var rng := RandomNumberGenerator.new(); rng.seed = 5
	for i in 200:
		var x := rng.randf_range(-390, 390); var z := rng.randf_range(-390, 390)
		var hit := U.ray(Vector3(x, 200, z), Vector3(x, -50, z), U.L_WORLD, [], false)
		if hit.has("collider") and hit.collider == w.terrain_body:
			maxerr = maxf(maxerr, absf(hit.position.y - World.height(x, z)))
	print("TEST terrain ray vs height max err=%.3f" % maxerr)
	# --- walk a capsule up all stair flights of the first town building onto the roof
	var hb: Building = w.buildings[0]
	var rs: Array = hb.world_roofs()
	var start: Vector3 = (hb.world_doors()[0] as Vector3) + (hb.world_doors()[0] - hb.center_w) * Vector3(1, 0, 1) * 0.0
	start = World.ground(start.x, start.z) + U.flat(hb.world_doors()[0] - hb.center_w).normalized() * 4.0
	var path: Array = [start]
	for q in hb.route_inside(start, rs[0]): path.append(q)
	print("TEST stairs: flights=%d roofs=%d doors=%d" % [hb.ramps.size(), rs.size(), hb.doors.size()])
	var walker := CharacterBody3D.new()
	walker.collision_layer = U.L_UNIT
	walker.collision_mask = U.L_WORLD | U.L_VEHICLE
	var wcs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new(); cap.radius = 0.35; cap.height = 1.8
	wcs.shape = cap; wcs.position = Vector3(0, 0.9, 0)
	walker.add_child(wcs)
	walker.floor_snap_length = 0.4
	add_child(walker)
	walker.global_position = path[0] + Vector3(0, 0.2, 0)
	var pi := 1
	var steps := 0
	var log_y: Array = []
	while pi < path.size() and steps < 1500:
		steps += 1
		var tgt: Vector3 = path[pi]
		var d := U.flat(tgt - walker.global_position)
		if d.length() < 0.35:
			log_y.append("%.1f" % walker.global_position.y)
			pi += 1
			continue
		var v := d.normalized() * 2.5
		walker.velocity = Vector3(v.x, walker.velocity.y - 9.8 / 60.0, v.z)
		if walker.is_on_floor() and walker.velocity.y < 0: walker.velocity.y = -0.5
		walker.move_and_slide()
		await get_tree().physics_frame
	print("TEST stair walk reached %d/%d waypoints in %d frames, y per waypoint %s, final y=%.2f (roof top=%.2f)" % [pi, path.size(), steps, log_y, walker.global_position.y, (rs[0] as Vector3).y if rs.size() > 0 else -1.0])
	walker.queue_free()
	var nbox := 0
	for b in w.buildings: nbox += b.boxes.size()
	print("TEST collision boxes total=%d" % nbox)
	# --- bullets on a town building
	var tb: Building = null
	for b in w.buildings:
		if b.kind == "townhouse": tb = b; break
	var wc := -1
	for i in range(Building.M + 2, tb.nx - Building.M - 2):
		var c := tb.idx(i, 8, Building.M)
		if tb.cell[c] != Building.EMPTY and tb.cell[c] != Building.TRIM: wc = c; break
	var wall_c := tb.global_transform * (tb.cell_center(wc) - Vector3(0, 0, Building.S * 0.5))
	var probe := U.ray(wall_c + tb.global_transform.basis.z * -10.0, wall_c + tb.global_transform.basis.z * 3.0, U.SHOT_MASK, [], true)
	print("TEST probe hits ", probe.get("collider"), " cell mat ", tb.cell[wc])
	var from := wall_c + tb.global_transform.basis.z * -10.0
	var removed := 0
	var before := tb.alive_cells
	for i in 30:
		var h := U.ray(from, wall_c + tb.global_transform.basis.z * 3.0, U.SHOT_MASK, [], true)
		if h.is_empty(): continue
		Explode.hit_world(h, 48.0, (wall_c - from).normalized())
		await _frames(1)
	print("TEST 30 carbine hits on %s: blocks %d -> %d" % [tb.kind, before, tb.alive_cells])
	# --- explosions
	var t := Time.get_ticks_msec()
	var house: Building = null
	for b in w.buildings:
		if b.kind == "house" and b.global_position.distance_to(World.ground2(World.POINTS[0])) < 60.0: house = b; break
	var hc := house.global_transform * Vector3(house.nx * Building.S * 0.5, 1.5, house.nz * Building.S * 0.5)
	before = house.alive_cells
	Explode.blast(hc, 9.0, 320.0, null, true)
	print("TEST tank HE in house: blocks %d -> %d (%d ms)" % [before, house.alive_cells, Time.get_ticks_msec() - t])
	await _frames(4)
	print("TEST after support: blocks=%d debris=%d" % [house.alive_cells, w.debris.count()])
	for i in 3:
		Explode.blast(hc + Vector3(randf_range(-3, 3), randf_range(0, 4), randf_range(-3, 3)), 12.0, 500.0, null, true)
		await _frames(2)
	print("TEST 3 artillery: blocks=%d/%d debris=%d spots=%d" % [house.alive_cells, house.total_cells, w.debris.count(), house.world_spots().size()])
	# crater
	var gp := Vector2(60, -150)
	var h0 := World.height(gp.x, gp.y)
	t = Time.get_ticks_msec()
	Explode.blast(World.ground2(gp), 6.0, 300.0)
	await _frames(2)
	var hit2 := U.ray(Vector3(gp.x, 100, gp.y), Vector3(gp.x, -50, gp.y), U.L_WORLD)
	print("TEST crater: h %.2f -> %.2f collision y=%.2f (%d ms)" % [h0, World.height(gp.x, gp.y), hit2.get("position", Vector3.ZERO).y, Time.get_ticks_msec() - t])
	# blow the south island bridge pier
	var br: Building = w.bridges[0]
	var cr: Dictionary = w.crossings[0]
	before = br.alive_cells
	var pier := br.global_transform * Vector3(br.nx / 3 * Building.S, 4.0, br.nz * 0.5 * Building.S)
	var deck := br.global_transform * Vector3(br.nx / 2 * Building.S, 6.6, br.nz * 0.5 * Building.S)
	print("TEST bridge deck surface before=%.2f" % World.surface_y(deck.x, deck.z))
	t = Time.get_ticks_msec()
	for i in 3:
		Explode.blast(pier + Vector3(0, i * 1.5, 0), 12.0, 900.0, null, false)
	Explode.blast(deck, 9.0, 600.0, null, false)
	await _frames(6)
	print("TEST bridge: blocks %d -> %d, crossing ok=%s, deck surface after=%.2f, debris=%d (%d ms)" % [before, br.alive_cells, cr.ok, World.surface_y(deck.x, deck.z), w.debris.count(), Time.get_ticks_msec() - t])
	print("TEST route S->N after bridge loss: ", w.route(Vector3(0, 10, -200), Vector3(10, 10, 200)))
	# trees
	var tr: TreeProp = w.trees[w.trees.size() / 2]
	print("TEST trees_near=", w.trees_near(tr.global_position + Vector3(2, 0.5, 0), 4.8).size(), " knocked0=", tr.knocked, " pos=", tr.global_position)
	Explode.blast(tr.global_position + Vector3(2, 0.5, 0), 6.0, 300.0)
	await _frames(30)
	print("TEST tree knocked=%s debris=%d" % [tr.knocked, w.debris.count()])
	# crush
	var car: Building = null
	for b in w.buildings:
		if b.kind == "car": car = b; break
	before = car.alive_cells
	w.crush(car.center_w, 2.5)
	print("TEST crush car: %d -> %d" % [before, car.alive_cells])
	# timing: single block hit on the church (collision rebox)
	var chb: Building = null
	for b in w.buildings:
		if b.kind == "church": chb = b
	var tus := Time.get_ticks_usec()
	var hits := 0
	for c in chb.solids:
		if chb.cell[c] != Building.EMPTY and chb.box_of[c] >= 0:
			chb.hit_block(-1, chb.global_transform * chb.cell_center(c), 999.0 * 0.0 + 140.0 * 3.0)
			hits += 1
			if hits >= 10: break
	print("TEST 10 heavy hits on church: avg us=%d boxes=%d" % [(Time.get_ticks_usec() - tus) / 10, chb.boxes.size()])
	# timing: support check on the biggest building
	var big: Building = w.buildings[0]
	for b in w.buildings:
		if b.total_cells > big.total_cells: big = b
	t = Time.get_ticks_usec()
	big.check_support()
	print("TEST support check biggest (%s %d cells) us=%d" % [big.kind, big.total_cells, Time.get_ticks_usec() - t])
	await _frames(120)
	print("TEST debris after 2s=%d" % w.debris.count())
	print("TEST DONE")
	quit()

func _count(n: Node) -> int:
	var c := 1
	for ch in n.get_children(): c += _count(ch)
	return c
