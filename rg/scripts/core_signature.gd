class_name CoreSignature
extends Node3D
## The signature support call of each country (see Nations.SIGNS). One node per call; frees itself when done.

var type := ""
var team := 0
var src = null
var pos := Vector3.ZERO
var dir := Vector3.FORWARD
var rad := 40.0
var t := 0.0
var _cd := 0.0
var _drones: Array = []     # {n, tgt, p, v, delay, prop}
var _shots: Array = []      # tracers from the gunship: {n, a, b, t, d}
var _plane: Node3D
var _dome: MeshInstance3D
var _snd: AudioStreamPlayer3D
static var _buzz: AudioStreamWAV

static func call_in(kind: String, tm: int, p: Vector3, d: Vector3, source) -> void:
	var s := CoreSignature.new()
	s.type = kind; s.team = tm; s.pos = p; s.dir = d; s.src = source
	s.rad = float(Nations.SIGNS[kind][3])
	U.root.add_child(s)
	s.global_position = p
	s._begin()

func _s():
	return src if is_instance_valid(src) else null

func _friends() -> Array:
	return Game.I.units_of(team, -1, false).filter(func(u): return u.kind != Unit.Kind.STRUCTURE and u.global_position.distance_to(pos) < rad)

func _foes(only_seen := true) -> Array:
	return Game.I.enemies_of(team).filter(func(u): return u.kind != Unit.Kind.STRUCTURE and u.vehicle == null and (u.spotted or not only_seen) and U.flat(u.global_position - pos).length() < rad)

func _ring(c: Color, d := 2.0) -> void:
	var r := CoreRing.new()
	U.root.add_child(r)
	r.setup(pos, rad, c, d)

