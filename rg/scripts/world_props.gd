class_name WorldProps
extends StaticBody3D
## OWNER: world agent. Small props drawn through shared MultiMeshes with one collision shape each on this body:
## fences, telephone poles with wires, street lamps, crates, barrels (red ones explode), hay bales, tank traps,
## concrete barriers, rocks, helipads, plus wind-swept grass and wheat (chunked, distance-culled, no collision).

static var I: WorldProps

var items: Array = []           # {pos, r, insts: Array[[key, idx]], owner, alive, surface, crush, explosive, kind}
var grid := {}                  # Vector2i -> Array[int]
var lists := {}                 # key -> Array of [Transform3D, Color, Color custom]
var mms := {}                   # key -> MultiMesh
var grass_chunks: Array = []    # [MultiMesh, PackedVector3Array positions]
const GRID := 8.0

static var _grass_mat: ShaderMaterial
static var _grass_mesh: ArrayMesh
static var _vcol: ShaderMaterial
static var _glow: StandardMaterial3D

const PROP_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
global uniform float rg_snow;
global uniform float rg_wet;
varying vec3 wn;
void vertex() { wn = normalize(mat3(MODEL_MATRIX) * NORMAL); }
void fragment() {
	float cover = rg_snow * smoothstep(0.55, 0.85, wn.y);
	ALBEDO = mix(COLOR.rgb * (1.0 - 0.3 * rg_wet), vec3(0.86, 0.89, 0.94), cover);
	ROUGHNESS = mix(0.8, 0.25, rg_wet);
}
"""
const GRASS_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley;
global uniform float rg_snow;
global uniform float rg_wet;
global uniform float rg_sand;
global uniform vec2 rg_wind;
void vertex() {
	VERTEX.y *= 1.0 - 0.45 * rg_snow;
	VERTEX *= 1.0 - rg_sand * step(0.35, fract(MODEL_MATRIX[3].x * 7.13 + MODEL_MATRIX[3].z * 3.7));
	vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float k = VERTEX.y * VERTEX.y;
	VERTEX.x += sin(TIME * 1.7 + wp.x * 0.35 + wp.z * 0.23) * 0.16 * k * (1.0 + length(rg_wind)) + rg_wind.x * 0.35 * k;
	VERTEX.z += cos(TIME * 1.4 + wp.z * 0.31 + wp.x * 0.07) * 0.1 * k * (1.0 + length(rg_wind)) + rg_wind.y * 0.35 * k;
	NORMAL = vec3(0.0, 1.0, 0.0);
}
void fragment() {
	ALBEDO = mix(mix(COLOR.rgb, vec3(0.62, 0.50, 0.27), rg_sand * 0.85) * (1.0 - 0.3 * rg_wet), vec3(0.82, 0.85, 0.9), rg_snow * 0.75);
	ROUGHNESS = mix(0.92, 0.5, rg_wet);
	BACKLIGHT = COLOR.rgb * 0.35;
}
"""

func _init() -> void:
	I = self
	collision_layer = U.L_WORLD
	collision_mask = 0
	set_meta("surface", "wood")

# ---------------------------------------------------------------- registration
func _inst(key: String, xf: Transform3D, c: Color, rough := 0.85, metal := 0.0) -> Array:
	# one instance batch per 100 m square, so squares out of view or far away are skipped
	key += "|%d|%d" % [floori(xf.origin.x / 100.0), floori(xf.origin.z / 100.0)]
	if not lists.has(key): lists[key] = []
	lists[key].append([xf, c, Color(rough, metal, 0, 0)])
	return [key, lists[key].size() - 1]

## Box instance: size in meters (uses the 0.5 m block mesh scaled).
func _box(xf: Transform3D, size: Vector3, c: Color, rough := 0.85, metal := 0.0) -> Array:
	return _inst("box", xf * Transform3D(Basis().scaled(size / Building.S), Vector3.ZERO), c, rough, metal)

func _cyl(xf: Transform3D, radius: float, height: float, c: Color) -> Array:
	return _inst("cyl", xf * Transform3D(Basis().scaled(Vector3(radius * 2.0, height, radius * 2.0)), Vector3.ZERO), c)

