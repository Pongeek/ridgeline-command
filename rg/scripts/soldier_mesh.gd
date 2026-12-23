class_name SoldierMesh
## OWNER: soldier agent. Builds merged vertex-colored meshes for soldier body segments and weapons.
## Every segment is ONE mesh (one draw call) built from many boxes/cylinders/balls, cached per look.

static var _cache := {}
static var _mats := {}
static var _box_arr: Array = []
static var _cyl_arr: Array = []
static var _ball_arr: Array = []

const SKINS := [Color(0.86, 0.68, 0.55), Color(0.74, 0.55, 0.42), Color(0.56, 0.39, 0.28), Color(0.38, 0.26, 0.19)]
const VIS_LAYER := 2              # soldier meshes render on visual layer 2 (blood decals skip it)

static func _prims() -> void:
	if not _box_arr.is_empty(): return
	var b := BoxMesh.new()
	_box_arr = b.get_mesh_arrays()
	var c := CylinderMesh.new()
	c.top_radius = 0.5; c.bottom_radius = 0.5; c.height = 1.0; c.radial_segments = 8; c.rings = 1
	_cyl_arr = c.get_mesh_arrays()
	var s := SphereMesh.new()
	s.radius = 0.5; s.height = 1.0; s.radial_segments = 10; s.rings = 6
	_ball_arr = s.get_mesh_arrays()

static func mat(kind: String) -> StandardMaterial3D:
	if _mats.has(kind): return _mats[kind]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	match kind:
		"cloth": m.roughness = 0.93
		"skin":
			m.roughness = 0.6
			m.rim_enabled = true; m.rim = 0.15; m.rim_tint = 0.6
		"gear": m.roughness = 0.78
		"metal": m.roughness = 0.45; m.metallic = 0.6; m.metallic_specular = 0.5
		"meat":
			m.roughness = 0.25; m.metallic_specular = 0.7
		_: m.roughness = 0.85
	_mats[kind] = m
	return m

## Glossy blood / wound material (not vertex colored).
static func wet(c: Color, rough := 0.18) -> StandardMaterial3D:
	var key := "wet|%s|%.2f" % [c.to_html(), rough]
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic_specular = 0.8
	m.clearcoat_enabled = true
	m.clearcoat = 0.6
	m.clearcoat_roughness = 0.1
	_mats[key] = m
	return m

class Kit:
	var st := SurfaceTool.new()
	var rng := RandomNumberGenerator.new()
	var jitter := 0.035
	var n := 0
	func _init(seed_v: int) -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		rng.seed = seed_v
	func col(c: Color) -> Color:
		var j := rng.randf_range(-jitter, jitter)
		return Color(clampf(c.r + j, 0.0, 1.0), clampf(c.g + j, 0.0, 1.0), clampf(c.b + j * 0.8, 0.0, 1.0), 1.0)
	func prim(arr: Array, xf: Transform3D, c: Color) -> void:
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var cc := col(c)
		var nb := xf.basis.inverse().transposed()
		for i in idx:
			st.set_color(cc)
			st.set_normal((nb * norms[i]).normalized())
			st.add_vertex(xf * verts[i])
		n += 1
	func xf(center: Vector3, size: Vector3, rot_deg: Vector3) -> Transform3D:
		var b := Basis.from_euler(rot_deg * (PI / 180.0)) * Basis.from_scale(size)
		return Transform3D(b, center)
	func box(center: Vector3, size: Vector3, c: Color, rot := Vector3.ZERO) -> void:
		prim(SoldierMesh._box_arr, xf(center, size, rot), c)
	## Cylinder along local Y (rotate with rot).
	func cyl(center: Vector3, r: float, h: float, c: Color, rot := Vector3.ZERO) -> void:
		prim(SoldierMesh._cyl_arr, xf(center, Vector3(r * 2.0, h, r * 2.0), rot), c)
	## Cylinder along Z.
	func zcyl(center: Vector3, r: float, h: float, c: Color) -> void:
		prim(SoldierMesh._cyl_arr, xf(center, Vector3(r * 2.0, h, r * 2.0), Vector3(90, 0, 0)), c)
	func ball(center: Vector3, size: Vector3, c: Color, rot := Vector3.ZERO) -> void:
		prim(SoldierMesh._ball_arr, xf(center, size, rot), c)
	func done() -> ArrayMesh:
		return st.commit()

