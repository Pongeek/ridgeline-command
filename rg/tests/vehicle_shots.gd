extends Node3D
## Vehicle agent visual check: tank, heli, a wreck, on a plain ground with golden-hour light; saves PNGs.
## Run: xvfb-run -s "-screen 0 1280x720x24" $G --path . --rendering-driver vulkan res://tests/vehicle_shots.tscn

var cam: Camera3D
var shots := []
var idx := 0
var wait := 0
var tank: Tank
var tank2: Tank
var heli: Heli
var heli2: Heli

func _ready() -> void:
	U.init(self)
	add_child(FX.new())
	add_child(Ballistics.new())
	add_child(Game.new())
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var ps := ProceduralSkyMaterial.new()
	ps.sky_top_color = Color(0.35, 0.5, 0.75); ps.sky_horizon_color = Color(0.85, 0.75, 0.6)
	sky.sky_material = ps
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.ssao_enabled = true
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -140, 0)
	sun.light_energy = 1.3
	sun.light_color = Color(1.0, 0.9, 0.75)
	sun.shadow_enabled = true
	add_child(sun)
	var g := StaticBody3D.new(); g.collision_layer = U.L_WORLD; add_child(g)
	var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(400, 2, 400); cs.shape = bs; cs.position.y = -1; g.add_child(cs)
	var gm := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(400, 400); gm.mesh = pm
	gm.material_override = U.mat(Color(0.36, 0.38, 0.26), 0.95); add_child(gm)
	cam = Camera3D.new(); cam.fov = 50; add_child(cam)
	tank = _tank(0, Vector3(0, 0, 0), 30.0)
	tank2 = _tank(1, Vector3(14, 0, 6), -60.0)
	heli = _heli(0, Vector3(-16, 0, 4), 120.0)
	heli2 = _heli(1, Vector3(-6, 14, 26), 200.0)
	shots = [
		["tank_front34", Vector3(7, 3.2, 9), Vector3(0, 1.4, 0)],
		["tank_rear34", Vector3(-8, 2.5, -7), Vector3(0, 1.2, 0)],
		["tank_side_low", Vector3(9, 1.0, -2), Vector3(0, 1.0, 0)],
		["heli_front", Vector3(-4.5, 3.5, -2.5), Vector3(-16, 2, 4)],
		["heli_side", Vector3(-24, 3.5, -10), Vector3(-17, 2, 3)],
		["heli_rear", Vector3(-34, 6, 16), Vector3(-16, 2, 4)],
		["heli_air", Vector3(4, 16, 36), Vector3(-6, 15, 26)],
		["group", Vector3(10, 14, 34), Vector3(-2, 2, 6)],
		["wreck", Vector3(24, 6, 16), Vector3(14, 1, 6)],
	]

func _tank(t: int, p: Vector3, yaw: float) -> Tank:
	var k := Tank.new(); k.team = t; k.position = p; k.rotation.y = deg_to_rad(yaw); add_child(k); k.setup(t)
	k.aim_turret(yaw + 20.0, 3.0)
	return k

func _heli(t: int, p: Vector3, yaw: float) -> Heli:
	var h := Heli.new(); h.team = t; h.position = p; h.rotation.y = deg_to_rad(yaw); add_child(h); h.setup(t)
	return h

func _physics_process(_dt: float) -> void:
	U.refresh_space()
	if heli2 != null and heli2.alive: heli2.order_stop()
	tank.possessed = true
	tank2.possessed = true

func _process(_dt: float) -> void:
	wait += 1
	if wait == 5:
		heli.on_possess()     # crew aboard: rotor spools up, stays on the ground (no input)
	if idx >= shots.size():
		get_tree().quit()
		return
	var s: Array = shots[idx]
	if s[0] == "wreck" and tank2.alive:
		var h := HitInfo.make(tank2.global_transform * Vector3(0, 1.2, -3.45), tank2.global_basis * Vector3(0, 0, 1), 300.0, null)
		h.vehicle_pen = 900.0
		tank2.take_hit(h); tank2.take_hit(h); tank2.take_hit(h)
		wait = 0
	cam.global_position = s[1]
	cam.look_at(s[2])
	if wait > 90 + idx * 0:
		var img := get_viewport().get_texture().get_image()
		img.save_png("res://tests/shots/vehicle_%s.png" % s[0])
		print("saved ", s[0])
		idx += 1
		wait = 50
