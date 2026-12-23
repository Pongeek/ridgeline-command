class_name SfxGen
## OWNER: combat agent. Procedural sound synthesis: every clip is built from code as an AudioStreamWAV.
## Layers: transient click, filtered noise blasts, pitched "boom" sweeps, crackle grains, echo taps, soft clip.
## SfxGen.build_all() -> Dictionary key -> Array[AudioStreamWAV] (variants). Safe to run on a worker thread.

const SR := 44100
const SR_LOW := 32000

# ---------------------------------------------------------------- tiny DSP kit
## Exponential envelope helper: value at t for attack a and decay tau.
static func _env(t: float, att: float, tau: float) -> float:
	if t < 0.0: return 0.0
	if t < att: return t / att
	return exp(-(t - att) / tau)

## Filtered noise burst. Low-pass cutoff glides from lp0 to lp1 over `glide` seconds, optional high-pass.
static func noise(buf: PackedFloat32Array, sr: int, start: float, length: float, amp: float, att: float, tau: float,
		lp0: float, lp1: float, glide: float, hp := 0.0, rng: RandomNumberGenerator = null) -> void:
	var n := buf.size()
	var i0 := int(start * sr)
	var i1 := mini(n, i0 + int(length * sr))
	var y := 0.0
	var y2 := 0.0
	var hy := 0.0
	var ah := 1.0 - exp(-TAU * maxf(hp, 1.0) / sr)
	var r := rng if rng != null else RandomNumberGenerator.new()
	for i in range(maxi(i0, 0), i1):
		var t := float(i - i0) / sr
		var g := clampf(t / maxf(glide, 0.001), 0.0, 1.0)
		var fc := lp0 * pow(lp1 / lp0, g)
		var a := 1.0 - exp(-TAU * fc / sr)
		var x := r.randf() * 2.0 - 1.0
		y += a * (x - y)
		y2 += a * (y - y2)          # 2-pole for smoother roll-off
		var o := y2
		if hp > 0.0:
			hy += ah * (o - hy)
			o = o - hy
		buf[i] += o * amp * _env(t, att, tau) * (1.0 + (fc / 4000.0) * 0.0)

## Sine sweep "boom" from f0 to f1 (exponential glide over `glide`), decaying.
static func boom(buf: PackedFloat32Array, sr: int, start: float, length: float, amp: float, att: float, tau: float,
		f0: float, f1: float, glide: float, drive := 1.0) -> void:
	var n := buf.size()
	var i0 := int(start * sr)
	var i1 := mini(n, i0 + int(length * sr))
	var ph := 0.0
	for i in range(maxi(i0, 0), i1):
		var t := float(i - i0) / sr
		var g := clampf(t / maxf(glide, 0.001), 0.0, 1.0)
		var f := f0 * pow(f1 / f0, g)
		ph += TAU * f / sr
		var s := sin(ph)
		if drive > 1.0: s = tanh(s * drive) / tanh(drive)
		buf[i] += s * amp * _env(t, att, tau)

## Short broadband click (the mechanical / muzzle transient).
static func click(buf: PackedFloat32Array, sr: int, start: float, amp: float, len_ms := 1.5, hp := 1500.0, rng: RandomNumberGenerator = null) -> void:
	noise(buf, sr, start, len_ms * 0.004, amp, 0.00005, len_ms * 0.001, 16000.0, 9000.0, 0.002, hp, rng)

## Metallic ring: a few inharmonic partials.
static func ring(buf: PackedFloat32Array, sr: int, start: float, amp: float, f: float, tau: float, partials := [1.0, 1.51, 2.27, 3.03]) -> void:
	var n := buf.size()
	var i0 := int(start * sr)
	var i1 := mini(n, i0 + int(tau * 6.0 * sr))
	for i in range(maxi(i0, 0), i1):
		var t := float(i - i0) / sr
		var s := 0.0
		var k := 1.0
		for p in partials:
			s += sin(TAU * f * p * t) * k * exp(-t / (tau / (1.0 + (p - 1.0) * 0.6)))
			k *= 0.62
		buf[i] += s * amp

## Random sparse grains (crackle, gravel, debris).
static func grains(buf: PackedFloat32Array, sr: int, start: float, length: float, count: int, amp: float, lp: float, decay_density: float,
		rng: RandomNumberGenerator, grain_ms := 4.0, hp := 300.0) -> void:
	for k in count:
		var u := rng.randf()
		var t := start + length * pow(u, decay_density)
		var a := amp * rng.randf_range(0.3, 1.0) * (1.0 - (t - start) / maxf(length, 0.001) * 0.7)
		noise(buf, sr, t, grain_ms * 0.003, a, 0.0002, grain_ms * 0.001 * rng.randf_range(0.5, 1.5), lp, lp * 0.6, 0.01, hp, rng)

