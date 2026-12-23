class_name Life
extends Node3D
## Things that make the valley feel lived in: window glass with curtains and lamps, chimney smoke, flocks of birds,
## families walking out of a held village, birdsong and crickets.

static var I: Life
const CELL := 6.0
const PANE := """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, diffuse_burley;
global uniform vec3 rg_room;
uniform float lamp = 0.0;
varying flat vec4 k;
void vertex() { k = INSTANCE_CUSTOM; }
void fragment() {
	vec2 u = UV;
	float side = min(u.x, 1.0 - u.x);
	float fold = 0.85 + 0.15 * sin(u.x * 70.0 + k.y * 9.0);
	float cloth = step(side, 0.13 + 0.10 * k.y) * step(0.25, k.z);
	float bar = max(step(abs(u.x - 0.5), 0.022), step(abs(u.y - 0.42), 0.018));
	float frame = max(step(side, 0.03), step(min(u.y, 1.0 - u.y), 0.035));
	vec3 fab = mix(vec3(0.62, 0.55, 0.42), vec3(0.42, 0.22, 0.18), k.w) * fold;
	float wood = max(bar, frame);
	float lit = lamp * step(k.x, 0.45);
	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	ALBEDO = mix(mix(vec3(0.10, 0.13, 0.15), fab, cloth), vec3(0.55, 0.51, 0.43), wood);
	EMISSION = mix(vec3(1.0, 0.62, 0.28) * lit * 0.9, fab * lit * 0.5, cloth) * (1.0 - wood);
	ALPHA = max(max(wood, cloth * 0.97), max(0.22 + 0.5 * fres, lit * 0.75));
	ROUGHNESS = mix(0.06, 0.8, max(wood, cloth));
	SPECULAR = 0.8;
}
"""
const BIRD := """
shader_type spatial;
render_mode cull_disabled, unshaded;
void vertex() {
	float s = INSTANCE_CUSTOM.x;
	VERTEX.y += abs(VERTEX.x) * sin(TIME * (9.0 + s * 4.0) + s * 40.0) * 0.8 * step(0.25, fract(TIME * 0.13 + s));
}
void fragment() { ALBEDO = vec3(0.06, 0.065, 0.08); }
"""
var mm: MultiMesh
var mat: ShaderMaterial
var panes: Array = []            # {xf, half: Vector2, b, cells, on}
var grid := {}
var birds: Array = []            # {c, r, h, s, a, fright, m: MultiMesh, off: Array}
var smokes: Array = []
var _snd: AudioStreamPlayer
var civs: Array = []
var _civ_mats := {}
var broken := 0

func _init() -> void: I = self

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_panes()
	_birds()
	_chimneys()
	if DisplayServer.get_name() != "headless":
		_snd = AudioStreamPlayer.new()
		_snd.volume_db = -60.0
		add_child(_snd)
	apply()

## Called when the hour or the weather changes.
func apply() -> void:
	var tod := CoreSettings.tod()
	var wx := CoreSettings.sky()
	var dark: float = [0.0, 0.15, 0.8, 0.45, 1.0][tod]
	if wx in [2, 4, 6]: dark = maxf(dark, 0.6)
	mat.set_shader_parameter("lamp", dark)
	for p in smokes: p.emitting = not wx in [4, 6]
	if _snd != null:
		var want := "" if wx in [2, 4, 6] else ("night" if tod == 4 else ("day" if wx in [0, 5] else ""))
		_snd.stop()
		if want != "":
			_snd.stream = _nature(want == "night")
			_snd.volume_db = -25.0
			_snd.play()

# ---------------------------------------------------------------- windows
func _panes() -> void:
	mat = ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = PANE
	var r := RandomNumberGenerator.new()
	r.seed = 5
	for b in World.I.buildings:
		for p in b.panes:
			var whole := true
			for q in p[3]: if b.cell[q] == Building.EMPTY: whole = false
			if not whole or r.randf() < 0.12: continue                 # some have lost their glass already
			var o: Vector3 = p[1]
			var x := Vector3.UP.cross(o).normalized()
			var gt: Transform3D = b.global_transform
			var xf := Transform3D(gt.basis * Basis(x, Vector3.UP, o), gt * (p[0] as Vector3))
			var i := panes.size()
			panes.append({xf = xf, half = p[2] * 0.5, b = b, cells = p[3], on = true})
			var key := _key(xf.origin)
			if not grid.has(key): grid[key] = PackedInt32Array()
			grid[key].append(i)
	mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	var q := QuadMesh.new()
	mm.mesh = q
	mm.instance_count = panes.size()
	for i in panes.size():
		var h: Vector2 = panes[i].half * 2.0
		var xf: Transform3D = panes[i].xf
		mm.set_instance_transform(i, Transform3D(xf.basis * Basis.from_scale(Vector3(h.x, h.y, 1)), xf.origin))
		mm.set_instance_custom_data(i, Color(r.randf(), r.randf(), r.randf(), r.randf()))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mi)