func _begin() -> void:
	var g := Game.I
	var col: Color = Defs.TEAM_MAIN[team]
	match type:
		"rockets":
			for i in 44:
				var a := randf() * TAU
				var r := rad * sqrt(randf())
				var p := pos + Vector3(cos(a) * r, 0, sin(a) * r)
				if i % 5 == 0:
					var f = g.spotted_near(team, p, 18.0)
					if f != null: p = f.global_position + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
				var at := g.time + 3.2 + i * 0.12 + randf_range(0.0, 0.25)
				if i % 3 == 0: g.events.append({at = at - 1.5, kind = "whistle_small", pos = p})
				g.events.append({at = at, kind = "shell", pos = p, src = src, team = team, r = 6.5, dmg = 260.0})
			queue_free()
		"creep":
			var side := Vector3(-dir.z, 0, dir.x)
			for row in 9:
				for i in 4:
					var p := pos + dir * (row * 11.0 - 10.0) + side * ((i - 1.5) * 11.0 + randf_range(-3, 3))
					var at := g.time + 3.0 + row * 1.9 + randf_range(0.0, 0.7)
					if i == 0: g.events.append({at = at - 1.5, kind = "whistle", pos = p})
					g.events.append({at = at, kind = "shell", pos = p, src = src, team = team, r = 7.5, dmg = 320.0})
			queue_free()
		"commando":
			var plane := CoreJet.new()
			U.root.add_child(plane)
			plane.setup(team, pos, dir, src, true)
			g.events.append({at = g.time + 2.8, kind = "drop", pos = pos, team = team, dir = dir, squad = Defs.Buy.SPECIAL})
			queue_free()
		"mobilise":
			for i in 2:
				var rp := g.rally_point(team) + g.base_forward(team).cross(Vector3.UP) * (i * 26.0 - 13.0)
				var sq := g.spawn_squad(team, rp)
				if team == g.player_team: CoreOrders.move_group(sq.members.duplicate(), g.gather_point(team) + Vector3(i * 14.0 - 7.0, 0, 0))
				elif g.ai != null: g.ai.on_produced(Defs.Buy.SQUAD, sq.members.duplicate())
			queue_free()
		"rally":
			for u in _friends():
				u.boost_until = g.time + 25.0
				if u.kind == Unit.Kind.SOLDIER:
					if u.is_downed(): u.body.revive()
					u.suppression = 0.0
					u.heal(60.0)
			_ring(col.lightened(0.3)); CoreAudio.play3d("capture", pos, 2.0, 300.0)
			queue_free()
		"charge":
			for u in _friends():
				if u.kind == Unit.Kind.TANK: u.boost_until = g.time + 25.0
			_ring(col.lightened(0.3))
			queue_free()
		"vanish":
			for u in _friends():
				u.hide_until = g.time + 25.0
				u.spotted_t = 0.0
			for i in 7: g.events.append({at = g.time + 0.2 + i * 0.12, kind = "smoke", pos = pos + Vector3(cos(i * 0.9), 0, sin(i * 0.9)) * (rad * 0.55 if i > 0 else 0.0)})
			_ring(Color(0.7, 0.8, 0.85))
			queue_free()
		"blackout":
			for u in Game.I.enemies_of(team):
				if u.kind != Unit.Kind.SOLDIER and u.global_position.distance_to(pos) < rad:
					u.stun_until = g.time + 14.0
					if FX.I != null: FX.I.impact(u.aim_point(), Vector3.UP, "metal")
			_ring(Color(0.45, 0.8, 1.0), 1.2); _ring(Color(0.8, 0.95, 1.0), 2.4)
			if FX.I != null: FX.I.sound2d_key("thunder", 0.6, 1.5)
			queue_free()
		"precise":
			var l := _foes()
			l.sort_custom(func(a, b): return (0 if a.kind == Unit.Kind.TANK else 1) < (0 if b.kind == Unit.Kind.TANK else 1))
			for i in 5:
				var u = l[i % l.size()] if not l.is_empty() else null
				var p: Vector3 = u.global_position if u != null else pos + Vector3(randf_range(-9, 9), 0, randf_range(-9, 9))
				var at := g.time + 2.6 + i * 0.9
				g.events.append({at = at - 1.5, kind = "whistle", pos = p})
				g.events.append({at = at, kind = "shell", pos = p, src = src, team = team, r = 5.5, dmg = 480.0, tgt = u})
			queue_free()
		"shield":
			g.shields.append({team = team, pos = pos, r = rad, till = g.time + 45.0})
			_dome = MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = rad; sm.height = rad * 1.3; sm.is_hemisphere = false
			sm.radial_segments = 24; sm.rings = 12
			_dome.mesh = sm
			var sh := Shader.new()
			sh.code = "shader_type spatial;\nrender_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;\nuniform vec4 col : source_color;\nuniform float k = 1.0;\nvoid fragment(){ float f = pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0); vec2 g = abs(fract(UV * vec2(24.0, 12.0)) - 0.5); float l = smoothstep(0.46, 0.5, max(g.x, g.y)); ALBEDO = col.rgb; ALPHA = (f * 0.22 + l * 0.12) * k; }"
			var m := ShaderMaterial.new()
			m.shader = sh
			m.set_shader_parameter("col", col.lightened(0.3))
			_dome.material_override = m
			add_child(_dome)
		"drones":
			_make_buzz()
			var start := Game.I.base_pos(team)
			var back := U.flat(start - pos).normalized() * 190.0
			var l := _foes()
			l.shuffle()
			for i in 10:
				var n := _drone(col)
				var p := pos + back + Vector3(randf_range(-18, 18), 34.0 + randf_range(-4, 8), randf_range(-18, 18))
				n.global_position = p
				_drones.append({n = n, tgt = l[i % l.size()] if not l.is_empty() else null, p = p, delay = i * 0.55, ph = randf() * TAU,
					aim = pos + Vector3(randf_range(-0.6, 0.6), 0, randf_range(-0.6, 0.6)) * rad})
		"gunship":
			_plane = Node3D.new()
			add_child(_plane)
			var grey := Color(0.3, 0.32, 0.33)
			U.box(_plane, Vector3(4.2, 4.2, 28.0), Vector3.ZERO, grey, 0.7, 0.2)
			U.box(_plane, Vector3(38.0, 0.6, 4.4), Vector3(0, 2.2, -2.0), grey.darkened(0.08), 0.7, 0.2)
			U.box(_plane, Vector3(13.0, 0.5, 2.8), Vector3(0, 1.8, 13.0), grey, 0.7, 0.2)
			U.box(_plane, Vector3(0.6, 7.0, 4.0), Vector3(0, 5.0, 12.6), grey.darkened(0.1), 0.7, 0.2)
			for x in [-13.0, -7.0, 7.0, 13.0]: U.box(_plane, Vector3(1.4, 1.4, 4.6), Vector3(x, 1.6, -3.4), grey.darkened(0.25), 0.6, 0.3)
			_snd = AudioStreamPlayer3D.new()
			_snd.stream = _make_buzz()
			_snd.pitch_scale = 0.32
			_snd.max_distance = 1200.0; _snd.unit_size = 70.0; _snd.volume_db = 4.0
			_plane.add_child(_snd)
			_snd.play()