## Echo taps: delayed, darker copies (outdoor slap-back off hills/buildings).
static func echo(buf: PackedFloat32Array, sr: int, taps: Array) -> void:
	var src := buf.duplicate()
	for tp in taps:
		var d := int(float(tp[0]) * sr)
		var g: float = tp[1]
		var a := 1.0 - exp(-TAU * float(tp[2]) / sr)
		var y := 0.0
		for i in range(d, buf.size()):
			y += a * (src[i - d] - y)
			buf[i] += y * g

## DC removal + soft clip + normalize to peak.
static func finish(buf: PackedFloat32Array, drive := 1.6, peak := 0.92, fade_ms := 30.0, sr := SR) -> void:
	var px := 0.0
	var py := 0.0
	for i in buf.size():
		var x := buf[i]
		var y := x - px + 0.995 * py
		px = x; py = y
		buf[i] = y
	var m := 0.0001
	for i in buf.size(): m = maxf(m, absf(buf[i]))
	var td := tanh(drive)
	for i in buf.size():
		buf[i] = tanh(buf[i] / m * drive) / td * peak
	var f := int(fade_ms * 0.001 * sr)
	var n := buf.size()
	for i in mini(f, n):
		buf[n - 1 - i] *= float(i) / f

static func to_wav(buf: PackedFloat32Array, sr: int, loop := false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(buf.size() * 2)
	for i in buf.size():
		bytes.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = sr
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = buf.size()
	return w

## Make the end flow into the start: generate len+xf, crossfade tail over head, keep len.
static func seamless(buf: PackedFloat32Array, keep: int) -> PackedFloat32Array:
	var xf := buf.size() - keep
	var out := buf.slice(0, keep)
	for i in xf:
		var a := float(i) / xf
		out[i] = buf[keep + i] * (1.0 - a) + out[i] * a
	return out

static func _buf(sec: float, sr: int) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(sec * sr))
	return b

