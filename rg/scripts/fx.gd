class_name FX
extends Node3D
## OWNER: combat agent. Particles, tracers, flashes, decals, camera shake and all sound.
## Everything pooled. Sounds are synthesized by SfxGen on a worker thread at start (silent for the first ~2-4 s).

static var I: FX

## Camera shake 0..~2. Add with add_shake(). Decays by itself; Player/Commander read it.
var shake := 0.0
## Listener-relative wind loop etc. are owned by others; FX only exposes loop().
var sfx_ready := false
var clips := {}                  # key -> Array[AudioStreamWAV]

const SOUND_SPEED := 343.0
const VM_LAYER := 1 << 19        # viewmodel visual layer (decals skip it)
const BODY_LAYER := 1 << 1       # soldiers should put their meshes here so world decals skip them

var _thread: Thread
var _mtx := Mutex.new()
var _pending_loops: Array = []   # [player, key]

# audio pools
var _p3: Array = []              # AudioStreamPlayer3D
var _p3_info: Array = []         # [start_msec, priority]
var _p2: Array = []
var _p2_i := 0
var _delayed: Array = []         # {t, key, pos, vol, pitch}
var _impacts_frame := 0
var _frame_id := -1

# particle pools: name -> {arr, i}
var _em := {}
var _tex := {}
var _mat := {}
var _shader_glow: Shader
var _shader_glow_bb: Shader

# lights / flashes / tracers
var _lights: Array = []          # {light, t, life, e0}
var _light_i := 0
var _flashes: Array = []         # {node, t, life}
var _flash_i := 0
var _tracers: Array = []         # MeshInstance3D pool
var _tracer_free: Array = []
var _fading_tracers: Array = []  # {m, t, life}
var _trails: Array = []
var _trail_free: Array = []
var _trail_dying: Array = []     # {e, t}

# decals
var _decals := {"bullet_hole": [], "blood": [], "scorch": []}
var _decal_i := {"bullet_hole": 0, "blood": 0, "scorch": 0}
const DECAL_BUDGET := {"bullet_hole": 320, "blood": 180, "scorch": 48}

# long effects
var _smokes: Array = []          # {e, t, stop}
var _fires: Array = []           # {root, flame, smoke, light, snd, t, stop, size}
var _flicker_t := 0.0
var _flame_quad: QuadMesh

func _init() -> void:
	I = self

func _ready() -> void:
	process_priority = 50
	_ensure_buses()
	_make_textures()
	_make_shaders()
	_make_audio_pools()
	_make_emitters()
	_make_light_pool()
	_make_flash_pool()
	_load_or_build_sfx()

func _exit_tree() -> void:
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()

# =====================================================================================
#  AUDIO
# =====================================================================================
func _ensure_buses() -> void:
	# World bus: outdoor reverb + slap-back delay; Near bus: drier, for the player's own weapon.
	if AudioServer.get_bus_index("World") == -1:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, "World")
		AudioServer.set_bus_send(i, "Master")
		var rv := AudioEffectReverb.new()
		rv.room_size = 0.75
		rv.damping = 0.55
		rv.spread = 1.0
		rv.hipass = 0.15
		rv.dry = 1.0
		rv.wet = 0.16
		rv.predelay_msec = 70.0
		rv.predelay_feedback = 0.25
		AudioServer.add_bus_effect(i, rv)
		var dl := AudioEffectDelay.new()
		dl.dry = 1.0
		dl.tap1_active = true
		dl.tap1_delay_ms = 190.0
		dl.tap1_level_db = -15.0
		dl.tap1_pan = -0.3
		dl.tap2_active = true
		dl.tap2_delay_ms = 410.0
		dl.tap2_level_db = -21.0
		dl.tap2_pan = 0.35
		dl.feedback_active = false
		AudioServer.add_bus_effect(i, dl)
	if AudioServer.get_bus_index("Near") == -1:
		AudioServer.add_bus()
		var j := AudioServer.bus_count - 1
		AudioServer.set_bus_name(j, "Near")
		AudioServer.set_bus_send(j, "Master")
		var rv2 := AudioEffectReverb.new()
		rv2.room_size = 0.6
		rv2.damping = 0.6
		rv2.dry = 1.0
		rv2.wet = 0.1
		rv2.predelay_msec = 50.0
		AudioServer.add_bus_effect(j, rv2)
		var cp := AudioEffectCompressor.new()
		cp.threshold = -10.0
		cp.ratio = 4.0
		cp.attack_us = 200.0
		cp.release_ms = 120.0
		AudioServer.add_bus_effect(j, cp)
	var m := AudioServer.get_bus_index("Master")
	var has_lim := false
	for k in AudioServer.get_bus_effect_count(m):
		if AudioServer.get_bus_effect(m, k) is AudioEffectHardLimiter: has_lim = true
	if not has_lim:
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = -0.5
		lim.pre_gain_db = 0.0
		AudioServer.add_bus_effect(m, lim)

func _make_audio_pools() -> void:
	for i in 72:
		var p := AudioStreamPlayer3D.new()
		p.bus = "World"
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.max_distance = 2200.0
		p.panning_strength = 1.0
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		p.attenuation_filter_db = -18.0
		p.attenuation_filter_cutoff_hz = 6000.0
		p.top_level = true
		add_child(p)
		_p3.append(p)
		_p3_info.append([0, 0.0])
	for i in 40:
		var q := AudioStreamPlayer.new()
		q.bus = "Near"
		add_child(q)
		_p2.append(q)

const _CACHE_DIR := "user://sfx_cache_v9"

func _load_or_build_sfx() -> void:
	# Cached clips load instantly; otherwise synthesize on a worker thread and save for next start.
	if DirAccess.dir_exists_absolute(_CACHE_DIR) and FileAccess.file_exists(_CACHE_DIR + "/index.txt"):
		var f := FileAccess.open(_CACHE_DIR + "/index.txt", FileAccess.READ)
		var ok := true
		var d := {}
		while f != null and not f.eof_reached():
			var line := f.get_line().strip_edges()
			if line == "": continue
			var parts := line.split(" ")
			var arr := []
			for v in int(parts[1]):
				var r = ResourceLoader.load("%s/%s_%d.res" % [_CACHE_DIR, parts[0], v], "", ResourceLoader.CACHE_MODE_IGNORE)
				if r == null: ok = false; break
				arr.append(r)
			d[parts[0]] = arr
		if ok and d.size() > 10:
			_on_sfx_built(d)
			return
	_thread = Thread.new()
	_thread.start(_thread_build)

func _thread_build() -> void:
	var d := SfxGen.build_all()
	DirAccess.make_dir_recursive_absolute(_CACHE_DIR)
	var lines := PackedStringArray()
	for k in d:
		var arr: Array = d[k]
		for v in arr.size():
			ResourceSaver.save(arr[v], "%s/%s_%d.res" % [_CACHE_DIR, k, v])
		lines.append("%s %d" % [k, arr.size()])
	var f := FileAccess.open(_CACHE_DIR + "/index.txt", FileAccess.WRITE)
	if f != null: f.store_string("\n".join(lines))
	call_deferred("_on_sfx_built", d)

func _on_sfx_built(d: Dictionary) -> void:
	_mtx.lock()
	clips = d
	sfx_ready = true
	_mtx.unlock()
	if _thread != null and _thread.is_started() and not _thread.is_alive():
		_thread.wait_to_finish()
	for pl in _pending_loops:
		if is_instance_valid(pl[0]):
			pl[0].stream = _clip(pl[1])
			if pl[0].is_inside_tree() and pl[0].autoplay: pl[0].play()
	_pending_loops.clear()

## Wait (blocking) until sounds are ready; for tests.
func wait_sfx() -> void:
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
		_thread = null

func _clip(key: String) -> AudioStream:
	var arr = clips.get(key)
	if arr == null or arr.size() == 0: return null
	if arr.size() == 1: return arr[0]
	# never the same take twice in a row
	var i: int = randi() % arr.size()
	if i == int(_last_take.get(key, -1)): i = (i + 1 + randi() % (arr.size() - 1)) % arr.size()
	_last_take[key] = i
	return arr[i]