static func _cached(key: String, maker: Callable) -> Mesh:
	if _cache.has(key): return _cache[key]
	_prims()
	var m: Mesh = maker.call()
	_cache[key] = m
	return m

static func uniform(team: int) -> Color: return Service.uniform(team)
static func uniform_dark(team: int) -> Color: return Service.uniform_dark(team)
static func vest(team: int) -> Color:
	var d: Color = Service.uniform_dark(team)
	return d.lerp(Color(0.2, 0.2, 0.18), 0.35)
const BOOT := Color(0.17, 0.13, 0.1)
const GLOVE := Color(0.12, 0.12, 0.11)
const STRAP := Color(0.1, 0.1, 0.09)

## Camo blotches on a box face set.
static func _camo(k: Kit, team: int, center: Vector3, size: Vector3, count: int) -> void:
	var d: Color = uniform_dark(team)
	var lt: Color = uniform(team).lightened(0.12)
	for i in count:
		var c := d if i % 2 == 0 else lt
		var p := center + Vector3(k.rng.randf_range(-0.45, 0.45) * size.x, k.rng.randf_range(-0.45, 0.45) * size.y, 0.0)
		var front := 1.0 if k.rng.randf() < 0.5 else -1.0
		p.z = center.z + front * (size.z * 0.5 + 0.003)
		k.box(p, Vector3(size.x * k.rng.randf_range(0.2, 0.4), size.y * k.rng.randf_range(0.12, 0.3), 0.008), c, Vector3(0, 0, k.rng.randf_range(-40, 40)))

# ---------- body segments (pivot-local space, Y up, faces +Z) ----------
static func pelvis(team: int, role: int) -> Mesh:
	return _cached("pelvis|%d|%d" % [team, role], func():
		var k := Kit.new(11 + team)
		var u := uniform(team)
		k.box(Vector3(0, -0.04, 0), Vector3(0.34, 0.17, 0.21), u)
		k.box(Vector3(0, 0.03, 0), Vector3(0.36, 0.06, 0.23), STRAP)            # belt
		k.box(Vector3(0, 0.03, 0.118), Vector3(0.07, 0.045, 0.01), Color(0.35, 0.33, 0.28), Vector3.ZERO)  # buckle
		k.box(Vector3(0.17, -0.02, 0.06), Vector3(0.05, 0.1, 0.09), vest(team))  # dump pouch
		k.box(Vector3(-0.19, -0.06, 0.0), Vector3(0.05, 0.13, 0.1), STRAP)      # holster
		k.box(Vector3(0.1, -0.03, -0.12), Vector3(0.12, 0.08, 0.05), vest(team)) # butt pack
		_camo(k, team, Vector3(0, -0.04, 0), Vector3(0.34, 0.17, 0.21), 4)
		return k.done())

static func stomach(team: int, role: int) -> Mesh:
	return _cached("stomach|%d|%d" % [team, role], func():
		var k := Kit.new(21 + team)
		var u := uniform(team)
		var v := vest(team)
		k.box(Vector3(0, 0.1, 0), Vector3(0.32, 0.22, 0.2), u)
		k.box(Vector3(0, 0.15, 0.005), Vector3(0.35, 0.13, 0.235), v)          # vest lower
		for i in 3:
			k.box(Vector3(-0.09 + i * 0.09, 0.15, 0.135), Vector3(0.075, 0.11, 0.045), v.darkened(0.12))
			k.box(Vector3(-0.09 + i * 0.09, 0.205, 0.137), Vector3(0.078, 0.02, 0.05), v.darkened(0.25))
		_camo(k, team, Vector3(0, 0.07, 0), Vector3(0.32, 0.12, 0.2), 3)
		return k.done())