func _item(pos: Vector3, r: float, insts: Array, shape: Shape3D, shape_xf: Transform3D, surface: String, crush: bool, kind: String, explosive := false) -> int:
	var owner := -1
	var bd: PropBody = null
	if shape != null:
		# small bodies per 40 m square: breaking one fence rebuilds a small shape list, not the whole map's
		var bk := Vector2i(floori(pos.x / 40.0), floori(pos.z / 40.0))
		if not _bodies.has(bk):
			var nb := PropBody.new()
			nb.collision_layer = U.L_WORLD
			nb.collision_mask = 0
			add_child(nb)
			_bodies[bk] = nb
		bd = _bodies[bk]
		owner = bd.create_shape_owner(bd)
		bd.shape_owner_add_shape(owner, shape)
		bd.shape_owner_set_transform(owner, shape_xf)
	items.append({body = bd, pos = pos, r = r, insts = insts, owner = owner, alive = true, surface = surface, crush = crush, kind = kind, explosive = explosive})
	var id := items.size() - 1
	var key := Vector2i(int(floor(pos.x / GRID)), int(floor(pos.z / GRID)))
	if not grid.has(key): grid[key] = []
	grid[key].append(id)
	return id

var _bodies := {}
class PropBody extends StaticBody3D:
	func surface_of(i: int, p: Vector3) -> String: return WorldProps.I.surface_of(i, p)
	func crush(p: Vector3, r := 4.0) -> void: WorldProps.I.crush(p, r)
	func hit_block(_i: int, p: Vector3, dmg: float, _d := Vector3.ZERO) -> bool: return WorldProps.I.hit(p, dmg) != "wire"

static func _boxshape(size: Vector3) -> BoxShape3D:
	var b := BoxShape3D.new()
	b.size = size
	return b

# ---------------------------------------------------------------- prop kinds
func fence_line(a: Vector2, e: Vector2, r: RandomNumberGenerator, c: Color) -> void:
	var total := a.distance_to(e)
	var n := maxi(int(total / 2.4), 1)
	var dir := (e - a).normalized()
	var yaw := atan2(-dir.y, dir.x)
	for i in n:
		if r.randf() < 0.07: continue
		var p0 := a.lerp(e, float(i) / n)
		var p1 := a.lerp(e, float(i + 1) / n)
		var g0 := World.ground(p0.x, p0.y)
		var g1 := World.ground(p1.x, p1.y)
		if World.is_water(p0.x, p0.y) or World.is_water(p1.x, p1.y): continue
		var seg := g0.distance_to(g1)
		var mid := (g0 + g1) * 0.5
		var f := (g1 - g0).normalized()
		var right := f.cross(Vector3.UP).normalized()
		var bas := Basis(f, right.cross(f).normalized(), right)        # local x along the fence
		if absf(f.y) > 0.4: bas = Basis(Vector3.UP, yaw)
		var cc := c.lightened(r.randf_range(-0.08, 0.06))
		var insts: Array = []
		insts.append(_box(Transform3D(Basis(Vector3.UP, yaw), g0 + Vector3(0, 0.55, 0)), Vector3(0.14, 1.25, 0.14), cc.darkened(0.1), 0.9))
		for hy in [0.45, 0.95]:
			if r.randf() < 0.06: continue
			insts.append(_box(Transform3D(bas, mid + Vector3(0, hy, 0)), Vector3(seg + 0.1, 0.11, 0.05), cc, 0.9))
		_item(mid, seg * 0.5, insts, _boxshape(Vector3(seg, 1.1, 0.12)), Transform3D(bas, mid + Vector3(0, 0.55, 0)), "wood", true, "fence")

func pole_line(pts: Array) -> void:
	var tops: Array = []
	for p in pts:
		var gp: Vector3 = p
		var insts: Array = []
		var c := Color(0.36, 0.29, 0.22)
		insts.append(_cyl(Transform3D(Basis(), gp + Vector3(0, 4.0, 0)), 0.13, 8.4, c))
		insts.append(_box(Transform3D(Basis(), gp + Vector3(0, 7.6, 0)), Vector3(1.8, 0.12, 0.12), c.darkened(0.1)))
		tops.append([gp + Vector3(0.8, 7.75, 0), gp + Vector3(-0.8, 7.75, 0), insts, _item(gp, 0.3, insts, _boxshape(Vector3(0.26, 8.4, 0.26)), Transform3D(Basis(), gp + Vector3(0, 4.2, 0)), "wood", true, "pole")])
	for i in tops.size() - 1:
		var t0: Array = tops[i]
		var t1: Array = tops[i + 1]
		if (t0[0] as Vector3).distance_to(t1[0]) > 45.0: continue
		var it: Dictionary = items[t0[3]]
		for side in 2:
			var a: Vector3 = t0[side]
			var b: Vector3 = t1[side]
			var m := (a + b) * 0.5 - Vector3(0, 0.6, 0)
			for seg in [[a, m], [m, b]]:
				var p0: Vector3 = seg[0]
				var p1: Vector3 = seg[1]
				var f := (p1 - p0)
				var len := f.length()
				f = f / maxf(len, 0.001)
				var right := f.cross(Vector3.UP).normalized()
				var up := right.cross(f).normalized()
				(it.insts as Array).append(_box(Transform3D(Basis(f, up, right), (p0 + p1) * 0.5), Vector3(len, 0.03, 0.03), Color(0.08, 0.08, 0.08), 0.6))

