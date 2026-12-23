class_name Main
extends Node3D
## OWNER: core agent. Builds everything at start: graphics (sky, sun, GI, fog, post), world, managers, UI.
## Order: U.init, environment+sun+camera, FX, Ballistics, Game, World.build(), capture points, structures,
## Commander, Player, HUD. Then shows the main menu (or starts Campaign.pending right away).

static var I: Main
var env: Environment
var world_env: WorldEnvironment
var sky_mat: ProceduralSkyMaterial
var sun: DirectionalLight3D
var fill: DirectionalLight3D
var cam: Camera3D
var cam_attr: CameraAttributesPractical
var game: Game
var world: World
var fps_label_t := 0.0

func _init() -> void:
	I = self

func _ready() -> void:
	CoreSettings.load_cfg()
	Campaign.load_save()
	CoreSettings.apply_volume()
	# who fights whom: the campaign enemy is always the Black Meridian, a skirmish enemy is your choice
	var pend: Dictionary = Campaign.pending
	var skirmish: bool = int(pend.get("mission", 0)) < 0
	Nations.apply(CoreSettings.nation, CoreSettings.foe if skirmish else "meridian", CoreSettings.gear, randi() % Nations.SETS.size() if skirmish else 0)
	U.init(self)
	U.refresh_space()
	_make_environment()
	_make_lights()
	_make_camera()
	apply_time_of_day()
	apply_graphics()

	var fx := FX.new(); fx.name = "FX"; add_child(fx)
	var bal := Ballistics.new(); bal.name = "Ballistics"; add_child(bal)
	game = Game.new(); game.name = "Game"; add_child(game)
	world = World.new(); world.name = "World"; add_child(world)
	world.build()
	var paths := Paths.new(); paths.name = "Paths"; add_child(paths)
	paths.build(world)
	add_child(CoreWeather.new())
	add_child(Voice.new())
	add_child(Life.new())
	_vox()
	U.refresh_space()
	game.build_map()          # capture points + base structures

	var cmd := Commander.new(); cmd.name = "Commander"; cmd.cam = cam; add_child(cmd)
	var pl := Player.new(); pl.name = "Player"; pl.cam = cam; add_child(pl)
	add_child(Story.new())
	var hud := HUD.new(); hud.name = "HUD"; add_child(hud)

	if not Campaign.pending.is_empty():
		var p: Dictionary = Campaign.pending
		Campaign.pending = {}
		game.call_deferred("start_battle", int(p.get("mission", -1)), int(p.get("diff", 1)))
	else:
		hud.call_deferred("show_menu")
		if not CoreIntro.played and DisplayServer.get_name() != "headless":
			var intro := CoreIntro.new()
			intro.finished.connect(hud.menu_enter)
			add_child(intro)

func _physics_process(_d: float) -> void:
	U.refresh_space()

# ---------------------------------------------------------------- environment
func _make_environment() -> void:
	env = Environment.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.use_debanding = true
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	# filmic tonemap, slightly punchy grade (Teardown-like warm contrast)
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.12

	# ambient occlusion: deep contact shadows between blocks
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 2.4
	env.ssao_power = 1.6
	env.ssao_detail = 0.6
	env.ssao_horizon = 0.06
	env.ssao_light_affect = 0.15
	env.ssao_ao_channel_affect = 0.0

	# bloom on muzzle flashes, fire and sun glints
	env.glow_enabled = true
	env.glow_normalized = false
	env.glow_intensity = 0.7
	env.glow_strength = 1.0
	env.glow_bloom = 0.06
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.glow_hdr_threshold = 1.1
	env.glow_hdr_scale = 2.0
	for i in 7:
		env.set_glow_level(i, 1.0 if i in [2, 3, 4, 5] else 0.0)

	# distance haze (aerial perspective) + volumetric fog with sun scattering
	env.fog_enabled = true
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.35
	env.fog_density = 0.0016
	env.fog_aerial_perspective = 0.35
	env.fog_sky_affect = 0.25
	env.fog_height = 6.0
	env.fog_height_density = 0.003
	env.volumetric_fog_density = 0.008
	env.volumetric_fog_albedo = Color(0.92, 0.9, 0.86)
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_length = 220.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_gi_inject = 0.6
	env.volumetric_fog_ambient_inject = 0.35
	env.volumetric_fog_sky_affect = 0.4

	# global illumination: bounced light inside buildings
	env.sdfgi_use_occlusion = true
	env.sdfgi_read_sky_light = true
	env.sdfgi_cascades = 5
	env.sdfgi_min_cell_size = 0.25
	env.sdfgi_bounce_feedback = 0.45
	env.sdfgi_energy = 1.0
	env.sdfgi_normal_bias = 1.1
	env.sdfgi_probe_bias = 1.1

	env.ssil_radius = 6.0
	env.ssil_intensity = 0.9
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0

	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

