class_name Gore
extends Node3D
## OWNER: soldier agent. Blood and body damage: sprays, droplets that splat on the ground and walls,
## growing blood pools, drag smears, wound meshes stuck on body parts, ragdolls with joints, dismemberment
## (head/arms/legs) with spurting stumps, gibs from heavy blasts, corpse budget (bodies stay ~3 minutes).
## Everything is static API; the Gore node creates itself under U.root on first use.

static var I: Gore

const MAX_DROPS := 1600
const MAX_DECALS := 380
const MAX_POOLS := 70
const MAX_CORPSES := 55
const CORPSE_LIFE := 170.0
const MAX_CHUNKS := 170
const CHUNK_LIFE := 140.0
const MAX_SPURTS := 28
const MAX_WOUNDS := 18
const DECAL_MASK := 0xFFFFF & ~(1 << (SoldierMesh.VIS_LAYER - 1))
const BLOOD := Color(0.32, 0.015, 0.02)
const BLOOD_WET := Color(0.42, 0.02, 0.025)

# droplets
var _mm: MultiMesh
var _dp := PackedVector3Array()
var _dv := PackedVector3Array()
var _dfy := PackedFloat32Array()
var _dsz := PackedFloat32Array()
var _dn := 0
var _splats_frame := 0

# decals
var _decals: Array = []
var _dec_i := 0
var _pools: Array = []          # [{d: Decal, size, max, rate}]
var _pool_i := 0
var _tex_splat: Array = []
var _tex_pool: Texture2D
var _tex_smear: Texture2D
var _tex_orm: Texture2D

# particles
var _mist: Array = []
var _mist_i := 0
var _spurts: Array = []         # [{p: CPUParticles3D, t, life, src}]
var _drop_mesh: SphereMesh
var _mist_mat: StandardMaterial3D

# bodies
var _corpses: Array = []        # [{s, t, pooled, frozen, sink}]
var _chunks: Array = []         # [{rb, t}]
var _wound_mesh: SphereMesh
var _rng := RandomNumberGenerator.new()

static func sys() -> Gore:
	if I != null and is_instance_valid(I) and I.is_inside_tree(): return I
	if U.root == null or not is_instance_valid(U.root): return null
	I = Gore.new()
	I.name = "Gore"
	U.root.add_child(I)
	return I

func _ready() -> void:
	_rng.randomize()
	_make_textures()
	_drop_mesh = SphereMesh.new()
	_drop_mesh.radius = 0.5; _drop_mesh.height = 1.0; _drop_mesh.radial_segments = 6; _drop_mesh.rings = 3
	_drop_mesh.material = SoldierMesh.wet(BLOOD_WET, 0.15)
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.mesh = _drop_mesh
	_mm.instance_count = MAX_DROPS
	_mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.extra_cull_margin = 4000.0
	add_child(mmi)
	_dp.resize(MAX_DROPS); _dv.resize(MAX_DROPS); _dfy.resize(MAX_DROPS); _dsz.resize(MAX_DROPS)
	_wound_mesh = SphereMesh.new()
	_wound_mesh.radius = 0.5; _wound_mesh.height = 1.0; _wound_mesh.radial_segments = 8; _wound_mesh.rings = 4
	_mist_mat = StandardMaterial3D.new()
	_mist_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mist_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mist_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_mist_mat.vertex_color_use_as_albedo = true
	_mist_mat.albedo_color = Color(0.45, 0.03, 0.03, 0.55)
	var gt := GradientTexture2D.new()
	var gg := Gradient.new()
	gg.set_color(0, Color(1, 1, 1, 1))
	gg.set_color(1, Color(1, 1, 1, 0))
	gt.gradient = gg
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	gt.width = 32
	gt.height = 32
	_mist_mat.albedo_texture = gt

# ======================================================================
# textures (procedural splats)
# ======================================================================
func _make_textures() -> void:
	for i in 5:
		_tex_splat.append(_blob_tex(64, 100 + i, 0.32, 6 + i * 2, 1.0, false))
	_tex_pool = _blob_tex(96, 7, 0.4, 4, 1.0, true)
	_tex_smear = _blob_tex(64, 9, 0.3, 3, 2.6, false)
	var orm := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	orm.fill(Color(1.0, 0.12, 0.0, 1.0))
	_tex_orm = ImageTexture.create_from_image(orm)

func _blob_tex(sz: int, seed_v: int, base_r: float, sats: int, elong: float, pool: bool) -> Texture2D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var amps: Array = []
	var phases: Array = []
	for k in 6:
		amps.append(rng.randf_range(0.03, 0.16) / (1.0 + k * 0.3))
		phases.append(rng.randf() * TAU)
	var circles: Array = []   # satellites [cx, cy, r]
	for s in sats:
		var a := rng.randf() * TAU
		var d := rng.randf_range(base_r * 0.9, 0.48)
		circles.append(Vector3(0.5 + cos(a) * d / elong, 0.5 + sin(a) * d, rng.randf_range(0.01, 0.045)))
	for y in sz:
		for x in sz:
			var u := (x + 0.5) / sz
			var v := (y + 0.5) / sz
			var dx := (u - 0.5) * elong
			var dy := v - 0.5
			var d := sqrt(dx * dx + dy * dy)
			var ang := atan2(dy, dx)
			var edge := base_r
			for k in 6:
				edge *= 1.0 + float(amps[k]) * sin((k + 2) * ang + float(phases[k]))
			var a := clampf((edge - d) / (edge * 0.12), 0.0, 1.0)
			for c in circles:
				var cd := Vector2(u - c.x, v - c.y).length()
				a = maxf(a, clampf((c.z - cd) / (c.z * 0.3), 0.0, 1.0))
			if a <= 0.0: continue
			var inner := clampf(1.0 - d / maxf(edge, 0.001), 0.0, 1.0)
			var dark := 0.65 + 0.35 * inner if pool else 0.8 + 0.2 * rng.randf()
			var col := Color(0.42 * dark, 0.02 * dark, 0.025 * dark, a * (0.96 if pool else 0.92))
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