var _last_take := {}
var _burst_n := {}               # key -> [time, voices started]: a volley does not eat the whole pool

const _SHOTS := ["rifle", "marksman", "mg", "smg", "pistol", "heli_gun", "cannon", "rocket", "thoomp", "punch"]
## How much each play may differ: [pitch, loudness in dB]. Shots a little, hits and debris more.
func _vary(key: String) -> Vector2:
	if key in _SHOTS: return Vector2(0.06, 1.2)
	if key.begins_with("imp_") or key in ["hitmark", "headshot", "debris", "glass", "crack", "whiz", "step", "step_hard", "body_fall"]: return Vector2(0.11, 2.0)
	return Vector2(0.03, 0.5)

## Per-clip loudness: [unit_size, max_db, max_distance]
func _sound_profile(key: String) -> Array:
	match key:
		"cannon": return [140.0, 12.0, 3000.0]
		"big_explosion": return [220.0, 14.0, 3500.0]
		"explosion": return [140.0, 12.0, 3000.0]
		"rocket": return [50.0, 8.0, 1800.0]
		"marksman", "mg", "heli_gun": return [45.0, 8.0, 2200.0]
		"rifle": return [38.0, 7.0, 2000.0]
		"smg", "pistol": return [24.0, 6.0, 1200.0]
		"crack": return [8.0, 6.0, 60.0]
		"whiz": return [5.0, 3.0, 40.0]
		"glass": return [9.0, 3.0, 220.0]
		"debris": return [12.0, 3.0, 300.0]
		"step", "step_hard": return [2.5, 0.0, 40.0]
		"click", "mag_out", "mag_in", "bolt", "reload", "pin", "bandage": return [2.0, 0.0, 30.0]
		"grenade", "body_fall": return [4.0, 2.0, 60.0]
	if key.begins_with("imp_"): return [5.0, 3.0, 180.0]
	return [8.0, 3.0, 400.0]

func _listener_pos() -> Vector3:
	var c := get_viewport().get_camera_3d() if is_inside_tree() else null
	return c.global_position if c != null else Vector3.ZERO

## Contract: play Defs.Snd id at a world position.
func sound(id: int, pos: Vector3, vol := 1.0, pitch := 1.0) -> void:
	sound_key(SfxGen.key_of(id), pos, vol, pitch)

## Contract: non-positional sound (player's own gun, UI).
func sound2d(id: int, vol := 1.0, pitch := 1.0) -> void:
	sound2d_key(SfxGen.key_of(id), vol, pitch)

func sound2d_key(key: String, vol := 1.0, pitch := 1.0) -> void:
	if not sfx_ready: return
	var s := _clip(key)
	if s == null: return
	# a free voice first, so a long tail is not cut off by the next shot
	for i in _p2.size():
		_p2_i = (_p2_i + 1) % _p2.size()
		if not _p2[_p2_i].playing: break
	var p: AudioStreamPlayer = _p2[_p2_i]
	var va := _vary(key)
	p.stream = s
	p.volume_db = linear_to_db(maxf(vol, 0.0001)) - randf() * va.y
	p.pitch_scale = pitch * randf_range(1.0 - va.x, 1.0 + va.x)
	p.play()

## Positional sound by clip key, with speed-of-sound delay for far sounds.
func sound_key(key: String, pos: Vector3, vol := 1.0, pitch := 1.0, delay := true) -> void:
	if not sfx_ready: return
	var d := pos.distance_to(_listener_pos())
	var prof := _sound_profile(key)
	if d > prof[2]: return
	if delay and d > 30.0:
		_delayed.append([Time.get_ticks_msec() + int(d / SOUND_SPEED * 1000.0), key, pos, vol, pitch])
		return
	_play3(key, pos, vol, pitch, d)

func _play3(key: String, pos: Vector3, vol: float, pitch: float, d: float) -> void:
	var s := _clip(key)
	if s == null: return
	var prof := _sound_profile(key)
	# priority: loud & near wins; steal the quietest / oldest voice
	var pri: float = prof[0] / maxf(d, 1.0) * vol
	var best := -1
	var best_score := INF
	var now := Time.get_ticks_msec()
	var bn: Array = _burst_n.get_or_add(key, [0, 0])
	if now - int(bn[0]) > 40: bn[0] = now; bn[1] = 0
	bn[1] += 1
	if bn[1] > 5 and d > 12.0: return            # five of the same within 40 ms sound like one anyway
	for i in _p3.size():
		var p: AudioStreamPlayer3D = _p3[i]
		if not p.playing:
			best = i
			break
		var info: Array = _p3_info[i]
		var score: float = info[1] - (now - int(info[0])) * 0.0005
		if score < best_score:
			best_score = score; best = i
	if best < 0: return
	if _p3[best].playing and _p3_info[best][1] > pri * 2.0: return
	var pl: AudioStreamPlayer3D = _p3[best]
	pl.stream = s
	pl.global_position = pos
	pl.unit_size = prof[0]
	pl.max_db = prof[1]
	pl.max_distance = prof[2]
	var va := _vary(key)
	pl.volume_db = linear_to_db(maxf(vol, 0.0001)) - randf() * va.y
	pl.pitch_scale = pitch * randf_range(1.0 - va.x, 1.0 + va.x)
	# far sounds lose highs (air absorption), bass travels
	pl.attenuation_filter_cutoff_hz = clampf(16000.0 - d * 18.0, 1500.0, 16000.0)
	pl.play()
	_p3_info[best] = [now, pri]

## Contract: a looping 3D sound owned by `parent` (engine_tank, rotor, wind, fire). Caller sets pitch/volume.
func loop(kind: String, parent: Node3D) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.bus = "World"
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	match kind:
		"engine_tank": p.unit_size = 22.0; p.max_distance = 700.0; p.max_db = 4.0
		"rotor": p.unit_size = 60.0; p.max_distance = 1500.0; p.max_db = 6.0
		"fire": p.unit_size = 6.0; p.max_distance = 120.0
		_: p.unit_size = 10.0; p.max_distance = 400.0
	p.attenuation_filter_db = -12.0
	p.attenuation_filter_cutoff_hz = 7000.0
	p.autoplay = true
	var key := "loop_" + kind
	if kind == "tracks": p.unit_size = 14.0; p.max_distance = 400.0
	if sfx_ready: p.stream = _clip(key)
	else: _pending_loops.append([p, key])
	if parent != null: parent.add_child(p)
	if p.stream != null and p.is_inside_tree(): p.play()
	return p

