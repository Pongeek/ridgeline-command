extends Node
const OUT := "D:/GAME/Ridgeline Command/RidgelineGodot/shots/"
var bad := 0
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child.call_deferred(load("res://main.tscn").instantiate())
	run()
func ok(n: String, b: bool, d = "") -> void:
	if not b: bad += 1
	print("  %s %s  %s" % ["ok  " if b else "FAIL", n, d])
func secs(t: float) -> void: await get_tree().create_timer(t, true, false, true).timeout
func shot(n: String, eye: Vector3, at: Vector3) -> void:
	if DisplayServer.get_name() == "headless": return
	var c := Camera3D.new(); add_child(c); c.fov = 65.0; c.far = 2500.0
	c.look_at_from_position(eye, at); c.current = true
	await secs(1.0)
	var fr := Engine.get_frames_drawn(); var t0 := Time.get_ticks_usec()
	await secs(0.6)
	print("  %s: %.0f fps" % [n, (Engine.get_frames_drawn() - fr) * 1e6 / (Time.get_ticks_usec() - t0)])
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
	c.queue_free()
func run() -> void:
	CoreIntro.played = true
	while Game.I == null or HUD.I == null or Life.I == null: await get_tree().process_frame
	await secs(0.4)
	HUD.I.start_battle_from_menu(-1, 1); Game.I.ai = null
	HUD.I.visible = false
	var L := Life.I
	ok("windows have glass", L.panes.size() > 200, L.panes.size())
	ok("chimneys smoke", L.smokes.size() > 4, L.smokes.size())
	var p: Dictionary = L.panes[40]
	L.shot(p.xf.origin + p.xf.basis.z * 3.0, p.xf.origin - p.xf.basis.z * 3.0)
	ok("a bullet breaks a pane", not p.on)
	var q: Dictionary = L.panes[90]
	var n0 := L.broken
	Explode.blast(q.xf.origin + q.xf.basis.z * 4.0, 7.0, 200.0)
	ok("a blast breaks windows near it", L.broken - n0 >= 2, L.broken - n0)
	var t0 := Time.get_ticks_usec()
	for i in 2000: L.shot(Vector3(randf_range(-150, 150), 3, 0), Vector3(randf_range(-150, 150), 3, 12))
	print("  shot check %.1f us" % ((Time.get_ticks_usec() - t0) / 2000.0))
	var o := World.ground2(World.POINTS[1])
	L.leave(1); L.leave(1); L.leave(1); L.leave(1)
	var a0: Vector3 = L.civs[0].n.global_position
	for zz in 6:
		await secs(0.4)
		print("  civ ", L.civs[0].n.global_position, " i ", L.civs[0].i, " of ", L.civs[0].pts.slice(0, 4), " t ", L.civs[0].t, " ts ", Engine.time_scale)
	ok("families walk", U.flat(L.civs[0].n.global_position - a0).length() > 2.0, L.civs[0].n.global_position.distance_to(a0))
	var cv: Vector3 = L.civs[0].n.global_position
	await shot("l_family", cv + Vector3(4.5, 1.8, 4.5), cv + Vector3.UP * 0.9)
	for gi in []:
		CoreSettings.gi = gi; Main.I.apply_graphics()
		await shot("l_street_gi%d" % gi, o + Vector3(-14, 2.2, 30), o + Vector3(4, 4, -8))
	print("  voxel bake %d ms" % VoxGI.bake_ms)
	CoreSettings.gi = 1; CoreSettings.time_of_day = 4; Main.I.apply_graphics(); Main.I.apply_time_of_day()
	await shot("l_night", o + Vector3(-14, 2.2, 30), o + Vector3(4, 4, -8))
	CoreSettings.time_of_day = 1; CoreSettings.weather = 1; Main.I.apply_time_of_day()
	await shot("l_rain", o + Vector3(-14, 2.2, 30), o + Vector3(4, 2, -8))
	CoreSettings.weather = 6; Main.I.apply_time_of_day()
	await shot("l_sand", o + Vector3(-20, 90, 70), o)
	print("life_test: ", "all ok" if bad == 0 else "%d FAILED" % bad)
	get_tree().quit()