func lamp(gp: Vector3) -> void:
	var c := Color(0.12, 0.16, 0.14)
	var insts: Array = []
	insts.append(_cyl(Transform3D(Basis(), gp + Vector3(0, 2.1, 0)), 0.07, 4.2, c))
	insts.append(_box(Transform3D(Basis(), gp + Vector3(0.35, 4.15, 0)), Vector3(0.8, 0.07, 0.07), c))
	insts.append(_inst("lamp", Transform3D(Basis().scaled(Vector3(0.28, 0.2, 0.28)), gp + Vector3(0.7, 4.05, 0)), Color(1.0, 0.85, 0.55)))
	_item(gp, 0.2, insts, _boxshape(Vector3(0.16, 4.2, 0.16)), Transform3D(Basis(), gp + Vector3(0, 2.1, 0)), "metal", true, "lamp")

func crate(gp: Vector3, yaw: float, s := 1.0) -> void:
	var c := Color(0.55, 0.42, 0.26).lerp(Color(0.40, 0.42, 0.28), randf() * 0.6)
	var size := Vector3(1.0, 0.9, 1.0) * s
	var xf := Transform3D(Basis(Vector3.UP, yaw), gp + Vector3(0, size.y * 0.5, 0))
	var insts := [_box(xf, size, c, 0.9)]
	insts.append(_box(xf, Vector3(size.x * 1.02, size.y * 0.18, size.z * 1.02), c.darkened(0.25), 0.9))
	_item(gp, 0.7 * s, insts, _boxshape(size), xf, "wood", true, "crate")

func barrel(gp: Vector3, explosive: bool) -> void:
	var c: Color = Color(0.70, 0.12, 0.10) if explosive else [Color(0.20, 0.32, 0.55), Color(0.30, 0.36, 0.24), Color(0.55, 0.55, 0.52)][randi() % 3]
	var xf := Transform3D(Basis(), gp + Vector3(0, 0.45, 0))
	var insts := [_cyl(xf, 0.3, 0.9, c)]
	insts.append(_cyl(xf, 0.31, 0.06, c.darkened(0.3)))
	_item(gp, 0.35, insts, _boxshape(Vector3(0.6, 0.9, 0.6)), xf, "metal", true, "barrel", explosive)

## Two gas cylinders. Small sharp blast with a fire.
func gas_bottles(gp: Vector3, yaw: float) -> void:
	var insts: Array = []
	for i in 2:
		var o := Vector3(0.18, 0, 0).rotated(Vector3.UP, yaw + PI * i)
		var c := Color(0.88, 0.42, 0.10) if i == 0 else Color(0.75, 0.13, 0.12)
		insts.append(_cyl(Transform3D(Basis(), gp + o + Vector3(0, 0.6, 0)), 0.15, 1.2, c))
		insts.append(_cyl(Transform3D(Basis(), gp + o + Vector3(0, 1.26, 0)), 0.06, 0.14, Color(0.7, 0.7, 0.68)))
	_power(_item(gp, 0.4, insts, _boxshape(Vector3(0.7, 1.3, 0.7)), Transform3D(Basis(Vector3.UP, yaw), gp + Vector3(0, 0.65, 0)), "metal", true, "gas", true), 5.5, 260.0, 8)

