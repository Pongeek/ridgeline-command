class_name CoreWeather
extends Node3D
## Rain, thunderstorm, snow and hurricane around the camera (nothing falls through roofs), lightning with shadows, and night flares.
## Shaders read the global parameters rg_snow, rg_wet and rg_wind. Gameplay reads sight, footing and wind.

static var I: CoreWeather
static var night := false
static var sight := 1.0          # how far everyone sees
static var footing := 1.0        # snow and mud slow people down
static var wind := Vector2.ZERO  # 0..1.6
var kind := 0
var storm := false
var snow_p: GPUParticles3D
var leaves: GPUParticles3D
var grit: GPUParticles3D
var roof: GPUParticlesCollisionHeightField3D
var wind_snd: AudioStreamPlayer
var _lie := 0.0                  # snow lying on the ground 0..1
var _t := 0.0
var _inside := 0.0
var _probe := 0.0
var _rip := 6.0
var _ripped := 0
var rain: GPUParticles3D
var bolt: DirectionalLight3D
var rain_snd: AudioStreamPlayer
var _next := 4.0
var _flash := 0.0
var _flicker := 0.0
var _flare_t := 3.0
var _flares: Array = []

func _init() -> void: I = self

func _ready() -> void:
	bolt = DirectionalLight3D.new()
	bolt.light_color = Color(0.75, 0.84, 1.0)
	bolt.light_energy = 0.0
	bolt.shadow_enabled = true
	bolt.directional_shadow_max_distance = 200.0
	bolt.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	bolt.visible = false
	add_child(bolt)
	rain = GPUParticles3D.new()
	rain.amount = 5000
	rain.lifetime = 0.75
	rain.local_coords = false
	rain.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 80, 80))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(22, 5, 22)
	pm.direction = Vector3(0.14, -1, 0.05)
	pm.spread = 1.5
	pm.initial_velocity_min = 26.0
	pm.initial_velocity_max = 32.0
	pm.gravity = Vector3.ZERO
	pm.particle_flag_align_y = true
	rain.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.012, 0.55)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.72, 0.8, 0.9, 0.3)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 0.8
	m.distance_fade_max_distance = 3.5
	q.material = m
	rain.draw_pass_1 = q
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rain.emitting = false
	rain.visible = false
	pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	add_child(rain)
	snow_p = _flakes(9000, 7.0, 0.05, Color(0.95, 0.97, 1.0, 0.9), 2.6)
	leaves = _flakes(260, 3.0, 0.16, Color(0.3, 0.33, 0.14, 1.0), 16.0)
	grit = _flakes(7000, 3.0, 0.045, Color(0.80, 0.62, 0.40, 1.0), 13.0)
	roof = GPUParticlesCollisionHeightField3D.new()
	roof.size = Vector3(56, 60, 56)
	roof.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_512
	roof.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
	roof.visible = false
	add_child(roof)
	if DisplayServer.get_name() != "headless":
		rain_snd = AudioStreamPlayer.new()
		rain_snd.stream = _rain_wav()
		rain_snd.volume_db = -19.0
		add_child(rain_snd)
		wind_snd = AudioStreamPlayer.new()
		wind_snd.stream = _wind_wav()
		add_child(wind_snd)
	apply(CoreSettings.tod())

static func _rain_wav() -> AudioStreamWAV:
	var n := 44100
	var d := PackedByteArray()
	d.resize(n * 2)
	var lp := 0.0
	var hp := 0.0
	var first := PackedFloat32Array()
	for i in n:
		var x := randf_range(-1.0, 1.0)
		lp += (x - lp) * 0.45
		hp += (lp - hp) * 0.02
		var v := (lp - hp) * 0.7
		if i < 2000: first.append(v)
		elif i >= n - 2000: v = lerpf(v, first[i - n + 2000], (i - n + 2000) / 2000.0)      # seamless loop
		d.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	w.data = d
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	return w

func _flakes(n: int, life: float, size: float, c: Color, v: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = n
	p.lifetime = life
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-50, -50, -50), Vector3(100, 100, 100))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(26, 9, 26)
	pm.direction = Vector3.DOWN
	pm.spread = 12.0
	pm.initial_velocity_min = v * 0.7
	pm.initial_velocity_max = v * 1.2
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.8
	pm.turbulence_noise_scale = 3.0
	pm.turbulence_influence_min = 0.03
	pm.turbulence_influence_max = 0.09
	pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = Color(c.r, c.g, c.b) * 0.12
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	q.material = m
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emitting = false
	p.visible = false
	add_child(p)
	return p