func _drone(col: Color) -> Node3D:
	var n := Node3D.new()
	add_child(n)
	var dk := Color(0.13, 0.13, 0.14)
	U.box(n, Vector3(0.34, 0.14, 0.42), Vector3.ZERO, dk, 0.6, 0.3)
	U.box(n, Vector3(0.18, 0.16, 0.5), Vector3(0, -0.15, 0), Color(0.36, 0.38, 0.26), 0.7)
	for a in [45.0, -45.0]:
		var arm := U.box(n, Vector3(1.15, 0.05, 0.07), Vector3(0, 0.04, 0), dk, 0.6, 0.3)
		arm.rotation_degrees.y = a
	for x in [-0.4, 0.4]:
		for z in [-0.4, 0.4]:
			var d := U.box(n, Vector3(0.44, 0.015, 0.44), Vector3(x, 0.11, z), Color(0.5, 0.5, 0.5), 0.5)
			d.transparency = 0.65
			d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var l := U.box(n, Vector3(0.06, 0.06, 0.06), Vector3(0, 0.1, -0.2), col)
	l.material_override = U.glow(col, 5.0)
	var s := AudioStreamPlayer3D.new()
	s.stream = _buzz
	s.pitch_scale = randf_range(0.9, 1.25)
	s.max_distance = 220.0; s.unit_size = 14.0
	n.add_child(s)
	s.play(randf() * 0.4)
	return n

static func _make_buzz() -> AudioStreamWAV:
	if _buzz != null: return _buzz
	var n := 22050
	var d := PackedByteArray()
	d.resize(n * 2)
	for i in n:
		var x := float(i) / n
		var v := 0.0
		for f in [180, 184, 362, 541]: v += fposmod(x * f, 1.0) * 2.0 - 1.0
		v = v * 0.16 * (0.8 + 0.2 * sin(x * TAU * 9.0))
		d.encode_s16(i * 2, int(clampf(v, -1, 1) * 28000.0))
	_buzz = AudioStreamWAV.new()
	_buzz.format = AudioStreamWAV.FORMAT_16_BITS
	_buzz.mix_rate = 22050
	_buzz.data = d
	_buzz.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_buzz.loop_end = n
	return _buzz

func _process(dt: float) -> void:
	t += dt
	match type:
		"shield":
			var k := Ease.out_back(clampf(t / 0.6, 0.0, 1.0)) * clampf((45.0 - t) / 1.5, 0.0, 1.0)
			_dome.scale = Vector3.ONE * maxf(k, 0.02)
			(_dome.material_override as ShaderMaterial).set_shader_parameter("k", k * (0.85 + 0.15 * sin(t * 3.0)))
			if t > 45.0: queue_free()
		"drones": _tick_drones(dt)
		"gunship": _tick_gunship(dt)