## Green ammunition crates with a yellow band. Big ones bring a house down.
func ammo_crate(gp: Vector3, yaw: float, big := false) -> void:
	var insts: Array = []
	var n := 3 if big else 2
	for i in n:
		var xf := Transform3D(Basis(Vector3.UP, yaw + (0.12 if i == 1 else 0.0)), gp + Vector3(0, 0.22 + i * 0.42, 0))
		insts.append(_box(xf, Vector3(1.0, 0.4, 0.62), Color(0.27, 0.33, 0.20), 0.85))
		insts.append(_box(xf, Vector3(0.16, 0.41, 0.63), Color(0.90, 0.72, 0.12), 0.7))
	var h := n * 0.42
	_power(_item(gp, 0.6, insts, _boxshape(Vector3(1.0, h, 0.7)), Transform3D(Basis(Vector3.UP, yaw), gp + Vector3(0, h * 0.5, 0)), "wood", true, "ammo", true), 9.0 if big else 6.5, 720.0 if big else 380.0, 0)

## White fuel tank on legs: the biggest bang on the map, leaves the ground burning.
func fuel_tank(gp: Vector3, yaw: float) -> void:
	var b := Basis(Vector3.UP, yaw)
	var insts: Array = []
	insts.append(_cyl(Transform3D(b * Basis(Vector3.BACK, PI * 0.5), gp + Vector3(0, 1.45, 0)), 0.85, 3.8, Color(0.86, 0.86, 0.82)))
	insts.append(_cyl(Transform3D(b * Basis(Vector3.BACK, PI * 0.5), gp + Vector3(0, 1.45, 0)), 0.865, 0.5, Color(0.78, 0.16, 0.12)))
	for x in [-1.3, 1.3]: insts.append(_box(Transform3D(b, gp + b * Vector3(x, 0.4, 0)), Vector3(0.25, 1.0, 1.3), Color(0.35, 0.36, 0.36), 0.6, 0.4))
	_power(_item(gp, 1.6, insts, _boxshape(Vector3(3.8, 2.3, 1.7)), Transform3D(b, gp + Vector3(0, 1.15, 0)), "metal", false, "fuel", true), 13.0, 850.0, 22)

func container(gp: Vector3, yaw: float, r: RandomNumberGenerator) -> void:
	var b := Basis(Vector3.UP, yaw)
	var c: Color = [Color(0.56, 0.24, 0.18), Color(0.20, 0.36, 0.46), Color(0.32, 0.40, 0.28), Color(0.70, 0.52, 0.20)][r.randi() % 4]
	var insts: Array = [_box(Transform3D(b, gp + Vector3(0, 1.25, 0)), Vector3(6.0, 2.5, 2.4), c, 0.6, 0.3)]
	for i in 9: insts.append(_box(Transform3D(b, gp + b * Vector3(-2.7 + i * 0.675, 1.25, 0)), Vector3(0.12, 2.3, 2.5), c.darkened(0.15), 0.6, 0.3))
	for z in [-1.18, 1.18]: insts.append(_box(Transform3D(b, gp + b * Vector3(0, 2.48, z)), Vector3(6.05, 0.12, 0.12), c.darkened(0.3), 0.5, 0.4))
	_item(gp, 3.0, insts, _boxshape(Vector3(6.0, 2.5, 2.4)), Transform3D(b, gp + Vector3(0, 1.25, 0)), "metal", false, "container")

func sign_board(gp: Vector3, yaw: float) -> void:
	var b := Basis(Vector3.UP, yaw)
	var insts: Array = [_box(Transform3D(b, gp + Vector3(0, 0.7, 0)), Vector3(0.08, 1.5, 0.08), Color(0.3, 0.3, 0.3)),
		_box(Transform3D(b, gp + b * Vector3(0, 1.45, 0.05)), Vector3(0.7, 0.7, 0.04), Color(0.95, 0.75, 0.10), 0.6)]
	for i in 3: insts.append(_box(Transform3D(b * Basis(Vector3.BACK, 0.7), gp + b * Vector3(-0.2 + i * 0.2, 1.45, 0.075)), Vector3(0.07, 0.5, 0.02), Color(0.08, 0.08, 0.08), 0.6))
	_item(gp, 0.3, insts, _boxshape(Vector3(0.5, 1.7, 0.12)), Transform3D(b, gp + Vector3(0, 0.85, 0)), "metal", true, "sign")