static func chest(team: int, role: int) -> Mesh:
	return _cached("chest|%d|%d" % [team, role], func():
		var k := Kit.new(31 + team * 7 + role)
		var u := uniform(team)
		var v := vest(team)
		var accent: Color = Defs.TEAM_MAIN[team]
		k.box(Vector3(0, 0.15, 0), Vector3(0.4, 0.3, 0.22), u)                   # torso
		k.box(Vector3(0, 0.14, 0.0), Vector3(0.38, 0.27, 0.27), v)               # plate carrier
		k.box(Vector3(0, 0.15, 0.14), Vector3(0.27, 0.2, 0.012), v.darkened(0.15))  # front plate edge
		k.box(Vector3(0.12, 0.27, 0.0), Vector3(0.07, 0.04, 0.28), STRAP)        # shoulder straps
		k.box(Vector3(-0.12, 0.27, 0.0), Vector3(0.07, 0.04, 0.28), STRAP)
		k.box(Vector3(0, 0.3, 0.02), Vector3(0.2, 0.05, 0.16), u.darkened(0.1))  # collar
		k.box(Vector3(0.09, 0.2, 0.15), Vector3(0.08, 0.06, 0.04), v.darkened(0.2))  # radio/admin pouch
		k.box(Vector3(-0.1, 0.21, 0.15), Vector3(0.05, 0.09, 0.04), STRAP)       # tourniquet holder
		k.box(Vector3(-0.1, 0.21, 0.172), Vector3(0.03, 0.07, 0.01), Color(0.6, 0.15, 0.1))
		_camo(k, team, Vector3(0, 0.15, 0), Vector3(0.4, 0.3, 0.22), 5)
		k.box(Vector3(0.0, 0.305, -0.11), Vector3(0.26, 0.02, 0.09), accent)      # shoulder marker panel
		# back gear
		match role:
			Defs.Role.LEADER:
				k.box(Vector3(0.0, 0.14, -0.18), Vector3(0.22, 0.26, 0.11), v.darkened(0.1))  # radio pack
				k.cyl(Vector3(0.08, 0.5, -0.2), 0.006, 0.55, STRAP)                         # antenna
				k.box(Vector3(0.0, 0.27, -0.19), Vector3(0.12, 0.03, 0.08), accent.darkened(0.3))
			Defs.Role.MEDIC:
				k.box(Vector3(0.0, 0.12, -0.2), Vector3(0.3, 0.3, 0.15), Color(0.55, 0.52, 0.45))  # med bag
				k.box(Vector3(0.0, 0.14, -0.281), Vector3(0.12, 0.12, 0.01), Color(0.85, 0.85, 0.8))
			Defs.Role.GUNNER:
				k.box(Vector3(0.0, 0.1, -0.17), Vector3(0.26, 0.22, 0.1), v.darkened(0.1))  # ammo can pack
				k.box(Vector3(0.0, 0.1, -0.225), Vector3(0.18, 0.14, 0.02), Color(0.25, 0.28, 0.2))
			Defs.Role.ENGINEER:
				k.box(Vector3(0, 0.12, -0.19), Vector3(0.3, 0.26, 0.13), Color(0.55, 0.38, 0.12))   # tool pack
				k.box(Vector3(0, 0.27, -0.19), Vector3(0.31, 0.04, 0.14), STRAP)
				k.box(Vector3(0.18, 0.16, -0.2), Vector3(0.035, 0.42, 0.035), Color(0.5, 0.52, 0.54))  # wrench
				k.box(Vector3(0.18, 0.38, -0.2), Vector3(0.09, 0.06, 0.04), Color(0.5, 0.52, 0.54))
				k.box(Vector3(0, 0.06, 0.155), Vector3(0.3, 0.05, 0.03), Color(0.85, 0.6, 0.15))    # hi-vis strip
			Defs.Role.SNIPER, Defs.Role.SPOTTER:
				var gr := RandomNumberGenerator.new()
				gr.seed = 77 + role
				for i in 46:            # ghillie rags
					var a := gr.randf() * TAU
					var c := Color(0.3, 0.33, 0.17).lerp(Color(0.42, 0.36, 0.22), gr.randf()).lerp(u, 0.25)
					k.box(Vector3(sin(a) * 0.21, gr.randf_range(-0.05, 0.31), cos(a) * 0.15), Vector3(0.05, gr.randf_range(0.07, 0.16), 0.03), c, Vector3(gr.randf_range(-25, 25), rad_to_deg(a), gr.randf_range(-20, 20)))
				if role == Defs.Role.SPOTTER:
					k.box(Vector3(0, 0.19, 0.19), Vector3(0.13, 0.07, 0.07), STRAP)                # binoculars
					k.box(Vector3(0.18, 0.2, -0.18), Vector3(0.07, 0.4, 0.07), Color(0.2, 0.22, 0.18))   # spotting scope
			Defs.Role.FLAMER:
				for x in [-0.085, 0.085]:
					k.cyl(Vector3(x, 0.14, -0.21), 0.078, 0.4, Color(0.55, 0.16, 0.08))
					k.cyl(Vector3(x, 0.36, -0.21), 0.05, 0.06, Color(0.25, 0.25, 0.26))
				k.box(Vector3(0, 0.12, -0.21), Vector3(0.33, 0.04, 0.18), STRAP)
				k.box(Vector3(0.0, 0.14, 0.16), Vector3(0.3, 0.26, 0.03), Color(0.3, 0.24, 0.17))      # leather apron
			Defs.Role.MORTAR:
				k.box(Vector3(-0.02, 0.2, -0.21), Vector3(0.1, 0.85, 0.1), Color(0.24, 0.27, 0.2), Vector3(0, 0, 24))  # tube
				k.box(Vector3(0.02, 0.1, -0.29), Vector3(0.32, 0.32, 0.035), Color(0.2, 0.22, 0.18))   # base plate
			Defs.Role.GRENADIER:
				for i in 6: k.box(Vector3(-0.15 + i * 0.06, 0.27 - i * 0.045, 0.165), Vector3(0.045, 0.07, 0.045), Color(0.72, 0.56, 0.2), Vector3(0, 0, -35))
				k.box(Vector3(0, 0.12, -0.17), Vector3(0.26, 0.24, 0.1), v.darkened(0.1))
			Defs.Role.BREACHER:
				k.box(Vector3(0, 0.14, 0.17), Vector3(0.36, 0.32, 0.04), v.darkened(0.3))               # heavy front plate
				k.box(Vector3(0.22, 0.27, 0), Vector3(0.12, 0.1, 0.22), v.darkened(0.25))               # shoulder plates
				k.box(Vector3(-0.22, 0.27, 0), Vector3(0.12, 0.1, 0.22), v.darkened(0.25))
				k.box(Vector3(0, 0.2, -0.18), Vector3(0.05, 0.72, 0.05), Color(0.42, 0.28, 0.15), Vector3(0, 0, -28))  # sledgehammer
				k.box(Vector3(0.18, 0.5, -0.18), Vector3(0.2, 0.1, 0.1), Color(0.3, 0.3, 0.32), Vector3(0, 0, -28))
			Defs.Role.RADIO:
				k.box(Vector3(0, 0.14, -0.2), Vector3(0.32, 0.36, 0.16), Color(0.24, 0.28, 0.2))
				k.box(Vector3(0, 0.29, -0.285), Vector3(0.22, 0.05, 0.01), Color(0.6, 0.8, 0.5))
				k.cyl(Vector3(0.13, 0.75, -0.2), 0.008, 0.95, STRAP)
				k.cyl(Vector3(-0.13, 0.55, -0.2), 0.008, 0.55, STRAP)
			_:
				k.box(Vector3(0.0, 0.12, -0.17), Vector3(0.24, 0.24, 0.1), v.darkened(0.05))  # assault pack
				k.box(Vector3(0.0, 0.25, -0.17), Vector3(0.26, 0.04, 0.11), STRAP)
		return k.done())