# ======================================================================
# droplets / mist / decals
# ======================================================================
func _add_drop(p: Vector3, v: Vector3, floor_y: float, size: float) -> void:
	var i := _dn
	if i >= MAX_DROPS:
		i = _rng.randi() % MAX_DROPS
	else:
		_dn += 1
	_dp[i] = p; _dv[i] = v; _dfy[i] = floor_y; _dsz[i] = size

func _process(dt: float) -> void:
	_splats_frame = 0
	_update_drops(dt)
	_update_pools(dt)
	_update_spurts(dt)
	_update_bodies(dt)

func _update_drops(dt: float) -> void:
	var i := 0
	while i < _dn:
		var v := _dv[i]
		v.y -= 9.8 * dt
		v *= 1.0 - 0.6 * dt
		var p := _dp[i] + v * dt
		if p.y <= _dfy[i]:
			if _splats_frame < 8 and _rng.randf() < 0.35:
				_splats_frame += 1
				_decal_at(Vector3(p.x, _dfy[i], p.z), Vector3.UP, clampf(_dsz[i] * 9.0, 0.06, 0.35), 0)
			_dn -= 1
			_dp[i] = _dp[_dn]; _dv[i] = _dv[_dn]; _dfy[i] = _dfy[_dn]; _dsz[i] = _dsz[_dn]
			continue
		_dp[i] = p; _dv[i] = v
		var s := _dsz[i]
		var sp := v.length()
		var b: Basis
		if sp > 0.5:
			var z := v / sp
			var x := z.cross(Vector3.UP if absf(z.y) < 0.95 else Vector3.RIGHT).normalized()
			var y := z.cross(x)
			b = Basis(x * s, y * s, z * s * (1.0 + minf(sp * 0.25, 2.5)))
		else:
			b = Basis.from_scale(Vector3.ONE * s)
		_mm.set_instance_transform(i, Transform3D(b, p))
		i += 1
	_mm.visible_instance_count = _dn

func _get_decal() -> Decal:
	var d: Decal
	if _decals.size() < MAX_DECALS:
		d = Decal.new()
		d.cull_mask = DECAL_MASK
		d.texture_orm = _tex_orm
		d.upper_fade = 0.2
		d.lower_fade = 0.35
		d.normal_fade = 0.25
		d.distance_fade_enabled = true
		d.distance_fade_begin = 140.0
		d.distance_fade_length = 40.0
		add_child(d)
		_decals.append(d)
	else:
		d = _decals[_dec_i]
		_dec_i = (_dec_i + 1) % MAX_DECALS
	d.visible = true
	return d

func _orient(d: Node3D, pos: Vector3, normal: Vector3, along := Vector3.ZERO) -> void:
	var n := normal.normalized()
	var ref := along if along.length_squared() > 0.001 else Vector3(_rng.randf_range(-1, 1), 0.0, _rng.randf_range(-1, 1))
	if absf(ref.normalized().dot(n)) > 0.95: ref = Vector3.RIGHT if absf(n.x) < 0.9 else Vector3.FORWARD
	var x := ref.cross(n).normalized()
	var z := x.cross(n).normalized()
	d.global_transform = Transform3D(Basis(x, n, z), pos)

func _decal_at(pos: Vector3, normal: Vector3, size: float, kind: int, along := Vector3.ZERO) -> Decal:
	var d := _get_decal()
	match kind:
		1: d.texture_albedo = _tex_smear
		_: d.texture_albedo = _tex_splat[_rng.randi() % _tex_splat.size()]
	var depth := 0.5 if normal.y > 0.6 else 0.3
	d.size = Vector3(size, depth, size * (1.0 if kind != 1 else 1.0))
	d.modulate = Color(1, 1, 1, 1).darkened(_rng.randf_range(0.0, 0.25))
	_orient(d, pos, normal, along)
	return d

# ======================================================================
# public static API
# ======================================================================
## Floor height under a point (world layer), or -INF.
static func floor_y(p: Vector3, depth := 6.0) -> float:
	var r := U.ray(p + Vector3(0, 0.3, 0), p - Vector3(0, depth, 0), U.L_WORLD)
	if r.is_empty(): return p.y - depth
	return r.position.y + 0.01

## Blood burst at a hit: mist puff, droplets flying along dir, splatter on the wall/floor behind.
static func spray(pos: Vector3, dir: Vector3, amount := 1.0) -> void:
	var g := sys()
	if g == null: return
	if FX.I != null: FX.I.blood(pos, dir, amount)
	g._mist_burst(pos, dir, amount)
	var fy := floor_y(pos)
	var n := int(clampf(12.0 + amount * 18.0, 10.0, 70.0))
	var d := dir.normalized() if dir.length_squared() > 0.001 else Vector3.UP
	for i in n:
		var v := (d * g._rng.randf_range(1.5, 5.5) + Vector3(g._rng.randf_range(-1.4, 1.4), g._rng.randf_range(-0.2, 1.8), g._rng.randf_range(-1.4, 1.4))) * clampf(amount, 0.6, 1.8)
		g._add_drop(pos, v, fy, g._rng.randf_range(0.018, 0.05))
	# exit splatter on whatever is behind the target
	var r := U.ray(pos + d * 0.15, pos + d * (2.2 + amount), U.L_WORLD)
	if not r.is_empty():
		g._decal_at(r.position, r.normal, clampf(0.7 + amount * 0.6, 0.6, 2.4), 0)
	elif fy > pos.y - 2.5 and g._rng.randf() < 0.8:
		var land := pos + Vector3(d.x, 0, d.z) * g._rng.randf_range(0.4, 1.4)
		g._decal_at(Vector3(land.x, fy, land.z), Vector3.UP, clampf(0.6 + amount * 0.5, 0.5, 1.9), 0)