## Wire fence, 2.2 m: bullets pass, nobody climbs it. Blast it, drive through it or use the gate.
func wire_fence(a: Vector2, e: Vector2) -> void:
	var total := a.distance_to(e)
	var n := maxi(int(round(total / 2.6)), 1)
	var c := Color(0.55, 0.58, 0.58)
	for i in n:
		var g0 := World.ground2(a.lerp(e, float(i) / n)); var g1 := World.ground2(a.lerp(e, float(i + 1) / n))
		var f := (g1 - g0).normalized()
		var rt := f.cross(Vector3.UP).normalized()
		var bas := Basis(f, rt.cross(f).normalized(), rt)
		var mid := (g0 + g1) * 0.5
		var l := g0.distance_to(g1)
		var insts: Array = [_box(Transform3D(Basis(), g0 + Vector3(0, 1.1, 0)), Vector3(0.09, 2.4, 0.09), c.darkened(0.35), 0.5, 0.6)]
		for y in [0.15, 0.6, 1.05, 1.5, 1.95, 2.2]: insts.append(_box(Transform3D(bas, mid + Vector3(0, y, 0)), Vector3(l, 0.025, 0.025), c, 0.45, 0.7))
		for k in 5: insts.append(_box(Transform3D(bas, mid + f * l * (k / 5.0 - 0.4) + Vector3(0, 1.05, 0)), Vector3(0.02, 1.9, 0.02), c, 0.45, 0.7))
		_item(mid, l * 0.5, insts, _boxshape(Vector3(l, 2.2, 0.08)), Transform3D(bas, mid + Vector3(0, 1.1, 0)), "wire", true, "wire")

func _power(id: int, r: float, dmg: float, fire: int) -> void: items[id].power = [r, dmg, fire]

func haybale(gp: Vector3, yaw: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, PI / 2.0), gp + Vector3(0, 0.6, 0))
	var c := Color(0.82, 0.70, 0.36).lerp(Color(0.72, 0.62, 0.32), randf())
	var insts := [_cyl(xf, 0.62, 1.2, c)]
	_item(gp, 0.8, insts, _boxshape(Vector3(1.2, 1.2, 1.2)), Transform3D(Basis(Vector3.UP, yaw), gp + Vector3(0, 0.6, 0)), "dirt", true, "hay")

func tank_trap(gp: Vector3, yaw: float) -> void:
	var c := Color(0.25, 0.24, 0.22)
	var insts: Array = []
	var base := Transform3D(Basis(Vector3.UP, yaw), gp + Vector3(0, 0.55, 0))
	insts.append(_box(base * Transform3D(Basis(Vector3.FORWARD, 0.8), Vector3.ZERO), Vector3(1.9, 0.2, 0.2), c, 0.5, 0.6))
	insts.append(_box(base * Transform3D(Basis(Vector3.FORWARD, -0.8), Vector3.ZERO), Vector3(1.9, 0.2, 0.2), c, 0.5, 0.6))
	insts.append(_box(base * Transform3D(Basis(Vector3.RIGHT, 0.8), Vector3.ZERO), Vector3(0.2, 0.2, 1.9), c, 0.5, 0.6))
	_item(gp, 1.0, insts, _boxshape(Vector3(1.5, 1.1, 1.5)), base, "metal", false, "trap")

func barrier(gp: Vector3, yaw: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw), gp + Vector3(0, 0.45, 0))
	var insts := [_box(xf, Vector3(3.0, 0.9, 0.6), Color(0.66, 0.65, 0.62), 0.95)]
	insts.append(_box(xf * Transform3D(Basis(), Vector3(0, 0.25, 0)), Vector3(3.02, 0.14, 0.62), Color(0.8, 0.2, 0.15), 0.9))
	_item(gp, 1.6, insts, _boxshape(Vector3(3.0, 0.9, 0.6)), xf, "stone", false, "barrier")

func rock(gp: Vector3, size: float, r: RandomNumberGenerator) -> void:
	var name := "rock%d" % r.randi_range(0, 2)
	var bas := Basis(Vector3.UP, r.randf() * TAU) * Basis(Vector3.RIGHT, r.randf_range(-0.25, 0.25))
	bas = bas.scaled(Vector3(size * r.randf_range(0.9, 1.5), size * r.randf_range(0.55, 0.95), size * r.randf_range(0.9, 1.4)))
	var xf := Transform3D(bas, gp + Vector3(0, size * 0.18, 0))
	var c := Color(0.50, 0.48, 0.45).lerp(Color(0.40, 0.39, 0.36), r.randf())
	if r.randf() < 0.3: c = c.lerp(Color(0.45, 0.52, 0.30), 0.35)
	TreeProp.add_instance(name, xf, c)
	var faces := TreeProp.mesh(name).get_faces()
	var pts := PackedVector3Array()
	for i in range(0, faces.size(), 3): pts.append(xf * faces[i])
	var sh := ConvexPolygonShape3D.new()
	sh.points = pts
	_item(gp, size, [], sh, Transform3D(), "stone", false, "rock")