static func _wind_wav() -> AudioStreamWAV:
	var n := 66150
	var d := PackedByteArray()
	d.resize(n * 2)
	var a := 0.0
	var b := 0.0
	var first := PackedFloat32Array()
	for i in n:
		var cut := 0.03 + 0.018 * sin(TAU * i / n) + 0.012 * sin(TAU * 3.0 * i / n + 1.0)
		a += (randf_range(-1.0, 1.0) - a) * cut
		b += (a - b) * cut * 1.6
		var v := b * 9.0
		if i < 4000: first.append(v)
		elif i >= n - 4000: v = lerpf(v, first[i - n + 4000], (i - n + 4000) / 4000.0)
		d.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	w.data = d
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	return w

func apply(tod: int) -> void:
	kind = CoreSettings.sky()
	storm = kind == 2 or kind == 4
	night = tod == 4
	sight = [1.0, 0.9, 0.82, 0.78, 0.62, 1.0, 0.5][kind]
	footing = [1.0, 1.0, 0.97, 0.9, 0.93, 0.95, 0.9][kind]
	var wet := kind in [1, 2, 4]
	rain.visible = wet
	rain.emitting = wet
	rain.amount_ratio = 0.5 if kind == 1 else 1.0
	snow_p.visible = kind == 3
	snow_p.emitting = kind == 3
	grit.visible = kind >= 5
	grit.emitting = kind >= 5
	grit.amount_ratio = 0.06 if kind == 5 else 1.0
	leaves.visible = kind == 4
	leaves.emitting = kind == 4
	roof.visible = kind > 0
	_lie = 0.6 if kind == 3 else 0.0
	RenderingServer.global_shader_parameter_set("rg_snow", _lie)
	RenderingServer.global_shader_parameter_set("rg_wet", [0.0, 0.75, 1.0, 0.0, 1.0, 0.0, 0.0][kind])
	RenderingServer.global_shader_parameter_set("rg_sand", 1.0 if kind >= 5 else 0.0)
	_blow(0.0)
	if wind_snd != null:
		if kind >= 2: wind_snd.play()
		else: wind_snd.stop()
	bolt.visible = false
	_flash = 0.0
	if rain_snd != null:
		if wet: rain_snd.play()
		else: rain_snd.stop()
	for f in _flares:
		if is_instance_valid(f.l): f.l.queue_free()
	_flares.clear()

func lightning() -> void:
	_flash = 1.0
	_flicker = randf_range(0.0, 10.0)
	bolt.rotation_degrees = Vector3(randf_range(-65, -28), randf() * 360.0, 0)
	bolt.visible = true
	if FX.I != null: FX.I.sound2d_key("thunder", randf_range(0.5, 0.95), randf_range(0.8, 1.1)) if randf() < 0.3 else _late_thunder(randf_range(0.8, 3.0))

func _late_thunder(t: float) -> void:
	get_tree().create_timer(t).timeout.connect(func():
		if FX.I != null: FX.I.sound2d_key("thunder", 0.45, randf_range(0.65, 0.9)))

func flare(p: Vector3) -> void:
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.86, 0.62)
	l.omni_range = 105.0
	l.omni_attenuation = 0.7
	l.shadow_enabled = true
	add_child(l)
	l.global_position = p + Vector3(0, 62, 0)
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.35; s.height = 0.7
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(6.0, 5.0, 3.4)
	s.material = m
	mi.mesh = s
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.add_child(mi)
	_flares.append({l = l, t = 26.0})

## Gusts: the wind swings and swells, everything that falls slants with it.
func _blow(dt: float) -> void:
	_t += dt
	var base: float = [0.12, 0.3, 0.6, 0.3, 1.25, 0.25, 1.0][kind]
	var gust := base * (1.0 + 0.35 * sin(_t * 0.7) + 0.2 * sin(_t * 1.9 + 1.0))
	wind = Vector2.from_angle(0.6 + 0.25 * sin(_t * 0.13)) * gust
	RenderingServer.global_shader_parameter_set("rg_wind", wind)
	if rain == null or kind == 0: return
	(rain.process_material as ParticleProcessMaterial).direction = Vector3(wind.x * 0.75, -1.0, wind.y * 0.75)
	(snow_p.process_material as ParticleProcessMaterial).direction = Vector3(wind.x * 2.4, -1.0, wind.y * 2.4)
	(grit.process_material as ParticleProcessMaterial).direction = Vector3(wind.x, -0.06, wind.y)
	(leaves.process_material as ParticleProcessMaterial).direction = Vector3(wind.x, -0.12, wind.y)

