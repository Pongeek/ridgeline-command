extends Node3D
## World agent visual check: builds the world with a simple golden-hour environment and saves screenshots.
## Run: xvfb-run -s "-screen 0 1280x720x24" $G --path . --rendering-driver vulkan res://tests/world_shots.tscn

var cams := [
	[Vector3(4, 7.5, -2), Vector3(16, 9, 9)],           # town square, NE block after a blast
	[Vector3(13.0, 6.9, 12.0), Vector3(9, 6.0, 19.5)],   # inside the NE block: stair flight
	[Vector3(14, 6.5, -75), Vector3(0, 4, -45)],         # stone bridge from the south bank, low
	[Vector3(275, 20, -160), Vector3(232, 6, -60)],      # Orchard Hill, wheat field and orchard
]
var cam: Camera3D
var i := 0
var wait := 0
var phase := 0

func _ready() -> void:
	U.init(self)
	var fx := FX.new(); add_child(fx)
	var game := Game.new(); add_child(game)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var ps := ProceduralSkyMaterial.new()
	ps.sky_top_color = Color(0.35, 0.5, 0.75); ps.sky_horizon_color = Color(0.85, 0.75, 0.6)
	ps.ground_horizon_color = Color(0.6, 0.55, 0.5)
	sky.sky_material = ps
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.ssao_enabled = true
	e.fog_enabled = true
	e.fog_density = 0.0006
	e.fog_light_color = Color(0.8, 0.75, 0.68)
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-32, -140, 0)
	sun.light_color = Color(1.0, 0.86, 0.68)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 300.0
	add_child(sun)
	var w := World.new(); add_child(w)
	w.build()
	cam = Camera3D.new()
	cam.far = 1500.0
	add_child(cam)
	_place()

func _place() -> void:
	cam.position = cams[i][0]
	cam.look_at(cams[i][1])
	wait = 0

func _process(_d: float) -> void:
	wait += 1
	if wait == 5 and phase == 0 and i == 0:
		# blow a hole in a building before the street shot
		Explode.blast(Vector3(19.5, 9.5, 8.0), 9.0, 420.0)
	if wait < (90 if i == 0 else 30): return
	var img := get_viewport().get_texture().get_image()
	img.save_png("/tmp/world_shots/shot_%d.png" % i)
	print("saved ", i)
	i += 1
	if i >= cams.size():
		get_tree().quit()
		return
	_place()

func _physics_process(_d: float) -> void:
	U.refresh_space()