func _key(p: Vector3) -> Vector2i: return Vector2i(floori(p.x / CELL), floori(p.z / CELL))

func _smash(i: int, dir := Vector3.ZERO, loud := true) -> void:
	var p: Dictionary = panes[i]
	if not p.on: return
	p.on = false
	broken += 1
	mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -500, 0)))
	if FX.I == null: return
	if loud:
		FX.I.sound_key("glass", p.xf.origin, 0.9, randf_range(0.85, 1.2))
		_shards(p.xf, p.half, dir)

var _shard_pool: Array = []
var _si := 0
func _shards(xf: Transform3D, half: Vector2, dir: Vector3) -> void:
	if _shard_pool.is_empty():
		var gm := StandardMaterial3D.new()
		gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gm.albedo_color = Color(0.75, 0.9, 0.95, 0.55)
		gm.roughness = 0.05
		gm.metallic_specular = 1.0
		gm.cull_mode = BaseMaterial3D.CULL_DISABLED
		var tri := PrismMesh.new()
		tri.size = Vector3(0.09, 0.12, 0.008)
		for k in 8:
			var c := CPUParticles3D.new()
			c.one_shot = true
			c.emitting = false
			c.amount = 26
			c.lifetime = 1.3
			c.explosiveness = 1.0
			c.mesh = tri
			c.material_override = gm
			c.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
			c.spread = 35.0
			c.initial_velocity_min = 0.6
			c.initial_velocity_max = 4.0
			c.angle_max = 360.0
			c.angular_velocity_min = -500.0
			c.angular_velocity_max = 500.0
			c.scale_amount_min = 0.4
			c.scale_amount_max = 1.4
			c.gravity = Vector3(0, -9.8, 0)
			add_child(c)
			_shard_pool.append(c)
	var c: CPUParticles3D = _shard_pool[_si]
	_si = (_si + 1) % _shard_pool.size()
	c.global_transform = Transform3D(Basis(), xf.origin)
	c.emission_box_extents = (xf.basis * Vector3(half.x, half.y, 0.02)).abs()
	c.direction = dir if dir.length() > 0.1 else xf.basis.z
	c.restart()

## A bullet flew from a to b: break the panes it crossed.
func shot(a: Vector3, b: Vector3) -> void:
	var L := a.distance_to(b)
	var n := maxi(1, ceili(L / (CELL * 0.5)))
	var last := Vector2i(1 << 20, 0)
	for s in n + 1:
		var key := _key(a.lerp(b, float(s) / n))
		if key == last or not grid.has(key): continue
		last = key
		for i in grid[key]:
			var p: Dictionary = panes[i]
			if not p.on: continue
			var xf: Transform3D = p.xf
			var za := xf.basis.z.dot(a - xf.origin)
			var zb := xf.basis.z.dot(b - xf.origin)
			if za * zb > 0.0 or is_equal_approx(za, zb): continue
			var h := a.lerp(b, za / (za - zb)) - xf.origin
			if absf(xf.basis.x.dot(h)) < p.half.x and absf(xf.basis.y.dot(h)) < p.half.y: _smash(i, (b - a) / maxf(L, 0.01))

## Every window around an explosion bursts, birds take off.
func blast(pos: Vector3, r: float) -> void:
	var R := r * 2.4 + 3.0
	var k0 := _key(pos - Vector3(R, 0, R)); var k1 := _key(pos + Vector3(R, 0, R))
	var loud := 0
	for x in range(k0.x, k1.x + 1):
		for z in range(k0.y, k1.y + 1):
			for i in grid.get(Vector2i(x, z), PackedInt32Array()):
				if not panes[i].on: continue
				var d: Vector3 = panes[i].xf.origin - pos
				if d.length() > R: continue
				_smash(i, d.normalized(), loud < 5)
				loud += 1
	for f in birds:
		if U.flat(pos - f.c).length() < 160.0: f.fright = 6.0

## Blocks of house b are gone: glass whose frame went goes too.
func wall_lost(b) -> void:
	var c: Vector3 = b.center_w
	var R: float = b.radius_w + CELL
	var k0 := _key(c - Vector3(R, 0, R)); var k1 := _key(c + Vector3(R, 0, R))
	for x in range(k0.x, k1.x + 1):
		for z in range(k0.y, k1.y + 1):
			for i in grid.get(Vector2i(x, z), PackedInt32Array()):
				var p: Dictionary = panes[i]
				if not p.on or p.b != b: continue
				for q in p.cells:
					if b.cell[q] == Building.EMPTY: _smash(i, Vector3.ZERO, randf() < 0.3); break

