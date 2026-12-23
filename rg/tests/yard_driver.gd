extends Node
## Explosive stores, gates, fences and craters. With a window it also takes pictures.
var bad := 0
var cam: Camera3D
var pics := DisplayServer.get_name() != "headless"
func ok(n: String, v: bool, x = "") -> void:
	print("  %s %s  %s" % ["ok  " if v else "FAIL", n, x]); bad += int(not v)
func secs(t: float) -> void: for i in int(t * 60): await get_tree().physics_frame
func shot(n: String, at: Vector3, from: Vector3) -> void:
	if not pics: return
	cam.global_position = from; cam.look_at(at); cam.make_current()
	await secs(0.35)
	get_viewport().get_texture().get_image().save_png("D:/GAME/Ridgeline Command/RidgelineGodot/shots/%s.png" % n)
func _process(_d: float) -> void: if cam != null: cam.make_current()
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	seed(3)
	Campaign.pending = {mission = -1, diff = 1}
	get_tree().root.add_child(load("res://main.tscn").instantiate())
	cam = Camera3D.new(); cam.fov = 60; add_child(cam)
	await secs(1.0)
	var g := Game.I
	for n in get_tree().get_nodes_in_group("intro"): n.queue_free()
	g.ai = null; g.tickets = [9999, 9999]
	if pics: HUD.I.visible = false
	var W := World.I; var P := W.props
	var count := {}
	for it in P.items: count[it.kind] = int(count.get(it.kind, 0)) + 1
	var gates := get_tree().get_nodes_in_group("gate")
	print("  props ", count, " gates ", gates.size())
	ok("gates on the map", gates.size() > 30, gates.size())
	# a man walks through a yard gate
	var gt: Gate = gates.filter(func(x): return not x.steel)[4]
	var a := gt.global_transform * Vector3(0, 0, 6); var b := gt.global_transform * Vector3(0, 0, -3)
	var s := Soldier.spawn(0, Defs.Role.RIFLEMAN, Squad.new(0), Game.ground_at(a.x, a.z) + Vector3(0, 0.1, 0), g.units_root)
	s.order_move_exact(Game.ground_at(b.x, b.z)); s.rush = true
	await shot("y1_yard", gt.global_position, gt.global_transform * Vector3(7, 7, 14))
	var opened := 0.0
	for i in 480:
		await get_tree().physics_frame
		opened = maxf(opened, gt.open)
		if pics and i == 100: await shot("y2_gate", gt.global_position + Vector3(0, 1, 0), gt.global_transform * Vector3(2.5, 2.4, -6))
		if U.flat(s.global_position - b).length() < 1.5: break
	ok("gate opens and he walks through", opened > 0.9 and U.flat(s.global_position - b).length() < 1.6, s.global_position.distance_to(b))
	s.order_move_exact(Game.ground_at((gt.global_transform * Vector3(0, 0, -9)).x, (gt.global_transform * Vector3(0, 0, -9)).z)); s.global_position = Game.ground_at((gt.global_transform * Vector3(0, 0, -9)).x, (gt.global_transform * Vector3(0, 0, -9)).z)
	await secs(3.5)
	ok("gate closes again", gt.open < 0.05, gt.open)
	gt.blast(gt.global_position + Vector3(0, 0, 1), 3.0, 300.0)
	ok("charge breaks the gate", gt._down)
	# hole in open ground
	var o := Vector3.ZERO
	for k in 400:
		var q := Vector2(randf_range(-250, 250), randf_range(-250, 250))
		if WorldLayout.road_dist(W, q) > 12.0 and not WorldLayout._near_building(W, q.x, q.y, 14.0) and World.river_d(q.x, q.y) > 40.0 and P._query(World.ground2(q), 9.0).is_empty(): o = World.ground2(q); break
	for c in [["grenade", 7.5, 190.0, 0.5], ["tank shell", 9.0, 320.0, 1.0], ["bomb", 14.0, 800.0, 2.0]]:
		var y0 := World.height(o.x, o.z)
		Explode.blast(o + Vector3(0, 0.2, 0), c[1], c[2])
		await secs(0.1)
		ok("%s digs a hole" % c[0], y0 - World.height(o.x, o.z) > c[3], "%.2f m" % (y0 - World.height(o.x, o.z)))
		o.x += 9.0; o = World.ground(o.x, o.z)
	await secs(1.5)
	await shot("y3_craters", o - Vector3(12, 0, 0), o + Vector3(-8, 9, 15))
	# one bullet into a store inside a house
	var worst := 1.0; var n := 0; var hs = null
	for i in P.items.size():
		var it: Dictionary = P.items[i]
		if it.kind != "ammo" or not it.alive: continue
		var h = W.building_at(it.pos + Vector3(0, 0.8, 0))
		if h == null: continue
		var before: float = h.alive_cells
		if n == 0: hs = h; await shot("y4_house", h.center_w, h.center_w + Vector3(13, 8, 15))
		P.hit(it.pos, 40.0)
		if n == 0 and pics: await secs(0.75); await shot("y5_boom", h.center_w, h.center_w + Vector3(13, 8, 15))
		await secs(1.2)
		var left: float = h.alive_cells / before
		worst = minf(worst, left)
		if n == 0: await secs(1.5); await shot("y6_after", h.center_w, h.center_w + Vector3(13, 8, 15))
		n += 1
		if n >= 6: break
	ok("a bullet into the store wrecks the house", n > 0 and worst < 0.6, "%d houses tried, worst left standing %.0f%%" % [n, worst * 100.0])
	# depot chain
	var ft: Dictionary = P.items.filter(func(x): return x.kind == "fuel" and x.alive)[0]
	var near := P._query(ft.pos, 16.0).size()
	await shot("y7_depot", ft.pos, ft.pos + Vector3(20, 13, 20))
	P.hit(ft.pos, 40.0)
	await secs(0.7)
	await shot("y8_depot_boom", ft.pos, ft.pos + Vector3(20, 13, 20))
	await secs(2.0)
	ok("fuel tank takes the depot with it", P._query(ft.pos, 16.0).size() < near * 0.6, "%d of %d things left" % [P._query(ft.pos, 16.0).size(), near])
	await shot("y9_depot_after", ft.pos, ft.pos + Vector3(20, 13, 20))
	# a bomb beside a house takes its footing away
	var fell := 0; var hn := 0
	for hb in W.buildings:
		if hb.is_bridge or hb.inner.size == Vector3.ZERO or hb.alive_cells < hb.total_cells or hb.kind == "barn": continue
		var c0: Vector3 = hb.center_w
		if hn == 0: await shot("y10_before", c0, c0 + Vector3(-16, 9, 14))
		Explode.blast(Game.ground_at(c0.x + hb.radius_w * 0.45, c0.z), 14.0, 700.0)
		await secs(0.8)
		if hn == 0: await shot("y11_fall", c0, c0 + Vector3(-16, 9, 14))
		await secs(1.4)
		if hn == 0: await shot("y12_after", c0, c0 + Vector3(-16, 9, 14))
		hn += 1
		if hb.alive_cells < hb.total_cells * 0.5: fell += 1
		if hn >= 6: break
	ok("bomb beside a house brings it down", fell >= hn / 2, "%d of %d" % [fell, hn])
	# gore: rifle fire and blasts take bodies apart
	var cut := 0; var half := 0; var gib := 0
	var fp := Game.ground_at(o.x + 30.0, o.z)
	for k in 40:
		var m := Soldier.spawn(1, Defs.Role.RIFLEMAN, Squad.new(1), fp + Vector3(k % 8 * 1.5, 0.1, k / 8 * 1.5), g.units_root)
		m.set_physics_process(false)
		if k < 24:
			for sh in 14:
				if not m.alive: break
				var hp := [HitInfo.Part.LLEG, HitInfo.Part.RARM, HitInfo.Part.HEAD, HitInfo.Part.THORAX][randi() % 4] as int
				var h := HitInfo.make(m.global_position + Vector3(0, 1.0, 0), Vector3(1, 0, 0), 48.0, null)
				h.part = hp; h.pen = 60.0
				m.take_hit(h)
		else: m.apply_blast(m.global_position + Vector3(2.2, 0.2, 0), 7.5, 320.0, null)
		if m.gibbed: gib += 1
		elif m.seg_severed[1]: half += 1
		elif m.seg_severed.has(true): cut += 1
	await shot("y13_gore", fp + Vector3(5, 0.5, 3), fp + Vector3(5, 4.5, 11))
	await secs(1.2)
	await shot("y14_gore", fp + Vector3(5, 0.5, 3), fp + Vector3(3, 2.2, 8))
	ok("bodies come apart", cut >= 6 and half + gib >= 4, "lost a limb %d, torn in half %d, blown apart %d of 40" % [cut, half, gib])
	print("yard_test: ", "all ok" if bad == 0 else "%d FAILED" % bad)
	get_tree().quit()