static func head(team: int, skin: int) -> Mesh:
	return _cached("head|%d|%d" % [team, skin], func():
		var k := Kit.new(41 + skin)
		k.jitter = 0.015
		var s: Color = SKINS[skin % SKINS.size()]
		k.cyl(Vector3(0, 0.03, 0), 0.055, 0.09, s.darkened(0.05))                 # neck
		k.ball(Vector3(0, 0.13, 0.005), Vector3(0.18, 0.23, 0.21), s)             # skull
		k.box(Vector3(0, 0.07, 0.045), Vector3(0.13, 0.07, 0.11), s)              # jaw
		k.box(Vector3(0, 0.125, 0.105), Vector3(0.03, 0.05, 0.035), s.darkened(0.05), Vector3(-10, 0, 0))  # nose
		k.box(Vector3(0.04, 0.15, 0.093), Vector3(0.035, 0.018, 0.01), Color(0.1, 0.08, 0.07))  # eyes
		k.box(Vector3(-0.04, 0.15, 0.093), Vector3(0.035, 0.018, 0.01), Color(0.1, 0.08, 0.07))
		k.box(Vector3(0, 0.17, 0.095), Vector3(0.11, 0.012, 0.012), s.darkened(0.35))  # brows
		k.box(Vector3(0, 0.085, 0.1), Vector3(0.05, 0.01, 0.01), s.darkened(0.3))   # mouth
		k.ball(Vector3(0.092, 0.13, 0.0), Vector3(0.025, 0.05, 0.035), s.darkened(0.08))  # ears
		k.ball(Vector3(-0.092, 0.13, 0.0), Vector3(0.025, 0.05, 0.035), s.darkened(0.08))
		k.box(Vector3(0, 0.07, 0.07), Vector3(0.12, 0.05, 0.08), s.darkened(0.25).lerp(Color(0.15, 0.12, 0.1), 0.4))  # stubble
		return k.done())