# ---------------------------------------------------------------- smoke and birds
func _chimneys() -> void:
	var tops: Array = []
	for b in World.I.buildings:
		if b.chimney != Vector3.ZERO: tops.append(b.global_transform * b.chimney)
	tops.shuffle()
	var puff := QuadMesh.new()
	puff.size = Vector2(1.4, 1.4)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = FX.I._tex.get("smoke") if FX.I != null else null
	puff.material = m
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.8, 0.8, 0.82, 0.0)); ramp.set_color(1, Color(0.8, 0.8, 0.82, 0.0))
	ramp.add_point(0.15, Color(0.78, 0.78, 0.8, 0.30))
	for k in mini(14, tops.size()):
		var p := CPUParticles3D.new()
		p.amount = 12
		p.lifetime = 7.0
		p.preprocess = 7.0
		p.mesh = puff
		p.direction = Vector3(0.3, 1, 0.12)
		p.spread = 6.0
		p.gravity = Vector3(0.22, 0.05, 0.1)
		p.initial_velocity_min = 0.7
		p.initial_velocity_max = 1.1
		p.angle_max = 360.0
		p.scale_amount_min = 0.6
		p.scale_amount_max = 1.3
		var cv := Curve.new()
		cv.add_point(Vector2(0, 0.25)); cv.add_point(Vector2(1, 1.0))
		p.scale_amount_curve = cv
		p.color_ramp = ramp
		p.visibility_range_end = 330.0
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(p)
		p.global_position = tops[k]
		smokes.append(p)

func _birds() -> void:
	var tri := ArrayMesh.new()
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, -0.25), Vector3(0, 0, 0.2), Vector3(-0.6, 0, 0.05), Vector3(0, 0, -0.25), Vector3(0.6, 0, 0.05), Vector3(0, 0, 0.2)])
	tri.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var bm := ShaderMaterial.new()
	bm.shader = Shader.new()
	bm.shader.code = BIRD
	for f in 4:
		var m := MultiMesh.new()
		m.transform_format = MultiMesh.TRANSFORM_3D
		m.use_custom_data = true
		m.mesh = tri
		m.instance_count = 16
		var off: Array = []
		for i in 16:
			off.append(Vector3(randf_range(-9, 9), randf_range(-2.5, 2.5), randf_range(-9, 9)))
			m.set_instance_custom_data(i, Color(randf(), 0, 0, 0))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = m
		mi.material_override = bm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mi.custom_aabb = AABB(Vector3(-600, 0, -600), Vector3(1200, 200, 1200))
		add_child(mi)
		var c := World.ground2(World.POINTS[f % World.POINTS.size()])
		birds.append({c = c + Vector3(randf_range(-60, 60), 0, randf_range(-60, 60)), r = randf_range(35, 80), h = randf_range(26, 44), s = randf_range(0.10, 0.16) * (1.0 if f % 2 == 0 else -1.0), a = randf() * TAU, fright = 0.0, m = m, off = off, n = mi})

# ---------------------------------------------------------------- families
## One villager leaves point i and walks to the shelter behind our base.
func leave(i: int) -> void:
	if civs.size() >= 12 or Paths.I == null: return
	var c := World.ground2(World.POINTS[i])
	var home := World.ground2(World.BASES[Game.I.player_team])
	var from := c + Vector3(randf_range(-9, 9), 0, randf_range(-9, 9))
	var pts := Paths.I.leg(from, home)
	var n := Node3D.new()
	add_child(n)
	n.global_position = World.ground(from.x, from.z)
	var kid := randf() < 0.3
	var sc := 0.66 if kid else randf_range(0.92, 1.03)
	n.scale = Vector3.ONE * sc
	var coat: Color = [Color(0.45, 0.22, 0.18), Color(0.24, 0.33, 0.42), Color(0.52, 0.44, 0.26), Color(0.33, 0.38, 0.25), Color(0.5, 0.48, 0.46)][randi() % 5]
	var skin := Color(0.80, 0.60, 0.47).darkened(randf() * 0.35)
	var legs := Color(0.2, 0.2, 0.24)
	var limbs: Array = []
	for s in [-1.0, 1.0]: limbs.append(_limb(n, Vector3(0.10 * s, 0.82, 0), Vector3(0.15, 0.8, 0.17), legs))
	for s in [-1.0, 1.0]: limbs.append(_limb(n, Vector3(0.29 * s, 1.36, 0), Vector3(0.12, 0.6, 0.13), coat.darkened(0.12)))
	_cube(n, Vector3(0, 1.10, 0), Vector3(0.44, 0.62, 0.26), coat)
	_cube(n, Vector3(0, 1.57, 0), Vector3(0.25, 0.27, 0.25), skin)
	_cube(n, Vector3(0, 1.70, 0.02), Vector3(0.28, 0.10, 0.29), [Color(0.25, 0.15, 0.08), Color(0.6, 0.6, 0.58), Color(0.6, 0.2, 0.18)][randi() % 3])
	if not kid: _cube(n, Vector3(0, 1.15, 0.24), Vector3(0.32, 0.42, 0.2), Color(0.42, 0.33, 0.2))      # what they could carry
	civs.append({n = n, pts = pts, i = 0, t = 0.0, limbs = limbs, v = randf_range(2.0, 2.6), sc = sc})