## Helipad markings (flat, no collision): concrete square, white H and ring, team lights.
func helipad(gp: Vector3, team: int) -> void:
	var y := gp + Vector3(0, 0.03, 0)
	_box(Transform3D(Basis(), y), Vector3(16, 0.12, 16), Color(0.50, 0.50, 0.48), 0.9)
	var white := Color(0.92, 0.92, 0.9)
	_box(Transform3D(Basis(), y + Vector3(-2.2, 0.04, 0)), Vector3(0.9, 0.1, 6.5), white)
	_box(Transform3D(Basis(), y + Vector3(2.2, 0.04, 0)), Vector3(0.9, 0.1, 6.5), white)
	_box(Transform3D(Basis(), y + Vector3(0, 0.04, 0)), Vector3(3.6, 0.1, 0.9), white)
	for i in 16:
		var a := TAU * i / 16.0
		_box(Transform3D(Basis(Vector3.UP, -a), y + Vector3(cos(a) * 6.8, 0.04, sin(a) * 6.8)), Vector3(0.5, 0.1, 2.2), Color(0.95, 0.80, 0.2))
	var tc := Color(0.3, 0.55, 1.0) if team == 0 else Color(1.0, 0.3, 0.25)
	for cx in [-7.8, 7.8]:
		for cz in [-7.8, 7.8]:
			_inst("lamp", Transform3D(Basis().scaled(Vector3(0.25, 0.25, 0.25)), y + Vector3(cx, 0.15, cz)), tc)

# ---------------------------------------------------------------- grass and wheat
static func grass_mesh() -> ArrayMesh:
	if _grass_mesh != null: return _grass_mesh
	var tris := PackedVector3Array()
	var cols := PackedColorArray()
	var r := RandomNumberGenerator.new()
	r.seed = 3
	for b in 7:
		var a := r.randf() * TAU
		var o := Vector3(r.randf_range(-0.18, 0.18), 0, r.randf_range(-0.18, 0.18))
		var side := Vector3(cos(a), 0, sin(a)) * 0.045
		var lean := Vector3(-sin(a), 0, cos(a)) * r.randf_range(0.05, 0.25)
		var hgt := r.randf_range(0.6, 1.0)
		var tip := o + lean + Vector3(0, hgt, 0)
		var mid := o + lean * 0.4 + Vector3(0, hgt * 0.5, 0)
		tris.append_array([o - side, o + side, mid + side * 0.6, o - side, mid + side * 0.6, mid - side * 0.6, mid - side * 0.6, mid + side * 0.6, tip])
		cols.append_array([Color(0.55, 0.55, 0.55), Color(0.55, 0.55, 0.55), Color(0.85, 0.85, 0.85), Color(0.55, 0.55, 0.55), Color(0.85, 0.85, 0.85), Color(0.85, 0.85, 0.85), Color(0.85, 0.85, 0.85), Color(0.85, 0.85, 0.85), Color(1.15, 1.15, 1.1)])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = tris
	arr[Mesh.ARRAY_COLOR] = cols
	var nrm := PackedVector3Array()
	nrm.resize(tris.size())
	nrm.fill(Vector3.UP)
	arr[Mesh.ARRAY_NORMAL] = nrm
	_grass_mesh = ArrayMesh.new()
	_grass_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return _grass_mesh

static func grass_material() -> ShaderMaterial:
	if _grass_mat == null:
		var sh := Shader.new()
		sh.code = GRASS_SHADER
		_grass_mat = ShaderMaterial.new()
		_grass_mat.shader = sh
	return _grass_mat

