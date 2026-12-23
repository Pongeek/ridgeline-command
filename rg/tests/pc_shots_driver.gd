extends Node
var main: Node
var frame := 0
var cam: Camera3D
var t := 0.0
var step := 0
var wait := 0.0
var blue: Squad
var red: Squad
var out := "D:/GAME/Ridgeline Command/RidgelineGodot/shots/"

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	CoreSettings.quality = 1
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)

func shot(nm: String) -> void:
	var img := get_viewport().get_texture().get_image()
	img.save_png(out + "/" + nm + ".png")
	print("[shot] ", nm, "  fps=", Engine.get_frames_per_second())

func view(from: Vector3, at: Vector3, fov := 60.0) -> void:
	if cam == null:
		cam = Camera3D.new()
		get_tree().root.add_child(cam)
	cam.global_position = from
	cam.fov = fov
	cam.far = 1500.0
	cam.look_at(at)
	cam.current = true

func _process(dt: float) -> void:
	frame += 1
	if Game.I == null or frame < 30: return
	if wait > 0.0:
		wait -= dt
		return
	var g = Game.I
	var P = World.POINTS
	match step:
		0:
			HUD.I.start_battle_from_menu(-1, 1)
			wait = 1.0
		1:
			var town: Vector3 = World.ground2(P[1])
			view(town + Vector3(-70, 55, -90), town + Vector3(0, 5, 0), 55.0)
			wait = 2.0
		2:
			shot("01_town_overview")
			var town: Vector3 = World.ground2(P[1])
			view(town + Vector3(-12, 3.0, -28), town + Vector3(5, 6, 10), 70.0)
			wait = 1.5
		3:
			shot("02_town_street")
			var mb: Vector3 = World.ground2(P[0])
			view(mb + Vector3(40, 30, -60), mb, 60.0)
			wait = 1.5
		4:
			shot("03_village")
			var c := World.ground2(Vector2(60, -120))
			blue = g.spawn_squad(0, c)
			red = g.spawn_squad(1, World.ground2(Vector2(60, -85)))
			for s in blue.members: s.order_attack(red.members[0])
			for s in red.members: s.order_attack(blue.members[0])
			view(c + Vector3(-14, 6, 4), c + Vector3(0, 1.2, 18), 60.0)
			wait = 6.0
		5:
			shot("04_firefight")
			wait = 6.0
		6:
			var c := World.ground2(Vector2(60, -102))
			view(c + Vector3(-12, 7, -14), c, 60.0)
			shot("05_firefight_later")
			# blast in the middle of the red squad for gore
			var alive: Array = red.alive_members()
			if alive.size() > 0:
				var p: Vector3 = alive[0].global_position
				Explode.blast(p + Vector3(0.5, 0.3, 0.5), 6.0, 300.0, null, true)
				view(p + Vector3(-7, 4.0, -7), p, 60.0)
			wait = 0.12
		7:
			shot("06_explosion")
			wait = 3.0
		8:
			shot("07_gore_after")
			# blow up a house
			var b = null
			for bb in World.I.buildings:
				if is_instance_valid(bb) and bb.global_position.distance_to(World.ground2(P[1])) < 70.0:
					b = bb; break
			if b != null:
				var bp: Vector3 = b.global_position
				view(bp + Vector3(-26, 14, -26), bp + Vector3(0, 4, 0), 60.0)
				Explode.blast(bp + Vector3(0, 3, 0), 7.0, 600.0, null, false)
			wait = 0.15
		9:
			shot("08_house_blast")
			wait = 3.5
		10:
			shot("09_house_after")
			var tk = g.spawn_tank(0, World.ground2(Vector2(-40, -150)))
			var hl = g.spawn_heli(0, World.ground2(Vector2(-25, -150)) + Vector3(0, 12, 0))
			var c := World.ground2(Vector2(-33, -150))
			view(c + Vector3(-18, 7, -16), c + Vector3(0, 3, 0), 55.0)
			wait = 2.5
		11:
			shot("10_vehicles")
			var s = null
			if blue != null:
				var am: Array = blue.alive_members()
				if am.size() > 0: s = am[0]
			if s != null:
				cam.current = false
				Player.I.possess(s)
			wait = 1.5
		12:
			shot("11_fps")
			wait = 0.5
		13:
			get_tree().quit()
	step += 1