static func helmet(team: int, role: int) -> Mesh:
	return _cached("helmet|%d|%d" % [team, role], func():
		var k := Kit.new(51 + team)
		var hc: Color = uniform(team).darkened(0.1)
		var accent: Color = Defs.TEAM_MAIN[team]
		k.ball(Vector3(0, 0.2, -0.005), Vector3(0.25, 0.17, 0.27), hc)            # shell
		k.box(Vector3(0, 0.155, 0.0), Vector3(0.255, 0.035, 0.275), hc.darkened(0.15))  # rim
		k.box(Vector3(0, 0.19, -0.13), Vector3(0.07, 0.035, 0.03), STRAP)          # counterweight
		k.box(Vector3(0, 0.23, 0.11), Vector3(0.05, 0.03, 0.04), STRAP)            # NVG mount
		k.prim(SoldierMesh._cyl_arr, k.xf(Vector3(0.0, 0.172, -0.003), Vector3(0.264, 0.034, 0.284), Vector3.ZERO), accent)  # team band
		k.box(Vector3(0, 0.284, -0.005), Vector3(0.09, 0.012, 0.13), accent)      # top panel, readable from the command camera
		match role:
			Defs.Role.SNIPER, Defs.Role.SPOTTER:
				for i in 16:
					var a := i * TAU / 16.0
					k.box(Vector3(sin(a) * 0.13, 0.17, cos(a) * 0.14), Vector3(0.06, 0.1, 0.03), Color(0.3, 0.33, 0.17).lerp(Color(0.42, 0.36, 0.22), fmod(i * 0.37, 1.0)), Vector3(18, rad_to_deg(a), 0))
			Defs.Role.BREACHER:
				k.box(Vector3(0, 0.12, 0.145), Vector3(0.2, 0.17, 0.015), Color(0.16, 0.2, 0.23))        # face shield
				k.box(Vector3(0, 0.215, 0.13), Vector3(0.24, 0.03, 0.05), STRAP)
			Defs.Role.FLAMER:
				k.box(Vector3(0, 0.1, 0.12), Vector3(0.16, 0.15, 0.06), Color(0.13, 0.13, 0.12))         # gas mask
				for x in [-0.04, 0.04]: k.box(Vector3(x, 0.14, 0.153), Vector3(0.05, 0.045, 0.01), Color(0.75, 0.5, 0.15))
				k.box(Vector3(0, 0.06, 0.17), Vector3(0.06, 0.06, 0.06), Color(0.25, 0.27, 0.22))
			Defs.Role.ENGINEER:
				k.box(Vector3(0, 0.215, 0), Vector3(0.258, 0.02, 0.278), Color(0.9, 0.65, 0.15))
			Defs.Role.RADIO:
				k.box(Vector3(0.12, 0.13, 0), Vector3(0.04, 0.09, 0.08), STRAP)
		k.box(Vector3(0.105, 0.09, 0.02), Vector3(0.012, 0.1, 0.012), STRAP)      # chin straps
		k.box(Vector3(-0.105, 0.09, 0.02), Vector3(0.012, 0.1, 0.012), STRAP)
		if role == Defs.Role.LEADER:
			k.box(Vector3(0.0, 0.18, 0.126), Vector3(0.14, 0.04, 0.03), Color(0.12, 0.14, 0.13))  # goggles on helmet
		return k.done())