func grass(w: World) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 4321
	var tall: Array = []
	for f in w.fields:
		if f.kind == "field_wheat" or f.kind == "field_sun" or f.kind == "field_lavender": tall.append(f)
	for cz in World.NC:
		for cx in World.NC:
			var xs := PackedFloat32Array()
			var pos := PackedVector3Array()
			var cols := PackedColorArray()
			var x0 := cx * World.CH - World.HALF
			var z0 := cz * World.CH - World.HALF
			for i in 2300:
				var x := x0 + r.randf() * World.CH
				var z := z0 + r.randf() * World.CH
				var k := clampi(int(round(z + World.HALF)), 0, World.N) * (World.N + 1) + clampi(int(round(x + World.HALF)), 0, World.N)
				var g := w.surf[k]
				var scale := 0.0
				var c := Color()
				if g == World.G_GRASS or (g == World.G_FOREST and r.randf() < 0.5):
					if w.rd[k] < 3.5: continue
					scale = r.randf_range(0.34, 0.72)
					c = w.col[k].lightened(r.randf_range(0.02, 0.16))
				elif g == World.G_FIELD:
					var fk := ""
					for f in tall:
						var d := Vector2(x, z) - (f.c as Vector2)
						var u := d.x * cos(f.yaw) - d.y * sin(f.yaw)
						var v := d.x * sin(f.yaw) + d.y * cos(f.yaw)
						if absf(u) < f.hx and absf(v) < f.hz: fk = f.kind
					if fk == "": continue
					for rep in 3:
						var xo := x + r.randf_range(-0.7, 0.7)
						var zo := z + r.randf_range(-0.7, 0.7)
						var sc := r.randf_range(0.8, 1.15)
						var cc := Color(0.86, 0.72, 0.36).lerp(Color(0.74, 0.60, 0.28), r.randf())
						if fk == "field_sun": cc = Color(0.30, 0.45, 0.17) if r.randf() < 0.6 else Color(0.95, 0.76, 0.12)
						if fk == "field_lavender": cc = Color(0.55, 0.45, 0.75).lerp(Color(0.42, 0.36, 0.62), r.randf())
						pos.append(Vector3(xo, World.height(xo, zo) - 0.05, zo))
						xs.append(sc)
						cols.append(cc)
					continue
				else:
					continue
				pos.append(Vector3(x, World.height(x, z) - 0.03, z))
				xs.append(scale)
				cols.append(c)
			if pos.is_empty(): continue
			var m := MultiMesh.new()
			m.transform_format = MultiMesh.TRANSFORM_3D
			m.use_colors = true
			m.mesh = grass_mesh()
			m.instance_count = pos.size()
			for i in pos.size():
				var s := xs[i]
				m.set_instance_transform(i, Transform3D(Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(s * 1.3, s, s * 1.3)), pos[i]))
				m.set_instance_color(i, cols[i])
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = m
			mi.material_override = grass_material()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 110.0
			mi.visibility_range_end_margin = 20.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			mi.custom_aabb = AABB(Vector3(x0, -10, z0), Vector3(World.CH, 80, World.CH))
			add_child(mi)
			grass_chunks.append([m, pos])

# ---------------------------------------------------------------- build
func finish() -> void:
	if _vcol == null:
		_vcol = ShaderMaterial.new()
		_vcol.shader = Shader.new()
		_vcol.shader.code = PROP_SHADER
		_glow = StandardMaterial3D.new()
		_glow.vertex_color_use_as_albedo = true
		_glow.emission_enabled = true
		_glow.emission = Color(1.0, 0.8, 0.5)
		_glow.emission_energy_multiplier = 1.5
	for key in lists:
		var list: Array = lists[key]
		var m := MultiMesh.new()
		m.transform_format = MultiMesh.TRANSFORM_3D
		m.use_colors = true
		var kd: String = key.split("|")[0]
		m.use_custom_data = kd == "box"
		match kd:
			"box": m.mesh = Building.block_mesh()
			"cyl":
				var cm := CylinderMesh.new()
				cm.top_radius = 0.5; cm.bottom_radius = 0.5; cm.height = 1.0; cm.radial_segments = 10; cm.rings = 1
				m.mesh = cm
			"lamp":
				var bm := BoxMesh.new()
				m.mesh = bm
		m.instance_count = list.size()
		for i in list.size():
			m.set_instance_transform(i, list[i][0])
			m.set_instance_color(i, list[i][1])
			if kd == "box": m.set_instance_custom_data(i, list[i][2])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = m
		mi.material_override = Building.block_material() if kd == "box" else (_glow if kd == "lamp" else _vcol)
		mi.visibility_range_end = 520.0
		add_child(mi)
		mms[key] = m

# ---------------------------------------------------------------- damage
func _query(pos: Vector3, r: float) -> Array:
	var out: Array = []
	var g0 := Vector2i(int(floor((pos.x - r - 4.0) / GRID)), int(floor((pos.z - r - 4.0) / GRID)))
	var g1 := Vector2i(int(floor((pos.x + r + 4.0) / GRID)), int(floor((pos.z + r + 4.0) / GRID)))
	for gz in range(g0.y, g1.y + 1):
		for gx in range(g0.x, g1.x + 1):
			var key := Vector2i(gx, gz)
			if not grid.has(key): continue
			for id in grid[key]:
				var it: Dictionary = items[id]
				if not it.alive: continue
				if U.flat((it.pos as Vector3) - pos).length() < r + it.r and absf((it.pos as Vector3).y - pos.y) < r + 9.0: out.append(id)
	return out

