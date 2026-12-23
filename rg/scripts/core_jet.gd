class_name CoreJet
extends Node3D
## OWNER: core agent. Airstrike: a fast jet flies a line over the target and drops a stick of bombs.

const SPEED := 165.0
const HALF_LEN := 520.0
const BOMBS := 6
## style -> [count, spacing m, fall s, radius, damage]. See Nations.STRIKES.
const STYLE := {"stick": [6, 9.0, 2.4, 9.0, 420.0], "four": [4, 10.0, 2.4, 9.0, 420.0], "pair": [4, 10.0, 2.4, 9.0, 420.0], "carpet": [14, 12.5, 2.6, 9.5, 430.0],
	"guided": [2, 14.0, 2.4, 11.0, 760.0], "cannon": [2, 26.0, 2.2, 9.0, 420.0], "fire": [8, 8.0, 2.0, 5.5, 140.0], "rockets": [16, 3.2, 0.9, 5.5, 240.0]}

var team := 0
var src = null
var style := "stick"
var _speed := SPEED
var _gun_t := 0.0
var _gun_s := 0.0
var dir := Vector3.FORWARD
var target := Vector3.ZERO
var s := 0.0
var _drops: Array = []     # distance along path where each bomb is released, paired with impact point
var _bombs: Array = []     # {node, from, to, t, dur}
var _start := Vector3.ZERO
var _alt := 90.0
var _snd: AudioStreamPlayer3D
var body: Node3D

func setup(t: int, tgt: Vector3, d: Vector3, source, transport := false, st := "stick") -> void:
	style = st
	if style == "carpet": _speed = 125.0
	team = t
	src = source
	target = tgt
	dir = Vector3(d.x, 0, d.z).normalized()
	if dir.length() < 0.1: dir = Vector3.FORWARD
	_alt = tgt.y + 85.0
	_start = tgt - dir * HALF_LEN
	global_position = Vector3(_start.x, _alt, _start.z)
	U.look_dir(self, dir)
	_build()
	# bombs land on a line through the target, 9 m apart; release ~2.4 s before the jet is overhead
	var fall := 2.4
	var sty: Array = STYLE.get(style, STYLE.stick)
	var cnt := int(sty[0])
	fall = float(sty[2])
	var seek: Array = []
	if style == "guided" and Game.I != null:
		seek = Game.I.enemies_of(team).filter(func(u): return u.spotted and u.global_position.distance_to(tgt) < 40.0)
		seek.sort_custom(func(a, b): return a.kind != Unit.Kind.SOLDIER and b.kind == Unit.Kind.SOLDIER)
	if style == "pair" and Game.I != null: Game.I.events.append({at = Game.I.time + 1.7, kind = "jet", pos = tgt + Vector3(-dir.z, 0, dir.x) * 9.0, team = team, dir = dir, src = src})
	for k in (0 if transport else cnt):
		var impact := tgt + dir * ((k - (cnt - 1) * 0.5) * float(sty[1]))
		if style == "rockets": impact += Vector3(randf_range(-9, 9), 0, randf_range(-9, 9))
		elif style == "carpet": impact += Vector3(randf_range(-5, 5), 0, randf_range(-5, 5))
		if k < seek.size(): impact = seek[k].global_position
		elif style != "guided" and k % 3 == 1 and Game.I != null:
			# spotters talk every third one onto somebody they can see, so a strike is never wasted
			var f = Game.I.spotted_near(team, impact, 16.0)
			if f != null: impact = f.global_position + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
		impact.y = World.height(impact.x, impact.z)
		var along := HALF_LEN + (k - (cnt - 1) * 0.5) * float(sty[1]) - _speed * fall * 0.35
		_drops.append([along, impact, fall, seek[k] if k < seek.size() else null])
	_snd = AudioStreamPlayer3D.new()
	_snd.stream = CoreAudio.stream("jet")
	_snd.max_distance = 1400.0
	_snd.unit_size = 120.0
	_snd.volume_db = 6.0
	_snd.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	add_child(_snd)
	_snd.play(0.6)
	if style == "carpet":
		body.scale = Vector3(2.4, 1.8, 2.0)
		_snd.pitch_scale = 0.7
	_gun_s = HALF_LEN - 45.0 - _speed * 0.5

