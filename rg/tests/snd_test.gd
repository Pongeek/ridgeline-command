extends SceneTree
## Numbers for the gun sounds: peak, clipping, how much is deep, how long it rings.
func _init() -> void:
	var g = load("res://scripts/sfx_gen.gd")
	var rng := RandomNumberGenerator.new(); rng.seed = 3
	for k in ["pistol", "smg", "rifle", "marksman", "mg", "shotgun"]:
		var p: Dictionary = g.gun_params().get(k, {})
		if p.is_empty(): continue
		var w = g.gunshot(p, rng)
		info(k, w)
	for k in ["hitmark", "headshot", "kill", "glass"]: info(k, g.small(rng, k))
	quit()
func info(k: String, w) -> void:
	var b := PackedFloat32Array()
	if w is PackedFloat32Array: b = w
	elif w is AudioStreamWAV:
		var d: PackedByteArray = w.data
		for i in d.size() / 2: b.append(d.decode_s16(i * 2) / 32768.0)
	var sr := 44100.0 if not w is AudioStreamWAV else float(w.mix_rate)
	var pk := 0.0; var clip := 0; var e := 0.0; var lo := 0.0; var y := 0.0; var y2 := 0.0
	var a := 1.0 - exp(-TAU * 160.0 / sr)
	var tail := 0
	for i in b.size():
		var x := b[i]
		pk = maxf(pk, absf(x))
		if absf(x) > 0.985: clip += 1
		y += a * (x - y); y2 += a * (y - y2)
		e += x * x; lo += y2 * y2
		if absf(x) > 0.02: tail = i
	print("%-9s len %.2f s  peak %.2f  clipped %d  rms %.3f  below 160 Hz %d%%  audible %.2f s" % [k, b.size() / sr, pk, clip, sqrt(e / maxf(b.size(), 1)), int(100.0 * lo / maxf(e, 1e-9)), tail / sr])