## Diffuse tail: the first moments of the sound come back many times, darker and quieter (hills, walls, forest).
static func diffuse(buf: PackedFloat32Array, sr: int, count: int, first: float, last: float, amp: float, rng: RandomNumberGenerator) -> void:
	var m := mini(int(0.07 * sr), buf.size())
	var bands: Array = []
	for fc in [2600.0, 1300.0, 650.0]:
		var a := 1.0 - exp(-TAU * fc / sr)
		var y := 0.0
		var y2 := 0.0
		var o := PackedFloat32Array()
		o.resize(m)
		for i in m:
			y += a * (buf[i] - y)
			y2 += a * (y - y2)
			o[i] = y2 * minf(1.0, float(m - i) / (m * 0.3))
		bands.append(o)
	for k in count:
		var u := float(k + rng.randf()) / count
		var at := int((first + (last - first) * u * u) * sr)
		var g := amp * exp(-3.4 * u) * (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(0.6, 1.1)
		var o: PackedFloat32Array = bands[mini(2, int(u * 3.6))]
		for i in m:
			if at + i >= buf.size(): break
			buf[at + i] += o[i] * g

# ---------------------------------------------------------------- recipes
## Gunshot built from class parameters. Distinct character per weapon class.
static func gunshot(p: Dictionary, rng: RandomNumberGenerator) -> AudioStreamWAV:
	var sr := SR
	var b := _buf(p.len, sr)
	click(b, sr, 0.0, p.click, 1.2, 2000.0, rng)
	# supersonic snap layered at the muzzle (rifles)
	if p.get("snap", 0.0) > 0.0:
		noise(b, sr, 0.0, 0.03, p.snap, 0.0001, 0.004, 14000.0, 6000.0, 0.01, 2500.0, rng)
	# muzzle blast: bright noise that darkens fast
	noise(b, sr, 0.0005, p.blast_tau * 8.0, p.blast * 1.25, 0.0004, p.blast_tau, p.lp0, p.lp1, p.blast_tau * 2.5, 60.0, rng)
	# chest-punch boom
	boom(b, sr, 0.0, p.boom_tau * 7.0, p.boom * 0.95, 0.001, p.boom_tau, p.f0, p.f1, p.boom_tau * 1.5, 2.8)
	boom(b, sr, 0.002, 0.3, p.boom * 0.5, 0.002, p.boom_tau * 1.5, p.f0 * 0.6, 34.0, 0.06, 1.5)      # felt more than heard
	# hard crunch in the first milliseconds
	noise(b, sr, 0.0, 0.05, 0.9, 0.0002, 0.007, 5200.0, 1800.0, 0.012, 500.0, rng)
	# mid "body" around 300-900 Hz (gives each class its colour)
	noise(b, sr, 0.001, p.boom_tau * 5.0, p.mid * 1.3, 0.002, p.boom_tau * 0.7, p.mid_f * 2.0, p.mid_f, p.boom_tau, p.mid_f * 0.5, rng)
	# mechanical action (bolt / feed) a few ms later
	if p.get("mech", 0.0) > 0.0:
		click(b, sr, p.get("mech_t", 0.03), p.mech, 2.5, 1200.0, rng)
		ring(b, sr, p.get("mech_t", 0.03), p.mech * 0.15, 2600.0 * rng.randf_range(0.9, 1.1), 0.012)
	# outdoor tail (diffuse reflections)
	diffuse(b, sr, 46, 0.035, p.len * 0.8, p.tail * 1.5, rng)
	noise(b, sr, 0.02, p.len, p.tail * 0.5, 0.05, p.tail_tau, p.tail_lp, p.tail_lp * 0.4, p.tail_tau * 2.0, 50.0, rng)
	echo(b, sr, p.get("echo", [[0.13, 0.22, 1400.0], [0.29, 0.12, 900.0]]))
	finish(b, p.get("drive", 1.8) * 1.35, 0.97, 60.0, sr)
	return to_wav(b, sr)

static func gun_params() -> Dictionary:
	return {
		"rifle": {len = 1.2, click = 1.0, snap = 0.7, blast = 1.0, blast_tau = 0.022, lp0 = 11000.0, lp1 = 1600.0,
			boom = 0.85, boom_tau = 0.055, f0 = 160.0, f1 = 52.0, mid = 0.45, mid_f = 700.0, mech = 0.25, mech_t = 0.028,
			tail = 0.22, tail_tau = 0.28, tail_lp = 1300.0, drive = 2.0},
		"marksman": {len = 1.7, click = 1.0, snap = 0.9, blast = 1.0, blast_tau = 0.03, lp0 = 10000.0, lp1 = 1100.0,
			boom = 1.0, boom_tau = 0.085, f0 = 130.0, f1 = 42.0, mid = 0.5, mid_f = 520.0, mech = 0.18, mech_t = 0.04,
			tail = 0.3, tail_tau = 0.45, tail_lp = 1000.0, drive = 2.3,
			echo = [[0.16, 0.28, 1200.0], [0.38, 0.16, 800.0], [0.7, 0.08, 600.0]]},
		"mg": {len = 1.3, click = 0.9, snap = 0.6, blast = 1.0, blast_tau = 0.028, lp0 = 9000.0, lp1 = 1200.0,
			boom = 1.0, boom_tau = 0.07, f0 = 120.0, f1 = 46.0, mid = 0.6, mid_f = 430.0, mech = 0.35, mech_t = 0.022,
			tail = 0.26, tail_tau = 0.32, tail_lp = 1100.0, drive = 2.4},
		"smg": {len = 0.75, click = 0.8, snap = 0.0, blast = 0.9, blast_tau = 0.016, lp0 = 7000.0, lp1 = 1400.0,
			boom = 0.75, boom_tau = 0.04, f0 = 190.0, f1 = 85.0, mid = 0.55, mid_f = 950.0, mech = 0.4, mech_t = 0.018,
			tail = 0.16, tail_tau = 0.16, tail_lp = 1500.0, drive = 1.9,
			echo = [[0.11, 0.18, 1500.0], [0.24, 0.08, 900.0]]},
		"pistol": {len = 0.8, click = 1.0, snap = 0.0, blast = 0.95, blast_tau = 0.014, lp0 = 8000.0, lp1 = 1700.0,
			boom = 0.7, boom_tau = 0.035, f0 = 220.0, f1 = 95.0, mid = 0.5, mid_f = 1100.0, mech = 0.45, mech_t = 0.02,
			tail = 0.15, tail_tau = 0.18, tail_lp = 1600.0, drive = 1.7,
			echo = [[0.12, 0.2, 1500.0], [0.27, 0.09, 900.0]]},
		"heli_gun": {len = 1.6, click = 0.8, snap = 0.3, blast = 1.0, blast_tau = 0.04, lp0 = 6000.0, lp1 = 600.0,
			boom = 1.0, boom_tau = 0.12, f0 = 95.0, f1 = 36.0, mid = 0.6, mid_f = 320.0, mech = 0.3, mech_t = 0.03,
			tail = 0.3, tail_tau = 0.5, tail_lp = 800.0, drive = 2.6,
			echo = [[0.18, 0.3, 900.0], [0.42, 0.18, 600.0]]},
	}

static func cannon(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var sr := SR_LOW
	var b := _buf(3.4, sr)
	click(b, sr, 0.0, 1.0, 2.0, 800.0, rng)
	noise(b, sr, 0.0, 0.8, 1.0, 0.001, 0.09, 5000.0, 250.0, 0.25, 30.0, rng)
	boom(b, sr, 0.0, 2.0, 1.2, 0.002, 0.33, 75.0, 24.0, 0.5, 3.0)
	boom(b, sr, 0.0, 1.0, 0.5, 0.002, 0.12, 150.0, 60.0, 0.15, 2.0)
	noise(b, sr, 0.02, 3.3, 0.55, 0.08, 0.9, 260.0, 90.0, 1.5, 20.0, rng)       # rolling rumble
	grains(b, sr, 0.05, 0.6, 30, 0.12, 2500.0, 1.6, rng, 5.0)
	echo(b, sr, [[0.35, 0.35, 500.0], [0.8, 0.22, 350.0], [1.4, 0.12, 250.0]])
	finish(b, 3.0, 0.98, 120.0, sr)
	return to_wav(b, sr)

static func rocket(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var sr := SR
	var b := _buf(1.9, sr)
	click(b, sr, 0.0, 0.8, 3.0, 600.0, rng)
	boom(b, sr, 0.0, 0.5, 0.7, 0.001, 0.07, 110.0, 45.0, 0.1, 2.0)
	noise(b, sr, 0.0, 0.25, 0.9, 0.001, 0.05, 6000.0, 900.0, 0.1, 80.0, rng)
	# whoosh: band of noise sweeping up while it leaves
	noise(b, sr, 0.02, 1.85, 0.75, 0.06, 0.55, 700.0, 3200.0, 1.2, 350.0, rng)
	noise(b, sr, 0.02, 1.85, 0.35, 0.03, 0.8, 300.0, 200.0, 1.0, 40.0, rng)
	grains(b, sr, 0.03, 1.2, 60, 0.08, 4000.0, 1.3, rng, 2.0, 1200.0)
	echo(b, sr, [[0.2, 0.2, 1200.0]])
	finish(b, 1.8, 0.92, 120.0, sr)
	return to_wav(b, sr)

static func explosion(rng: RandomNumberGenerator, big: bool) -> AudioStreamWAV:
	var sr := SR_LOW
	var L := 5.0 if big else 3.4
	var b := _buf(L, sr)
	click(b, sr, 0.0, 1.0, 3.0, 400.0, rng)
	noise(b, sr, 0.0, 1.5, 1.0, 0.001, 0.16 if not big else 0.26, 4500.0, 160.0, 0.5, 20.0, rng)
	boom(b, sr, 0.0, L, 1.3, 0.003, 0.45 if not big else 0.7, 62.0 if not big else 50.0, 22.0, 0.8, 3.5)
	diffuse(b, sr, 40, 0.09, L * 0.7, 0.5, rng)
	noise(b, sr, 0.01, L, 0.7, 0.05, 1.1 if not big else 1.8, 220.0, 70.0, 2.0, 18.0, rng)   # long rumble
	grains(b, sr, 0.04, 1.4 if not big else 2.4, 90 if not big else 160, 0.2, 3000.0, 1.8, rng, 6.0, 250.0)   # debris crackle
	grains(b, sr, 0.3, 2.0, 40, 0.07, 1500.0, 1.2, rng, 10.0, 150.0)     # falling dirt
	echo(b, sr, [[0.4, 0.4, 400.0], [0.95, 0.25, 300.0], [1.7, 0.14, 220.0]])
	finish(b, 3.2, 0.99, 200.0, sr)
	return to_wav(b, sr)

static func crack(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var sr := SR
	var b := _buf(0.35, sr)
	# N-wave: sharp rise, linear fall through zero, sharp return
	var n1 := int(0.00025 * sr)
	var n2 := int(0.0016 * sr)
	for i in n1: b[i] += float(i) / n1
	for i in n2: b[n1 + i] += 1.0 - 2.0 * float(i) / n2
	for i in n1: b[n1 + n2 + i] += -1.0 + float(i) / n1
	noise(b, sr, 0.0, 0.02, 0.6, 0.0001, 0.003, 16000.0, 9000.0, 0.01, 3000.0, rng)
	noise(b, sr, 0.001, 0.3, 0.22, 0.004, 0.05, 6000.0, 2500.0, 0.1, 1800.0, rng)    # whizz
	echo(b, sr, [[0.07, 0.25, 3000.0], [0.15, 0.12, 2000.0]])
	finish(b, 1.5, 0.95, 30.0, sr)
	return to_wav(b, sr)

static func whiz(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var sr := SR
	var b := _buf(0.35, sr)
	noise(b, sr, 0.0, 0.35, 0.8, 0.08, 0.06, 2600.0, 1400.0, 0.3, 900.0, rng)
	finish(b, 1.3, 0.8, 40.0, sr)
	return to_wav(b, sr)

static func impact(rng: RandomNumberGenerator, surface: String) -> AudioStreamWAV:
	var sr := SR
	var b := _buf(0.45, sr)
	match surface:
		"stone":
			click(b, sr, 0.0, 1.0, 1.5, 2500.0, rng)
			noise(b, sr, 0.0, 0.12, 0.8, 0.0003, 0.012, 9000.0, 2500.0, 0.03, 600.0, rng)
			grains(b, sr, 0.005, 0.25, 14, 0.25, 6000.0, 1.5, rng, 2.0, 1500.0)
		"metal":
			click(b, sr, 0.0, 1.0, 1.0, 3000.0, rng)
			ring(b, sr, 0.0, 0.55, rng.randf_range(1700.0, 2600.0), 0.07)
			ring(b, sr, 0.0, 0.25, rng.randf_range(3800.0, 5200.0), 0.04)
		"wood":
			click(b, sr, 0.0, 0.7, 2.0, 800.0, rng)
			boom(b, sr, 0.0, 0.12, 0.6, 0.0005, 0.018, 520.0, 300.0, 0.02)
			noise(b, sr, 0.0, 0.1, 0.5, 0.0005, 0.02, 3000.0, 900.0, 0.03, 300.0, rng)
			grains(b, sr, 0.004, 0.12, 6, 0.2, 3500.0, 1.3, rng, 3.0, 800.0)
		"water":
			boom(b, sr, 0.0, 0.1, 0.5, 0.001, 0.02, 900.0, 300.0, 0.03)
			noise(b, sr, 0.0, 0.4, 0.7, 0.004, 0.07, 5000.0, 1600.0, 0.15, 900.0, rng)
			grains(b, sr, 0.02, 0.35, 25, 0.25, 7000.0, 1.0, rng, 2.0, 2500.0)
		"flesh":
			boom(b, sr, 0.0, 0.2, 1.0, 0.0008, 0.035, 140.0, 60.0, 0.05, 2.0)
			noise(b, sr, 0.0, 0.2, 0.8, 0.001, 0.03, 1800.0, 500.0, 0.06, 120.0, rng)
			noise(b, sr, 0.015, 0.15, 0.35, 0.01, 0.03, 900.0, 600.0, 0.05, 350.0, rng)  # wet squelch
			click(b, sr, 0.0, 0.5, 1.0, 1500.0, rng)
		"ricochet":
			click(b, sr, 0.0, 1.0, 1.0, 2500.0, rng)
			var n := b.size()
			var ph := 0.0
			var f0 := rng.randf_range(2600.0, 4200.0)
			for i in n:
				var t := float(i) / sr
				var f := f0 * (1.0 - t * 1.3) + 60.0 * sin(t * 70.0)
				ph += TAU * maxf(f, 300.0) / sr
				b[i] += sin(ph) * 0.45 * exp(-t / 0.13) * minf(t / 0.004, 1.0)
		_:  # dirt
			click(b, sr, 0.0, 0.5, 2.0, 600.0, rng)
			boom(b, sr, 0.0, 0.15, 0.6, 0.0008, 0.02, 260.0, 110.0, 0.03, 1.5)
			noise(b, sr, 0.0, 0.2, 0.7, 0.001, 0.03, 4000.0, 900.0, 0.05, 150.0, rng)
			grains(b, sr, 0.01, 0.3, 18, 0.2, 3000.0, 1.6, rng, 3.0, 500.0)
	finish(b, 1.5, 0.9, 30.0, sr)
	return to_wav(b, sr)

static func small(rng: RandomNumberGenerator, kind: String) -> AudioStreamWAV:
	var sr := SR
	var b: PackedFloat32Array
	match kind:
		"click":      # dry fire / selector
			b = _buf(0.12, sr)
			click(b, sr, 0.0, 0.8, 1.0, 2000.0, rng)
			ring(b, sr, 0.0, 0.2, 3100.0, 0.006)
			click(b, sr, 0.012, 0.5, 1.0, 2500.0, rng)
		"mag_out":
			b = _buf(0.45, sr)
			click(b, sr, 0.0, 0.7, 2.0, 1500.0, rng)
			ring(b, sr, 0.0, 0.15, 2200.0, 0.01)
			noise(b, sr, 0.03, 0.3, 0.3, 0.02, 0.07, 2500.0, 1500.0, 0.1, 500.0, rng)   # slide
		"mag_in":
			b = _buf(0.35, sr)
			noise(b, sr, 0.0, 0.08, 0.3, 0.01, 0.03, 2500.0, 1500.0, 0.05, 500.0, rng)
			click(b, sr, 0.07, 1.0, 2.5, 900.0, rng)
			boom(b, sr, 0.07, 0.06, 0.4, 0.0005, 0.01, 400.0, 250.0, 0.02)
			ring(b, sr, 0.07, 0.2, 1900.0, 0.012)
		"bolt":
			b = _buf(0.45, sr)
			click(b, sr, 0.0, 0.8, 2.0, 1200.0, rng)
			noise(b, sr, 0.01, 0.1, 0.35, 0.005, 0.03, 4000.0, 2000.0, 0.05, 800.0, rng)
			click(b, sr, 0.13, 1.0, 2.5, 1000.0, rng)
			ring(b, sr, 0.13, 0.25, 2400.0, 0.015)
			boom(b, sr, 0.13, 0.05, 0.3, 0.0005, 0.01, 350.0, 200.0, 0.02)
		"reload":
			b = _buf(0.6, sr)
			click(b, sr, 0.0, 0.9, 2.5, 900.0, rng)
			ring(b, sr, 0.0, 0.2, 1900.0, 0.012)
			click(b, sr, 0.25, 0.8, 2.0, 1200.0, rng)
			click(b, sr, 0.36, 1.0, 2.5, 1000.0, rng)
			ring(b, sr, 0.36, 0.25, 2400.0, 0.015)
		"grenade":    # grenade bounce clink
			b = _buf(0.3, sr)
			click(b, sr, 0.0, 0.7, 1.0, 1500.0, rng)
			ring(b, sr, 0.0, 0.5, rng.randf_range(1500.0, 2000.0), 0.03)
			boom(b, sr, 0.0, 0.08, 0.4, 0.0005, 0.012, 260.0, 160.0, 0.02)
		"pin":
			b = _buf(0.3, sr)
			ring(b, sr, 0.0, 0.3, 4200.0, 0.02)
			click(b, sr, 0.08, 0.6, 1.0, 2500.0, rng)
			ring(b, sr, 0.08, 0.35, 3300.0, 0.03)
		"glass":
			b = _buf(1.1, sr)
			noise(b, sr, 0.0, 0.09, 0.7, 0.0004, 0.016, 7000.0, 3000.0, 0.03, 900.0, rng)
			for k in 26:
				var u := rng.randf()
				ring(b, sr, 0.01 + 0.65 * u * u, rng.randf_range(0.05, 0.22) * (1.0 - u * 0.6), rng.randf_range(2300.0, 7200.0), rng.randf_range(0.015, 0.07))
			grains(b, sr, 0.03, 0.8, 40, 0.3, 7000.0, 1.8, rng, 2.0, 1800.0)
		"debris":
			b = _buf(1.2, sr)
			grains(b, sr, 0.0, 1.1, 70, 0.5, 3500.0, 1.7, rng, 6.0, 200.0)
			noise(b, sr, 0.0, 1.1, 0.3, 0.02, 0.35, 900.0, 300.0, 0.6, 60.0, rng)
		"step":
			b = _buf(0.25, sr)
			boom(b, sr, 0.0, 0.1, 0.55, 0.002, 0.018, 110.0, 70.0, 0.03)
			noise(b, sr, 0.0, 0.18, 0.5, 0.006, 0.035, 2600.0, 1200.0, 0.06, 200.0, rng)
			grains(b, sr, 0.005, 0.12, 8, 0.25, 4500.0, 1.2, rng, 2.0, 1500.0)
		"step_hard":
			b = _buf(0.22, sr)
			click(b, sr, 0.0, 0.5, 2.0, 700.0, rng)
			boom(b, sr, 0.0, 0.08, 0.4, 0.001, 0.012, 180.0, 120.0, 0.02)
			grains(b, sr, 0.004, 0.08, 6, 0.2, 6000.0, 1.0, rng, 1.5, 2000.0)
		"flesh":
			return impact(rng, "flesh")
		"body_fall":
			b = _buf(0.6, sr)
			boom(b, sr, 0.0, 0.3, 0.9, 0.003, 0.06, 90.0, 50.0, 0.08, 1.5)
			noise(b, sr, 0.0, 0.4, 0.5, 0.004, 0.08, 1500.0, 500.0, 0.1, 80.0, rng)
			boom(b, sr, 0.12, 0.2, 0.4, 0.003, 0.04, 120.0, 70.0, 0.05)
			click(b, sr, 0.09, 0.3, 2.0, 1500.0, rng)   # gear rattle
		"bandage":
			b = _buf(0.7, sr)
			noise(b, sr, 0.0, 0.7, 0.5, 0.08, 0.25, 6000.0, 3000.0, 0.3, 1500.0, rng)
			grains(b, sr, 0.0, 0.6, 30, 0.2, 7000.0, 1.0, rng, 1.0, 3000.0)
		"heartbeat":
			b = _buf(0.9, sr)
			boom(b, sr, 0.0, 0.2, 1.0, 0.005, 0.04, 55.0, 40.0, 0.05)
			boom(b, sr, 0.22, 0.2, 0.7, 0.005, 0.04, 50.0, 38.0, 0.05)
		"hitmark":
			b = _buf(0.08, sr)
			noise(b, sr, 0.0, 0.05, 0.9, 0.0002, 0.006, 3600.0, 900.0, 0.01, 350.0, rng)      # dry smack, no beep
			boom(b, sr, 0.0, 0.06, 0.7, 0.0004, 0.011, 420.0, 170.0, 0.012, 1.5)
		"kill":       # low thump with a bright two-note confirm on top
			b = _buf(0.45, sr)
			boom(b, sr, 0.0, 0.35, 1.2, 0.001, 0.07, 130.0, 38.0, 0.06, 2.4)
			noise(b, sr, 0.0, 0.12, 0.8, 0.0004, 0.02, 2600.0, 420.0, 0.05, 120.0, rng)
			grains(b, sr, 0.01, 0.12, 9, 0.35, 2600.0, 1.2, rng, 5.0, 300.0)
			ring(b, sr, 0.03, 0.16, 392.0, 0.10, [1.0, 2.0])
		"headshot":   # cracked bell and a wet snap
			b = _buf(0.35, sr)
			ring(b, sr, 0.0, 0.6, 2350.0, 0.05, [1.0, 1.48, 2.1])
			noise(b, sr, 0.004, 0.07, 0.7, 0.0005, 0.014, 5200.0, 900.0, 0.03, 250.0, rng)
			boom(b, sr, 0.0, 0.08, 0.5, 0.0005, 0.016, 300.0, 110.0, 0.02)
		"thunder":
			b = _buf(4.0, sr)
			noise(b, sr, 0.0, 0.5, 0.9, 0.004, 0.12, 3800.0, 700.0, 0.12, 60.0, rng)
			for k in 7: noise(b, sr, 0.1 + k * 0.42 + rng.randf() * 0.2, 1.3, rng.randf_range(0.35, 0.8) * (1.0 - k * 0.1), 0.05, 0.5, 420.0, 70.0, 0.5, 20.0, rng)
		"thoomp":     # grenade or mortar leaving the tube
			b = _buf(0.4, sr)
			boom(b, sr, 0.0, 0.35, 1.0, 0.002, 0.07, 210.0, 70.0, 0.05, 1.8)
			noise(b, sr, 0.0, 0.18, 0.4, 0.001, 0.04, 1500.0, 260.0, 0.05, 90.0, rng)
		"punch":      # sub thump layered under the player's own shots
			b = _buf(0.22, sr)
			boom(b, sr, 0.0, 0.22, 1.2, 0.0008, 0.05, 105.0, 34.0, 0.05, 2.6)
			noise(b, sr, 0.0, 0.04, 0.35, 0.0002, 0.008, 2400.0, 500.0, 0.015, 120.0, rng)
		"breath":
			b = _buf(1.2, sr)
			noise(b, sr, 0.0, 1.2, 0.5, 0.35, 0.3, 1400.0, 900.0, 0.6, 250.0, rng)
		"tinnitus":
			b = _buf(3.0, sr)
			for i in b.size():
				var t := float(i) / sr
				b[i] = sin(TAU * 3800.0 * t) * 0.3 * minf(t / 0.05, 1.0) * exp(-t / 1.2)
		_:
			b = _buf(0.1, sr)
			click(b, sr, 0.0, 0.5, 1.0, 1500.0, rng)
	finish(b, 1.3, 0.9, 20.0, sr)
	return to_wav(b, sr)

# ---------------------------------------------------------------- loops
static func loop_clip(rng: RandomNumberGenerator, kind: String) -> AudioStreamWAV:
	var sr := 22050
	var L := 2.0
	var xf := 0.25
	var b := _buf(L + xf, sr)
	var n := b.size()
	match kind:
		"engine_tank":
			# diesel: 32 Hz firing with harmonics, rough combustion noise, track clatter at 9 Hz
			var y := 0.0
			for i in n:
				var t := float(i) / sr
				var s := 0.0
				for h in range(1, 9):
					s += sin(TAU * 32.0 * h * t + h * 0.7) / h
				var pulse := 0.6 + 0.4 * maxf(0.0, sin(TAU * 32.0 * t))
				y += 0.03 * ((rng.randf() * 2.0 - 1.0) - y)
				b[i] = s * 0.5 * pulse + y * 2.2 * pulse
			for k in 20:
				var t0 := k / 9.0
				noise(b, sr, t0, 0.06, 0.14, 0.001, 0.012, 2200.0, 1000.0, 0.02, 400.0, rng)
				ring(b, sr, t0 + 0.005, 0.04, 900.0 + rng.randf() * 300.0, 0.01)
		"tracks":
			# track links slapping the road wheels + squeal: 12 Hz clatter
			for k in int((L + xf) * 12.0):
				var t0 := k / 12.0 + rng.randf_range(-0.004, 0.004)
				click(b, sr, t0, 0.6, 3.0, 400.0, rng)
				ring(b, sr, t0, 0.18, 700.0 + rng.randf() * 500.0, 0.02)
				noise(b, sr, t0, 0.05, 0.3, 0.001, 0.015, 2500.0, 900.0, 0.02, 200.0, rng)
			noise(b, sr, 0.0, L + xf, 0.25, 0.0001, 1000.0, 600.0, 600.0, 1.0, 60.0, rng)
			for i in n:
				var t := float(i) / sr
				b[i] += sin(TAU * 1500.0 * t + sin(TAU * 3.0 * t) * 4.0) * 0.03
		"rotor":
			# 4 blades x 5 rev/s = 20 slaps/s, turbine whine, broadband wash
			for k in int((L + xf) * 20.0):
				var t0 := k / 20.0
				boom(b, sr, t0, 0.05, 0.9, 0.002, 0.014, 75.0, 50.0, 0.02, 2.0)
				noise(b, sr, t0, 0.04, 0.5, 0.001, 0.01, 1600.0, 600.0, 0.02, 60.0, rng)
			noise(b, sr, 0.0, L + xf, 0.22, 0.0001, 1000.0, 600.0, 600.0, 1.0, 40.0, rng)
			for i in n:
				var t := float(i) / sr
				b[i] += sin(TAU * 2200.0 * t) * 0.03 + sin(TAU * 4400.0 * t) * 0.01
		"wind":
			L = 4.0
			b = _buf(L + xf, sr)
			n = b.size()
			noise(b, sr, 0.0, L + xf, 1.0, 0.0001, 1000.0, 420.0, 420.0, 1.0, 40.0, rng)
			noise(b, sr, 0.0, L + xf, 0.25, 0.0001, 1000.0, 1800.0, 1800.0, 1.0, 900.0, rng)
			for i in n:
				var t := float(i) / sr
				b[i] *= 0.55 + 0.45 * sin(TAU * 0.25 * t) * sin(TAU * 0.5 * t + 1.0)
		"fire":
			L = 3.0
			b = _buf(L + xf, sr)
			noise(b, sr, 0.0, L + xf, 1.0, 0.0001, 1000.0, 380.0, 380.0, 1.0, 30.0, rng)    # roar
			grains(b, sr, 0.0, L + xf, 160, 0.9, 6000.0, 1.0, rng, 1.2, 1500.0)              # crackle
			grains(b, sr, 0.0, L + xf, 25, 0.7, 2000.0, 1.0, rng, 6.0, 300.0)               # pops
	var keep := int(L * sr)
	var m := 0.0001
	for i in b.size(): m = maxf(m, absf(b[i]))
	for i in b.size(): b[i] = tanh(b[i] / m * 1.4) * 0.8
	var out := seamless(b, keep)
	return to_wav(out, sr, true)

# ---------------------------------------------------------------- all
## Returns key -> Array of AudioStreamWAV variants.
static func build_all() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var d := {}
	var gp := gun_params()
	for k in gp:
		var arr := []
		for v in 3:
			var p: Dictionary = gp[k].duplicate()
			p.boom_tau *= rng.randf_range(0.9, 1.1)
			p.f0 *= rng.randf_range(0.93, 1.07)
			arr.append(gunshot(p, rng))
		d[k] = arr
	d["cannon"] = [cannon(rng), cannon(rng)]
	d["rocket"] = [rocket(rng)]
	d["explosion"] = [explosion(rng, false), explosion(rng, false)]
	d["big_explosion"] = [explosion(rng, true)]
	d["crack"] = [crack(rng), crack(rng)]
	d["whiz"] = [whiz(rng)]
	for s in ["dirt", "stone", "metal", "wood", "water", "flesh", "ricochet"]:
		d["imp_" + s] = [impact(rng, s), impact(rng, s)]
	for s in ["click", "mag_out", "mag_in", "bolt", "reload", "grenade", "pin", "glass", "debris", "step", "step_hard", "body_fall",
			"bandage", "heartbeat", "hitmark", "breath", "tinnitus", "kill", "headshot", "punch", "thoomp", "thunder"]:
		d[s] = [small(rng, s)] if s != "step" and s != "grenade" and s != "debris" and s != "glass" else [small(rng, s), small(rng, s), small(rng, s)]
	for s in ["engine_tank", "tracks", "rotor", "wind", "fire"]:
		d["loop_" + s] = [loop_clip(rng, s)]
	return d

## Defs.Snd id -> clip key.
static func key_of(id: int) -> String:
	match id:
		Defs.Snd.RIFLE: return "rifle"
		Defs.Snd.MARKSMAN: return "marksman"
		Defs.Snd.MG: return "mg"
		Defs.Snd.SMG: return "smg"
		Defs.Snd.PISTOL: return "pistol"
		Defs.Snd.CANNON: return "cannon"
		Defs.Snd.ROCKET: return "rocket"
		Defs.Snd.EXPLOSION: return "explosion"
		Defs.Snd.BIG_EXPLOSION: return "big_explosion"
		Defs.Snd.HELI_GUN: return "heli_gun"
		Defs.Snd.CRACK: return "crack"
		Defs.Snd.IMPACT: return "imp_dirt"
		Defs.Snd.CLICK: return "click"
		Defs.Snd.RELOAD: return "reload"
		Defs.Snd.GRENADE: return "grenade"
		Defs.Snd.DEBRIS: return "debris"
		Defs.Snd.STEP: return "step"
		Defs.Snd.HIT_FLESH: return "imp_flesh"
	return "click"
