extends Node
## First-person screenshots on a real GPU: hip, red-dot aim, scope, kill feedback.
var main: Node
var step := 0
var wait := 1.0
var f := 0
var reds: Array = []
var me = null
const OUT := "D:/GAME/Ridgeline Command/RidgelineGodot/shots/"
func _ready() -> void:
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
func shot(n: String) -> void:
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
	print("[shot] ", n, " fps=", Engine.get_frames_per_second())
func aim_at(p: Vector3) -> void:
	var d: Vector3 = (p - me.eye_position()).normalized()
	Player.I.yaw = U.yaw_of(d)
	Player.I.pitch = rad_to_deg(asin(d.y))
func put(role: int, team: int, p: Vector3):
	var s = Soldier.spawn(team, role, Squad.new(team), World.ground(p.x, p.z) + Vector3(0, 0.2, 0), Game.I.units_root)
	Game.I.add_unit(s)
	return s
func _process(dt: float) -> void:
	f += 1
	if Game.I == null or f < 30: return
	wait -= dt
	if wait > 0.0: return
	match step:
		0:
			HUD.I.start_battle_from_menu(-1, 1); wait = 1.0
		1:
			var p := World.ground2(World.POINTS[1]) + Vector3(0, 0, -34)
			me = put(Defs.Role.RIFLEMAN, 0, p)
			for i in 4:
				var e = put(i, 1, p + Vector3(-3 + i * 2.2, 0, 13 + i * 2))
				e.set_physics_process(false); e.set_process(false)
				reds.append(e)
			Player.I.possess(me); wait = 0.8
		2:
			aim_at(reds[0].global_position + Vector3(0, 1.3, 0)); wait = 0.2
		3: shot("f1_hip"); Player.I.force_ads = true; wait = 0.7
		4:
			shot("f2_ads")
			var h := HitInfo.make(reds[0].global_position + Vector3(0, 1.62, 0), Player.I.aim_dir, 200.0, me)
			h.part = HitInfo.Part.HEAD; h.pen = 60.0
			reds[0].take_hit(h)
			Player.I.on_shot(Defs.CARBINE)
			Player.I.on_hit_confirmed(reds[0], not reds[0].alive, true); wait = 0.07
		5: shot("f3_kill"); Player.I.force_ads = false; Player.I.release(); wait = 0.3
		6:
			me = put(Defs.Role.MARKSMAN, 0, World.ground2(World.POINTS[1]) + Vector3(6, 0, -38)); wait = 0.3
		7: Player.I.possess(me); Player.I.force_ads = true; aim_at(reds[2].global_position + Vector3(0, 1.4, 0)); wait = 0.9
		8: shot("f4_scope"); get_tree().quit()
	step += 1