func _make_lights() -> void:
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 300.0
	sun.directional_shadow_split_1 = 0.05
	sun.directional_shadow_split_2 = 0.16
	sun.directional_shadow_split_3 = 0.42
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.85
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 1.2
	sun.light_angular_distance = 0.6
	sun.light_volumetric_fog_energy = 1.4
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	add_child(sun)
	# soft cool fill from the opposite side (no shadow) so shade is never pitch black
	fill = DirectionalLight3D.new()
	fill.name = "SkyFill"
	fill.shadow_enabled = false
	fill.light_energy = 0.12
	fill.light_specular = 0.0
	fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(fill)

func _make_camera() -> void:
	cam = Camera3D.new()
	cam.name = "MainCamera"
	cam.near = 0.05
	cam.far = 2500.0
	cam.fov = 60.0
	cam_attr = CameraAttributesPractical.new()
	cam_attr.dof_blur_far_enabled = false
	cam_attr.dof_blur_near_enabled = false
	cam_attr.auto_exposure_enabled = false
	cam.attributes = cam_attr
	add_child(cam)
	cam.position = Vector3(0, 140, -300)
	cam.look_at(Vector3.ZERO)
	cam.current = true

## Sun angle, colors and fog for the chosen time of day (CoreSettings.time_of_day).
func apply_time_of_day() -> void:
	var tod := CoreSettings.tod()
	var elev := 14.0; var azim := 215.0
	var sun_col := Color(1.0, 0.8, 0.58); var sun_e := 1.7
	var top := Color(0.34, 0.45, 0.62); var hor := Color(0.92, 0.74, 0.56)
	var gnd_h := Color(0.55, 0.47, 0.38); var gnd_b := Color(0.18, 0.16, 0.14)
	var fog_c := Color(0.85, 0.7, 0.55); var fog_d := 0.0006; var vfog := 0.0022
	var vfog_alb := Color(0.95, 0.86, 0.74)
	var amb := 0.85; var exposure := 1.0; var fill_e := 0.12
	match tod:
		0: # noon
			elev = 58.0; azim = 160.0
			sun_col = Color(1.0, 0.97, 0.92); sun_e = 2.2
			top = Color(0.2, 0.42, 0.82); hor = Color(0.66, 0.76, 0.88)
			gnd_h = Color(0.52, 0.5, 0.45)
			fog_c = Color(0.7, 0.78, 0.88); fog_d = 0.0004; vfog = 0.0012
			vfog_alb = Color(0.9, 0.92, 0.95)
			amb = 0.9; exposure = 0.95; fill_e = 0.15
		2: # dusk
			elev = 3.5; azim = 250.0
			sun_col = Color(1.0, 0.5, 0.28); sun_e = 1.25
			top = Color(0.12, 0.16, 0.34); hor = Color(0.96, 0.46, 0.26)
			gnd_h = Color(0.4, 0.28, 0.22); gnd_b = Color(0.08, 0.07, 0.07)
			fog_c = Color(0.75, 0.42, 0.3); fog_d = 0.001; vfog = 0.005
			vfog_alb = Color(0.95, 0.7, 0.55)
			amb = 0.7; exposure = 1.25; fill_e = 0.2
		3: # storm
			elev = 38.0; azim = 200.0
			sun_col = Color(0.72, 0.8, 0.92); sun_e = 0.42
			top = Color(0.13, 0.16, 0.2); hor = Color(0.3, 0.35, 0.4)
			gnd_h = Color(0.24, 0.26, 0.27); gnd_b = Color(0.08, 0.09, 0.1)
			fog_c = Color(0.3, 0.35, 0.4); fog_d = 0.0026; vfog = 0.006
			vfog_alb = Color(0.75, 0.82, 0.9)
			amb = 0.95; exposure = 1.45; fill_e = 0.1
		4: # night
			elev = 32.0; azim = 140.0
			sun_col = Color(0.5, 0.64, 1.0); sun_e = 0.34
			top = Color(0.012, 0.022, 0.055); hor = Color(0.05, 0.08, 0.15)
			gnd_h = Color(0.04, 0.05, 0.08); gnd_b = Color(0.01, 0.012, 0.02)
			fog_c = Color(0.05, 0.08, 0.15); fog_d = 0.0012; vfog = 0.004
			vfog_alb = Color(0.6, 0.7, 0.95)
			amb = 0.95; exposure = 1.9; fill_e = 0.09
	var wx := CoreSettings.sky()
	if wx > 0 and tod != 3:
		# clouds: weaker, whiter sun and a grey sky as bright as the hour allows
		var k: float = [0.0, 0.72, 0.85, 0.75, 0.92, 0.45, 0.94][wx]
		var lum := hor.get_luminance()
		var grey := Color(0.86, 0.95, 1.05) * lum * (0.95 if wx == 3 else (0.55 if wx >= 2 else 0.7))
		if wx >= 5: grey = Color(1.0, 0.77, 0.50) * lum * (1.1 if wx == 5 else 0.85)      # dust in the air
		hor = hor.lerp(Color(grey.r, grey.g, grey.b), k)
		top = top.lerp(Color(grey.r * 0.62, grey.g * 0.64, grey.b * 0.68), k if wx != 5 else 0.12)
		gnd_h = gnd_h.lerp(Color(grey.r, grey.g, grey.b) * 0.7, k)
		fog_c = fog_c.lerp(Color(grey.r, grey.g, grey.b), k)
		sun_col = sun_col.lerp(Color(0.85, 0.9, 1.0) if wx < 5 else Color(1.0, 0.84, 0.62), k * 0.95)
		vfog_alb = vfog_alb.lerp(Color(0.8, 0.86, 0.94) if wx < 5 else Color(0.95, 0.76, 0.52), k)
		sun_e *= (1.0 - k * 0.72) if wx != 5 else 1.1
		exposure *= [1.0, 1.15, 1.3, 1.0, 1.35, 0.95, 1.15][wx]
	fog_d = maxf(fog_d, [0.0, 0.0016, 0.0026, 0.0034, 0.0048, 0.0009, 0.011][wx])
	vfog = maxf(vfog, [0.0, 0.004, 0.006, 0.005, 0.009, 0.002, 0.014][wx])
	env.adjustment_saturation = [1.12, 1.0, 0.95, 1.0, 0.88, 1.1, 0.95][wx] if tod != 3 else 0.95
	if CoreWeather.I != null: CoreWeather.I.apply(tod)
	if Life.I != null and Life.I.mm != null: Life.I.apply()
	# rooms never go pitch black: blocks under a roof glow a little in the colour of the sky
	var room: Color = hor.lerp(top, 0.4) * float([0.16, 0.15, 0.13, 0.12, 0.45][tod])
	RenderingServer.global_shader_parameter_set("rg_room", Vector3(room.r, room.g, room.b))
	sun.rotation_degrees = Vector3(-elev, azim, 0.0)
	sun.light_color = sun_col
	sun.light_energy = sun_e
	fill.rotation_degrees = Vector3(-35.0, azim + 180.0, 0.0)
	fill.light_color = Color(0.6, 0.7, 0.95) if tod == 4 else Color(0.82, 0.82, 0.86)
	fill.light_energy = fill_e
	sky_mat.sky_top_color = top
	sky_mat.sky_horizon_color = hor
	sky_mat.sky_curve = 0.12
	sky_mat.sky_energy_multiplier = 1.0
	sky_mat.ground_horizon_color = gnd_h
	sky_mat.ground_bottom_color = gnd_b
	sky_mat.ground_curve = 0.05
	sky_mat.sun_angle_max = 30.0
	sky_mat.sun_curve = 0.12
	env.fog_light_color = fog_c
	_fog_d = fog_d
	_vfog_d = vfog
	env.volumetric_fog_albedo = vfog_alb
	env.ambient_light_sky_contribution = amb
	env.tonemap_exposure = exposure

