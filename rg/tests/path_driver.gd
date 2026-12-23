extends Node
## 48 soldiers and 4 tanks walk across the map with A* on or off: who arrives, how long it takes, how often they scrape a wall.
var men: Array = []
func _ready() -> void:
	seed(9)
	Campaign.pending = {mission = -1, diff = 1}
	get_tree().root.add_child(load("res://main.tscn").instantiate())
	var t0 := Time.get_ticks_msec()
	for i in 600:
		await get_tree().physics_frame
		if Paths.I != null and Paths.I.ready_ and Game.I.started: break
	print("path grid ready after %d ms, closed cells %d, build frame total" % [Time.get_ticks_msec() - t0, Array(Paths.I._solid).filter(func(x): return x > 0).size()])
	var off := OS.get_environment("PART") == "off"
	if off: Paths.I.ready_ = false; Paths.I.set_physics_process(false)
	var g := Game.I
	g.ai = null
	for u in g.units.duplicate():
		if u.kind != Unit.Kind.STRUCTURE: u.alive = false; u.queue_free()
	var bs := World.I.buildings.filter(func(b): return not b.is_bridge and b.inner.size != Vector3.ZERO)
	for i in 48:
		var b = bs[randi() % bs.size()]
		# start behind a house, goal behind another house on the same bank 60 to 120 m off
		var a := _beside(b)
		var e := Vector3.INF
		for k in 200:
			var c = bs[randi() % bs.size()]
			var d: float = c.center_w.distance_to(b.center_w)
			if c != b and d > 50.0 and d < 120.0 and World.I.side_of(c.center_w.x, c.center_w.z) == World.I.side_of(a.x, a.z): e = _beside(c); break
		if e == Vector3.INF: continue
		var s := Soldier.spawn(0, Defs.Role.RIFLEMAN, Squad.new(0), a + Vector3(0, 0.2, 0), g.units_root)
		s.order_move_exact(e)
		s.rush = true
		men.append({s = s, e = e, a = a, t = -1.0, wall = 0, n = 0, len = 0.0, last = a})
	var tk: Array = []
	for i in 4:
		var t = g.spawn_tank(0, World.ground2(World.POINTS[i % 3] + Vector2(30, 30)))
		t.order_move(World.ground2(World.POINTS[(i + 1) % 3] + Vector2(-14, 12)))
		tk.append([t, t.global_position])
	await get_tree().physics_frame
	var el := 0.0
	Paths.I.search_us = 0; Paths.I.searches = 0
	while el < 60.0:
		await get_tree().physics_frame
		el += 1.0 / 60.0
		for m in men:
			if m.t >= 0.0 or not is_instance_valid(m.s): continue
			m.n += 1
			m.len += U.flat(m.s.global_position - m.last).length()
			m.last = m.s.global_position
			if m.s.is_on_wall(): m.wall += 1
			if U.flat(m.s.global_position - m.e).length() < 2.2: m.t = el
	var done := men.filter(func(m): return m.t >= 0.0)
	var w := 0; var n := 0; var v := 0.0; var det := 0.0
	for m in men: w += m.wall; n += m.n
	for m in done: v += U.flat(m.e - m.a).length() / m.t; det += m.len / U.flat(m.e - m.a).length()
	print("path %s: %d of %d arrived in 60 s, straight speed %.2f m/s, path / straight line %.2f, touching a wall %.1f%% of the time" % ["OFF" if off else "ON ", done.size(), men.size(), v / maxi(done.size(), 1), det / maxi(done.size(), 1), 100.0 * w / maxi(n, 1)])
	print("path searches %d, %.3f ms each, %.2f ms per frame" % [Paths.I.searches, Paths.I.search_us / 1000.0 / maxi(Paths.I.searches, 1), Paths.I.search_us / 1000.0 / 3600.0])
	for x in tk: print("path tank drove %.0f m, goal in %.0f m" % [x[0].global_position.distance_to(x[1]), U.flat(x[0].global_position - x[0].move_goal).length()])
	if not off:
		for m in men:
			if m.t < 0.0: print("path missing: ", m.s.global_position.snapped(Vector3.ONE), " -> ", m.e.snapped(Vector3.ONE), " route ", m.s._route_i, "/", m.s._route.size(), " task ", m.s._task, " nav ", m.s._nav_on, " doing ", m.s.doing); _why(m)
	get_tree().quit()

func _beside(b) -> Vector3:
	for k in 60:
		var a := randf() * TAU
		var p: Vector3 = b.center_w + Vector3(cos(a), 0, sin(a)) * (b.radius_w * randf_range(0.7, 1.25))
		if World.I.building_at(p) == null and Paths.I._solid[Paths._k(Paths.cell(p))] == 0 and not Paths.I._closed_in(Paths.cell(p)): return Game.ground_at(p.x, p.z)
	return Game.ground_at(b.center_w.x + b.radius_w * 1.4, b.center_w.z)

func _why(m) -> void:
	var s = m.s
	var P := Paths.I
	print("   walls: goal cell ", P._solid[Paths._k(Paths.cell(m.e))], " closed in ", P._closed_in(Paths.cell(m.e)), " house at goal ", World.I.building_at(m.e), " at me ", World.I.building_at(s.global_position), " way ", s._nav_goal.snapped(Vector3.ONE), " corner ", s._path_pt, " route ", s._route)
	var me := Paths.cell(s.global_position)
	for z in range(-7, 8):
		var l := "   "
		for x in range(-14, 15):
			var c := me + Vector2i(x, z)
			var w := Paths.cell(s._nav_goal)
			l += "S" if c == me else ("G" if c == w else ("#" if P._solid[Paths._k(c)] > 0 else ("~" if P.fine.get_point_weight_scale(c) > 3.9 else ".")))
		print(l)
