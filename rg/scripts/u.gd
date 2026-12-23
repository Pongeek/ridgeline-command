class_name U
## Shared helpers: collision layers, materials, simple meshes, rays, math.

const L_WORLD := 1
const L_UNIT := 2
const L_HITBOX := 4
const L_DEBRIS := 8
const L_VEHICLE := 16
const SHOT_MASK := L_WORLD | L_HITBOX | L_VEHICLE

static var root: Node3D
static var space: PhysicsDirectSpaceState3D
static var _mats := {}
static var _box := BoxMesh.new()
static var _cyl := CylinderMesh.new()
static var _sph := SphereMesh.new()

static func init(r: Node3D) -> void:
	root = r
	_cyl.top_radius = 0.5; _cyl.bottom_radius = 0.5; _cyl.height = 1.0; _cyl.radial_segments = 12
	_sph.radius = 0.5; _sph.height = 1.0; _sph.radial_segments = 12; _sph.rings = 6

static func refresh_space() -> void:
	space = root.get_world_3d().direct_space_state

# ---------- materials ----------
static func mat(c: Color, rough := 0.85, metal := 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f" % [c.to_html(), rough, metal]
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = 0.35
	if c.a < 0.99:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats[key] = m
	return m

static func glow(c: Color, energy := 3.0) -> StandardMaterial3D:
	var key := "glow|%s|%.1f" % [c.to_html(), energy]
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mats[key] = m
	return m

static func additive(c: Color, billboard := false) -> StandardMaterial3D:
	var key := "add|%s|%s" % [c.to_html(), billboard]
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	if billboard: m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_mats[key] = m
	return m

static func vcol_mat(rough := 0.95) -> StandardMaterial3D:
	var key := "vcol|%.2f" % rough
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = rough
	_mats[key] = m
	return m

# ---------- meshes ----------
static func box(parent: Node, size: Vector3, pos: Vector3, c: Color, rough := 0.85, metal := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _box
	mi.scale = size
	mi.position = pos
	mi.material_override = mat(c, rough, metal)
	parent.add_child(mi)
	return mi

static func cyl(parent: Node, radius: float, height: float, pos: Vector3, c: Color, rough := 0.7, metal := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _cyl
	mi.scale = Vector3(radius * 2.0, height, radius * 2.0)
	mi.position = pos
	mi.material_override = mat(c, rough, metal)
	parent.add_child(mi)
	return mi

static func sphere(parent: Node, radius: float, pos: Vector3, c: Color, rough := 0.8) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _sph
	mi.scale = Vector3.ONE * radius * 2.0
	mi.position = pos
	mi.material_override = mat(c, rough)
	parent.add_child(mi)
	return mi

static func pivot(parent: Node, pos: Vector3, nm := "") -> Node3D:
	var n := Node3D.new()
	if nm != "": n.name = nm
	n.position = pos
	parent.add_child(n)
	return n

# ---------- physics ----------
static func ray(from: Vector3, to: Vector3, mask: int, exclude: Array = [], areas := false) -> Dictionary:
	if space == null: return {}
	var q := PhysicsRayQueryParameters3D.create(from, to, mask, exclude)
	q.collide_with_areas = areas
	q.hit_from_inside = false
	return space.intersect_ray(q)

static func sphere_query(center: Vector3, radius: float, mask: int, areas := false, max_results := 64) -> Array:
	if space == null: return []
	var s := SphereShape3D.new()
	s.radius = radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = s
	q.transform = Transform3D(Basis(), center)
	q.collision_mask = mask
	q.collide_with_areas = areas
	q.collide_with_bodies = true
	return space.intersect_shape(q, max_results)

# ---------- math ----------
static func dir_yaw(yaw_deg: float) -> Vector3:
	var r := deg_to_rad(yaw_deg)
	return Vector3(sin(r), 0.0, cos(r))

static func yaw_of(v: Vector3) -> float:
	return rad_to_deg(atan2(v.x, v.z))

static func dir_yaw_pitch(yaw_deg: float, pitch_deg: float) -> Vector3:
	var y := deg_to_rad(yaw_deg)
	var p := deg_to_rad(pitch_deg)
	return Vector3(sin(y) * cos(p), sin(p), cos(y) * cos(p))

static func flat(v: Vector3) -> Vector3: return Vector3(v.x, 0.0, v.z)

static func angle_diff(a: float, b: float) -> float:
	return wrapf(b - a, -180.0, 180.0)

static func move_angle(a: float, b: float, step: float) -> float:
	var d := angle_diff(a, b)
	return a + clampf(d, -step, step)

static func spread(dir: Vector3, deg: float) -> Vector3:
	if deg <= 0.0: return dir
	var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	var r := dir.cross(up).normalized()
	var u := r.cross(dir).normalized()
	var a := randf() * TAU
	var m := tan(deg_to_rad(deg)) * sqrt(randf())
	return (dir + (r * cos(a) + u * sin(a)) * m).normalized()

## Point the node's -Z at a direction (cameras look down -Z).
static func look_dir(n: Node3D, dir: Vector3) -> void:
	if dir.length_squared() < 1e-6: return
	var up := Vector3.UP if absf(dir.normalized().y) < 0.98 else Vector3.FORWARD
	n.global_basis = Basis.looking_at(dir, up)