## A few drops falling from a bleeding body.
static func drip(pos: Vector3, heavy := false) -> void:
	var g := sys()
	if g == null: return
	var fy := floor_y(pos, 3.0)
	var n := 3 if heavy else 1
	for i in n:
		g._add_drop(pos + Vector3(g._rng.randf_range(-0.1, 0.1), 0, g._rng.randf_range(-0.1, 0.1)),
			Vector3(g._rng.randf_range(-0.2, 0.2), -0.3, g._rng.randf_range(-0.2, 0.2)), fy, g._rng.randf_range(0.01, 0.02))
	if heavy and g._rng.randf() < 0.3:
		g._decal_at(Vector3(pos.x, fy, pos.z), Vector3.UP, g._rng.randf_range(0.12, 0.3), 0)

## Blood decal on a surface.
static func splat(pos: Vector3, normal := Vector3.UP, size := 0.5) -> void:
	var g := sys()
	if g == null: return
	g._decal_at(pos, normal, size, 0)

## Smear (dragging a bleeding body).
static func smear(pos: Vector3, along: Vector3, size := 0.6) -> void:
	var g := sys()
	if g == null: return
	var fy := floor_y(pos, 2.0)
	g._decal_at(Vector3(pos.x, fy, pos.z), Vector3.UP, size, 1, along)

## Pool that grows under a body. Returns the decal (or null).
static func blood_pool(pos: Vector3, max_size := 1.3, rate := 0.035) -> Decal:
	var g := sys()
	if g == null: return null
	max_size *= 1.6
	rate *= 2.0
	var fy := floor_y(pos, 3.0)
	var d: Decal
	if g._pools.size() < MAX_POOLS:
		d = Decal.new()
		d.cull_mask = DECAL_MASK
		d.texture_albedo = g._tex_pool
		d.texture_orm = g._tex_orm
		d.upper_fade = 0.15
		d.lower_fade = 0.3
		d.normal_fade = 0.3
		d.distance_fade_enabled = true
		d.distance_fade_begin = 160.0
		d.distance_fade_length = 40.0
		g.add_child(d)
		g._pools.append({d = d, size = 0.1, max = max_size, rate = rate})
	else:
		var e: Dictionary = g._pools[g._pool_i]
		g._pool_i = (g._pool_i + 1) % MAX_POOLS
		d = e.d
		e.size = 0.1; e.max = max_size; e.rate = rate
	d.size = Vector3(0.1, 0.5, 0.1)
	g._orient(d, Vector3(pos.x, fy, pos.z), Vector3.UP)
	return d

func _update_pools(dt: float) -> void:
	for e in _pools:
		if e.size < e.max:
			e.size = minf(e.max, e.size + e.rate * dt * (1.0 + (e.max - e.size)))
			var d: Decal = e.d
			d.size = Vector3(e.size, 0.5, e.size * 0.85)

## Wound (bullet hole + blood stain + streak) stuck on a body part node.
static func wound(s, part_node: Node3D, point: Vector3, dir: Vector3, exit := false) -> void:
	var g := sys()
	if g == null or part_node == null or not is_instance_valid(part_node): return
	if s != null and is_instance_valid(s):
		if s.wound_n >= MAX_WOUNDS: return
		s.wound_n += 1
	var w := MeshInstance3D.new()
	w.mesh = g._wound_mesh
	w.material_override = SoldierMesh.wet(Color(0.2, 0.01, 0.012), 0.2)
	w.layers = 1 << (SoldierMesh.VIS_LAYER - 1)
	w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w.set_meta("gore", true)
	part_node.add_child(w)
	var n := -dir.normalized() if not exit else dir.normalized()
	g._orient(w, point, n)
	var sz := g._rng.randf_range(0.04, 0.06) * (1.8 if exit else 1.0)
	w.scale = Vector3(sz, 0.015, sz * 1.25)
	# dark hole
	var hole := MeshInstance3D.new()
	hole.mesh = g._wound_mesh
	hole.material_override = SoldierMesh.wet(Color(0.04, 0.0, 0.0), 0.3)
	hole.layers = w.layers
	hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w.add_child(hole)
	hole.position = Vector3(0, 0.4, 0)
	hole.scale = Vector3(0.38, 0.6, 0.38)
	# streak running down (in world -Y at creation time)
	var st := MeshInstance3D.new()
	st.mesh = g._wound_mesh
	st.material_override = SoldierMesh.wet(Color(0.3, 0.015, 0.02), 0.15)
	st.layers = w.layers
	st.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	st.set_meta("gore", true)
	part_node.add_child(st)
	var down := Vector3.DOWN - n * n.dot(Vector3.DOWN)
	if down.length_squared() < 0.01: down = Vector3(0.0, 0.0, 1.0)
	down = down.normalized()
	var len := g._rng.randf_range(0.07, 0.16) * (1.5 if exit else 1.0)
	var sb := Basis(n.cross(down).normalized(), n, down)
	st.global_transform = Transform3D(sb * Basis.from_scale(Vector3(0.028, 0.01, len)), point + down * len * 0.45 + n * 0.004)