## Low / High / Ultra (CoreSettings.quality). Low keeps 144+ fps easily; Ultra is for screenshots.
func apply_graphics() -> void:
	var q := CoreSettings.quality
	var vp := get_viewport()
	env.sdfgi_enabled = q >= 1 and CoreSettings.gi == 1
	_vox()
	env.volumetric_fog_enabled = q >= 1
	env.ssil_enabled = q >= 2
	env.ssr_enabled = q >= 1 and CoreSettings.reflections
	env.ssao_enabled = true
	env.glow_enabled = true
	sun.directional_shadow_max_distance = [180.0, 300.0, 380.0][q]
	sun.shadow_blur = [0.8, 1.2, 1.4][q]
	RenderingServer.directional_shadow_atlas_set_size([4096, 8192, 16384][q], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_HIGH, RenderingServer.SHADOW_QUALITY_SOFT_ULTRA][q])
	RenderingServer.environment_set_ssao_quality([RenderingServer.ENV_SSAO_QUALITY_LOW,
		RenderingServer.ENV_SSAO_QUALITY_HIGH, RenderingServer.ENV_SSAO_QUALITY_ULTRA][q], q == 0, 0.5, 2, 50.0, 300.0)
	RenderingServer.environment_set_volumetric_fog_volume_size([64, 96, 160][q], [64, 96, 128][q])
	RenderingServer.environment_set_sdfgi_ray_count([RenderingServer.ENV_SDFGI_RAY_COUNT_8,
		RenderingServer.ENV_SDFGI_RAY_COUNT_32, RenderingServer.ENV_SDFGI_RAY_COUNT_64][q])
	if vp != null:
		vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][q]
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if q == 0 else Viewport.SCREEN_SPACE_AA_DISABLED
		vp.use_taa = false
		vp.use_occlusion_culling = not OS.has_environment("NOCULL")
		vp.mesh_lod_threshold = [2.0, 1.0, 0.5][q]

