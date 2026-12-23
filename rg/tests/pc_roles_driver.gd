extends Node
## Pictures of the specialists, their weapons in first person, and the unit buttons. Also compares frame time hip / aiming.
var main: Node
var step := 0
var wait := 1.0
var men: Array = []
var me = null
var cam: Camera3D
var times: Array = []
var rec := false
const OUT := "D:/GAME/Ridgeline Command/RidgelineGodot/shots/"
const W := [[Defs.Role.SNIPER, 0], [Defs.Role.BREACHER, 0], [Defs.Role.FLAMER, 0], [Defs.Role.GRENADIER, 1], [Defs.Role.MORTAR, 1], [Defs.Role.RIFLEMAN, 0]]
var wi := 0
func _ready() -> void:
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
func shot(n: String) -> void: get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
func put(role: int, p: Vector3, act := false):
	var s = Soldier.spawn(0, role, Squad.new(0), World.ground(p.x, p.z) + Vector3(0, 0.2, 0), Game.I.units_root)
	Game.I.add_unit(s)
	return s
func ms(a: Array) -> String:
	a.sort()
	return "median %.1f ms, slow %.1f ms (%d frames)" % [a[a.size() / 2], a[int(a.size() * 0.95)], a.size()]
func _process(dt: float) -> void:
	if Game.I == null or HUD.I == null: return
	if rec: times.append(dt * 1000.0)
	if cam != null: cam.make_current()
	wait -= dt
	if wait > 0.0: return
	var g := Game.I
	var o := World.ground2(World.POINTS[1]) + Vector3(0, 0, -34)
	match step:
		0: HUD.I.start_battle_from_menu(-1, 1); g.ai = null; g.supply[0] = 3000; wait = 0.8
		1: shot("r0_units"); for r in range(6, 14): men.append(put(r, o + Vector3((r - 9.5) * 1.05, 0, 6))); wait = 0.9
		2:
			for m in men: m.yaw_deg = U.yaw_of(Vector3(0, 0, -1)); m.set_physics_process(false)
			cam = Camera3D.new(); cam.fov = 40.0; add_child(cam)
			cam.global_position = o + Vector3(0, 2.0, -4.0); cam.look_at(o + Vector3(0, 0.95, 6)); HUD.I.visible = false; wait = 0.4
		3:
			shot("r1_front")
			cam.global_position = o + Vector3(2, 2.3, 15.0); cam.look_at(o + Vector3(0, 0.95, 6)); wait = 0.3
		4:
			shot("r2_back"); cam.queue_free(); cam = null; HUD.I.visible = true
			for m in men: m.queue_free()
			men.clear(); wait = 0.2
		5:
			if me != null: Player.I.force_ads = false; Player.I.release(); me.queue_free()
			me = put(W[wi][0], o); wait = 0.2
		6: Player.I.possess(me); Player.I.yaw = U.yaw_of(Vector3(0, 0, 1)); Player.I.pitch = 4.0; wait = 0.4
		7:
			if W[wi][1] == 1:
				for i in me.weapons.size():
					if me.weapons[i] != null and me.weapons[i].w.cls == Defs.WClass.GL: me.switch_weapon(i)
			wait = 1.2
		8:
			shot("rw%d_hip" % wi); Player.I.force_ads = true; wait = 0.7
			if W[wi][0] == Defs.Role.FLAMER: Player.I.force_ads = false; me.set_meta("t", 1); wait = 0.5
		9:
			if W[wi][0] == Defs.Role.FLAMER:
				wait = 5.0
				for i in 14:
					CombatFlame.of(me).spray(me.eye_position(), Player.I.aim_dir, me.muzzle_position()); await get_tree().create_timer(0.05).timeout
				wait = 0.1
			shot("rw%d_ads" % wi); wi += 1
			if wi < W.size(): step = 4
			else: Player.I.force_ads = false; wait = 1.0
		10: rec = true; wait = 3.0
		11: print("[fps] hip   ", ms(times)); rec = false; times = []; Player.I.force_ads = true; wait = 1.0
		12: rec = true; wait = 3.0
		13: print("[fps] aim   ", ms(times)); times = []; Player.I._lens.visible = false; wait = 0.5
		14: times = []; wait = 3.0
		15: print("[fps] aim, lens off ", ms(times)); get_tree().quit()
	step += 1