func remove(id: int) -> void:
	var it: Dictionary = items[id]
	if not it.alive: return
	it.alive = false
	var hidden := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), it.pos)
	for ki in it.insts:
		if mms.has(ki[0]): (mms[ki[0]] as MultiMesh).set_instance_transform(ki[1], hidden)
	if it.owner >= 0:
		it.body.remove_shape_owner(it.owner)
		it.owner = -1

## Explosion: everything but rocks in radius breaks; red barrels go off.
func blast(pos: Vector3, r: float) -> void:
	for id in _query(pos, r):
		var it: Dictionary = items[id]
		if it.kind == "rock" or it.kind == "container": continue
		if it.kind == "trap" or it.kind == "barrier":
			if U.flat((it.pos as Vector3) - pos).length() > r * 0.45: continue
		_break(id)

func _break(id: int) -> void:
	var it: Dictionary = items[id]
	if not it.alive: return
	remove(id)
	if FX.I != null: FX.I.impact(it.pos + Vector3(0, 0.5, 0), Vector3.UP, it.surface)
	if it.explosive:
		var p: Vector3 = it.pos + Vector3(0, 0.6, 0)
		var pw: Array = it.get("power", [5.5, 190.0, 4])
		if is_inside_tree() and it.has("power"):
			get_tree().create_timer(randf_range(0.1, 0.45)).timeout.connect(func():
				Explode.blast(p, pw[0], pw[1], null, true)
				if pw[2] > 0 and Game.I != null:
					for k in (3 if pw[2] > 15 else 1):
						var q := p + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3)) * (1.0 if k > 0 else 0.0)
						Game.I.events.append({at = Game.I.time + 0.1, kind = "burn", pos = Game.ground_at(q.x, q.z), src = null, left = int(pw[2])}))
		elif is_inside_tree():
			get_tree().create_timer(randf_range(0.08, 0.3)).timeout.connect(func(): Explode.blast(p, 5.5, 190.0, null, true))

## Surface for impact FX (Ballistics duck-types this).
func surface_of(_shape_idx: int, point: Vector3) -> String:
	var best := -1
	var bd := 2.5
	for id in _query(point, 1.5):
		var d := U.flat((items[id].pos as Vector3) - point).length() - (items[id].r as float)
		if d < bd: bd = d; best = id
	return "wood" if best < 0 else String(items[best].surface)

## Tank hull pushing through: fences, crates, barrels, hay, poles, lamps (vehicles call crush(from)).
func crush(pos: Vector3, r := 4.0) -> void:
	for id in _query(pos, r):
		var it: Dictionary = items[id]
		if it.crush: _break(id)

## Bullet/shell hit near a world point. Returns the surface name.
func hit(point: Vector3, damage: float) -> String:
	var best := -1
	var bd := 2.5
	for id in _query(point, 1.5):
		var d := U.flat((items[id].pos as Vector3) - point).length() - (items[id].r as float)
		if d < bd: bd = d; best = id
	if best < 0: return "wood"
	var it: Dictionary = items[best]
	if it.explosive and damage >= 20.0: _break(best)
	elif damage >= 150.0 and not it.kind in ["rock", "trap", "container"]: _break(best)
	return it.surface

## Terrain changed under props (crater): small props there break, grass there is removed.
func ground_changed(pos: Vector3, r: float) -> void:
	for id in _query(pos, r):
		var it: Dictionary = items[id]
		if it.crush and absf((it.pos as Vector3).y - World.height(it.pos.x, it.pos.z)) > 0.25: _break(id)
	var hidden := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), pos)
	for gc in grass_chunks:
		var ps: PackedVector3Array = gc[1]
		if ps.is_empty(): continue
		var p0 := ps[0]
		if absf(p0.x - pos.x) > World.CH + r or absf(p0.z - pos.z) > World.CH + r: continue
		var m: MultiMesh = gc[0]
		for i in ps.size():
			if absf(ps[i].x - pos.x) < r and absf(ps[i].z - pos.z) < r and U.flat(ps[i] - pos).length() < r:
				m.set_instance_transform(i, hidden)
