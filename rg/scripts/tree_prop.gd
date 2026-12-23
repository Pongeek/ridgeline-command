class_name TreeProp
extends StaticBody3D
## OWNER: world agent. A tree (oak, pine, birch, fruit, poplar). Standing trees are drawn through shared,
## region-split MultiMeshes (cheap); this node only holds the trunk collision. knock() hides the instances
## and drops the tree as a rigid body (layer U.L_DEBRIS) that topples away from the blast.

enum { OAK, PINE, BIRCH, FRUIT, POPLAR }

var kind := OAK
var height_m := 8.0
var trunk_r := 0.25
var knocked := false
var parts: Array = []           # [key, index, local Transform3D, Color, mesh name]
var _cs: CollisionShape3D

static var _meshes := {}
static var _pending := {}       # key -> Array of [Transform3D, Color]
static var _mm := {}            # key -> MultiMesh
static var _mat_leaf: ShaderMaterial
static var _mat_bark: ShaderMaterial
const REGION := 160.0

const FOLIAGE_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
global uniform float rg_snow;
global uniform float rg_wet;
global uniform float rg_sand;
global uniform vec2 rg_wind;
uniform float sway = 1.0;
varying float vn;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float t = TIME;
	float k = sway * 0.035 * max(VERTEX.y + 1.0, 0.0);
	float gale = length(rg_wind);
	k *= 1.0 + gale * 1.6;
	t *= 1.0 + 0.0 * gale;
	VERTEX.x += sin(t * 1.4 + wp.x * 0.31 + wp.z * 0.17) * k + sin(t * 5.3 + wp.x) * k * 0.25 * gale + rg_wind.x * 0.10 * sway * max(VERTEX.y + 1.0, 0.0);
	VERTEX.z += rg_wind.y * 0.10 * sway * max(VERTEX.y + 1.0, 0.0);
	VERTEX.z += cos(t * 1.1 + wp.z * 0.27 + wp.x * 0.11) * k * 0.8;
}
float h3(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }
void fragment() {
	vec3 wpos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float n = h3(floor(wpos * 5.0));
	float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y;
	float cover = smoothstep(0.35, 0.6, rg_snow * (up * 0.95 + 0.25 * n));
	vec3 leaf = COLOR.rgb;
	float lg = dot(leaf, vec3(0.3, 0.6, 0.1));
	leaf = mix(leaf, vec3(1.35, 1.12, 0.62) * (lg * 0.9 + 0.05), rg_sand * 0.8 * step(max(COLOR.r, COLOR.b), COLOR.g));
	ALBEDO = mix(leaf * (0.86 + 0.24 * n) * (1.0 - 0.3 * rg_wet), vec3(0.85, 0.88, 0.93), cover);
	ROUGHNESS = mix(0.88, 0.45, rg_wet * 0.7);
	BACKLIGHT = COLOR.rgb * 0.3 * sway;
}
"""

# ---------------------------------------------------------------- meshes
## Flat-shaded mesh; triangles are re-wound so they face away from `center` (Godot front faces are clockwise).
static func _flat_mesh(tris: PackedVector3Array, cols: PackedColorArray, center := Vector3.ZERO) -> ArrayMesh:
	var nrm := PackedVector3Array()
	nrm.resize(tris.size())
	for t in range(0, tris.size(), 3):
		var n := (tris[t + 2] - tris[t]).cross(tris[t + 1] - tris[t]).normalized()
		var cen := (tris[t] + tris[t + 1] + tris[t + 2]) / 3.0
		if n.dot(cen - center) < 0.0:
			var tv := tris[t + 1]; tris[t + 1] = tris[t + 2]; tris[t + 2] = tv
			var tc := cols[t + 1]; cols[t + 1] = cols[t + 2]; cols[t + 2] = tc
			n = -n
		nrm[t] = n; nrm[t + 1] = n; nrm[t + 2] = n
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = tris
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_COLOR] = cols
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

## Noisy low-poly sphere (radius ~1), darker underneath.
static func blob_mesh(seed_: int, bumps := 0.2) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = seed_
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v: Array = [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0), Vector3(0, -1, t), Vector3(0, 1, t),
		Vector3(0, -1, -t), Vector3(0, 1, -t), Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var f: Array = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
		[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	for i in v.size(): v[i] = (v[i] as Vector3).normalized()
	# one subdivision
	var mids := {}
	var f2: Array = []
	for tri in f:
		var m3: Array = []
		for e in 3:
			var a: int = tri[e]
			var b2: int = tri[(e + 1) % 3]
			var key := mini(a, b2) * 1000 + maxi(a, b2)
			if not mids.has(key):
				v.append(((v[a] as Vector3) + (v[b2] as Vector3)).normalized())
				mids[key] = v.size() - 1
			m3.append(mids[key])
		f2.append([tri[0], m3[0], m3[2]]); f2.append([tri[1], m3[1], m3[0]]); f2.append([tri[2], m3[2], m3[1]]); f2.append([m3[0], m3[1], m3[2]])
	for i in v.size():
		var p: Vector3 = v[i]
		v[i] = p * (1.0 + r.randf_range(-bumps, bumps))
		v[i].y *= 0.85
	var tris := PackedVector3Array()
	var cols := PackedColorArray()
	for tri in f2:
		for e in 3:
			var p: Vector3 = v[tri[e]]
			tris.append(p)
			var s := clampf(0.72 + (p.y + 1.0) * 0.18 + r.randf_range(-0.04, 0.04), 0.6, 1.1)
			cols.append(Color(s, s, s))
	return _flat_mesh(tris, cols)

## Jagged cone layer for pines (radius 1, height 1, base at y=0).
static func cone_mesh(seed_: int) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = seed_
	var seg := 10
	var ring: Array = []
	for i in seg:
		var a := TAU * i / seg
		var rad := 1.0 if i % 2 == 0 else 0.72
		ring.append(Vector3(cos(a) * rad, (0.0 if i % 2 == 0 else 0.12) + r.randf_range(-0.04, 0.04), sin(a) * rad))
	var apex := Vector3(r.randf_range(-0.05, 0.05), 1.0, r.randf_range(-0.05, 0.05))
	var inner := Vector3(0, 0.2, 0)
	var tris := PackedVector3Array()
	var cols := PackedColorArray()
	for i in seg:
		var a: Vector3 = ring[i]
		var b2: Vector3 = ring[(i + 1) % seg]
		tris.append_array([apex, b2, a])
		cols.append_array([Color(1.05, 1.05, 1.05), Color(0.8, 0.8, 0.8), Color(0.8, 0.8, 0.8)])
		tris.append_array([inner, a, b2])
		cols.append_array([Color(0.55, 0.55, 0.55), Color(0.65, 0.65, 0.65), Color(0.65, 0.65, 0.65)])
	return _flat_mesh(tris, cols, Vector3(0, 0.45, 0))

## Tapered hex trunk, base at y=0, height 1, radius 1 -> 0.6.
static func trunk_mesh() -> ArrayMesh:
	var seg := 6
	var tris := PackedVector3Array()
	var cols := PackedColorArray()
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var b0 := Vector3(cos(a0), 0, sin(a0)); var b1 := Vector3(cos(a1), 0, sin(a1))
		var t0 := Vector3(cos(a0) * 0.6, 1, sin(a0) * 0.6); var t1 := Vector3(cos(a1) * 0.6, 1, sin(a1) * 0.6)
		tris.append_array([b0, t0, b1, b1, t0, t1])
		cols.append_array([Color(0.8, 0.8, 0.8), Color(1, 1, 1), Color(0.8, 0.8, 0.8), Color(0.8, 0.8, 0.8), Color(1, 1, 1), Color(1, 1, 1)])
	return _flat_mesh(tris, cols, Vector3(0, 0.5, 0))

static func mesh(name: String) -> Mesh:
	if _meshes.has(name): return _meshes[name]
	var m: Mesh
	match name:
		"trunk": m = trunk_mesh()
		"blob0": m = blob_mesh(11)
		"blob1": m = blob_mesh(23, 0.26)
		"blob2": m = blob_mesh(37, 0.14)
		"cone0": m = cone_mesh(5)
		"cone1": m = cone_mesh(9)
		"rock0": m = blob_mesh(101, 0.3)
		"rock1": m = blob_mesh(131, 0.38)
		"rock2": m = blob_mesh(177, 0.22)
		_: m = blob_mesh(1)
	_meshes[name] = m
	return m

static func material(bark: bool) -> ShaderMaterial:
	if _mat_leaf == null:
		var sh := Shader.new()
		sh.code = FOLIAGE_SHADER
		_mat_leaf = ShaderMaterial.new()
		_mat_leaf.shader = sh
		_mat_leaf.set_shader_parameter("sway", 1.0)
		_mat_bark = ShaderMaterial.new()
		_mat_bark.shader = sh
		_mat_bark.set_shader_parameter("sway", 0.0)
	return _mat_bark if bark else _mat_leaf

static func _key(name: String, p: Vector3) -> String:
	return "%s|%d|%d" % [name, int(floor(p.x / REGION)), int(floor(p.z / REGION))]

## Register one drawn piece; returns [key, index].
static func add_instance(name: String, xf: Transform3D, c: Color) -> Array:
	var key := _key(name, xf.origin)
	if not _pending.has(key): _pending[key] = []
	_pending[key].append([xf, c])
	return [key, _pending[key].size() - 1]

## Build every MultiMesh registered so far (call once after placing all trees, bushes and rocks).
static func build_render(parent: Node3D) -> void:
	for key in _pending:
		var list: Array = _pending[key]
		var name: String = (key as String).split("|")[0]
		var m := MultiMesh.new()
		m.transform_format = MultiMesh.TRANSFORM_3D
		m.use_colors = true
		m.mesh = mesh(name)
		m.instance_count = list.size()
		for i in list.size():
			m.set_instance_transform(i, list[i][0])
			m.set_instance_color(i, list[i][1])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = m
		mi.material_override = material(name == "trunk" or name.begins_with("rock"))
		if name.begins_with("blob") or name.begins_with("cone"): mi.visibility_range_end = 900.0
		parent.add_child(mi)
		_mm[key] = m

static func reset_static() -> void:
	_pending.clear()
	_mm.clear()

## Bush (no collision): a few blobs on the ground.
static func add_bush(p: Vector3, r: RandomNumberGenerator, tint: Color) -> void:
	if World.I != null:
		for b in World.I.buildings_near(p, 1.0):      # not through a wall or on the living-room floor
			var lp: Vector3 = (b as Building).global_transform.affine_inverse() * p
			if lp.x > -0.8 and lp.z > -0.8 and lp.x < b.nx * Building.S + 0.8 and lp.z < b.nz * Building.S + 0.8: return
	for n in r.randi_range(1, 3):
		var s := r.randf_range(0.5, 1.1)
		var off := Vector3(r.randf_range(-0.7, 0.7), s * 0.55, r.randf_range(-0.7, 0.7))
		var b := Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(s * r.randf_range(1.0, 1.4), s, s * r.randf_range(1.0, 1.4)))
		add_instance("blob%d" % r.randi_range(0, 2), Transform3D(b, p + off), tint.lightened(r.randf_range(-0.12, 0.1)))

# ---------------------------------------------------------------- setup
func setup(pos: Vector3, r: RandomNumberGenerator, k := -1) -> void:
	kind = k if k >= 0 else (PINE if r.randf() < 0.35 else (BIRCH if r.randf() < 0.18 else (POPLAR if r.randf() < 0.08 else OAK)))
	collision_layer = U.L_WORLD
	collision_mask = 0
	set_meta("surface", "wood")
	var yaw := r.randf() * TAU
	position = pos
	rotation.y = yaw
	var base := Transform3D(Basis(Vector3.UP, yaw), pos)
	var green := Color(0.28, 0.43, 0.17).lerp(Color(0.42, 0.53, 0.20), r.randf())
	if r.randf() < 0.08: green = [Color(0.78, 0.46, 0.16), Color(0.80, 0.66, 0.22), Color(0.64, 0.24, 0.14)][r.randi() % 3]
	var bark := Color(0.36, 0.27, 0.20).lerp(Color(0.44, 0.36, 0.28), r.randf())
	var trunk_h := 3.0
	match kind:
		OAK:
			height_m = r.randf_range(7.0, 11.0)
			trunk_r = r.randf_range(0.22, 0.38)
			trunk_h = height_m * 0.55
			_part(base, "trunk", Transform3D(Basis().scaled(Vector3(trunk_r, trunk_h, trunk_r)), Vector3.ZERO), bark)
			var crown := height_m * 0.42
			for n in r.randi_range(4, 7):
				var s := crown * r.randf_range(0.38, 0.6)
				var o := Vector3(r.randf_range(-0.55, 0.55) * crown, height_m - crown + r.randf_range(-0.15, 0.45) * crown, r.randf_range(-0.55, 0.55) * crown)
				_part(base, "blob%d" % r.randi_range(0, 2), Transform3D(Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(s * 1.1, s * 0.9, s * 1.1)), o), green.lightened(r.randf_range(-0.1, 0.08)))
		PINE:
			height_m = r.randf_range(10.0, 17.0)
			trunk_r = r.randf_range(0.2, 0.32)
			trunk_h = height_m * 0.9
			green = Color(0.13, 0.27, 0.16).lerp(Color(0.20, 0.36, 0.20), r.randf())
			_part(base, "trunk", Transform3D(Basis().scaled(Vector3(trunk_r, trunk_h, trunk_r)), Vector3.ZERO), bark.darkened(0.15))
			var layers := r.randi_range(4, 6)
			for n in layers:
				var t := float(n) / layers
				var rad := lerpf(height_m * 0.24, height_m * 0.07, t)
				var y := lerpf(height_m * 0.25, height_m * 0.82, t)
				_part(base, "cone%d" % (n % 2), Transform3D(Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(rad, height_m * 0.26, rad)), Vector3(0, y, 0)), green.lightened(t * 0.12))
		BIRCH:
			height_m = r.randf_range(8.0, 12.0)
			trunk_r = r.randf_range(0.14, 0.2)
			trunk_h = height_m * 0.8
			_part(base, "trunk", Transform3D(Basis().scaled(Vector3(trunk_r, trunk_h, trunk_r)), Vector3.ZERO), Color(0.86, 0.84, 0.78))
			green = Color(0.45, 0.58, 0.22).lerp(Color(0.6, 0.62, 0.25), r.randf())
			for n in r.randi_range(3, 5):
				var s := r.randf_range(1.1, 1.8)
				var o := Vector3(r.randf_range(-1.0, 1.0), height_m * r.randf_range(0.55, 0.9), r.randf_range(-1.0, 1.0))
				_part(base, "blob%d" % r.randi_range(0, 2), Transform3D(Basis().scaled(Vector3(s, s * 1.2, s)), o), green.lightened(r.randf_range(-0.08, 0.1)))
		FRUIT:
			height_m = r.randf_range(4.0, 5.5)
			trunk_r = r.randf_range(0.14, 0.2)
			trunk_h = height_m * 0.5
			_part(base, "trunk", Transform3D(Basis().scaled(Vector3(trunk_r, trunk_h, trunk_r)), Vector3.ZERO), bark)
			var fc := green
			if r.randf() < 0.35: fc = Color(0.93, 0.70, 0.78)
			for n in r.randi_range(3, 5):
				var s := r.randf_range(1.0, 1.6)
				var o := Vector3(r.randf_range(-0.9, 0.9), height_m * r.randf_range(0.6, 0.85), r.randf_range(-0.9, 0.9))
				_part(base, "blob%d" % r.randi_range(0, 2), Transform3D(Basis().scaled(Vector3(s, s * 0.85, s)), o), fc.lightened(r.randf_range(-0.08, 0.08)))
		POPLAR:
			height_m = r.randf_range(12.0, 17.0)
			trunk_r = r.randf_range(0.2, 0.28)
			trunk_h = height_m * 0.4
			_part(base, "trunk", Transform3D(Basis().scaled(Vector3(trunk_r, trunk_h, trunk_r)), Vector3.ZERO), bark)
			for n in 4:
				var o := Vector3(r.randf_range(-0.3, 0.3), height_m * (0.35 + n * 0.17), r.randf_range(-0.3, 0.3))
				_part(base, "blob%d" % (n % 3), Transform3D(Basis().scaled(Vector3(1.4, height_m * 0.16, 1.4)), o), green.darkened(0.05))
	_cs = CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = trunk_r * 1.1 + 0.05
	cyl.height = maxf(trunk_h, 2.0)
	_cs.shape = cyl
	_cs.position = Vector3(0, cyl.height * 0.5, 0)
	add_child(_cs)

func _part(base: Transform3D, name: String, local: Transform3D, c: Color) -> void:
	var ki := add_instance(name, base * local, c)
	parts.append([ki[0], ki[1], local, c, name])

# ---------------------------------------------------------------- knock down
func knock(from: Vector3, force: float) -> void:
	if knocked: return
	knocked = true
	var hidden := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), global_position)
	var by_mesh := {}
	for p in parts:
		if _mm.has(p[0]): (_mm[p[0]] as MultiMesh).set_instance_transform(p[1], hidden)
		if not by_mesh.has(p[4]): by_mesh[p[4]] = []
		by_mesh[p[4]].append(p)
	if _cs != null: _cs.set_deferred("disabled", true)
	var body := RigidBody3D.new()
	body.collision_layer = U.L_DEBRIS
	body.collision_mask = U.L_WORLD | U.L_DEBRIS | U.L_VEHICLE
	body.mass = clampf(height_m * trunk_r * 90.0, 60.0, 900.0)
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = Vector3(0, height_m * 0.45, 0)
	body.angular_damp = 0.4
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = trunk_r + 0.05
	cyl.height = height_m * 0.85
	cs.shape = cyl
	cs.position = Vector3(0, cyl.height * 0.5, 0)
	body.add_child(cs)
	var cs2 := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = clampf(height_m * 0.2, 0.8, 2.6)
	cs2.shape = sp
	cs2.position = Vector3(0, height_m * 0.72, 0)
	body.add_child(cs2)
	for name in by_mesh:
		var list: Array = by_mesh[name]
		var m := MultiMesh.new()
		m.transform_format = MultiMesh.TRANSFORM_3D
		m.use_colors = true
		m.mesh = mesh(name)
		m.instance_count = list.size()
		for i in list.size():
			m.set_instance_transform(i, list[i][2])
			m.set_instance_color(i, (list[i][3] as Color).darkened(0.05))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = m
		mi.material_override = material(name == "trunk")
		body.add_child(mi)
	var gt := global_transform
	if WorldDebris.I != null: WorldDebris.I.adopt(body, randf_range(45.0, 70.0))
	else: get_parent().add_child(body)
	body.global_transform = gt
	var dir := U.flat(gt.origin - from)
	if dir.length_squared() < 0.01: dir = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
	dir = dir.normalized()
	var imp := clampf(force, 40.0, 900.0) * body.mass / 260.0
	body.apply_impulse(dir * imp, Vector3(0, height_m * 0.7, 0))
	body.apply_central_impulse(Vector3.UP * body.mass * 0.6)

## Surface name for impacts.
func surface() -> String: return "wood"