func _tick_drones(dt: float) -> void:
	for i in range(_drones.size() - 1, -1, -1):
		var d: Dictionary = _drones[i]
		if t < float(d.delay): continue
		var tg = d.tgt
		if tg != null and (not is_instance_valid(tg) or not tg.alive):
			var l := _foes()
			d.tgt = l.pick_random() if not l.is_empty() else null
			tg = d.tgt
		var goal: Vector3 = tg.global_position + Vector3(0, 0.8, 0) if tg != null else Game.ground_at(d.aim.x, d.aim.z)
		var p: Vector3 = d.p
		var flat := U.flat(goal - p)
		var want: Vector3
		if flat.length() > 26.0:      # cruise high, weaving
			var cruise := goal.y + 22.0
			want = flat.normalized() * 34.0 + Vector3(0, (cruise - p.y) * 1.2, 0)
			want += Vector3(-flat.z, 0, flat.x).normalized() * sin(t * 2.6 + float(d.ph)) * 9.0
		else: want = (goal - p).normalized() * 30.0
		p += want * dt
		var n: Node3D = d.n
		n.global_position = p
		if flat.length() > 0.5: U.look_dir(n, (flat.normalized() + Vector3(0, -0.35, 0)).normalized())
		d.p = p
		var shot := false
		if Engine.get_process_frames() % 20 == i % 20 and p.distance_to(goal) < 60.0:      # riflemen near the target can knock it down
			for u in Game.I.enemies_of(team):
				if u.kind == Unit.Kind.SOLDIER and u.global_position.distance_to(p) < 45.0 and randf() < 0.012: shot = true; break
		if Game.I.intercept(team, p, false): shot = true
		if p.distance_to(goal) < 1.4 or p.y < World.height(p.x, p.z) + 0.3 or shot or t > 40.0:
			Explode.blast(p, 2.0 if shot else 4.0, 40.0 if shot else 230.0, _s(), not shot)
			if not shot and tg != null and is_instance_valid(tg) and tg.alive and tg.kind != Unit.Kind.SOLDIER: tg.apply_blast(tg.global_position + Vector3(0, 1.6, 0), 7.0, 620.0, _s())
			n.queue_free()
			_drones.remove_at(i)
	if _drones.is_empty(): queue_free()

func _tick_gunship(dt: float) -> void:
	var fade := Ease.in_out(clampf(t / 3.0, 0.0, 1.0)) * (1.0 - Ease.in_out(clampf((t - 25.0) / 4.0, 0.0, 1.0)))
	var a := t * 0.28
	var r := lerpf(620.0, 135.0, fade)
	_plane.global_position = pos + Vector3(cos(a) * r, 118.0, sin(a) * r)
	U.look_dir(_plane, Vector3(-sin(a), 0, cos(a)))
	_plane.rotation.z = 0.3 * fade
	_cd -= dt
	if t > 3.0 and t < 25.0 and _cd <= 0.0:
		var l := _foes()
		_cd = 0.34 if not l.is_empty() else 0.8
		if not l.is_empty():
			var u = l.pick_random()
			var b: Vector3 = u.global_position + Vector3(randf_range(-2.4, 2.4), 0, randf_range(-2.4, 2.4))
			var n := U.box(self, Vector3(0.14, 0.14, 7.0), Vector3.ZERO, Color.WHITE)
			n.material_override = U.glow(Color(1.0, 0.45, 0.2), 9.0)
			n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_shots.append({n = n, a = _plane.global_position, b = b, t = 0.0})
			if FX.I != null: FX.I.sound(Defs.Snd.HELI_GUN, _plane.global_position, 1.3, 0.7)
	for i in range(_shots.size() - 1, -1, -1):
		var s: Dictionary = _shots[i]
		s.t += dt / 0.32
		var f := minf(float(s.t), 1.0)
		s.n.global_position = (s.a as Vector3).lerp(s.b, f)
		U.look_dir(s.n, s.b - s.a)
		if f >= 1.0:
			if not Game.I.intercept(team, s.b): Explode.blast(s.b, 4.2, 230.0, _s(), false)
			s.n.queue_free()
			_shots.remove_at(i)
	if t > 29.0: queue_free()