static func upper_arm(team: int, left: bool, role: int) -> Mesh:
	return _cached("uarm|%d|%s|%d" % [team, left, role], func():
		var k := Kit.new(61 + int(left))
		var u := uniform(team)
		var side := 1.0 if left else -1.0
		k.ball(Vector3(0, -0.01, 0), Vector3(0.12, 0.11, 0.12), u)
		k.cyl(Vector3(0, -0.15, 0), 0.055, 0.28, u)
		k.box(Vector3(side * 0.055, -0.07, 0), Vector3(0.012, 0.06, 0.06), Defs.TEAM_MAIN[0 if team == 0 else 1])   # team patch
		if role == Defs.Role.MEDIC and left:
			k.cyl(Vector3(0, -0.12, 0), 0.058, 0.05, Color(0.88, 0.88, 0.84))   # white armband
		_camo(k, team, Vector3(0, -0.15, 0), Vector3(0.11, 0.26, 0.11), 2)
		return k.done())

static func forearm(team: int, skin: int) -> Mesh:
	return _cached("farm|%d|%d" % [team, skin], func():
		var k := Kit.new(71)
		var u := uniform(team)
		k.cyl(Vector3(0, -0.11, 0), 0.048, 0.22, u)
		k.cyl(Vector3(0, -0.215, 0), 0.042, 0.035, SKINS[skin % SKINS.size()])   # wrist
		k.box(Vector3(0, -0.28, 0.008), Vector3(0.065, 0.1, 0.045), GLOVE)       # glove/hand
		k.box(Vector3(0, -0.33, 0.02), Vector3(0.055, 0.035, 0.04), GLOVE)
		return k.done())

static func thigh(team: int) -> Mesh:
	return _cached("thigh|%d" % team, func():
		var k := Kit.new(81 + team)
		var u := uniform(team)
		k.cyl(Vector3(0, -0.2, 0), 0.078, 0.42, u)
		k.box(Vector3(0.075, -0.22, 0.01), Vector3(0.03, 0.12, 0.1), u.darkened(0.1))  # cargo pocket
		k.box(Vector3(0, -0.41, 0.065), Vector3(0.11, 0.1, 0.04), STRAP)              # knee pad
		_camo(k, team, Vector3(0, -0.2, 0), Vector3(0.15, 0.36, 0.15), 3)
		return k.done())

static func shin(team: int) -> Mesh:
	return _cached("shin|%d" % team, func():
		var k := Kit.new(91 + team)
		var u := uniform(team)
		k.cyl(Vector3(0, -0.17, 0), 0.062, 0.34, u)
		k.cyl(Vector3(0, -0.33, 0), 0.066, 0.1, BOOT)                            # boot shaft
		k.box(Vector3(0, -0.43, 0.045), Vector3(0.11, 0.1, 0.27), BOOT)           # boot
		k.box(Vector3(0, -0.475, 0.045), Vector3(0.115, 0.025, 0.28), Color(0.07, 0.06, 0.05))  # sole
		return k.done())

# ---------- weapons (origin = right-hand grip, barrel along +Z) ----------
## Returns {mesh, muzzle, lgrip, stock}
static var _wdata := {}