## Complete bullet-hit effect on a living or dead soldier (spray, wounds, exit wound).
static func bullet_hit(s, part_node: Node3D, h: HitInfo, blocked: bool) -> void:
	var g := sys()
	if g == null: return
	if blocked:
		if FX.I != null: FX.I.impact(h.point, -h.dir, "metal")
		return
	var amt := clampf(h.damage / 45.0, 0.5, 2.5)
	spray(h.point, h.dir, amt)
	spray(h.point, -h.dir * 0.5 + Vector3(0, 0.3, 0), amt * 0.35)
	if FX.I != null: FX.I.sound(Defs.Snd.HIT_FLESH, h.point, 0.9, g._rng.randf_range(0.85, 1.15))
	wound(s, part_node, h.point, h.dir, false)
	if h.damage > 40.0 and g._rng.randf() < 0.6:
		wound(s, part_node, h.point + h.dir.normalized() * 0.2, h.dir, true)

# ======================================================================
# mist + spurts
# ======================================================================
func _mist_burst(pos: Vector3, dir: Vector3, amount: float) -> void:
	var p: CPUParticles3D
	if _mist.size() < 24:
		p = CPUParticles3D.new()
		p.one_shot = true
		p.emitting = false
		p.amount = 20
		p.lifetime = 0.8
		p.explosiveness = 0.95
		p.local_coords = false
		var q := QuadMesh.new()
		q.size = Vector2(0.27, 0.27)
		q.material = _mist_mat
		p.mesh = q
		p.spread = 35.0
		p.gravity = Vector3(0, -2.5, 0)
		p.damping_min = 2.5; p.damping_max = 4.0
		p.scale_amount_min = 0.6; p.scale_amount_max = 1.8
		var curve := Curve.new()
		curve.add_point(Vector2(0, 0.4)); curve.add_point(Vector2(1, 1.6))
		p.scale_amount_curve = curve
		var grad := Gradient.new()
		grad.set_color(0, Color(0.5, 0.03, 0.03, 0.7))
		grad.set_color(1, Color(0.3, 0.02, 0.02, 0.0))
		p.color_ramp = grad
		add_child(p)
		_mist.append(p)
	else:
		p = _mist[_mist_i]
		_mist_i = (_mist_i + 1) % _mist.size()
	p.global_position = pos
	p.direction = dir.normalized() if dir.length_squared() > 0.001 else Vector3.UP
	p.initial_velocity_min = 0.8 * amount
	p.initial_velocity_max = 2.8 * amount
	p.amount = int(clampf(10 + amount * 14, 8, 40))
	p.restart()

## Pulsing arterial spurt attached to `parent` at local `lpos`, spraying along local `ldir`.
static func spurt(parent: Node3D, lpos: Vector3, ldir: Vector3, life := 9.0) -> void:
	var g := sys()
	if g == null or parent == null or not is_instance_valid(parent): return
	if g._spurts.size() >= MAX_SPURTS:
		var old: Dictionary = g._spurts.pop_front()
		if is_instance_valid(old.p): old.p.queue_free()
	var p := CPUParticles3D.new()
	p.amount = 50
	p.lifetime = 0.9
	p.local_coords = false
	p.mesh = g._drop_mesh
	p.spread = 14.0
	p.direction = Vector3(0, 1, 0)
	p.gravity = Vector3(0, -9.8, 0)
	p.initial_velocity_min = 1.8
	p.initial_velocity_max = 3.6
	p.scale_amount_min = 0.018
	p.scale_amount_max = 0.035
	p.set_meta("gore", true)
	parent.add_child(p)
	var y := ldir.normalized() if ldir.length_squared() > 0.001 else Vector3.UP
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	p.transform = Transform3D(Basis(x, y, x.cross(y)), lpos)
	p.emitting = true
	g._spurts.append({p = p, t = 0.0, life = life})

func _update_spurts(dt: float) -> void:
	var i := 0
	while i < _spurts.size():
		var e: Dictionary = _spurts[i]
		if not is_instance_valid(e.p):      # went away together with its body
			_spurts.remove_at(i)
			continue
		var p: CPUParticles3D = e.p
		e.t += dt
		var k: float = clampf(1.0 - e.t / e.life, 0.0, 1.0)
		if k <= 0.0:
			p.emitting = false
			if e.t > e.life + 1.2:
				p.queue_free()
				_spurts.remove_at(i)
				continue
		else:
			var beat: bool = fmod(e.t * 1.3, 1.0) < 0.42
			p.emitting = beat
			p.initial_velocity_min = 1.2 + 2.2 * k
			p.initial_velocity_max = 2.4 + 3.4 * k
			if beat and _rng.randf() < 0.25 and p.is_inside_tree():
				var gp := p.global_position
				_add_drop(gp, p.global_basis.y * (1.5 + 3.0 * k), floor_y(gp, 3.0), 0.025)
		i += 1

# ======================================================================
# ragdolls, dismemberment, gibs
# ======================================================================
const SEG_PART := [HitInfo.Part.STOMACH, HitInfo.Part.STOMACH, HitInfo.Part.THORAX, HitInfo.Part.HEAD,
	HitInfo.Part.LARM, HitInfo.Part.LARM, HitInfo.Part.RARM, HitInfo.Part.RARM,
	HitInfo.Part.LLEG, HitInfo.Part.LLEG, HitInfo.Part.RLEG, HitInfo.Part.RLEG]

## Segment indices whose parent chain reaches i (i included).
static func subtree(segs: Array, i: int) -> Array:
	var out: Array = [i]
	var changed := true
	while changed:
		changed = false
		for j in segs.size():
			if out.has(j): continue
			if out.has(int(segs[j].parent)):
				out.append(j)
				changed = true
	return out

