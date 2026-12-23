extends Node
## Pictures of every weather: street level, command view and indoors.
var cam: Camera3D
const OUT := "D:/GAME/Ridgeline Command/RidgelineGodot/shots/"
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child.call_deferred(load("res://main.tscn").instantiate())
	run()
func secs(t: float) -> void: await get_tree().create_timer(t).timeout
func shot(n: String, p: Vector3, to: Vector3, w := 0.8) -> void:
	cam.global_position = p; cam.look_at(to); cam.make_current(); cam.reset_physics_interpolation()
	await secs(w)
	cam.make_current()
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
func run() -> void:
	while Game.I == null or HUD.I == null: await get_tree().process_frame
	await secs(0.5)
	HUD.I.start_battle_from_menu(-1, 1); Game.I.ai = null
	cam = Camera3D.new(); cam.fov = 65.0; cam.far = 2500; add_child(cam); HUD.I.visible = false
	var c: Vector3 = World.ground2(World.POINTS[1])
	var home: Building = null
	for b in World.I.buildings:
		if not b.is_bridge and b.inner.size != Vector3.ZERO and (home == null or b.center_w.distance_to(c) < home.center_w.distance_to(c)): home = b
	var rm: Vector3 = home.global_transform * home.inner.get_center()
	rm.y = (home.global_transform * home.inner.position).y + 2.0
	var st := c
	for k in 400:
		var q := Game.ground_at(c.x + randf_range(-45, 45), c.z + randf_range(-45, 45)) + Vector3(0, 1.8, 0)
		if World.is_water(q.x, q.z) or not U.ray(q, q + Vector3(0, 30, 0), U.L_WORLD).is_empty() or q.y < World.WATER_Y + 1.5: continue
		var hit := U.ray(q, q + (c - q).normalized() * 25.0 , U.L_WORLD)
		if hit.is_empty(): st = q; break
	var inb := 0
	for tr in World.I.trees:
		for b in World.I.buildings_near(tr.global_position, 0.1):
			if (b as Building).contains_point(tr.global_position + Vector3(0, 0.8, 0)): inb += 1
	print("[weather] trees inside houses: ", inb)
	var tods := [1, 0, 3, 0, 2, 0, 1]
	for k in range(int(OS.get_environment("FROM")) if OS.has_environment("FROM") else 0, 7):
		CoreSettings.weather = k; CoreSettings.time_of_day = tods[k]
		Main.I.apply_time_of_day()
		if k == 3: CoreWeather.I._lie = 0.9
		await shot("w%d_a" % k, st, c + Vector3(0, 3.0, 0), 3.0)
		await shot("w%d_b" % k, c + Vector3(-50, 42, 50), c + Vector3(6, 0, -6), 1.0)
		if k in [2, 3]: await shot("w%d_c" % k, rm, rm + Vector3(3, 0.1, 5), 1.2)
	print("[weather] DONE")
	get_tree().quit()
