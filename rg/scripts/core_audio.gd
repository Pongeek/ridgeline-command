class_name CoreAudio
## OWNER: core agent. Small procedural sounds for the command layer: shell whistle, jet flyover,
## UI clicks, capture chimes, alerts. Built once into AudioStreamWAV (16-bit mono, 22 kHz).

const RATE := 22050
static var _cache := {}

static func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var v := int(clampf(samples[i], -1.0, 1.0) * 32000.0)
		data.encode_s16(i * 2, v)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w

static func stream(id: String) -> AudioStreamWAV:
	if _cache.has(id): return _cache[id]
	var s: AudioStreamWAV
	match id:
		"whistle": s = _make_whistle()
		"jet": s = _make_jet()
		"click": s = _make_hit(0.09, 330.0, 170.0, 0.018, 0.55, 0.004)
		"thud": s = _make_hit(0.32, 130.0, 48.0, 0.06, 1.0, 0.02)
		"blast": s = _make_hit(1.8, 90.0, 26.0, 0.42, 1.0, 0.33)
		"bye_chime": s = _make_tone([784.0, 988.0, 1175.0, 1568.0, 1175.0, 1568.0], 0.15, 0.4)
		"hover": s = _make_tone([900.0], 0.02, 0.2)
		"buy": s = _make_tone([660.0, 990.0], 0.09, 0.45)
		"capture": s = _make_tone([523.0, 659.0, 784.0], 0.14, 0.5)
		"lost": s = _make_tone([784.0, 587.0, 440.0], 0.16, 0.5)
		"alert": s = _make_tone([880.0, 0.0, 880.0], 0.08, 0.45)
		"radio": s = _make_radio()
		_: s = _make_tone([440.0], 0.1, 0.3)
	_cache[id] = s
	return s

## Block knock: falling thump plus a burst of filtered noise.
static func _make_hit(dur: float, f0: float, f1: float, tau: float, vol: float, ntau: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array(); out.resize(n)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		ph += TAU * lerpf(f1, f0, exp(-t / (tau * 0.5))) / RATE
		lp = lerpf(lp, randf_range(-1.0, 1.0), lerpf(0.08, 0.6, exp(-t / (ntau * 0.6))))
		out[i] = tanh((sin(ph) * exp(-t / tau) * 1.3 + lp * exp(-t / ntau) * 1.1) * 1.4) * vol * 0.8
	return _wav(out)

static func _make_tone(freqs: Array, each: float, vol: float) -> AudioStreamWAV:
	var n := int(each * RATE)
	var out := PackedFloat32Array()
	out.resize(n * freqs.size())
	for k in freqs.size():
		var f: float = freqs[k]
		for i in n:
			var t := float(i) / RATE
			var env := minf(1.0, t * 200.0) * (1.0 - float(i) / n)
			var v := 0.0
			if f > 0.0: v = (sin(TAU * f * t) * 0.7 + sin(TAU * f * 2.0 * t) * 0.2) * env * vol
			out[k * n + i] = v
	return _wav(out)

static func _make_whistle() -> AudioStreamWAV:
	var dur := 1.7
	var n := int(dur * RATE)
	var out := PackedFloat32Array(); out.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / n
		var f := lerpf(2100.0, 520.0, t * t * 0.4 + t * 0.6)
		ph += TAU * f / RATE
		var env := minf(1.0, t * 6.0) * (0.35 + 0.65 * t)
		out[i] = (sin(ph) * 0.6 + (randf() - 0.5) * 0.25) * env * 0.55
	return _wav(out)

static func _make_jet() -> AudioStreamWAV:
	var dur := 4.0
	var n := int(dur * RATE)
	var out := PackedFloat32Array(); out.resize(n)
	var lp := 0.0; var lp2 := 0.0
	for i in n:
		var t := float(i) / n
		var white := randf() * 2.0 - 1.0
		lp += (white - lp) * 0.18
		lp2 += (lp - lp2) * 0.05
		var whine := sin(TAU * (1800.0 - 900.0 * t) * float(i) / RATE) * 0.08
		var env := sin(t * PI)
		env = pow(env, 0.6)
		out[i] = (lp * 1.4 + lp2 * 2.5 + whine) * env * 0.9
	return _wav(out)

static func _make_radio() -> AudioStreamWAV:
	var dur := 0.25
	var n := int(dur * RATE)
	var out := PackedFloat32Array(); out.resize(n)
	for i in n:
		var t := float(i) / n
		out[i] = (randf() - 0.5) * 0.4 * (1.0 - t) + sin(TAU * 1200.0 * float(i) / RATE) * 0.15 * (1.0 - t)
	return _wav(out)

static var _pool3: Array = []
static var _pool2: Array = []
## A silent player from the pool; a new one while the pool is small, else the oldest.
static func _free(pool: Array, make: Callable, most: int) -> Node:
	for i in range(pool.size() - 1, -1, -1):
		if not is_instance_valid(pool[i]) or not pool[i].is_inside_tree(): pool.remove_at(i)
	for i in pool.size():
		if not pool[i].playing: return pool[i]
	if pool.size() < most:
		var n: Node = make.call()
		U.root.add_child(n)
		pool.append(n)
		return n
	var o = pool.pop_front()
	pool.append(o)
	return o

## Fire-and-forget 3D sound.
static func play3d(id: String, pos: Vector3, vol_db := 0.0, max_dist := 900.0, pitch := 1.0) -> AudioStreamPlayer3D:
	if U.root == null or not U.root.is_inside_tree(): return null
	var p: AudioStreamPlayer3D = _free(_pool3, func(): return AudioStreamPlayer3D.new(), 20)
	p.stream = stream(id)
	p.volume_db = vol_db
	p.max_distance = max_dist
	p.unit_size = 40.0
	p.pitch_scale = pitch
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	p.global_position = pos
	p.play()
	return p

## Fire-and-forget UI sound (always plays, even while paused).
static func ui(id: String, vol_db := -8.0, pitch := 1.0) -> void:
	if U.root == null or not U.root.is_inside_tree(): return
	var p: AudioStreamPlayer = _free(_pool2, func(): return AudioStreamPlayer.new(), 12)
	p.stream = stream(id)
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	p.play()