## Builds rigid bodies for segments `idxs` of soldier `s` (moves the visual meshes into them).
func _make_bodies(s, idxs: Array, jointed: bool, keep_areas: bool, holder: Node) -> Dictionary:
	var segs: Array = s.rag_segments()
	var out := {}
	for i in idxs:
		var sg: Dictionary = segs[i]
		var piv: Node3D = sg.node
		if piv == null or not is_instance_valid(piv): continue
		var rb := RigidBody3D.new()
		rb.top_level = true
		rb.collision_layer = U.L_DEBRIS
		rb.collision_mask = U.L_WORLD | U.L_VEHICLE | U.L_DEBRIS
		rb.mass = sg.mass
		rb.linear_damp = 0.12
		rb.angular_damp = 1.8
		rb.can_sleep = true
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sg.size
		cs.shape = bs
		cs.position = sg.center
		rb.add_child(cs)
		holder.add_child(rb)
		rb.global_transform = piv.global_transform.orthonormalized()
		for c in piv.get_children():
			if c.has_meta("pivot"): continue
			if c is Area3D and not keep_areas:
				c.queue_free()
				continue
			if c is Node3D:
				c.reparent(rb, true)
		rb.set_meta("seg", i)
		out[i] = rb
	if jointed:
		for i in idxs:
			var p: int = segs[i].parent
			if p < 0 or not out.has(i) or not out.has(p): continue
			var j := _joint(holder, out[p], out[i], segs[i].node.global_transform, str(segs[i].kind))
			if s.rag_joints.size() > i: s.rag_joints[i] = j
	return out

func _joint(holder: Node, a: RigidBody3D, b: RigidBody3D, xf: Transform3D, kind: String) -> Generic6DOFJoint3D:
	var j := Generic6DOFJoint3D.new()
	var lim := Vector3(0.4, 0.4, 0.4)
	var lo := -lim
	var hi := lim
	match kind:
		"spine": lo = Vector3(-0.5, -0.4, -0.35); hi = Vector3(0.6, 0.4, 0.35)
		"neck": lo = Vector3(-0.7, -0.9, -0.45); hi = Vector3(0.7, 0.9, 0.45)
		"shoulder": lo = Vector3(-2.6, -1.0, -1.4); hi = Vector3(1.0, 1.0, 1.4)
		"elbow": lo = Vector3(-2.3, -0.12, -0.12); hi = Vector3(0.05, 0.12, 0.12)
		"hip": lo = Vector3(-1.6, -0.5, -0.6); hi = Vector3(0.5, 0.5, 0.6)
		"knee": lo = Vector3(-0.05, -0.1, -0.1); hi = Vector3(2.3, 0.1, 0.1)
	j.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, lo.x)
	j.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, hi.x)
	j.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, lo.y)
	j.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, hi.y)
	j.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, lo.z)
	j.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, hi.z)
	j.top_level = true
	holder.add_child(j)
	j.global_transform = xf.orthonormalized()
	j.node_a = j.get_path_to(a)
	j.node_b = j.get_path_to(b)
	return j

## Turn a dead soldier into a jointed ragdoll, pushed along impulse_dir.
static func ragdoll(s, impulse_dir: Vector3, force: float, jointed := true) -> void:
	var g := sys()
	if g == null or s == null or not is_instance_valid(s) or s.ragdolled: return
	s.ragdolled = true
	var segs: Array = s.rag_segments()
	var idxs: Array = []
	for i in segs.size():
		if not s.seg_severed[i]: idxs.append(i)
	s.rag_joints.resize(segs.size())
	var bodies: Dictionary = g._make_bodies(s, idxs, jointed, true, s)
	if s.rag_bodies.size() < segs.size(): s.rag_bodies.resize(segs.size())
	var base_v: Vector3 = s.velocity
	var d := impulse_dir.normalized() if impulse_dir.length_squared() > 0.0001 else Vector3.UP
	for i in bodies:
		var rb: RigidBody3D = bodies[i]
		s.rag_bodies[i] = rb
		rb.linear_velocity = base_v
	# main push on chest + a bit on everything so the body folds
	for i in bodies:
		var rb: RigidBody3D = bodies[i]
		var k := 1.0 if i == 2 else (0.6 if i <= 3 else 0.35)
		rb.apply_central_impulse(d * force * k * rb.mass / 10.0 + Vector3(g._rng.randf_range(-0.3, 0.3), 0, g._rng.randf_range(-0.3, 0.3)) * rb.mass)
	# weapon falls out of the hands
	g._drop_weapon_visual(s, d * force * 0.05)
	s.rig.visible = false
	g._register_corpse(s)

func _drop_weapon_visual(s, push: Vector3) -> void:
	var mi: MeshInstance3D = s.weapon_mesh
	if mi == null or not is_instance_valid(mi) or not mi.is_inside_tree(): return
	var rb := RigidBody3D.new()
	rb.top_level = true
	rb.collision_layer = U.L_DEBRIS
	rb.collision_mask = U.L_WORLD | U.L_DEBRIS | U.L_VEHICLE
	rb.mass = 3.5
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.06, 0.12, 0.75)
	cs.shape = bs
	cs.position = Vector3(0, 0.03, 0.15)
	rb.add_child(cs)
	s.add_child(rb)
	rb.global_transform = mi.global_transform.orthonormalized()
	mi.reparent(rb, true)
	rb.linear_velocity = s.velocity + push + Vector3(_rng.randf_range(-1, 1), 1.0, _rng.randf_range(-1, 1))
	rb.angular_velocity = Vector3(_rng.randf_range(-4, 4), _rng.randf_range(-4, 4), _rng.randf_range(-4, 4))
	s.weapon_drop_body = rb
	s.weapon_mesh = null