func _cube(p: Node3D, at: Vector3, sz: Vector3, c: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = Building.block_mesh()
	m.scale = sz / Building.S
	m.position = at
	if not _civ_mats.has(c): _civ_mats[c] = U.mat(c, 0.9, 0.0)
	m.material_override = _civ_mats[c]
	p.add_child(m)
	return m

func _limb(p: Node3D, top: Vector3, sz: Vector3, c: Color) -> Node3D:
	var j := Node3D.new()
	j.position = top
	p.add_child(j)
	_cube(j, Vector3(0, -sz.y * 0.5, 0), sz, c)
	return j

func _process(dt: float) -> void:
	for f in birds:
		f.fright = maxf(0.0, f.fright - dt)
		f.a += f.s * dt * (1.0 + f.fright * 0.5)
		f.lift = lerpf(float(f.get("lift", 0.0)), 22.0 if f.fright > 0.0 else 0.0, dt * 0.5)
		f.n.visible = not CoreSettings.sky() in [2, 4, 6]
		var c: Vector3 = f.c + Vector3(cos(f.a) * f.r, f.h + f.lift, sin(f.a) * f.r)
		var d := Vector3(-sin(f.a), 0, cos(f.a)) * signf(f.s)
		var bs := Basis.looking_at(d, Vector3.UP)
		for i in 16: f.m.set_instance_transform(i, Transform3D(bs, c + (f.off[i] as Vector3) * (1.0 + f.fright * 0.25)))
	for i in range(civs.size() - 1, -1, -1):
		var c: Dictionary = civs[i]
		var n: Node3D = c.n
		c.t += dt
		var to: Vector3 = c.pts[c.i] - n.global_position
		to.y = 0.0
		if to.length() < 1.2:
			c.i += 1
		if c.i >= c.pts.size() or c.t > 70.0:
			n.queue_free()
			civs.remove_at(i)
			continue
		var d := to.normalized()
		var p: Vector3 = n.global_position + d * c.v * dt
		p.y = maxf(World.height(p.x, p.z), World.WATER_Y + 0.4)
		n.global_position = p
		n.basis = n.basis.orthonormalized().slerp(Basis.looking_at(d, Vector3.UP), clampf(dt * 6.0, 0.0, 1.0)).scaled(Vector3.ONE * c.sc)
		var sw := sin(c.t * c.v * 3.1) * 0.65
		c.limbs[0].rotation.x = sw; c.limbs[1].rotation.x = -sw
		c.limbs[2].rotation.x = -sw * 0.8; c.limbs[3].rotation.x = sw * 0.8

# ---------------------------------------------------------------- birdsong, crickets
static var _nat := {}
static func _nature(night: bool) -> AudioStreamWAV:
	if _nat.has(night): return _nat[night]
	var sr := 22050
	var b := PackedFloat32Array()
	b.resize(sr * 9)
	var r := RandomNumberGenerator.new()
	r.seed = 9
	if night:
		for c in 3:
			var f := 4100.0 + c * 260.0
			var t := 0.2 * c
			while t < 8.6:
				for q in 3:
					var i0 := int((t + q * 0.045) * sr)
					for i in 700:
						if i0 + i < b.size(): b[i0 + i] += sin(TAU * f * i / sr) * sin(PI * i / 700.0) * 0.10
				t += 0.52 + c * 0.13
	else:
		for s in 13:
			var t := r.randf_range(0.0, 7.8)
			var f0 := r.randf_range(2300.0, 4300.0)
			var vol := r.randf_range(0.03, 0.12)
			var up := r.randf_range(-900.0, 900.0)
			for q in r.randi_range(2, 6):
				var L := int(r.randf_range(0.04, 0.11) * sr)
				var i0 := int(t * sr)
				var ph := 0.0
				for i in L:
					var x := float(i) / L
					ph += TAU * (f0 + up * x + sin(x * 19.0) * 160.0) / sr
					if i0 + i < b.size(): b[i0 + i] += sin(ph) * sin(PI * x) * vol
				t += float(L) / sr + r.randf_range(0.03, 0.09)
	var w := CoreAudio._wav(b)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = b.size()
	_nat[night] = w
	return w