## A hurricane pulls trees out and tears blocks off roofs.
func _tear() -> void:
	if World.I == null or _ripped > 45: return
	_ripped += 1
	var from := Vector3(wind.x, 0, wind.y).normalized()
	if randf() < 0.6:
		var trees: Array = World.I.trees
		if trees.is_empty(): return
		var tr = trees[randi() % trees.size()]
		if is_instance_valid(tr) and tr.has_method("knock"): tr.knock(tr.global_position - from * 3.0, 9.0)
	else:
		var b = World.I.buildings[randi() % World.I.buildings.size()]
		if is_instance_valid(b) and not b.is_bridge and b.alive_cells > 40:
			b.blast(b.center_w + Vector3(randf_range(-0.4, 0.4) * b.nx * 0.5, b.ny * 0.25, randf_range(-0.4, 0.4) * b.nz * 0.5), 1.4, 140.0)

func _process(dt: float) -> void:
	_blow(dt)
	if kind > 0:
		var eye := get_viewport().get_camera_3d()
		if eye != null:
			var c := eye.global_position
			var gy := World.height(c.x, c.z)
			var low := c.y - gy < 30.0
			var mid := c if low else c - eye.global_basis.z * 12.0
			var up := Vector3(-wind.x * 7.0, 9.0, -wind.y * 7.0)
			rain.global_position = mid + up + Vector3(0, 2, 0)
			snow_p.global_position = mid + Vector3(-wind.x * 5.0, 7.0, -wind.y * 5.0)
			grit.global_position = mid + Vector3(-wind.x * 16.0, 1.0, -wind.y * 16.0)
			leaves.global_position = mid + Vector3(-wind.x * 12.0, 3.0, -wind.y * 12.0)
			var want := Vector3(c.x, gy + 24.0, c.z)
			if roof.global_position.distance_squared_to(want) > 49.0 or _probe <= 0.0: roof.global_position = want
			_probe -= dt
			if _probe <= 0.0:
				_probe = 0.4
				_inside = 1.0 if low and not U.ray(c, c + Vector3(0, 14, 0), U.L_WORLD).is_empty() else 0.0
		if rain_snd != null:
			rain_snd.volume_db = move_toward(rain_snd.volume_db, [-60.0, -24.0, -19.0, -60.0, -16.0, -60.0, -60.0][kind] - 8.0 * _inside, dt * 25.0)
			wind_snd.volume_db = move_toward(wind_snd.volume_db, linear_to_db(clampf(wind.length() * 0.45, 0.02, 0.9)) - 7.0 - 9.0 * _inside, dt * 25.0)
	if kind == 3 and _lie < 1.0 and Game.I != null and Game.I.started:
		_lie = minf(1.0, _lie + dt / 300.0)       # it keeps settling during the battle
		RenderingServer.global_shader_parameter_set("rg_snow", _lie)
	if kind == 4 and Game.I != null and Game.I.started and not Game.I.over:
		_rip -= dt
		if _rip <= 0.0:
			_rip = randf_range(4.0, 11.0)
			_tear()
	if storm:
		_next -= dt
		if _next <= 0.0:
			_next = randf_range(5.0, 15.0)
			lightning()
		if _flash > 0.0:
			_flash -= dt * 2.6
			_flicker += dt * 55.0
			bolt.light_energy = maxf(_flash, 0.0) * 3.2 * (0.55 + 0.45 * sin(_flicker))
			if _flash <= 0.0: bolt.visible = false
	if night and Game.I != null and Game.I.started:
		_flare_t -= dt
		if _flare_t <= 0.0:
			_flare_t = randf_range(15.0, 24.0)
			var best: Vector3 = World.ground2(World.POINTS[randi() % World.POINTS.size()])
			for u in Game.I.units:
				if is_instance_valid(u) and u.alive and u.kind == Unit.Kind.SOLDIER and u.suppression > 0.5 and randf() < 0.3: best = u.global_position; break
			flare(best + Vector3(randf_range(-14, 14), 0, randf_range(-14, 14)))
	for i in range(_flares.size() - 1, -1, -1):
		var f: Dictionary = _flares[i]
		f.t -= dt
		f.l.global_position += Vector3(0.8, -2.0, 0.3) * dt
		f.l.light_energy = randf_range(4.6, 5.4) * clampf(f.t / 3.0, 0.0, 1.0) * clampf((26.0 - f.t) / 0.6, 0.0, 1.0)
		if f.t <= 0.0:
			f.l.queue_free()
			_flares.remove_at(i)
