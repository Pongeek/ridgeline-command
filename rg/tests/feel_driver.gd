extends Node
## Every sight on every gun, recoil in motion, crosshairs, hit-stop. Numbers headless, pictures windowed.
const OUT := "D:/GAME/Ridgeline Command/RidgelineGodot/shots/"
var bad := 0
var pics := DisplayServer.get_name() != "headless"
var me
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child.call_deferred(load("res://main.tscn").instantiate())
	run()
func ok(n: String, b: bool, d = "") -> void:
	if not b: bad += 1
	print("  %s %s  %s" % ["ok  " if b else "FAIL", n, d])
func secs(t: float) -> void: await get_tree().create_timer(t, true, false, true).timeout
func shot(n: String) -> void:
	if not pics: return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
func ride(role: int, p: Vector3) -> void:
	if me != null: Player.I.release()
	me = Soldier.spawn(0, role, Squad.new(0), p, Game.I.units_root)
	Game.I.add_unit(me)
	await secs(0.1)
	Player.I.possess(me)
	await secs(0.7)
func run() -> void:
	CoreIntro.played = true
	while Game.I == null or HUD.I == null: await get_tree().process_frame
	await secs(0.4)
	HUD.I.start_battle_from_menu(-1, 1); Game.I.ai = null
	var p := World.ground2(World.POINTS[1]) + Vector3(6, 0.3, -38)
	CoreSettings.sights = {}
	for spec in [[Defs.Role.RIFLEMAN, "RIFLE"], [Defs.Role.GUNNER, "MG"], [Defs.Role.MARKSMAN, "MARKSMAN"]]:
		p.x += 4.0; await ride(spec[0], p)
		Player.I.yaw = 0.0; Player.I.pitch = 2.0
		var w = Player.I._cur_w
		var g: String = Sights.group(w)
		ok("gun group " + spec[1], g == spec[1], w.name)
		if g == "": continue
		await shot("g_%s_hip" % g)
		Player.I.force_ads = true
		for id in Sights.GUNS[g]:
			CoreSettings.sights[g] = id
			Player.I._vm.build(w, 0, id); Player.I._vm.lower_t = 0.0
			for q in 45: await get_tree().process_frame
			await secs(0.3)
			print("vm ", g, id, " kick ", Player.I._vm.kick, " ads ", Player.I._vm.ads_t, " pos ", Player.I._vm.weapon.position, " rot ", Player.I._vm.weapon.rotation, " low ", Player.I._vm.lower_t, " fov ", Player.I.cam.fov, " vm ", Player.I._vm.transform)
			await shot("g_%s_%s" % [g, id])
		Player.I.force_ads = false
	p.x += 4.0; await ride(Defs.Role.RIFLEMAN, p)
	Player.I.yaw = 0.0; Player.I.pitch = 2.0
	await secs(0.5)
	var hi := 0.0; var p0: float = Player.I.pitch
	for k in 6:
		Player.I.on_shot(Player.I._cur_w)
		for f in 5:
			await get_tree().process_frame
			hi = maxf(hi, Player.I._kick.y)
		if k == 1: await shot("g_fire")
	ok("camera kicks", hi > 0.4 and hi < 5.0, "peak %.2f deg, climb %.2f" % [hi, Player.I.pitch - p0])
	await secs(0.8)
	ok("and settles", absf(Player.I._kick.y) < 0.05, Player.I._kick)
	Player.I.hit_stop(70, 0.04)
	if pics:
		var t0 := Time.get_ticks_msec()
		var low := Engine.time_scale
		while Engine.time_scale != Game.I.speed and Time.get_ticks_msec() - t0 < 1000: await get_tree().process_frame
		ok("kill freezes for a blink", low < 0.1 and Time.get_ticks_msec() - t0 < 140, "%d ms" % (Time.get_ticks_msec() - t0))
	print("feel_test: ", "all ok" if bad == 0 else "%d FAILED" % bad)
	get_tree().quit()