func set_dof(on: bool, far_dist := 80.0) -> void:
	cam_attr.dof_blur_far_enabled = on
	cam_attr.dof_blur_far_distance = far_dist
	cam_attr.dof_blur_far_transition = far_dist * 0.8
	cam_attr.dof_blur_amount = 0.06

var _fog_d := 0.001
var _vfog_d := 0.002
var vox: VoxGI
## Voxel light is baked the first time it is chosen (about a second), then only shown or hidden.
func _vox() -> void:
	var on := CoreSettings.gi == 2 and CoreSettings.quality >= 1 and DisplayServer.get_name() != "headless"
	if on and vox == null and World.I != null and not World.I.buildings.is_empty():
		vox = VoxGI.new()
		add_child(vox)
		vox.build()
	if vox != null: vox.visible = on

func _process(_dt: float) -> void:
	# subtle camera haze: tighter fog when the camera is high (command view) so the map reads clearly
	if cam != null and env != null:
		var h := cam.global_position.y
		env.fog_density = _fog_d * lerpf(1.0, 0.22, clampf((h - 20.0) / 50.0, 0.0, 1.0)) if _fog_d > 0.002 else _fog_d
		env.volumetric_fog_density = _vfog_d * lerpf(1.0, 0.15, clampf((h - 20.0) / 50.0, 0.0, 1.0))
		env.fog_height = 6.0 + clampf(h * 0.02, 0.0, 6.0)