## Cut segment `seg` (Soldier.SEG_*) off: flying limb or head, spurting stump. Works alive (limb flies off,
## soldier keeps going downed/dead) or on a ragdoll.
static func sever(s, seg: int, dir: Vector3, force: float) -> bool:
	var g := sys()
	if g == null or s == null or not is_instance_valid(s): return false
	if (seg <= 2 and not (seg == 1 and s.ragdolled)) or seg >= s.seg_severed.size() or s.seg_severed[seg]: return false
	var segs: Array = s.rag_segments()
	var parent: int = segs[seg].parent
	var d := dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
	var sub := subtree(segs, seg)
	for i in sub: s.seg_severed[i] = true
	var root_xf: Transform3D = segs[seg].node.global_transform
	var limb: RigidBody3D = null
	if s.ragdolled:
		limb = s.rag_bodies[seg]
		if s.rag_joints.size() > seg and s.rag_joints[seg] != null and is_instance_valid(s.rag_joints[seg]):
			root_xf = s.rag_joints[seg].global_transform
			s.rag_joints[seg].queue_free()
			s.rag_joints[seg] = null
		var prb = s.rag_bodies[parent]
		if prb != null and is_instance_valid(prb):
			prb.freeze = false
			g._stump(prb, prb.to_local(root_xf.origin), prb.global_basis.inverse() * (root_xf.origin - prb.global_position).normalized(), s.dead_t < 25.0)
		if limb != null and is_instance_valid(limb):
			limb.freeze = false
	else:
		var bodies: Dictionary = g._make_bodies(s, sub, true, false, s)
		limb = bodies.get(seg)
		for i in bodies:
			s.rag_bodies[i] = bodies[i]
			bodies[i].linear_velocity = s.velocity
		var ppiv: Node3D = segs[parent].node
		var lpos: Vector3 = segs[seg].node.position
		g._stump(ppiv, lpos, lpos.normalized() if lpos.length() > 0.01 else Vector3.UP, true)
	if limb != null and is_instance_valid(limb):
		g._stump(limb, Vector3.ZERO, Vector3.UP, false)
		limb.apply_central_impulse((d * force + Vector3.UP * force * 0.4) * limb.mass / 6.0)
		limb.angular_velocity = Vector3(g._rng.randf_range(-12, 12), g._rng.randf_range(-12, 12), g._rng.randf_range(-12, 12))
		g._track_chunk(limb)
	if seg == 1:
		# the waist: insides spill out, both halves bleed out
		for k in 7: g._meat(root_xf.origin, d * g._rng.randf_range(0.5, 3.0) + Vector3(g._rng.randf_range(-1.5, 1.5), g._rng.randf_range(0.3, 2.5), g._rng.randf_range(-1.5, 1.5)), g._rng.randf_range(0.05, 0.13))
		blood_pool(root_xf.origin, 1.9, 0.09)
	spray(root_xf.origin, d + Vector3.UP * 0.5, 2.2)
	spray(root_xf.origin, -d + Vector3.UP * 0.3, 1.4)
	var fy := floor_y(root_xf.origin, 4.0)
	g._decal_at(Vector3(root_xf.origin.x, fy, root_xf.origin.z) + Vector3(d.x, 0, d.z) * 0.6, Vector3.UP, g._rng.randf_range(0.7, 1.3), 0)
	return true

## A heavy round to the head: the skull bursts instead of flying off whole.
static func head_burst(s, pos: Vector3, dir: Vector3) -> void:
	var g := sys()
	if g == null: return
	var rb = s.rag_bodies[3] if s.rag_bodies.size() > 3 else null
	if rb != null and is_instance_valid(rb):
		for m in rb.find_children("*", "MeshInstance3D", true, false): m.visible = false
	var d := dir.normalized()
	for k in 9:
		var v := (d * g._rng.randf_range(1.5, 6.0) + Vector3(g._rng.randf_range(-2, 2), g._rng.randf_range(0.5, 3.5), g._rng.randf_range(-2, 2)))
		g._meat(pos + Vector3(g._rng.randf_range(-0.07, 0.07), g._rng.randf_range(-0.05, 0.08), g._rng.randf_range(-0.07, 0.07)), v, g._rng.randf_range(0.03, 0.085))
	for k in 3: spray(pos, d + Vector3(g._rng.randf_range(-0.6, 0.6), g._rng.randf_range(0.0, 0.8), g._rng.randf_range(-0.6, 0.6)), 2.4)
	g._mist_burst(pos, d, 2.5)

## Meat cap + bone stub + (optional) arterial spurt.
func _stump(node: Node3D, lpos: Vector3, ldir: Vector3, spurting: bool) -> void:
	if node == null or not is_instance_valid(node): return
	var out := ldir.normalized() if ldir.length_squared() > 0.0001 else Vector3.UP
	var m := MeshInstance3D.new()
	m.mesh = _wound_mesh
	m.material_override = SoldierMesh.wet(Color(0.35, 0.03, 0.04), 0.22)
	m.layers = 1 << (SoldierMesh.VIS_LAYER - 1)
	m.set_meta("gore", true)
	node.add_child(m)
	var x := out.cross(Vector3.FORWARD if absf(out.z) < 0.9 else Vector3.RIGHT).normalized()
	var b := Basis(x, out, x.cross(out))
	m.transform = Transform3D(b * Basis.from_scale(Vector3(0.12, 0.06, 0.12)), lpos)
	var bone := MeshInstance3D.new()
	bone.mesh = _wound_mesh
	bone.material_override = SoldierMesh.wet(Color(0.85, 0.8, 0.7), 0.4)
	bone.layers = m.layers
	bone.set_meta("gore", true)
	node.add_child(bone)
	bone.transform = Transform3D(b * Basis.from_scale(Vector3(0.035, 0.09, 0.035)), lpos + out * 0.03)
	var shred := MeshInstance3D.new()
	shred.mesh = _wound_mesh
	shred.material_override = SoldierMesh.wet(Color(0.22, 0.01, 0.015), 0.3)
	shred.layers = m.layers
	shred.set_meta("gore", true)
	node.add_child(shred)
	shred.transform = Transform3D(Basis(out, _rng.randf() * TAU) * b * Basis.from_scale(Vector3(0.15, 0.03, 0.14)), lpos - out * 0.01)
	if spurting:
		spurt(node, lpos + out * 0.02, out, _rng.randf_range(7.0, 12.0))

