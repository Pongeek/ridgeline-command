extends Node
## Storm, night, collapse, fire and gore: pictures, and the slowest frame while a building comes down.
var main: Node
var step := 0
var wait := 1.0
var cam: Camera3D
var b: Building
var times: Array = []
var rec := false
var busy := false
var me
var foe
var o: Vector3
const OUT := "D:/GAME/Ridgeline Command/RidgelineGodot/shots/"
func _ready() -> void:
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
var skip := 0
func shot(n: String) -> void:
	skip = 3
	if DisplayServer.get_name() != "headless": get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
func put(role: int, team: int, p: Vector3):
	var s = Soldier.spawn(team, role, Squad.new(team), World.ground(p.x, p.z) + Vector3(0, 0.2, 0), Game.I.units_root)
	Game.I.add_unit(s)
	if team == 1:
		for q in s.inventory.slots:
			if q != null: q.loaded = 0; q.mags = 0
		s.inventory.frags = 0
	return s
func ms() -> String:
	times.sort()
	return "median %.1f ms, slowest %.1f ms, over 16.7 ms: %d of %d" % [times[times.size() / 2], times[-1], times.filter(func(x): return x > 16.7).size(), times.size()]
func view(p: Vector3, to: Vector3) -> void:
	cam.global_position = p; cam.look_at(to)
func _process(dt: float) -> void:
	if Game.I == null or HUD.I == null: return
	skip -= 1
	if rec and skip < 0: times.append(dt * 1000.0)
	if cam != null: cam.make_current()
	wait -= dt
	if wait > 0.0 or busy: return
	busy = true
	match step:
		0: HUD.I.start_battle_from_menu(-1, 1); Game.I.ai = null; wait = 0.8
		1:
			o = World.ground2(World.POINTS[1]) + Vector3(0, 0, -34)
			for x in World.I.buildings_near(o, 60.0):
				if x.ny >= 14 and x.kind != "church" and not x.is_bridge and (b == null or x.total_cells > b.total_cells): b = x
			print("[world] building kind=%s blocks=%d layers=%d" % [b.kind, b.total_cells, b.ny])
			cam = Camera3D.new(); cam.fov = 60.0; add_child(cam); HUD.I.visible = false
			view(b.center_w + Vector3(-9, 5, -30), b.center_w); wait = 0.5
		2: rec = true; wait = 1.5
		3:
			print("[fps] before collapse: ", ms()); times = []
			var gt := b.global_transform
			for k in 9:
				# along the front wall and both side walls, ground floor
				var t := (k + 0.5) / 9.0
				for q in [Vector3(b.nx * 0.5 * t, 1.4, 1.2), Vector3(1.2, 1.4, b.nz * 0.5 * t), Vector3(b.nx * 0.5 - 1.2, 1.4, b.nz * 0.5 * t)]: Explode.blast(gt * q, 7.0, 420.0, null, false)
				await get_tree().process_frame
			wait = 0.45
		4: shot("w1_fall"); wait = 1.0
		5: shot("w2_fall"); wait = 2.0
		6:
			print("[fps] collapse:        ", ms()); times = []; rec = false
			print("[world] blocks left %d of %d, pieces %d" % [b.alive_cells, b.total_cells, World.I.debris.count()])
			shot("w3_rubble"); CoreSettings.time_of_day = 3; Main.I.apply_time_of_day()
			view(o + Vector3(0, 1.8, -8), o + Vector3(0, 3.0, 20)); wait = 1.6
		7: rec = true; CoreWeather.I.lightning(); wait = 0.06
		8: shot("w4_storm"); wait = 1.5
		9:
			print("[fps] storm:           ", ms()); times = []; rec = false
			CoreSettings.time_of_day = 4; Main.I.apply_time_of_day(); CoreWeather.I.flare(o + Vector3(6, -22, 14)); wait = 1.6; rec = true
		10: shot("w5_night"); print("[fps] night + flare:   ", ms()); times = []; rec = false
		11:
			CoreSettings.time_of_day = 1; Main.I.apply_time_of_day()
			cam.queue_free(); cam = null; HUD.I.visible = true
			me = put(Defs.Role.FLAMER, 0, o); foe = put(1, 1, o + Vector3(-1.4, 0, 9)); put(2, 1, o + Vector3(1.6, 0, 8)); wait = 0.3
		12: Player.I.possess(me); Player.I.yaw = U.yaw_of(Vector3(-0.05, 0, 1)); Player.I.pitch = -3.0; wait = 0.3
		13:
			wait = 9.0
			for i in 9: CombatFlame.of(me).spray(me.eye_position(), Player.I.aim_dir, me.muzzle_position()); await get_tree().create_timer(0.09).timeout
			shot("w6_flame"); wait = 1.2
		14:
			shot("w7_burning")
			print("[world] burning foe alive=%s burn_t=%.1f" % [is_instance_valid(foe) and foe.alive, foe.burn_t if is_instance_valid(foe) else -1.0])
			foe = put(1, 1, o + Vector3(0.0, 0, 3.6)); foe.set_physics_process(false); foe.yaw_deg = 180.0; wait = 0.3
		15:
			foe.set_physics_process(true)
			for t in 8:
				if not foe.alive: break
				var h := HitInfo.make(foe.global_position + Vector3(0, 1.65, 0), Vector3(0, 0, 1), 190.0, me); h.part = HitInfo.Part.HEAD; h.pen = 90.0
				foe.take_hit(h)
			Player.I.on_hit_confirmed(foe, not foe.alive, true); wait = 0.12
		16: shot("w8_head"); wait = 0.5
		17: print("[world] DONE"); get_tree().quit()
	step += 1
	busy = false
