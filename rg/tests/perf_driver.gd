extends Node
## CPU cost of one 60 Hz step (physics + frame) in a battle of about 100 units, headless, so no screen or driver limits.
## PART switches one system off to show what it costs. Unlimited health keeps the unit count equal between runs.
var ts: Array = []
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	seed(4)
	Campaign.pending = {mission = -1, diff = 1}
	get_tree().root.add_child(load("res://main.tscn").instantiate())
	for i in 120: await get_tree().physics_frame
	var g := Game.I
	g.ai = null; g.tickets = [9999, 9999]; g.supply = [0, 0]
	var o := World.ground2(World.POINTS[1])
	var f := g.base_forward(0)
	var r := f.cross(Vector3.UP)
	for i in 8:
		var x := r * (i - 3.5) * 13.0
		for t in 2:
			var p: Vector3 = o + x - f * 55.0 * (1 - 2 * t)
			CoreOrders.move_group(g.spawn_squad(t, Game.ground_at(p.x, p.z), [0, 3, 0, 6, 0, 3, 0, 4][i]).members, o + x * 0.5)
	for i in 3:
		for t in 2:
			var p: Vector3 = o + r * (i - 1) * 30.0 - f * 80.0 * (1 - 2 * t)
			g.spawn_tank(t, Game.ground_at(p.x, p.z), [Defs.Buy.TANK, Defs.Buy.APC, Defs.Buy.JEEP][i]).order_move(o)
	var cam := Camera3D.new()
	add_child(cam)
	cam.global_position = o + Vector3(0, 45, 0) - f * 60.0
	cam.look_at(o)
	for i in 420: await get_tree().physics_frame
	var part := OS.get_environment("PART")
	var men: Array = g.units.filter(func(u): return is_instance_valid(u) and u.alive and u.kind == Unit.Kind.SOLDIER)
	match part:
		"no soldier animation": for m in men: m.set_process(false)
		"no soldier brain or moving": for m in men: m.set_physics_process(false)
		"no vehicles":
			for u in g.units:
				if is_instance_valid(u) and u.kind in [Unit.Kind.TANK, Unit.Kind.HELI]: u.set_process(false); u.set_physics_process(false)
		"no effects, gore, debris":
			for n in [FX.I, get_tree().root.find_child("Gore", true, false), get_tree().root.find_child("WorldDebris", true, false)]:
				if n != null: n.set_process(false); n.set_physics_process(false)
		"riding a soldier", "riding, no player code", "riding, no hud":
			men.sort_custom(func(a, b): return a.global_position.distance_to(o) < b.global_position.distance_to(o))
			Player.I.possess(men.filter(func(m): return m.team == 0 and not m.is_downed())[0])
			cam.queue_free(); cam = null
			for i in 30: await get_tree().process_frame
			if part == "riding, no player code": Player.I.set_process(false); Player.I.set_physics_process(false)
			if part == "riding, no hud": HUD.I.process_mode = Node.PROCESS_MODE_DISABLED
		"no hud": HUD.I.process_mode = Node.PROCESS_MODE_DISABLED
		"no game rules": g.set_process(false); g.set_physics_process(false)
	var last := Time.get_ticks_usec()
	var n0 := 0
	for i in 420:
		await get_tree().process_frame
		if cam != null: cam.make_current()
		var now := Time.get_ticks_usec()
		ts.append((now - last) / 1000.0); last = now
		n0 += men.filter(func(m): return is_instance_valid(m) and m.alive).size()
	ts.sort()
	var sum := 0.0
	for t in ts: sum += t
	print("perf %-28s average %.2f ms  median %.2f  95%% under %.2f  slowest %.1f  soldiers alive %d" % [part if part != "" else "everything on", sum / ts.size(), ts[ts.size() / 2], ts[int(ts.size() * 0.95)], ts[-1], n0 / 420])
	get_tree().quit()