## Heavy blast: the body comes apart (unjointed parts, meat chunks, huge spray).
static func gib(s, center: Vector3, force: float) -> void:
	var g := sys()
	if g == null or s == null or not is_instance_valid(s): return
	if s.gibbed: return
	s.gibbed = true
	if not s.ragdolled:
		ragdoll(s, Vector3.UP, 0.0, false)
	for j in s.rag_joints:
		if j != null and is_instance_valid(j): j.queue_free()
	s.rag_joints.fill(null)
	var chest_p: Vector3 = s.global_position + Vector3(0, 1.0, 0)
	for i in s.rag_bodies.size():
		var rb = s.rag_bodies[i]
		if rb == null or not is_instance_valid(rb): continue
		rb.freeze = false
		var away: Vector3 = (rb.global_position - center)
		away.y = maxf(away.y, 0.2)
		away = away.normalized()
		rb.apply_central_impulse((away * force + Vector3.UP * force * 0.5) * rb.mass / 8.0 * g._rng.randf_range(0.6, 1.3))
		rb.angular_velocity = Vector3(g._rng.randf_range(-15, 15), g._rng.randf_range(-15, 15), g._rng.randf_range(-15, 15))
		if i != 2 and i != 0:
			g._stump(rb, Vector3.ZERO, Vector3.UP, g._rng.randf() < 0.3)
		if i > 2:
			s.seg_severed[i] = true
			g._track_chunk(rb)
		if i == 2:
			chest_p = rb.global_position
			g._stump(rb, Vector3(0, 0.3, 0), Vector3.UP, true)
	var n := g._rng.randi_range(7, 12)
	for k in n:
		var v := Vector3(g._rng.randf_range(-1, 1), g._rng.randf_range(0.3, 1.4), g._rng.randf_range(-1, 1)).normalized() * force * g._rng.randf_range(0.06, 0.14)
		g._meat(chest_p + Vector3(g._rng.randf_range(-0.3, 0.3), g._rng.randf_range(-0.3, 0.3), g._rng.randf_range(-0.3, 0.3)), v, g._rng.randf_range(0.05, 0.16))
	for k in 4:
		var dir := Vector3(g._rng.randf_range(-1, 1), g._rng.randf_range(-0.2, 1.0), g._rng.randf_range(-1, 1))
		spray(chest_p, dir, 2.5)
	var fy := floor_y(chest_p, 4.0)
	for k in 7:
		var off := Vector3(g._rng.randf_range(-3, 3), 0, g._rng.randf_range(-3, 3))
		g._decal_at(Vector3(chest_p.x, fy, chest_p.z) + off, Vector3.UP, g._rng.randf_range(0.5, 1.6), 0)
	blood_pool(chest_p, 2.0, 0.08)
	if FX.I != null: FX.I.sound(Defs.Snd.HIT_FLESH, chest_p, 1.4, 0.6)

func _meat(pos: Vector3, vel: Vector3, size: float) -> void:
	var rb := RigidBody3D.new()
	rb.collision_layer = U.L_DEBRIS
	rb.collision_mask = U.L_WORLD | U.L_DEBRIS
	rb.mass = size * 12.0
	rb.angular_damp = 1.0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3.ONE * size * 0.9
	cs.shape = bs
	rb.add_child(cs)
	var m := MeshInstance3D.new()
	m.mesh = _wound_mesh
	m.material_override = SoldierMesh.wet(Color(0.38, 0.04, 0.05) if _rng.randf() < 0.7 else Color(0.55, 0.3, 0.28), 0.25)
	m.layers = 1 << (SoldierMesh.VIS_LAYER - 1)
	m.scale = Vector3(size, size * _rng.randf_range(0.5, 0.9), size * _rng.randf_range(0.8, 1.4))
	rb.add_child(m)
	add_child(rb)
	rb.global_position = pos
	rb.linear_velocity = vel
	rb.angular_velocity = Vector3(_rng.randf_range(-10, 10), _rng.randf_range(-10, 10), _rng.randf_range(-10, 10))
	_track_chunk(rb)

func _track_chunk(rb: RigidBody3D) -> void:
	_chunks.append({rb = rb, t = 0.0})
	while _chunks.size() > MAX_CHUNKS:
		var e: Dictionary = _chunks.pop_front()
		if is_instance_valid(e.rb): e.rb.queue_free()

# ======================================================================
# corpse budget + corpse damage
# ======================================================================
func _register_corpse(s) -> void:
	for e in _corpses:
		if e.s == s: return
	_corpses.append({s = s, t = 0.0, pooled = false, frozen = false, sink = -1.0})
	var alive_n := 0
	for e in _corpses:
		if e.sink < 0.0: alive_n += 1
	if alive_n > MAX_CORPSES:
		for e in _corpses:
			if e.sink < 0.0:
				e.sink = 0.0
				break