static func weapon(w: Defs.Weapon) -> Dictionary:
	if _wdata.has(w.name): return _wdata[w.name]
	_prims()
	var k := Kit.new(hash(w.name))
	k.jitter = 0.02
	var blk := Color(0.09, 0.09, 0.09)
	var gun := Color(0.2, 0.2, 0.21)
	var tan := Color(0.5, 0.43, 0.32)
	var wood := Color(0.38, 0.24, 0.13)
	var muzzle := Vector3(0, 0.05, 0.6)
	var lgrip := Vector3(0, 0.0, 0.27)
	var stock := Vector3(0, 0.04, -0.25)
	match w.cls:
		Defs.WClass.PISTOL:
			k.box(Vector3(0, 0.045, 0.06), Vector3(0.03, 0.035, 0.18), gun)
			k.box(Vector3(0, 0.0, 0.0), Vector3(0.028, 0.09, 0.045), blk, Vector3(-15, 0, 0))
			k.box(Vector3(0, 0.022, 0.025), Vector3(0.012, 0.025, 0.04), blk)
			muzzle = Vector3(0, 0.045, 0.16); lgrip = Vector3(0.0, -0.01, 0.0); stock = Vector3.ZERO
		Defs.WClass.LAUNCHER:
			k.zcyl(Vector3(0, 0.08, 0.08), 0.045, 1.05, Color(0.27, 0.31, 0.22))
			k.zcyl(Vector3(0, 0.08, 0.62), 0.06, 0.12, Color(0.2, 0.23, 0.17))      # warhead/front cap
			k.zcyl(Vector3(0, 0.08, -0.46), 0.052, 0.06, blk)
			k.box(Vector3(0, 0.0, 0.0), Vector3(0.03, 0.09, 0.04), blk, Vector3(-15, 0, 0))
			k.box(Vector3(0, 0.0, 0.25), Vector3(0.03, 0.08, 0.035), blk)
			k.box(Vector3(-0.055, 0.1, 0.18), Vector3(0.04, 0.05, 0.08), blk)          # sight
			muzzle = Vector3(0, 0.08, 0.66); lgrip = Vector3(0, 0.0, 0.25); stock = Vector3(0, 0.08, -0.45)
		Defs.WClass.SHOTGUN:
			k.box(Vector3(0, 0.05, 0.05), Vector3(0.05, 0.075, 0.3), gun)
			k.box(Vector3(0, 0.0, -0.005), Vector3(0.032, 0.1, 0.045), wood, Vector3(-18, 0, 0))
			k.box(Vector3(0, 0.03, -0.2), Vector3(0.045, 0.09, 0.24), wood)
			k.zcyl(Vector3(0, 0.07, 0.42), 0.017, 0.5, blk)
			k.zcyl(Vector3(0, 0.035, 0.36), 0.015, 0.4, blk)
			k.box(Vector3(0, 0.035, 0.32), Vector3(0.055, 0.055, 0.16), wood)
			muzzle = Vector3(0, 0.07, 0.68); lgrip = Vector3(0, 0.0, 0.32)
		Defs.WClass.FLAMER:
			k.zcyl(Vector3(0, 0.05, 0.25), 0.026, 0.7, gun)
			k.zcyl(Vector3(0, 0.05, 0.62), 0.045, 0.09, blk)
			k.zcyl(Vector3(0, 0.0, 0.5), 0.014, 0.26, Color(0.72, 0.42, 0.12))
			k.box(Vector3(0, 0.0, 0.0), Vector3(0.03, 0.1, 0.04), blk)
			k.box(Vector3(0, -0.01, 0.28), Vector3(0.03, 0.1, 0.04), blk)
			k.zcyl(Vector3(0, 0.0, -0.18), 0.02, 0.3, Color(0.12, 0.11, 0.1))
			muzzle = Vector3(0, 0.05, 0.7)
		Defs.WClass.GL:
			var fat := 1.0 if w.name != "Mortar" else 1.35
			k.zcyl(Vector3(0, 0.06, 0.36), 0.036 * fat, 0.46 * fat, Color(0.2, 0.22, 0.18))
			if w.name != "Mortar": k.zcyl(Vector3(0, 0.03, 0.08), 0.085, 0.15, gun)
			k.box(Vector3(0, 0.0, -0.03), Vector3(0.032, 0.1, 0.045), blk, Vector3(-18, 0, 0))
			k.box(Vector3(0, 0.04, -0.2), Vector3(0.04, 0.08, 0.2), blk)
			k.box(Vector3(0, -0.02, 0.32), Vector3(0.03, 0.08, 0.035), blk)
			muzzle = Vector3(0, 0.06, 0.6 * fat); lgrip = Vector3(0, -0.02, 0.3)
		_:
			var long := 1.0
			var furn := blk
			if w.cls == Defs.WClass.MARKSMAN: long = 1.25; furn = tan
			elif w.cls == Defs.WClass.MG: long = 1.2
			if w.name == "Sniper rifle": long = 1.55; furn = Color(0.3, 0.33, 0.2)
			elif w.cls == Defs.WClass.SMG: long = 0.7
			if w.name == "Battle rifle": furn = wood; long = 1.12
			k.box(Vector3(0, 0.05, 0.05), Vector3(0.05, 0.075, 0.3), gun)            # receiver
			k.box(Vector3(0, 0.0, -0.005), Vector3(0.032, 0.1, 0.045), furn, Vector3(-18, 0, 0))  # pistol grip
			k.box(Vector3(0, 0.035, -0.2 * long), Vector3(0.04, 0.09, 0.22 * long), furn)  # stock
			k.box(Vector3(0, 0.05, 0.27 * long), Vector3(0.055, 0.06, 0.2 * long), furn)   # handguard
			var bl := 0.28 * long
			k.zcyl(Vector3(0, 0.055, 0.37 * long + bl * 0.5), 0.011, bl, blk)         # barrel
			k.zcyl(Vector3(0, 0.055, 0.37 * long + bl + 0.02), 0.017, 0.05, blk)      # muzzle device
			k.box(Vector3(0, 0.09, 0.08), Vector3(0.022, 0.012, 0.3), blk)            # top rail
			muzzle = Vector3(0, 0.055, 0.37 * long + bl + 0.05)
			lgrip = Vector3(0, 0.02, 0.27 * long)
			stock = Vector3(0, 0.04, -0.31 * long)
			match w.cls:
				Defs.WClass.MG:
					k.box(Vector3(0, -0.04, 0.1), Vector3(0.09, 0.1, 0.11), Color(0.25, 0.28, 0.2))   # ammo box
					k.box(Vector3(0, 0.12, 0.1), Vector3(0.02, 0.05, 0.1), blk)            # carry handle
					k.box(Vector3(0.03, 0.0, 0.62), Vector3(0.012, 0.012, 0.2), blk, Vector3(-60, 0, 15))  # bipod (folded)
					k.box(Vector3(-0.03, 0.0, 0.62), Vector3(0.012, 0.012, 0.2), blk, Vector3(-60, 0, -15))
				Defs.WClass.MARKSMAN:
					k.zcyl(Vector3(0, 0.125, 0.07), 0.024, 0.3, blk)                    # scope
					k.zcyl(Vector3(0, 0.125, 0.23), 0.032, 0.05, blk)
					k.box(Vector3(0, -0.06, 0.1), Vector3(0.03, 0.1, 0.06), blk, Vector3(15, 0, 0))   # mag
				_:
					k.box(Vector3(0, -0.06, 0.1), Vector3(0.028, 0.13, 0.06), blk if w.cls != Defs.WClass.SMG else gun, Vector3(15, 0, 0))  # mag
					if w.cls != Defs.WClass.SMG:
						k.box(Vector3(0, 0.115, 0.06), Vector3(0.035, 0.04, 0.07), blk)   # red dot
						k.box(Vector3(0, -0.04, 0.3 * long), Vector3(0.025, 0.06, 0.03), blk)  # fore grip
	var d := {mesh = k.done(), muzzle = muzzle, lgrip = lgrip, stock = stock}
	_wdata[w.name] = d
	return d

# ---------- helpers ----------
static func instance(parent: Node3D, mesh: Mesh, kind := "cloth", pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat(kind)
	mi.position = pos
	mi.layers = 1 << (VIS_LAYER - 1)
	parent.add_child(mi)
	return mi