func _build() -> void:
	# model faces -Z (look_dir), so build the nose toward -Z
	body = Node3D.new()
	add_child(body)
	var grey := Color(0.42, 0.45, 0.48)
	U.box(body, Vector3(1.4, 1.3, 13.0), Vector3(0, 0, 0), grey, 0.55, 0.4)
	U.box(body, Vector3(0.9, 0.7, 2.6), Vector3(0, 0.75, -3.2), Color(0.15, 0.2, 0.25), 0.1, 0.6)   # canopy
	var wing := U.box(body, Vector3(11.0, 0.22, 3.6), Vector3(0, -0.1, 0.6), grey.darkened(0.05), 0.6, 0.3)
	wing.rotation.y = 0.0
	U.box(body, Vector3(4.6, 0.18, 1.8), Vector3(0, 0, 5.6), grey, 0.6, 0.3)                          # tailplane
	U.box(body, Vector3(0.2, 2.4, 2.0), Vector3(0, 1.4, 5.4), grey.darkened(0.08), 0.6, 0.3)          # fin
	U.box(body, Vector3(0.9, 0.5, 0.5), Vector3(0, 0, -6.6), grey.darkened(0.2), 0.4, 0.5)            # nose
	var glow := U.sphere(body, 0.55, Vector3(0, 0, 6.6), Color.WHITE)
	glow.material_override = U.glow(Color(1.0, 0.55, 0.25), 6.0)
	var stripe := U.box(body, Vector3(1.42, 0.2, 2.0), Vector3(0, 0.3, 2.5), Defs.TEAM_MAIN[team].darkened(0.3), 0.6)
	stripe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _process(dt: float) -> void:
	s += _speed * dt
	if style == "cannon": _strafe(dt)
	var p := _start + dir * s
	global_position = Vector3(p.x, _alt, p.z)
	if body != null: body.rotation.z = sin(s * 0.004) * 0.08
	var i := 0
	while i < _drops.size():
		var d: Array = _drops[i]
		if s >= float(d[0]):
			_drop(d[1], d[2], d[3])
			_drops.remove_at(i)
		else:
			i += 1
	i = 0
	while i < _bombs.size():
		var b: Dictionary = _bombs[i]
		b.t = float(b.t) + dt
		var f := clampf(float(b.t) / float(b.dur), 0.0, 1.0)
		var from: Vector3 = b.from
		if b.tgt != null and is_instance_valid(b.tgt) and b.tgt.alive: b.to = b.tgt.global_position
		var to: Vector3 = b.to
		var pos := from.lerp(to, f)
		pos.y = lerpf(from.y, to.y, f * f)
		var n: Node3D = b.node
		if is_instance_valid(n):
			var prev := n.global_position
			n.global_position = pos
			if pos.distance_to(prev) > 0.01: U.look_dir(n, pos - prev)
		if f >= 1.0:
			if is_instance_valid(n): n.queue_free()
			var srcv = src if is_instance_valid(src) else null
			var sty: Array = STYLE.get(style, STYLE.stick)
			if Game.I == null or not Game.I.intercept(team, to):
				Explode.blast(to + Vector3(0, 0.3, 0), float(sty[3]), float(sty[4]), srcv, style != "fire")
				if style == "fire" and Game.I != null:
					if FX.I != null: FX.I.fire_at(to, 26.0, 1.9)
					Game.I.events.append({at = Game.I.time + 0.2, kind = "burn", pos = to, src = srcv, left = 44})
			if FX.I != null:
				var cam := get_viewport().get_camera_3d()
				if cam != null:
					FX.I.shake = maxf(FX.I.shake, 0.9 * clampf(1.0 - cam.global_position.distance_to(to) / 180.0, 0.0, 1.0))
			_bombs.remove_at(i)
		else:
			i += 1
	if s > HALF_LEN * 2.0 and _drops.is_empty() and _bombs.is_empty():
		queue_free()

## Cannon run: shells walk along the ground under the jet, tracers from the nose.
func _strafe(dt: float) -> void:
	if s < _gun_s or s > _gun_s + _speed * 0.72: return
	_gun_t -= dt
	while _gun_t <= 0.0:
		_gun_t += 0.022
		var f := (s - _gun_s) / (_speed * 0.72)
		var side := Vector3(-dir.z, 0, dir.x)
		var p := target + dir * lerpf(-45.0, 45.0, f) + side * randf_range(-4.0, 4.0)
		p.y = World.height(p.x, p.z)
		if Game.I != null and Game.I.intercept(team, p): continue
		if randf() < 0.8: Explode.blast(p + Vector3(0, 0.2, 0), 3.4, 150.0, src if is_instance_valid(src) else null, false)
		elif FX.I != null: FX.I.impact(p, Vector3.UP, "dirt")
		var n := Node3D.new()
		add_sibling(n)
		var m := U.box(n, Vector3(0.16, 0.16, 9.0), Vector3.ZERO, Color.WHITE)
		m.material_override = U.glow(Color(1.0, 0.6, 0.25), 8.0)
		n.global_position = global_position.lerp(p, 0.5)
		U.look_dir(n, p - global_position)
		get_tree().create_timer(0.05).timeout.connect(n.queue_free)
	if FX.I != null and Engine.get_process_frames() % 5 == 0: FX.I.sound(Defs.Snd.HELI_GUN, global_position, 1.6, 0.55)

func _drop(impact: Vector3, fall: float, tgt = null) -> void:
	var n := Node3D.new()
	add_sibling(n)
	U.box(n, Vector3(0.35, 0.35, 1.5), Vector3.ZERO, Color(0.25, 0.27, 0.24), 0.6, 0.3)
	n.global_position = global_position + Vector3(0, -1.2, 0)
	_bombs.append({node = n, from = n.global_position, to = impact, t = 0.0, dur = fall, tgt = tgt})