func _update_bodies(dt: float) -> void:
	var i := 0
	while i < _corpses.size():
		var e: Dictionary = _corpses[i]
		var s = e.s
		if s == null or not is_instance_valid(s):
			_corpses.remove_at(i)
			continue
		e.t += dt
		if not e.pooled and e.t > 1.5:
			e.pooled = true
			var chest = s.rag_bodies[2] if s.rag_bodies.size() > 2 else null
			var p: Vector3 = chest.global_position if chest != null and is_instance_valid(chest) else s.global_position
			blood_pool(p, _rng.randf_range(1.1, 1.8), 0.03)
		if not e.frozen and e.t > 8.0 and int(e.t * 2.0) % 2 == 0:
			var slow := true
			for rb in s.rag_bodies:
				if rb != null and is_instance_valid(rb) and not rb.freeze and rb.linear_velocity.length_squared() > 0.05:
					slow = false
					break
			if slow or e.t > 20.0:
				e.frozen = true
				for rb in s.rag_bodies:
					if rb != null and is_instance_valid(rb): rb.freeze = true
				if s.weapon_drop_body != null and is_instance_valid(s.weapon_drop_body): s.weapon_drop_body.freeze = true
		if e.sink < 0.0 and e.t > CORPSE_LIFE:
			e.sink = 0.0
		if e.sink >= 0.0:
			e.sink += dt
			for rb in s.rag_bodies:
				if rb != null and is_instance_valid(rb):
					rb.freeze = true
					rb.global_position.y -= dt * 0.12
			if e.sink > 5.0:
				_corpses.remove_at(i)
				s.queue_free()
				continue
		i += 1
	# loose chunks
	i = 0
	while i < _chunks.size():
		var c: Dictionary = _chunks[i]
		if not is_instance_valid(c.rb):
			_chunks.remove_at(i)
			continue
		c.t += dt
		if c.t > 7.0 and not c.rb.freeze and c.rb.linear_velocity.length_squared() < 0.04:
			c.rb.freeze = true
		if c.t > CHUNK_LIFE:
			c.rb.queue_free()
			_chunks.remove_at(i)
			continue
		i += 1

## Ragdoll body nearest to a point for a HitInfo.Part (or any part with -1).
static func body_near(s, part: int, point: Vector3) -> RigidBody3D:
	var best: RigidBody3D = null
	var bd := 1e9
	for i in s.rag_bodies.size():
		var rb = s.rag_bodies[i]
		if rb == null or not is_instance_valid(rb) or s.seg_severed[i]: continue
		if part >= 0 and SEG_PART[i] != part: continue
		var d: float = rb.global_position.distance_squared_to(point)
		if d < bd:
			bd = d; best = rb
	return best

## A bullet hit a dead body: more blood, wounds, it jerks, big rounds rip limbs off.
static func corpse_hit(s, h: HitInfo) -> void:
	var g := sys()
	if g == null or not s.ragdolled: return
	var rb := body_near(s, h.part, h.point)
	if rb == null: rb = body_near(s, -1, h.point)
	if rb == null: return
	rb.freeze = false
	rb.apply_impulse(h.dir.normalized() * clampf(h.damage, 10.0, 300.0) * 0.045, h.point - rb.global_position)
	bullet_hit(s, rb, h, false)
	var seg: int = rb.get_meta("seg", -1)
	if seg > 2 and (h.damage >= 85.0 and g._rng.randf() < 0.4 or h.damage >= 140.0 or (h.damage >= 40.0 and g._rng.randf() < 0.16)):
		sever(s, seg, h.dir, clampf(h.damage * 0.05, 4.0, 14.0))

## Blast on one dead body.
static func corpse_blast(s, pos: Vector3, radius: float, damage: float) -> void:
	var g := sys()
	if g == null or not s.ragdolled: return
	var chest = s.rag_bodies[2] if s.rag_bodies.size() > 2 else null
	var c: Vector3 = chest.global_position if chest != null and is_instance_valid(chest) else s.global_position
	var dist := c.distance_to(pos)
	if dist > radius * 1.3: return
	var f := clampf(1.0 - dist / (radius * 1.3), 0.0, 1.0)
	var eff := damage * f
	if eff > 160.0 and dist < radius * 0.5 and not s.gibbed:
		gib(s, pos, 10.0 + eff * 0.05)
		return
	if eff > 60.0:
		for k in 2:
			var seg: int = [3, 4, 5, 6, 7, 8, 9, 10, 11][g._rng.randi() % 9]
			if g._rng.randf() < clampf(eff / 300.0, 0.1, 0.7):
				sever(s, seg, c - pos, 6.0 + eff * 0.03)
	for rb in s.rag_bodies:
		if rb == null or not is_instance_valid(rb): continue
		rb.freeze = false
		var away: Vector3 = (rb.global_position - pos)
		away.y = maxf(away.y, 0.3)
		rb.apply_central_impulse(away.normalized() * eff * 0.04 * rb.mass / 6.0)
	spray(c, Vector3.UP, clampf(eff / 80.0, 0.5, 2.0))

## Push corpses and loose limbs/meat around an explosion (call from Explode.blast).
static func blast(pos: Vector3, radius: float, damage: float) -> void:
	var g := sys()
	if g == null: return
	var fr := Engine.get_physics_frames()
	for e in g._corpses.duplicate():
		var s = e.s
		if s == null or not is_instance_valid(s): continue
		if s.blast_frame == fr: continue
		s.blast_frame = fr
		corpse_blast(s, pos, radius, damage)
	for c in g._chunks:
		var rb = c.rb
		if not is_instance_valid(rb): continue
		var d: float = rb.global_position.distance_to(pos)
		if d > radius * 1.5: continue
		rb.freeze = false
		var away: Vector3 = (rb.global_position - pos)
		away.y = maxf(away.y, 0.4)
		rb.apply_central_impulse(away.normalized() * damage * (1.0 - d / (radius * 1.5)) * 0.03 * rb.mass)

static func corpse_count() -> int:
	return 0 if I == null or not is_instance_valid(I) else I._corpses.size()

static func stats() -> Dictionary:
	if I == null or not is_instance_valid(I): return {}
	return {corpses = I._corpses.size(), chunks = I._chunks.size(), drops = I._dn, decals = I._decals.size(),
		pools = I._pools.size(), spurts = I._spurts.size()}
