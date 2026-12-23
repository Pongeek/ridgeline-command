extends Node
## Headless check of the "fix round": every building can be entered, mantling, engage ranges, squad orders, speed, end of battle.
var fails := 0
func ok(n: String, v: bool, extra := "") -> void:
	print(("  ok   " if v else "  FAIL ") + n + "  " + extra)
	if not v: fails += 1
func frames(n: int) -> void:
	for i in n: await get_tree().physics_frame
func put(role: int, team: int, p: Vector3, sq = null):
	var s = Soldier.spawn(team, role, sq if sq != null else Squad.new(team), p, Game.I.units_root)
	Game.I.add_unit(s)
	return s
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child.call_deferred(load("res://main.tscn").instantiate())
	await frames(30)
	Game.I.start_battle(-1, 1)
	await frames(5)
	for u in Game.I.units:
		if u.kind != Unit.Kind.STRUCTURE: u.global_position.y += 400; u.set_physics_process(false); u.set_process(false)
	Game.I.set_process(false)
	# --- walk into one building of each kind and every barn, up to the firing spots
	var seen := {}
	var jobs := []
	for b in World.I.buildings:
		if not is_instance_valid(b) or b.windows.is_empty() or b.doors.is_empty(): continue
		if b.kind != "barn" and seen.get(b.kind, 0) >= 3: continue
		seen[b.kind] = seen.get(b.kind, 0) + 1
		var sp: Array = b.world_spots()
		if sp.is_empty(): continue
		var d: Vector3 = b.world_doors()[0]
		var start: Vector3 = World.ground(d.x + (d.x - b.global_position.x) * 0.3, d.z + (d.z - b.global_position.z) * 0.3)
		start = d + U.flat(d - b.center_w).normalized() * 5.0
		start = World.ground(start.x, start.z) + Vector3(0, 0.4, 0)
		var s = put(Defs.Role.RIFLEMAN, 0, start)
		var hi: Dictionary = sp[0]
		for q in sp:
			if q.pos.y > hi.pos.y: hi = q
		s.order_garrison(b)
		# aim for the highest spot
		s._gar_spot = hi.pos; s._nav_to(hi.pos, false, true)
		jobs.append([b.kind, s, hi.pos, 0.0, false])
	print("entering: ", seen)
	for i in 60 * 40:
		await get_tree().physics_frame
		for j in jobs:
			if j[4]: continue
			j[3] += 1.0 / 60
			var p0: Vector3 = j[1].global_position
			if j.size() < 6: j.append(p0); j.append(0.0)
			if p0.distance_to(j[5]) > 1.5: j[6] = 99.0      # teleported by the garrison fallback
			j[5] = p0
			if U.flat(p0 - j[2]).length() < 0.9 and absf(p0.y - j[2].y) < 0.9: j[4] = true
	for j in jobs:
		if not j[4] or j[6] > 1.0 or j[3] > 20.0: print("   ", j[0], " nav_on ", j[1]._nav_on, " route ", j[1]._route, " i ", j[1]._route_i, " pos ", j[1].global_position, " wish ", j[1]._wish, " kind ", j[1].order_kind, " stuck ", j[1]._stuck_n)
	for j in jobs: ok("enter %s" % j[0], j[4], "%.1f s%s" % [j[3], "  (needed the teleport fallback)" if j[6] > 1.0 else ""] + ("" if j[4] else "  at %s want %s" % [j[1].global_position, j[2]]))
	for j in jobs: j[1].queue_free()
	# --- mantle over boxes of several heights
	var base := World.ground2(World.POINTS[1]) + Vector3(0, 0, -20)
	var flat := StaticBody3D.new(); flat.collision_layer = U.L_WORLD; add_child(flat)
	var y0 := 60.0
	var mk := func(sz: Vector3, at: Vector3):
		var c := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = sz; c.shape = sh; flat.add_child(c); c.global_position = at
	mk.call(Vector3(60, 1, 60), base + Vector3(0, y0 - 0.5, 0))
	var hs := [0.7, 1.2, 1.7, 2.0]
	for i in hs.size():
		mk.call(Vector3(3, hs[i], 0.4), base + Vector3(-9 + i * 6, y0 + hs[i] * 0.5, 0))
		mk.call(Vector3(3, 2.8, 6), base + Vector3(-9 + i * 6, y0 + 1.4, 12))
	await frames(3)
	for i in hs.size():
		var s = put(Defs.Role.RIFLEMAN, 0, base + Vector3(-9 + i * 6, y0 + 0.05, -0.75))
		await frames(20)
		var did: bool = s.try_mantle(Vector3(0, 0, 1))
		await frames(80)
		ok("vault %.1f m wall" % hs[i], did and s.global_position.z > base.z + 0.4 and absf(s.global_position.y - base.y - y0) < 0.3, str(s.global_position - base))
		s.global_position = base + Vector3(-9 + i * 6, y0 + 0.05, 8.2); await frames(5)
		ok("no climb on 2.8 m wall", not s.try_mantle(Vector3(0, 0, 1)))
		s.queue_free()
	# AI crosses a wall on its own
	mk.call(Vector3(40, 1.0, 0.4), base + Vector3(0, y0 + 0.5, -10))
	var ai = put(Defs.Role.RIFLEMAN, 0, base + Vector3(0, y0 + 0.05, -14))
	await frames(5)
	ai.order_move_exact(base + Vector3(0, y0, -6))
	await frames(60 * 8)
	ok("soldier goes over a wall by itself", ai.global_position.z > base.z - 8.5, str(ai.global_position - base))
	ai.queue_free()
	# --- ranges: a rifleman holds fire at 140 m and shoots at 60 m
	var sh1 = put(Defs.Role.RIFLEMAN, 0, base + Vector3(0, y0 + 0.05, -20))
	var tg = put(Defs.Role.RIFLEMAN, 1, base + Vector3(0, y0 + 0.05, 20)); tg.set_physics_process(false)
	mk.call(Vector3(6, 1, 6), base + Vector3(130, y0 - 0.5, -20))
	tg.global_position = base + Vector3(130, y0 + 0.05, -20)
	await frames(60 * 4)
	ok("holds fire at 130 m", sh1.shots_fired == 0, str(sh1.shots_fired))
	tg.global_position = base + Vector3(26, y0 + 0.05, -20)
	await frames(60 * 4)
	ok("shoots at 26 m", sh1.shots_fired > 0, str(sh1.shots_fired))
	# --- squad orders
	var sq := Squad.new(0)
	var men := []
	for k in 4: men.append(put(Defs.Role.RIFLEMAN, 0, base + Vector3(-20 + k, y0 + 0.05, 14), sq))
	await frames(5)
	Player.I.possess(men[0])
	ok("squad follows when you take over", men[1].order_kind == Soldier.ORD_FOLLOW)
	Player.I.release()
	CoreOrders.attack(men, tg if is_instance_valid(tg) and tg.alive else sh1)
	ok("attack order set", men[1].order_kind == Soldier.ORD_ATTACK)
	CoreOrders.move_group(men, base + Vector3(-10, 0, 0), false, true)
	ok("advance order set", men[1].hunt and men[1].order_kind == Soldier.ORD_MOVE)
	# --- speed and end
	Game.I.set_speed(3.0)
	ok("speed x3", is_equal_approx(Engine.time_scale, 3.0))
	Game.I.end_battle(0)
	ok("battle stops when it ends", get_tree().paused and HUD.I.end_panel.visible and Engine.time_scale == 1.0)
	print("fix_test: %d FAIL" % fails if fails > 0 else "fix_test: all ok")
	get_tree().quit()
