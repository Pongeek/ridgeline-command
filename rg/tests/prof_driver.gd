extends Node
## Career pages, camo, jeep sight, then a heavy battle: about 100 soldiers and 12 vehicles in the town. Frame times.
var main: Node
var step := 0
var wait := 1.5
var cam: Camera3D
var times: Array = []
var rec := false
var skip := 0
var jeep
var o: Vector3
const OUT := "D:/GAME/Ridgeline Command/RidgelineGodot/shots/"
func _ready() -> void:
	get_window().always_on_top = true
	get_window().grab_focus()
	process_mode = Node.PROCESS_MODE_ALWAYS
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
func shot(n: String) -> void: skip = 4; get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
func ms(n: String) -> void:
	times.sort(); var c := times.size()
	print("[fps] window focused: ", get_window().has_focus())
	print("[fps] %s: %s median %.1f ms (%.0f fps), 95%% under %.1f, slowest %.1f, over 16.7: %d of %d, units %d" % [n, get_window().size, times[c / 2], 1000.0 / times[c / 2], times[int(c * 0.95)], times[-1], times.filter(func(x): return x > 16.7).size(), c, Game.I.units.filter(func(u): return is_instance_valid(u) and u.alive).size()])
	times = []
	var a := acc.duplicate()
	print("      average ms: scripts per frame %.1f, physics tick %.1f, render CPU %.1f, GPU %.1f, draw calls %d, triangles %.1f M" % [a[0] / a[4], a[1] / a[4], a[2] / a[4], a[3] / a[4], Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1e6])
	acc = [0.0, 0.0, 0.0, 0.0, 0]
var acc := [0.0, 0.0, 0.0, 0.0, 0]
func _process(dt: float) -> void:
	if Game.I == null or HUD.I == null: return
	skip -= 1
	if rec and skip < 0:
		times.append(dt * 1000.0)
		var v := get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(v, true)
		acc[0] += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		acc[1] += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		acc[2] += RenderingServer.viewport_get_measured_render_time_cpu(v) + RenderingServer.get_frame_setup_time_cpu()
		acc[3] += RenderingServer.viewport_get_measured_render_time_gpu(v)
		acc[4] += 1
	if cam != null: cam.make_current()
	wait -= dt
	if wait > 0.0: return
	var g := Game.I
	match step:
		0:
			for n in get_tree().get_nodes_in_group("intro"): n.queue_free()
			if not OS.has_environment("PAGES"): step = 1; HUD.I.start_battle_from_menu(-1, 1); g.ai = null; g.tickets = [9999, 9999]; g.supply = [0, 0]; step = 2; wait = 0.6; Player.I.view_mode = "tp"; step = 3; return
			Service.points = 3100; Service.camo = 1; Campaign.credits = 900
			HUD.I.menu.visible = true; HUD.I._show_page("upgrades"); wait = 1.5
		1:
			shot("b1_hq"); HUD.I.start_battle_from_menu(-1, 1); g.ai = null; g.tickets = [9999, 9999]; g.supply = [0, 0]; wait = 1.0
		2:
			jeep = g.units_of(0, Unit.Kind.TANK).filter(func(u): return u is LightVehicle)[0]
			Player.I.possess(jeep); Player.I.view_mode = "sight"; wait = 0.8
		3:
			if jeep != null: shot("b2_jeep_sight"); Player.I.release()
			o = World.ground2(World.POINTS[1])
			var f := g.base_forward(0)
			var r := f.cross(Vector3.UP)
			for i in 8:
				var x := r * (i - 3.5) * 13.0
				for t in 2:
					var s = g.spawn_squad(t, Game.ground_at((o + x - f * 55.0 * (1 - 2 * t)).x, (o + x - f * 55.0 * (1 - 2 * t)).z), [0, 3, 0, 6, 0, 3, 0, 4][i])
					CoreOrders.move_group(s.members, o + x * 0.5)
			for i in 3:
				for t in 2:
					var p: Vector3 = o + r * (i - 1) * 30.0 - f * 80.0 * (1 - 2 * t)
					var v = g.spawn_tank(t, Game.ground_at(p.x, p.z), [Defs.Buy.TANK, Defs.Buy.APC, Defs.Buy.JEEP][i]); v.order_move(o)
			for t in 2: g.spawn_heli(t, o - f * 90.0 * (1 - 2 * t)).order_move(o + Vector3(0, 30, 0))
			wait = 8.0
		4: rec = true; wait = 1.0
		5:
			ms("heavy battle, command view"); shot("b3_command")
			var me = g.units_of(0, Unit.Kind.SOLDIER).filter(func(u): return u.vehicle == null and not u.is_downed())
			me.sort_custom(func(a, b): return a.global_position.distance_to(o) < b.global_position.distance_to(o))
			Player.I.possess(me[0]); Player.I.yaw = U.yaw_of(o - me[0].global_position); wait = 0.6; rec = false
		6: prof(); wait = 60.0
		7: ms("heavy battle, first person "); shot("b4_fps"); g.end_battle(0); rec = false; wait = 6.5
		8: shot("b5_end"); print("[big] DONE"); get_tree().quit()
	step += 1

func med(sec: float) -> Array:
	var a: Array = []
	var t := Time.get_ticks_msec() + int(sec * 1000)
	var pr := 0.0
	while Time.get_ticks_msec() < t:
		var t0 := Time.get_ticks_usec()
		await get_tree().process_frame
		a.append((Time.get_ticks_usec() - t0) / 1000.0)
	a.sort()
	return [a[a.size() / 2], a[int(a.size() * 0.9)]]
func prof() -> void:
	for u in Game.I.units: if u is Soldier and u.body != null: u.set("god", true)
	var L := {"fps_hud": [HUD.I.fps_hud], "fps_hud again": [HUD.I.fps_hud], "hud": [HUD.I], "player": [Player.I]}
	for k in L:
		var a: Array = await med(0.8)
		for n in L[k]:
			if not is_instance_valid(n): continue
			n.set_process(false)
			if n is CanvasItem: n.modulate.a = 0.0; if n is CanvasItem: n.visible = false
		var b: Array = await med(0.8)
		for n in L[k]:
			if is_instance_valid(n): n.set_process(true)
			if is_instance_valid(n) and n is CanvasItem: n.modulate.a = 1.0
		print("off %-10s %5.1f -> %5.1f ms  (90%%: %.1f -> %.1f)  n %d" % [k, a[0], b[0], a[1], b[1], L[k].size()])
	for k in ["soldiers_phys", "tanks_phys"]:
		var us: Array = Game.I.units.filter(func(u): return is_instance_valid(u) and (u is Soldier) == (k == "soldiers_phys") and u != Player.I.unit)
		var a: Array = await med(0.8)
		for n in us: if is_instance_valid(n): n.set_physics_process(false)
		var b: Array = await med(0.8)
		for n in us: if is_instance_valid(n): n.set_physics_process(true)
		print("off %-10s %5.1f -> %5.1f ms  (90%%: %.1f -> %.1f)  n %d" % [k, a[0], b[0], a[1], b[1], us.size()])
	print("window ", get_window().has_focus(), " fps ", Engine.get_frames_per_second())
	get_tree().quit()