# =====================================================================================
#  TEXTURES / SHADERS / MATERIALS
# =====================================================================================
func _img_tex(img: Image) -> ImageTexture:
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _make_textures() -> void:
	var nz := FastNoiseLite.new()
	nz.seed = 7
	nz.frequency = 0.06
	nz.fractal_octaves = 4
	# soft round puff
	var s := 64
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var r := Vector2(x - s * 0.5 + 0.5, y - s * 0.5 + 0.5).length() / (s * 0.5)
			var a := clampf(1.0 - r, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a * (3.0 - 2.0 * a)))
	_tex.soft = _img_tex(img)
	# billowy smoke puff (noise-eroded)
	s = 128
	img = Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var r := Vector2(x - s * 0.5 + 0.5, y - s * 0.5 + 0.5).length() / (s * 0.5)
			var n := nz.get_noise_2d(x, y) * 0.5 + 0.5
			var a := clampf((1.0 - r) * 1.35 - (1.0 - n) * 0.55, 0.0, 1.0)
			var shade := 0.8 + 0.2 * n
			img.set_pixel(x, y, Color(shade, shade, shade, a * a * (3.0 - 2.0 * a)))
	_tex.smoke = _img_tex(img)
	# fire blob
	s = 64
	img = Image.create(s, s, false, Image.FORMAT_RGBA8)
	nz.frequency = 0.12
	for y in s:
		for x in s:
			var r := Vector2(x - s * 0.5 + 0.5, (y - s * 0.5 + 0.5) * 0.85).length() / (s * 0.5)
			var n := nz.get_noise_2d(x + 300, y) * 0.5 + 0.5
			var a := clampf((1.0 - r) * 1.5 - (1.0 - n) * 0.6, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_tex.fire = _img_tex(img)
	# muzzle star
	img = Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var v := Vector2(x - s * 0.5 + 0.5, y - s * 0.5 + 0.5) / (s * 0.5)
			var r := v.length()
			var ang := atan2(v.y, v.x)
			var star := pow(absf(cos(ang * 2.5)), 6.0) * clampf(1.0 - r, 0.0, 1.0)
			var core := clampf(1.0 - r * 2.2, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, clampf(core + star * 0.9, 0.0, 1.0)))
	_tex.star = _img_tex(img)
	# side flash (long flame tongue along +Y)
	img = Image.create(32, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 32:
			var u := absf(x - 15.5) / 16.0
			var v := y / 63.0
			var w := (1.0 - v) * 0.9 + 0.1
			var a := clampf(1.0 - u / maxf(w * (0.6 + 0.4 * sin(v * 18.0) * 0.3 + 0.4), 0.05), 0.0, 1.0) * (1.0 - v)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_tex.tongue = _img_tex(img)
	_make_decal_textures(nz)

func _make_decal_textures(nz: FastNoiseLite) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	# bullet hole: black core, torn ring, radial cracks
	var s := 64
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var cracks := []
	for k in 7: cracks.append(rng.randf() * TAU)
	for y in s:
		for x in s:
			var v := Vector2(x - s * 0.5 + 0.5, y - s * 0.5 + 0.5) / (s * 0.5)
			var r := v.length()
			var ang := atan2(v.y, v.x)
			var n := nz.get_noise_2d(x * 3.0, y * 3.0) * 0.5 + 0.5
			var c := Color(0, 0, 0, 0)
			if r < 0.16 + n * 0.05:
				c = Color(0.02, 0.02, 0.02, 1.0)
			elif r < 0.42 + n * 0.12:
				var t := (r - 0.16) / 0.3
				c = Color(0.12, 0.11, 0.1, clampf(1.0 - t, 0.0, 1.0) * 0.95)
			for ca in cracks:
				var da := absf(wrapf(ang - ca, -PI, PI))
				if da < 0.06 * (1.0 - r) and r < 0.95:
					c = Color(0.08, 0.08, 0.08, maxf(c.a, 0.8 * (1.0 - r)))
			img.set_pixel(x, y, c)
	_tex.d_bullet = _img_tex(img)
	# blood splats (3 variants): blob + satellites + streaks
	var blood_tex := []
	var orm_tex := []
	for vnt in 3:
		s = 128
		img = Image.create(s, s, false, Image.FORMAT_RGBA8)
		var orm := Image.create(s, s, false, Image.FORMAT_RGBA8)
		var drops := []
		for k in 18:
			var a := rng.randf() * TAU
			var dd := rng.randf_range(0.35, 0.95)
			drops.append([Vector2(cos(a), sin(a)) * dd, rng.randf_range(0.025, 0.09)])
		var dir_a := rng.randf() * TAU
		for y in s:
			for x in s:
				var v := Vector2(x - s * 0.5 + 0.5, y - s * 0.5 + 0.5) / (s * 0.5)
				var n := nz.get_noise_2d(x * 2.0 + vnt * 97.0, y * 2.0) * 0.5 + 0.5
				var r := v.length()
				var a := clampf((0.5 + n * 0.35 - r) * 9.0, 0.0, 1.0)
				# streak in one direction (spray)
				var along := v.dot(Vector2(cos(dir_a), sin(dir_a)))
				var across := absf(v.cross(Vector2(cos(dir_a), sin(dir_a))))
				if along > 0.0 and across < 0.06 * (1.0 - along) * (0.6 + n): a = maxf(a, clampf(1.0 - along, 0.0, 1.0))
				for dr in drops:
					var dp: Vector2 = dr[0]
					var rr: float = dr[1]
					if v.distance_to(dp) < rr: a = 1.0
				var depth := clampf(1.0 - r, 0.0, 1.0)
				var col := Color(0.32 - depth * 0.12, 0.015, 0.02, a * 0.96)
				img.set_pixel(x, y, col)
				orm.set_pixel(x, y, Color(1.0, 0.18 + (1.0 - n) * 0.15, 0.0, 1.0))
		blood_tex.append(_img_tex(img))
		orm_tex.append(_img_tex(orm))
	_tex.d_blood = blood_tex
	_tex.d_blood_orm = orm_tex
	# scorch
	s = 128
	img = Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var v := Vector2(x - s * 0.5 + 0.5, y - s * 0.5 + 0.5) / (s * 0.5)
			var n := nz.get_noise_2d(x * 1.5 + 500.0, y * 1.5) * 0.5 + 0.5
			var r := v.length()
			var a := clampf((1.0 - r) * 1.7 - (1.0 - n) * 0.7, 0.0, 1.0)
			var k := 0.04 + n * 0.05
			img.set_pixel(x, y, Color(k, k * 0.9, k * 0.8, a * 0.92))
	_tex.d_scorch = _img_tex(img)

const GLOW_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
instance uniform vec4 col : source_color = vec4(1.0, 0.8, 0.5, 1.0);
instance uniform float energy = 4.0;
uniform sampler2D tex : source_color, filter_linear_mipmap, hint_default_white;
void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = col.rgb * energy * t.a * col.a;
}
"""
const GLOW_SHADER_BB := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
instance uniform vec4 col : source_color = vec4(1.0, 0.8, 0.5, 1.0);
instance uniform float energy = 4.0;
uniform sampler2D tex : source_color, filter_linear_mipmap, hint_default_white;
void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	mat4 m = mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * m;
}
void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = col.rgb * energy * t.a * col.a;
}
"""

func _make_shaders() -> void:
	_shader_glow = Shader.new()
	_shader_glow.code = GLOW_SHADER
	_shader_glow_bb = Shader.new()
	_shader_glow_bb.code = GLOW_SHADER_BB
	_mat.tracer = ShaderMaterial.new()
	_mat.tracer.shader = _shader_glow
	_mat.flash_bb = ShaderMaterial.new()
	_mat.flash_bb.shader = _shader_glow_bb
	_mat.flash_bb.set_shader_parameter("tex", _tex.star)
	_mat.flash_side = ShaderMaterial.new()
	_mat.flash_side.shader = _shader_glow
	_mat.flash_side.set_shader_parameter("tex", _tex.tongue)
	_mat.flash_glow = ShaderMaterial.new()
	_mat.flash_glow.shader = _shader_glow_bb
	_mat.flash_glow.set_shader_parameter("tex", _tex.soft)
	_mat.puff = _puff_mat(_tex.smoke, false)
	_mat.puff_soft = _puff_mat(_tex.soft, false)
	_mat.fire = _fire_mat()
	_mat.fireball = _puff_mat(_tex.smoke, true)
	_mat.fireball.proximity_fade_distance = 1.5
	_mat.chunk = StandardMaterial3D.new()
	_mat.chunk.vertex_color_use_as_albedo = true
	_mat.chunk.roughness = 0.9
	_mat.spark = StandardMaterial3D.new()
	_mat.spark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.spark.vertex_color_use_as_albedo = true
	_mat.spark.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat.spark.disable_receive_shadows = true
	_mat.blood_drop = StandardMaterial3D.new()
	_mat.blood_drop.vertex_color_use_as_albedo = true
	_mat.blood_drop.roughness = 0.25
	_mat.blood_drop.metallic_specular = 0.6

