extends Node
## Pictures of the jeep and APC: outside, with a squad, ridden, firing and wrecked.
var main: Node
var step := 0
var wait := 1.0
var cam: Camera3D
var jeep
var apc
var o: Vector3
const OUT := "D:/GAME/Ridgeline Command/RidgelineGodot/shots/"
func _ready() -> void:
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
func shot(n: String) -> void: get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
func view(p: Vector3, to: Vector3) -> void: cam.global_position = p; cam.look_at(to)
func _process(dt: float) -> void:
	if Game.I == null or HUD.I == null: return
	if cam != null: cam.make_current()
	wait -= dt
	if wait > 0.0: return
	var g := Game.I
	match step:
		0: HUD.I.start_battle_from_menu(-1, 1); g.ai = null; g.supply = [5000, 0]; wait = 0.8
		1:
			o = Game.ground_at(g.rally_point(0).x + 30.0, g.rally_point(0).z) + g.base_forward(0) * 45.0
			jeep = g.spawn_tank(0, o, Defs.Buy.JEEP); apc = g.spawn_tank(0, o + Vector3(7, 0, 0), Defs.Buy.APC)
			var sq = g.spawn_squad(0, o + Vector3(0, 0, -6), 0)
			for i in 3: jeep.board(sq.members[i])
			cam = Camera3D.new(); cam.fov = 45.0; add_child(cam); HUD.I.visible = false; wait = 1.0
		2: o = jeep.global_position; view(o + jeep.global_basis * Vector3(-4.5, 2.6, 6.0), o + Vector3(0, 1, 0)); wait = 0.4
		3: shot("v1_jeep"); view(o + jeep.global_basis * Vector3(4.5, 3.2, -5.5), o + Vector3(0, 1, 0)); wait = 0.4
		4: shot("v2_jeep_back"); o = apc.global_position; view(o + apc.global_basis * Vector3(5.5, 3.2, 7.5), o + Vector3(0, 1.2, 0)); wait = 0.4
		5: shot("v3_apc"); view(o + apc.global_basis * Vector3(5.0, 3.6, -8.0), o + Vector3(0, 1.2, 0)); wait = 0.4
		6: shot("v4_apc_back"); cam.queue_free(); cam = null; HUD.I.visible = true; Player.I.possess(jeep); wait = 0.7
		7: for i in 3: jeep._coax_held = true; jeep._weapons(0.13)
		8: shot("v5_ride_jeep"); Player.I.view_mode = "sight"; wait = 0.7
		9: shot("v6_jeep_sight"); Player.I.release() if Player.I.has_method("release") else null; Player.I.possess(apc); wait = 0.7
		10: shot("v7_ride_apc"); Player.I.view_mode = "sight"; wait = 0.7
		11: shot("v8_apc_sight"); jeep._destroy(true); apc._destroy(true); wait = 1.2
		12: shot("v9_wreck")
		13: print("[light] DONE"); get_tree().quit()
	step += 1