func _puff_mat(t: Texture2D, unshaded: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = t
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if unshaded else BaseMaterial3D.SHADING_MODE_PER_VERTEX
	m.roughness = 1.0
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 0.8
	m.disable_receive_shadows = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _fire_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _tex.fire
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 0.5
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

# =====================================================================================
#  PARTICLE EMITTERS (pooled CPUParticles3D)
# =====================================================================================
func _grad(stops: Array) -> Gradient:
	# stops: [[offset, Color], ...]
	var g := Gradient.new()
	g.offsets = PackedFloat32Array()
	g.colors = PackedColorArray()
	for s in stops:
		g.add_point(s[0], s[1])
	return g

func _curve(pts: Array) -> Curve:
	var c := Curve.new()
	c.max_value = 10.0
	for p in pts: c.add_point(Vector2(p[0], p[1]))
	return c

func _quad(sz: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(sz, sz)
	return q

func _boxm(sz: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = sz
	return b

## cfg keys: mesh mat amount life vel(Vector2) spread grav damp scale(Vector2) scurve ramp align expl flat shape radius aspeed one_shot
func _emitter(cfg: Dictionary) -> CPUParticles3D:
	var e := CPUParticles3D.new()
	e.mesh = cfg.mesh
	e.material_override = cfg.mat
	e.amount = cfg.amount
	e.lifetime = cfg.life
	e.one_shot = cfg.get("one_shot", true)
	e.explosiveness = cfg.get("expl", 1.0)
	e.randomness = 0.5
	e.lifetime_randomness = cfg.get("life_rand", 0.4)
	e.local_coords = false
	e.emitting = false
	e.direction = Vector3(0, 1, 0)
	e.spread = cfg.get("spread", 30.0)
	e.flatness = cfg.get("flat", 0.0)
	var v: Vector2 = cfg.get("vel", Vector2(1, 3))
	e.initial_velocity_min = v.x
	e.initial_velocity_max = v.y
	e.gravity = cfg.get("grav", Vector3(0, -9.8, 0))
	var dp: float = cfg.get("damp", 0.0)
	e.damping_min = dp * 0.7
	e.damping_max = dp
	var sc: Vector2 = cfg.get("scale", Vector2(1, 1))
	e.scale_amount_min = sc.x
	e.scale_amount_max = sc.y
	if cfg.has("scurve"): e.scale_amount_curve = _curve(cfg.scurve)
	if cfg.has("ramp"): e.color_ramp = _grad(cfg.ramp)
	if cfg.get("align", false): e.particle_flag_align_y = true
	if cfg.get("rot", false):
		e.angle_min = 0.0
		e.angle_max = 360.0
		e.angular_velocity_min = -40.0
		e.angular_velocity_max = 40.0
	if cfg.get("spin", false):
		e.particle_flag_rotate_y = true
		e.angular_velocity_min = -400.0
		e.angular_velocity_max = 400.0
	match cfg.get("shape", ""):
		"sphere":
			e.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
			e.emission_sphere_radius = cfg.get("radius", 0.5)
		"box":
			e.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
			e.emission_box_extents = Vector3.ONE * cfg.get("radius", 0.5)
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cfg.get("shadow", false) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.top_level = true
	add_child(e)
	return e

func _pool(nm: String, n: int, cfg: Dictionary) -> void:
	var arr := []
	for i in n: arr.append(_emitter(cfg))
	_em[nm] = {arr = arr, i = 0, cfg = cfg}

func _make_emitters() -> void:
	var white := Color(1, 1, 1, 1)
	_pool("spark", 14, {mesh = _boxm(Vector3(0.012, 0.16, 0.012)), mat = _mat.spark, amount = 14, life = 0.45,
		vel = Vector2(4, 15), spread = 55.0, damp = 2.0, scale = Vector2(0.6, 1.3), align = true,
		ramp = [[0.0, Color(6.0, 4.5, 2.2)], [0.5, Color(3.0, 1.4, 0.4)], [1.0, Color(0.6, 0.15, 0.02)]]})
	_pool("spark_big", 5, {mesh = _boxm(Vector3(0.02, 0.3, 0.02)), mat = _mat.spark, amount = 40, life = 1.1,
		vel = Vector2(8, 32), spread = 75.0, damp = 1.0, scale = Vector2(0.6, 1.5), align = true,
		ramp = [[0.0, Color(7.0, 5.0, 2.5)], [0.6, Color(3.0, 1.2, 0.3)], [1.0, Color(0.5, 0.1, 0.0)]]})
	_pool("chips", 14, {mesh = _boxm(Vector3(0.035, 0.035, 0.035)), mat = _mat.chunk, amount = 12, life = 1.0,
		vel = Vector2(2.5, 8.0), spread = 40.0, scale = Vector2(0.5, 1.6), rot = true, spin = true})
	_pool("clods", 14, {mesh = _boxm(Vector3(0.06, 0.05, 0.06)), mat = _mat.chunk, amount = 14, life = 1.2,
		vel = Vector2(2.0, 7.0), spread = 32.0, scale = Vector2(0.4, 1.4), spin = true})
	_pool("splinters", 10, {mesh = _boxm(Vector3(0.015, 0.12, 0.02)), mat = _mat.chunk, amount = 10, life = 1.1,
		vel = Vector2(3.0, 8.0), spread = 45.0, scale = Vector2(0.5, 1.4), align = true})
	_pool("dust", 18, {mesh = _quad(1.0), mat = _mat.puff, amount = 6, life = 1.8, vel = Vector2(0.3, 1.8), spread = 45.0,
		grav = Vector3(0, 0.25, 0), damp = 1.8, scale = Vector2(0.25, 0.5), rot = true,
		scurve = [[0.0, 0.5], [0.3, 1.6], [1.0, 2.6]],
		ramp = [[0.0, Color(1, 1, 1, 0.75)], [0.4, Color(1, 1, 1, 0.45)], [1.0, Color(1, 1, 1, 0.0)]]})
	_pool("droplets", 8, {mesh = _boxm(Vector3(0.02, 0.07, 0.02)), mat = _mat.blood_drop, amount = 26, life = 1.1,
		vel = Vector2(3.0, 9.0), spread = 16.0, scale = Vector2(0.5, 1.4), align = true})
	_pool("blood_mist", 18, {mesh = _quad(1.0), mat = _mat.puff, amount = 9, life = 0.7, vel = Vector2(0.8, 4.5), spread = 35.0,
		grav = Vector3(0, -1.0, 0), damp = 6.0, scale = Vector2(0.12, 0.3), rot = true,
		scurve = [[0.0, 0.6], [0.3, 1.8], [1.0, 2.8]],
		ramp = [[0.0, Color(0.55, 0.02, 0.02, 0.95)], [0.5, Color(0.35, 0.01, 0.01, 0.5)], [1.0, Color(0.25, 0.0, 0.0, 0.0)]]})
	_pool("blood_drops", 18, {mesh = _boxm(Vector3(0.014, 0.06, 0.014)), mat = _mat.blood_drop, amount = 20, life = 1.0,
		vel = Vector2(2.0, 8.0), spread = 24.0, scale = Vector2(0.6, 1.6), align = true,
		ramp = [[0.0, Color(0.45, 0.01, 0.01)], [1.0, Color(0.22, 0.0, 0.0)]]})
	_pool("muzzle_smoke", 18, {mesh = _quad(1.0), mat = _mat.puff, amount = 5, life = 1.5, vel = Vector2(0.4, 2.4), spread = 18.0,
		grav = Vector3(0, 0.35, 0), damp = 3.0, scale = Vector2(0.12, 0.25), rot = true,
		scurve = [[0.0, 0.6], [0.4, 2.2], [1.0, 4.0]],
		ramp = [[0.0, Color(0.8, 0.78, 0.74, 0.32)], [1.0, Color(0.8, 0.78, 0.74, 0.0)]]})
	_pool("fireball", 6, {mesh = _quad(1.0), mat = _mat.fireball, amount = 30, life = 1.6, vel = Vector2(1.5, 7.0), spread = 180.0,
		grav = Vector3(0, 2.2, 0), damp = 6.0, scale = Vector2(0.9, 1.7), rot = true, shape = "sphere", radius = 0.5, life_rand = 0.5,
		scurve = [[0.0, 0.45], [0.15, 1.1], [1.0, 2.2]],
		ramp = [[0.0, Color(5.0, 3.6, 1.8, 1.0)], [0.1, Color(3.2, 1.5, 0.4, 1.0)], [0.25, Color(1.2, 0.38, 0.08, 0.95)],
			[0.42, Color(0.14, 0.1, 0.08, 0.9)], [0.75, Color(0.1, 0.09, 0.08, 0.6)], [1.0, Color(0.12, 0.11, 0.1, 0.0)]]})
	_pool("fire_core", 6, {mesh = _quad(1.0), mat = _mat.fire, amount = 12, life = 0.35, vel = Vector2(1.0, 5.0), spread = 180.0,
		damp = 8.0, scale = Vector2(1.0, 1.6), rot = true, shape = "sphere", radius = 0.3,
		scurve = [[0.0, 0.6], [0.3, 1.2], [1.0, 1.4]],
		ramp = [[0.0, Color(4.0, 3.0, 1.8, 1.0)], [0.5, Color(2.0, 0.8, 0.2, 0.8)], [1.0, Color(0.3, 0.05, 0.0, 0.0)]]})
	_pool("ex_debris", 6, {mesh = _boxm(Vector3(0.12, 0.1, 0.14)), mat = _mat.chunk, amount = 30, life = 2.8,
		vel = Vector2(6.0, 22.0), spread = 55.0, scale = Vector2(0.4, 2.2), spin = true, shadow = true})
	_pool("ex_dirt", 6, {mesh = _quad(1.0), mat = _mat.puff, amount = 22, life = 2.6, vel = Vector2(5.0, 17.0), spread = 28.0,
		grav = Vector3(0, -7.0, 0), damp = 1.5, scale = Vector2(0.8, 1.6), rot = true,
		scurve = [[0.0, 0.6], [0.3, 1.5], [1.0, 2.4]],
		ramp = [[0.0, Color(0.32, 0.25, 0.18, 0.95)], [0.6, Color(0.35, 0.29, 0.22, 0.6)], [1.0, Color(0.4, 0.34, 0.27, 0.0)]]})
	_pool("ring", 6, {mesh = _quad(1.0), mat = _mat.puff, amount = 32, life = 2.4, vel = Vector2(5.0, 9.0), spread = 180.0, flat = 1.0,
		grav = Vector3(0, 0.3, 0), damp = 6.5, scale = Vector2(1.0, 1.8), rot = true, life_rand = 0.3,
		scurve = [[0.0, 0.5], [0.3, 1.5], [1.0, 2.6]],
		ramp = [[0.0, Color(0.6, 0.54, 0.46, 0.85)], [0.5, Color(0.62, 0.57, 0.5, 0.5)], [1.0, Color(0.62, 0.56, 0.48, 0.0)]]})
	_pool("smoke_col", 8, {mesh = _quad(1.0), mat = _mat.puff, amount = 34, life = 10.0, expl = 0.8, vel = Vector2(1.2, 5.0), spread = 18.0,
		grav = Vector3(0.25, 0.8, 0.1), damp = 0.45, scale = Vector2(1.8, 3.0), rot = true, shape = "sphere", radius = 0.9,
		scurve = [[0.0, 0.5], [0.25, 1.4], [1.0, 3.6]],
		ramp = [[0.0, Color(0.1, 0.09, 0.08, 0.0)], [0.05, Color(0.1, 0.09, 0.08, 0.9)], [0.5, Color(0.22, 0.21, 0.2, 0.6)], [1.0, Color(0.42, 0.41, 0.4, 0.0)]]})
	_pool("smoke_burst", 8, {mesh = _quad(1.0), mat = _mat.puff, amount = 26, life = 14.0, vel = Vector2(1.5, 5.0), spread = 180.0, flat = 0.6,
		grav = Vector3(0.18, 0.05, 0.12), damp = 1.6, scale = Vector2(3.0, 4.5), rot = true, shape = "sphere", radius = 1.0, life_rand = 0.3,
		scurve = [[0.0, 0.3], [0.08, 1.0], [1.0, 1.9]],
		ramp = [[0.0, Color(0.88, 0.88, 0.87, 0.0)], [0.04, Color(0.88, 0.88, 0.87, 0.95)], [0.75, Color(0.84, 0.84, 0.84, 0.8)], [1.0, Color(0.82, 0.82, 0.82, 0.0)]]})
	_pool("water_mist", 8, {mesh = _quad(1.0), mat = _mat.puff_soft, amount = 10, life = 1.4, vel = Vector2(1.0, 5.5), spread = 14.0,
		grav = Vector3(0, -3.0, 0), damp = 1.5, scale = Vector2(0.3, 0.6), rot = true,
		scurve = [[0.0, 0.5], [0.5, 1.5], [1.0, 2.2]],
		ramp = [[0.0, Color(0.95, 0.97, 1.0, 0.8)], [1.0, Color(0.9, 0.95, 1.0, 0.0)]]})
	for nm in ["ring"]:
		for e in _em[nm].arr:
			e.direction = Vector3(1, 0, 0)
	# smoke screens (continuous)
	for i in 8:
		var e := _emitter({mesh = _quad(1.0), mat = _mat.puff, amount = 64, life = 15.0, expl = 0.0, one_shot = false,
			vel = Vector2(0.3, 1.6), spread = 180.0, flat = 0.5, grav = Vector3(0.18, 0.06, 0.12), damp = 0.25,
			scale = Vector2(3.5, 5.5), rot = true, shape = "sphere", radius = 2.0, life_rand = 0.3,
			scurve = [[0.0, 0.4], [0.2, 1.2], [1.0, 2.0]],
			ramp = [[0.0, Color(0.86, 0.86, 0.85, 0.0)], [0.08, Color(0.86, 0.86, 0.85, 0.92)], [0.75, Color(0.82, 0.82, 0.82, 0.75)], [1.0, Color(0.8, 0.8, 0.8, 0.0)]]})
		_smokes.append({e = e, t = -1.0, stop = 0.0})
	# rocket trails (continuous, attached by Ballistics)
	for i in 14:
		var e := _emitter({mesh = _quad(1.0), mat = _mat.puff, amount = 70, life = 2.6, expl = 0.0, one_shot = false,
			vel = Vector2(0.1, 0.9), spread = 180.0, grav = Vector3(0.1, 0.45, 0.0), damp = 0.8, scale = Vector2(0.35, 0.6), rot = true,
			scurve = [[0.0, 0.5], [0.3, 1.6], [1.0, 3.2]],
			ramp = [[0.0, Color(1.4, 1.1, 0.8, 0.9)], [0.05, Color(0.75, 0.73, 0.7, 0.7)], [1.0, Color(0.8, 0.8, 0.8, 0.0)]]})
		_trails.append(e)
		_trail_free.append(e)
	# fires
	_flame_quad = QuadMesh.new()
	_flame_quad.size = Vector2(0.8, 1.4)
	_flame_quad.center_offset = Vector3(0, 0.35, 0)
	for i in 16:
		var root := Node3D.new()
		root.top_level = true
		add_child(root)
		var flame := _emitter({mesh = _flame_quad, mat = _mat.fireball, amount = 42, life = 1.0, expl = 0.0, one_shot = false,
			vel = Vector2(0.8, 2.4), spread = 12.0, grav = Vector3(0, 2.8, 0), damp = 0.6, scale = Vector2(0.5, 0.95), rot = true,
			shape = "sphere", radius = 0.4, scurve = [[0.0, 0.7], [0.25, 1.15], [1.0, 0.25]],
			ramp = [[0.0, Color(2.4, 1.5, 0.5, 0.0)], [0.1, Color(2.2, 1.0, 0.28, 0.95)], [0.45, Color(1.3, 0.38, 0.07, 0.75)],
				[0.8, Color(0.18, 0.1, 0.06, 0.45)], [1.0, Color(0.1, 0.1, 0.1, 0.0)]]})
		var smk := _emitter({mesh = _quad(1.0), mat = _mat.puff, amount = 18, life = 6.0, expl = 0.0, one_shot = false,
			vel = Vector2(1.0, 2.5), spread = 12.0, grav = Vector3(0.25, 0.8, 0.1), damp = 0.3, scale = Vector2(0.9, 1.6), rot = true,
			shape = "sphere", radius = 0.4, scurve = [[0.0, 0.5], [0.4, 1.6], [1.0, 3.2]],
			ramp = [[0.0, Color(0.08, 0.07, 0.07, 0.0)], [0.1, Color(0.1, 0.09, 0.09, 0.8)], [1.0, Color(0.3, 0.3, 0.3, 0.0)]]})
		var lt := OmniLight3D.new()
		lt.light_color = Color(1.0, 0.55, 0.22)
		lt.shadow_enabled = false
		lt.visible = false
		root.add_child(lt)
		_fires.append({root = root, flame = flame, smoke = smk, light = lt, snd = null, t = -1.0, stop = 0.0, size = 1.0})

func _orient(e: Node3D, pos: Vector3, dir: Vector3) -> void:
	var y := dir.normalized() if dir.length_squared() > 1e-6 else Vector3.UP
	var ref := Vector3.RIGHT if absf(y.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x := y.cross(ref).normalized()
	var z := x.cross(y).normalized()
	e.global_transform = Transform3D(Basis(x, y, z), pos)

## Fire one pooled one-shot emitter. color multiplies the ramp/vertex colour.
func emit(nm: String, pos: Vector3, dir: Vector3, color := Color(1, 1, 1, 1), scale_mul := 1.0, vel_mul := 1.0) -> CPUParticles3D:
	var p = _em.get(nm)
	if p == null: return null
	var e: CPUParticles3D = p.arr[p.i]
	p.i = (p.i + 1) % p.arr.size()
	var cfg: Dictionary = p.cfg
	var sc: Vector2 = cfg.get("scale", Vector2(1, 1))
	e.scale_amount_min = sc.x * scale_mul
	e.scale_amount_max = sc.y * scale_mul
	var v: Vector2 = cfg.get("vel", Vector2(1, 3))
	e.initial_velocity_min = v.x * vel_mul
	e.initial_velocity_max = v.y * vel_mul
	e.color = color
	_orient(e, pos, dir)
	e.restart()
	e.emitting = true
	return e

func _cam() -> Camera3D:
	return get_viewport().get_camera_3d() if is_inside_tree() else null

func _cam_dist(pos: Vector3) -> float:
	var c := _cam()
	return pos.distance_to(c.global_position) if c != null else 0.0

## Rough on-screen test so off-screen small effects are skipped.
func _visible_ish(pos: Vector3, max_d: float) -> bool:
	var c := _cam()
	if c == null: return true
	var d := pos - c.global_position
	if d.length() > max_d: return false
	if d.length() < 6.0: return true
	return d.normalized().dot(-c.global_basis.z) > 0.25

# =====================================================================================
#  LIGHTS, FLASHES, TRACERS
# =====================================================================================
func _make_light_pool() -> void:
	for i in 14:
		var l := OmniLight3D.new()
		l.visible = false
		l.shadow_enabled = false
		l.top_level = true
		l.omni_attenuation = 1.4
		add_child(l)
		_lights.append({light = l, t = 0.0, life = 0.0, e0 = 0.0})

func flash_light(pos: Vector3, color: Color, energy: float, rng: float, life: float, shadow := false) -> void:
	var d: Dictionary = _lights[_light_i]
	_light_i = (_light_i + 1) % _lights.size()
	var l: OmniLight3D = d.light
	l.global_position = pos
	l.light_color = color
	l.omni_range = rng
	l.light_energy = energy
	l.shadow_enabled = shadow
	l.visible = true
	d.t = life; d.life = life; d.e0 = energy

func _make_flash_pool() -> void:
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var side := QuadMesh.new()
	side.size = Vector2(0.5, 1.0)
	side.center_offset = Vector3(0, 0.5, 0)
	for i in 20:
		var root := Node3D.new()
		root.top_level = true
		root.visible = false
		add_child(root)
		var bb := MeshInstance3D.new()
		bb.mesh = q
		bb.material_override = _mat.flash_bb
		bb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(bb)
		# two crossed tongues along local +Y (= shot direction)
		for k in 2:
			var t := MeshInstance3D.new()
			t.mesh = side
			t.material_override = _mat.flash_side
			t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			t.rotation.y = k * PI * 0.5
			root.add_child(t)
		_flashes.append({node = root, t = 0.0, life = 0.0})
	# tracers
	var tm := BoxMesh.new()
	tm.size = Vector3(1, 1, 1)
	for i in 120:
		var m := MeshInstance3D.new()
		m.mesh = tm
		m.material_override = _mat.tracer
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.top_level = true
		m.visible = false
		add_child(m)
		_tracers.append(m)
		_tracer_free.append(m)

## Contract: muzzle flash at pos facing dir. big = cannon / heavy gun.
func muzzle(pos: Vector3, dir: Vector3, big := false) -> void:
	var near := _cam_dist(pos)
	if near > 900.0: return
	var col := Color(1.0, 0.62, 0.28)
	flash_light(pos + dir * 0.3, col, 12.0 if big else 4.6, 18.0 if big else 8.0, 0.1 if big else 0.06, near < 14.0)
	var f: Dictionary = _flashes[_flash_i]
	_flash_i = (_flash_i + 1) % _flashes.size()
	var root: Node3D = f.node
	_orient(root, pos, dir)
	root.rotate_object_local(Vector3.UP, randf() * TAU)
	var s := (2.6 if big else 0.55) * randf_range(0.8, 1.25)
	root.scale = Vector3.ONE * s
	root.visible = true
	for c in root.get_children():
		(c as GeometryInstance3D).set_instance_shader_parameter("col", Color(1.0, 0.65, 0.3, 1.0))
		(c as GeometryInstance3D).set_instance_shader_parameter("energy", 6.0)
	f.t = 0.05 if not big else 0.09
	f.life = f.t
	for c in root.get_children(): (c as Node3D).visible = true
	if near < 250.0:
		emit("muzzle_smoke", pos + dir * 0.1, dir, Color(1, 1, 1, 1), 3.5 if big else 1.0, 2.0 if big else 1.0)
	if big:
		emit("muzzle_smoke", pos + dir * 1.0, dir, Color(0.9, 0.88, 0.85, 1), 6.0, 3.0)
		var gy := CU.height(pos.x, pos.z, pos.y - 2.0)
		if pos.y - gy < 4.0:
			emit("ring", Vector3(pos.x, gy + 0.3, pos.z), Vector3.UP, Color(0.7, 0.62, 0.5, 1), 1.0, 0.8)
		add_shake_at(pos, 0.5, 40.0)

## Contract: a short fading streak.
func tracer(from: Vector3, to: Vector3, color: Color) -> void:
	var m := tracer_acquire(color)
	if m == null: return
	tracer_set(m, to, from)
	_fading_tracers.append({m = m, t = 0.07, life = 0.07})

func tracer_acquire(color: Color, energy := 7.0) -> MeshInstance3D:
	if _tracer_free.is_empty(): return null
	var m: MeshInstance3D = _tracer_free.pop_back()
	m.set_instance_shader_parameter("col", color)
	m.set_instance_shader_parameter("energy", energy)
	m.visible = true
	return m

## Stretch a tracer between tail and head. Thickness grows with distance so far tracers stay visible.
func tracer_set(m: MeshInstance3D, head: Vector3, tail: Vector3, cam_pos = null) -> void:
	var d := head - tail
	var L := d.length()
	if L < 0.01:
		m.visible = false
		return
	m.visible = true
	var cd := 20.0
	if cam_pos is Vector3:
		cd = head.distance_to(cam_pos)
	else:
		var c := _cam()
		if c != null: cd = head.distance_to(c.global_position)
	var th := clampf(0.018 + cd * 0.0011, 0.018, 0.6)
	var z := d / L
	var ref := Vector3.UP if absf(z.y) < 0.95 else Vector3.RIGHT
	var x := ref.cross(z).normalized()
	var y := z.cross(x)
	m.global_transform = Transform3D(Basis(x * th, y * th, z * L), (head + tail) * 0.5)

func tracer_release(m: MeshInstance3D) -> void:
	if m == null: return
	m.visible = false
	if not _tracer_free.has(m): _tracer_free.append(m)

## Smoke trail emitter for a rocket; call trail_move each frame, trail_release when it ends.
func trail_acquire() -> CPUParticles3D:
	if _trail_free.is_empty(): return null
	var e: CPUParticles3D = _trail_free.pop_back()
	e.emitting = true
	return e

func trail_move(e: CPUParticles3D, pos: Vector3, back: Vector3) -> void:
	if e == null: return
	_orient(e, pos, back)

func trail_release(e: CPUParticles3D) -> void:
	if e == null: return
	e.emitting = false
	_trail_dying.append({e = e, t = e.lifetime + 0.2})

# =====================================================================================
#  IMPACTS, BLOOD, EXPLOSIONS, SMOKE, FIRE
# =====================================================================================
const SURF_COL := {
	"dirt": Color(0.36, 0.28, 0.2), "stone": Color(0.55, 0.53, 0.5), "wood": Color(0.55, 0.4, 0.24),
	"metal": Color(0.4, 0.4, 0.42), "water": Color(0.9, 0.95, 1.0), "flesh": Color(0.4, 0.02, 0.02)}

## Contract: bullet impact on a surface: particles + sound (decal is separate).
func impact(pos: Vector3, normal: Vector3, surface := "dirt", tint = null) -> void:
	var f := Engine.get_process_frames()
	if f != _frame_id:
		_frame_id = f
		_impacts_frame = 0
	_impacts_frame += 1
	var show := _impacts_frame <= 14 and _visible_ish(pos, 260.0)
	var col: Color = tint if tint is Color else SURF_COL.get(surface, SURF_COL.dirt)
	if show:
		match surface:
			"stone":
				emit("chips", pos, normal, col)
				emit("dust", pos + normal * 0.05, normal, col.lightened(0.2), 0.8)
				if randf() < 0.6: emit("spark", pos, normal, Color(1, 1, 1, 1), 0.7, 0.8)
			"metal":
				emit("spark", pos, normal)
				flash_light(pos + normal * 0.1, Color(1.0, 0.7, 0.35), 1.6, 2.5, 0.04)
			"wood":
				emit("splinters", pos, normal, col)
				emit("dust", pos + normal * 0.05, normal, col.lightened(0.25), 0.6)
			"water":
				emit("droplets", pos, Vector3.UP, Color(0.85, 0.92, 1.0, 1))
				emit("water_mist", pos, Vector3.UP, Color(1, 1, 1, 1), 1.0, 1.0)
			"flesh":
				blood(pos, -normal, 0.6)
				return
			_:
				emit("clods", pos, normal, col)
				emit("dust", pos + normal * 0.05, normal.lerp(Vector3.UP, 0.4), col.lightened(0.15), 1.0)
	if surface == "wire": surface = "metal"
	sound_key("imp_" + (surface if surface != "" else "dirt"), pos, 0.9, randf_range(0.9, 1.1))

func ricochet(pos: Vector3, normal: Vector3) -> void:
	if _visible_ish(pos, 200.0):
		emit("spark", pos, normal, Color(1, 1, 1, 1), 0.8, 1.2)
	sound_key("imp_ricochet", pos, 0.8, randf_range(0.85, 1.15))

## Contract: blood burst at pos flying along dir. amount ~0.3 (graze) .. 3 (limb off).
func blood(pos: Vector3, dir: Vector3, amount := 1.0) -> void:
	var d := dir.normalized() if dir.length_squared() > 1e-6 else Vector3.UP
	if _visible_ish(pos, 220.0):
		emit("blood_mist", pos, d, Color(1, 1, 1, 1), clampf(0.7 + amount * 0.5, 0.5, 3.0), clampf(0.7 + amount * 0.3, 0.5, 2.0))
		emit("blood_drops", pos, d.lerp(Vector3.UP, 0.25), Color(1, 1, 1, 1), clampf(0.8 + amount * 0.3, 0.6, 2.0), clampf(0.8 + amount * 0.2, 0.6, 1.8))
		if amount > 1.5:
			emit("blood_drops", pos, -d.lerp(Vector3.UP, 0.5), Color(1, 1, 1, 1), 1.3, 1.2)
			emit("blood_mist", pos, Vector3.UP, Color(1, 1, 1, 1), 2.0, 0.8)
	# spray onto the wall / ground behind, and drips under
	var h := U.ray(pos, pos + d * (2.2 + amount), U.L_WORLD | U.L_VEHICLE)
	if not h.is_empty():
		decal(h.position, h.normal, "blood", null, clampf(0.45 + amount * 0.35, 0.3, 1.8))
	if randf() < 0.75:
		var g := U.ray(pos, pos + Vector3.DOWN * 3.0 + d * 0.6, U.L_WORLD)
		if not g.is_empty():
			decal(g.position, g.normal, "blood", null, clampf(0.25 + amount * 0.25, 0.2, 1.2))

## Contract: visual + audio explosion (damage is Explode.blast's job).
func explosion(pos: Vector3, radius: float) -> void:
	var r := clampf(radius, 0.8, 16.0)
	var d := _cam_dist(pos)
	var gy := CU.height(pos.x, pos.z, pos.y - 1.0)
	var on_ground := pos.y - gy < maxf(2.5, r * 0.6)
	var surf_y := CU.surface_y(pos.x, pos.z, gy)
	var in_water := CU.is_water(pos.x, pos.z) and pos.y < CU.water_y() + 1.5
	flash_light(pos + Vector3.UP * 0.6, Color(1.0, 0.62, 0.3), 14.0 + r * 3.0, r * 6.0, 0.35 + r * 0.03, r >= 6.0)
	# white-hot core flash sprite
	var f: Dictionary = _flashes[_flash_i]
	_flash_i = (_flash_i + 1) % _flashes.size()
	_orient(f.node, pos, Vector3.UP)
	f.node.scale = Vector3.ONE * r * 1.6
	f.node.visible = true
	var ci := 0
	for c in f.node.get_children():
		(c as GeometryInstance3D).set_instance_shader_parameter("col", Color(1.0, 0.7, 0.4, 1.0))
		(c as GeometryInstance3D).set_instance_shader_parameter("energy", 5.0)
		(c as Node3D).visible = ci == 0          # only the round flash, no muzzle tongues
		ci += 1
	f.t = 0.12; f.life = 0.12
	if d < 1400.0:
		emit("fire_core", pos + Vector3.UP * r * 0.1, Vector3.UP, Color(1, 1, 1, 1), r * 0.5, r * 0.4)
		emit("fireball", pos + Vector3.UP * r * 0.15, Vector3.UP, Color(1, 1, 1, 1), r * 0.42, clampf(r * 0.28, 0.4, 2.6))
		emit("smoke_col", pos + Vector3.UP * r * 0.2, Vector3.UP, Color(1, 1, 1, 1), r * 0.45, clampf(r * 0.35, 0.6, 3.0))
		emit("spark_big", pos, Vector3.UP, Color(1, 1, 1, 1), 1.0, clampf(r * 0.3, 0.5, 2.0))
		if in_water:
			emit("droplets", pos, Vector3.UP, Color(0.85, 0.92, 1.0, 1), r * 0.6, r * 0.8)
			emit("water_mist", pos, Vector3.UP, Color(1, 1, 1, 1), r * 0.8, r * 0.7)
			emit("water_mist", pos, Vector3.UP, Color(1, 1, 1, 1), r * 1.2, r * 0.4)
		elif on_ground:
			var gpos := Vector3(pos.x, maxf(gy, minf(surf_y, pos.y)) + 0.2, pos.z)
			emit("ex_dirt", gpos, Vector3.UP, Color(1, 1, 1, 1), r * 0.4, clampf(r * 0.28, 0.5, 2.2))
			emit("ex_debris", gpos, Vector3.UP, Color(0.28, 0.23, 0.17, 1), clampf(r * 0.3, 0.5, 2.5), clampf(r * 0.25, 0.5, 2.0))
			emit("ring", gpos, CU.normal_at(pos.x, pos.z), Color(1, 1, 1, 1), r * 0.4, clampf(r * 0.22, 0.4, 2.2))
		else:
			emit("ex_debris", pos, Vector3.UP, Color(0.22, 0.2, 0.18, 1), clampf(r * 0.25, 0.5, 2.0), clampf(r * 0.3, 0.6, 2.0))
	# scorch under it
	var h := U.ray(pos + Vector3.UP * 0.6, pos + Vector3.DOWN * maxf(r * 0.7, 1.5), U.L_WORLD)
	if not h.is_empty():
		decal(h.position, h.normal, "scorch", null, r * 1.5)
	add_shake_at(pos, clampf(r * 0.28, 0.25, 2.0), 40.0 + r * 18.0)
	sound_key("big_explosion" if r >= 7.0 else "explosion", pos, 1.0, randf_range(0.9, 1.08) * (1.15 if r < 3.0 else 1.0))
	if d < 60.0 and r >= 4.0:
		sound_key("debris", pos + Vector3.UP, 0.7, randf_range(0.9, 1.1), false)
	if d < r * 2.5 and Player.I != null and Player.I.active():
		Player.I.on_blast_near(pos, r)

## Contract: smoke screen. radius ~4-12, time = seconds it keeps emitting.
func smoke(pos: Vector3, radius: float, time: float) -> void:
	var best: Dictionary = _smokes[0]
	for s in _smokes:
		if s.t < 0.0: best = s; break
		if s.t < best.t: best = s
	var e: CPUParticles3D = best.e
	e.emission_sphere_radius = maxf(radius * 0.45, 0.5)
	e.scale_amount_min = radius * 0.55
	e.scale_amount_max = radius * 0.85
	_orient(e, pos + Vector3.UP * radius * 0.25, Vector3.UP)
	e.restart()
	e.emitting = true
	best.t = time + e.lifetime
	best.stop = e.lifetime
	# initial billow so the screen forms in a couple of seconds
	emit("smoke_burst", pos + Vector3.UP * radius * 0.2, Vector3.UP, Color(1, 1, 1, 1), radius / 7.0, clampf(radius / 7.0, 0.5, 1.6))

## Contract: burning fire for `time` seconds. size ~0.5 (small) .. 3 (vehicle).
func fire_at(pos: Vector3, time: float, size := 1.0) -> void:
	var best: Dictionary = _fires[0]
	for f in _fires:
		if f.t < 0.0: best = f; break
		if f.t < best.t: best = f
	var root: Node3D = best.root
	root.global_position = pos
	var fl: CPUParticles3D = best.flame
	var sm: CPUParticles3D = best.smoke
	_orient(fl, pos, Vector3.UP)
	_orient(sm, pos + Vector3.UP * size, Vector3.UP)
	fl.emission_sphere_radius = 0.3 * size
	fl.scale_amount_min = 0.6 * size
	fl.scale_amount_max = 1.1 * size
	sm.emission_sphere_radius = 0.3 * size
	sm.scale_amount_min = 0.9 * size
	sm.scale_amount_max = 1.8 * size
	fl.emitting = true
	sm.emitting = true
	var lt: OmniLight3D = best.light
	lt.position = Vector3.UP * (0.6 * size)
	lt.omni_range = 6.0 * size + 2.0
	lt.visible = true
	if best.snd == null or not is_instance_valid(best.snd):
		best.snd = loop("fire", root)
	best.snd.volume_db = linear_to_db(clampf(size, 0.3, 2.0))
	if best.snd.stream != null and not best.snd.playing: best.snd.play()
	best.size = size
	best.t = time + sm.lifetime
	best.stop = sm.lifetime

# =====================================================================================
#  DECALS
# =====================================================================================
## Contract: decal at pos on a surface with normal. kinds: bullet_hole, blood, scorch. parent = moving body to stick to.
func decal(pos: Vector3, normal: Vector3, kind: String, parent: Node3D = null, size := -1.0) -> void:
	if not _decals.has(kind): return
	var arr: Array = _decals[kind]
	var dc: Decal
	if arr.size() < DECAL_BUDGET[kind]:
		dc = _new_decal(kind)
		arr.append(dc)
	else:
		var i: int = _decal_i[kind]
		_decal_i[kind] = (i + 1) % arr.size()
		dc = arr[i]
		if not is_instance_valid(dc):
			dc = _new_decal(kind)
			arr[i] = dc
	var sz := size
	if sz <= 0.0:
		sz = {"bullet_hole": 0.13, "blood": 0.7, "scorch": 3.0}[kind]
	if kind == "bullet_hole": sz *= randf_range(0.8, 1.25)
	if kind == "blood":
		dc.texture_albedo = _tex.d_blood[randi() % 3]
		dc.texture_orm = _tex.d_blood_orm[randi() % 3]
	var depth := 0.25 if kind == "bullet_hole" else maxf(sz * 0.5, 0.4)
	dc.size = Vector3(sz, depth, sz)
	# reparent onto moving bodies (debris, vehicles); world decals live under FX
	var want: Node = parent if parent != null and is_instance_valid(parent) else self
	if dc.get_parent() != want:
		if dc.get_parent() != null: dc.get_parent().remove_child(dc)
		want.add_child(dc)
	var y := normal.normalized() if normal.length_squared() > 1e-6 else Vector3.UP
	var ref := Vector3.RIGHT if absf(y.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x := y.cross(ref).normalized()
	var z := x.cross(y)
	var b := Basis(x, y, z).rotated(y, randf() * TAU)
	dc.global_transform = Transform3D(b, pos + y * 0.02)
	dc.visible = true

func _new_decal(kind: String) -> Decal:
	var d := Decal.new()
	d.cull_mask = 0xFFFFF & ~(VM_LAYER | BODY_LAYER)
	d.normal_fade = 0.35
	d.upper_fade = 0.1
	d.lower_fade = 0.3
	d.distance_fade_enabled = true
	match kind:
		"bullet_hole":
			d.texture_albedo = _tex.d_bullet
			d.distance_fade_begin = 70.0
			d.distance_fade_length = 20.0
		"blood":
			d.texture_albedo = _tex.d_blood[0]
			d.texture_orm = _tex.d_blood_orm[0]
			d.distance_fade_begin = 120.0
			d.distance_fade_length = 30.0
		"scorch":
			d.texture_albedo = _tex.d_scorch
			d.distance_fade_begin = 300.0
			d.distance_fade_length = 60.0
	add_child(d)
	return d

# =====================================================================================
#  SHAKE + UPDATE
# =====================================================================================
func add_shake(v: float) -> void:
	shake = minf(maxf(shake, v * CoreSettings.shake), 2.5)

## Shake scaled by distance to the camera.
func add_shake_at(pos: Vector3, strength: float, reach: float) -> void:
	var d := _cam_dist(pos)
	if d > reach: return
	shake = minf(maxf(shake, strength * (1.0 - d / reach) * CoreSettings.blast_shake), 2.5)

func _process(dt: float) -> void:
	shake = maxf(0.0, shake - dt * (0.9 + shake * 1.6))
	# delayed (speed of sound) sounds
	if not _delayed.is_empty():
		var now := Time.get_ticks_msec()
		var keep := []
		var lp := _listener_pos()
		for s in _delayed:
			if now >= int(s[0]):
				_play3(s[1], s[2], s[3], s[4], (s[2] as Vector3).distance_to(lp))
			else:
				keep.append(s)
		_delayed = keep
	for d in _lights:
		if d.t > 0.0:
			d.t -= dt
			var k := clampf(d.t / maxf(d.life, 0.001), 0.0, 1.0)
			d.light.light_energy = d.e0 * k * k
			if d.t <= 0.0: d.light.visible = false
	for f in _flashes:
		if f.t > 0.0:
			f.t -= dt
			if f.t <= 0.0: f.node.visible = false
	if not _fading_tracers.is_empty():
		var keep2 := []
		for t in _fading_tracers:
			t.t -= dt
			if t.t <= 0.0:
				tracer_release(t.m)
			else:
				t.m.set_instance_shader_parameter("energy", 7.0 * t.t / t.life)
				keep2.append(t)
		_fading_tracers = keep2
	if not _trail_dying.is_empty():
		var keep3 := []
		for t in _trail_dying:
			t.t -= dt
			if t.t <= 0.0: _trail_free.append(t.e)
			else: keep3.append(t)
		_trail_dying = keep3
	for s in _smokes:
		if s.t >= 0.0:
			s.t -= dt
			if s.t <= s.stop: s.e.emitting = false
			if s.t < 0.0: s.t = -1.0
	_flicker_t += dt
	for f in _fires:
		if f.t >= 0.0:
			f.t -= dt
			if f.t > f.stop:
				f.light.light_energy = (2.2 + sin(_flicker_t * 23.0 + f.size) * 0.5 + randf() * 0.7) * f.size
			if f.t <= f.stop and f.flame.emitting:
				f.flame.emitting = false
				f.light.visible = false
				if f.snd != null and is_instance_valid(f.snd): f.snd.stop()
			if f.t < 0.0:
				f.smoke.emitting = false
				f.t = -1.0
