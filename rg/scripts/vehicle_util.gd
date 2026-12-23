class_name VehicleUtil
## OWNER: vehicle agent. Shared helpers for Tank and Heli: world queries (safe when World is missing
## or older), a mesh Builder that merges many boxes/cylinders/extrusions into ONE vertex-coloured mesh
## (few draw calls, lots of detail), crushing props, particles and charring wrecks.

static var _mats := {}

# ---------------------------------------------------------------- world queries
static func world() -> Node:
	if World.I != null and is_instance_valid(World.I): return World.I
	return null

static func terrain_y(x: float, z: float) -> float:
	if world() == null: return 0.0
	return World.height(x, z)

static func water_level() -> float:
	var w := world()
	if w == null: return -1.0e9
	var v = w.get("WATER_Y")
	if v == null: return -1.0e9
	return float(v)

static func is_water(x: float, z: float) -> bool:
	var w := world()
	if w == null: return false
	if w.has_method("is_water"): return bool(w.call("is_water", x, z))
	return terrain_y(x, z) < water_level()

## Water depth over a surface height (0 when dry, or when the surface is a bridge above the water).
static func water_depth(x: float, z: float, surface_y: float) -> float:
	var wl := water_level()
	if wl < -1.0e8: return 0.0
	if surface_y >= wl: return 0.0
	if not is_water(x, z): return 0.0
	return wl - surface_y

static func _skip(col) -> bool:
	if col == null: return false
	if col is TreeProp: return true
	if col is Node and (col as Node).get_parent() is TreeProp: return true
	return false

## Ray straight down from `from` for `depth` metres against the world (trees ignored).
## Returns {hit: bool, y: float, normal: Vector3, collider, pos: Vector3}
static func surface_below(from: Vector3, depth: float, exclude: Array = []) -> Dictionary:
	var ex := exclude.duplicate()
	for _i in 4:
		var r := U.ray(from, from + Vector3.DOWN * depth, U.L_WORLD, ex)
		if r.is_empty(): break
		if _skip(r.collider):
			ex.append(r.collider.get_rid())
			continue
		return {hit = true, y = r.position.y, normal = r.normal, collider = r.collider, pos = r.position}
	var ty := terrain_y(from.x, from.z)
	return {hit = false, y = ty, normal = Vector3.UP, collider = null, pos = Vector3(from.x, ty, from.z)}

## Highest walkable surface at x,z (roofs, bridges, terrain).
static func top_surface(x: float, z: float, exclude: Array = []) -> Dictionary:
	return surface_below(Vector3(x, 400.0, z), 800.0, exclude)

static func base_pos(team: int) -> Vector3:
	var b = World.BASES
	if b is Array and b.size() > team:
		var p: Vector2 = b[team]
		return Vector3(p.x, terrain_y(p.x, p.y), p.y)
	return Vector3.ZERO

# ---------------------------------------------------------------- crushing
static func find_with(n, method: String) -> Node:
	var c = n
	var steps := 0
	while c != null and c is Node and steps < 5:
		if c is World or c is Unit: return null
		if (c as Node).has_method(method): return c
		c = (c as Node).get_parent()
		steps += 1
	return null

## A heavy vehicle drove into `col`. Knocks trees, smashes building blocks, shoves debris.
## Returns 0 nothing, 1 prop knocked, 2 block broken, 3 debris pushed.
static func crush(col, shape_idx: int, point: Vector3, from: Vector3, force: float, dmg: float) -> int:
	if col == null or not is_instance_valid(col): return 0
	if col is RigidBody3D:
		var rb := col as RigidBody3D
		rb.apply_impulse((point - from).normalized() * force * 0.4 + Vector3.UP * force * 0.1, point - rb.global_position)
		return 3
	var k := find_with(col, "knock")
	if k != null:
		k.call("knock", from, force)
		return 1
	var cr := find_with(col, "crush")          # WorldProps.crush(from, r): fences, crates, barrels, poles...
	if cr != null:
		cr.call("crush", point, 2.5)
		return 1
	if dmg > 0.0:
		var b := find_with(col, "hit_block")
		if b != null and b.get("is_bridge") == true: return 0      # never bulldoze bridges
		if b != null:
			b.call("hit_block", shape_idx, point, dmg, (point - from).normalized())
			return 2
	return 0

## World-side crush (fences, props, crushable buildings, trees) if the World offers it.
static func world_crush(pos: Vector3, radius: float, from: Vector3) -> void:
	var w := world()
	if w != null and w.has_method("crush"): w.call("crush", pos, radius, from)

## Waypoints that avoid deep water (bridges / fords) if the World offers routing, else [to].
static func route(from: Vector3, to: Vector3, vehicle := true) -> PackedVector3Array:
	var w := world()
	if w != null and w.has_method("route"):
		var r = w.call("route", from, to, vehicle)
		if r is PackedVector3Array and r.size() > 0: return r
	return PackedVector3Array([to])

static func helipad(team: int) -> Vector3:
	var w := world()
	if w != null and w.has_method("helipad"):
		var v = w.call("helipad", team)
		if v is Vector3: return v
	return base_pos(team)

# ---------------------------------------------------------------- materials
static func paint_mat(rough := 0.72, metal := 0.25) -> StandardMaterial3D:
	var key := "p%.2f%.2f" % [rough, metal]
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true          # colours are authored in sRGB like everywhere else
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = 0.4
	_mats[key] = m
	return m

static func glass_mat() -> StandardMaterial3D:
	if _mats.has("glass"): return _mats["glass"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.10, 0.14, 0.18, 0.55)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.04
	m.metallic = 0.7
	m.metallic_specular = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats["glass"] = m
	return m

static func blur_mat(c: Color) -> StandardMaterial3D:
	var key := "blur" + c.to_html()
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_mats[key] = m
	return m

static func charred_mat() -> StandardMaterial3D:
	if _mats.has("char"): return _mats["char"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.075, 0.068, 0.062)
	m.roughness = 0.97
	m.metallic = 0.15
	_mats["char"] = m
	return m

## Burnt look for a destroyed vehicle (keeps glass/blur hidden).
static func char_model(root: Node) -> void:
	for c in root.get_children():
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			if mi.has_meta("glass") or mi.has_meta("blur"):
				mi.visible = false
			else:
				mi.material_override = charred_mat()
		elif c is MultiMeshInstance3D:
			(c as MultiMeshInstance3D).material_override = charred_mat()
		elif c is Label3D:
			(c as Label3D).visible = false
		char_model(c)

static func vary(c: Color, rng_amount: float) -> Color:
	var f := 1.0 + randf_range(-rng_amount, rng_amount)
	return Color(clampf(c.r * f, 0, 1), clampf(c.g * f, 0, 1), clampf(c.b * f, 0, 1), c.a)

# ---------------------------------------------------------------- particles
## Soft billboard dust/smoke emitter (CPU particles, cheap). Not emitting by default.
static func dust(parent: Node3D, pos: Vector3, c: Color, amount := 24, life := 1.6, size := 1.2) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.position = pos
	p.amount = amount
	p.lifetime = life
	p.emitting = false
	p.local_coords = false
	p.direction = Vector3(0, 1, 0)
	p.spread = 60.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 2.2
	p.gravity = Vector3(0, 0.25, 0)
	p.damping_min = 0.6
	p.damping_max = 1.2
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size * 1.4
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.35)); curve.add_point(Vector2(0.4, 1.0)); curve.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, Color(c.r, c.g, c.b, 0.55))
	grad.set_color(1, Color(c.r, c.g, c.b, 0.0))
	p.color_ramp = grad
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = Color(1, 1, 1, 1)
	m.albedo_texture = soft_dot()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	return p

## Soft round puff texture for particles (shared).
static func soft_dot() -> Texture2D:
	if _mats.has("dot"): return _mats["dot"]
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.45, Color(1, 1, 1, 0.55))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	_mats["dot"] = t
	return t

static func add_box_shape(body: CollisionObject3D, size: Vector3, pos: Vector3) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = pos
	body.add_child(cs)
	return cs

static func spawn_parent(n: Node) -> Node:
	if U.root != null and is_instance_valid(U.root): return U.root
	if n.get_parent() != null: return n.get_parent()
	return n.get_tree().current_scene

# ---------------------------------------------------------------- mesh builder
## Collects triangles with vertex colours and outward normals, then commits ONE mesh.
class Builder:
	var st := SurfaceTool.new()
	var count := 0
	var x := Transform3D.IDENTITY     # current local transform for the next primitives

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	func tri(a: Vector3, b: Vector3, c: Vector3, n: Vector3, col: Color) -> void:
		var pa := x * a
		var pb := x * b
		var pc := x * c
		var nn := (x.basis * n).normalized()
		if (pb - pa).cross(pc - pa).dot(nn) > 0.0:
			var t := pb; pb = pc; pc = t
		st.set_color(col); st.set_normal(nn); st.add_vertex(pa)
		st.set_color(col); st.set_normal(nn); st.add_vertex(pb)
		st.set_color(col); st.set_normal(nn); st.add_vertex(pc)
		count += 3

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color) -> void:
		tri(a, b, c, n, col)
		tri(a, c, d, n, col)

	## Axis-aligned box (in the builder's current transform), optional rotation in degrees.
	func box(size: Vector3, pos: Vector3, col: Color, rot_deg := Vector3.ZERO) -> void:
		var old := x
		x = x * Transform3D(Basis.from_euler(rot_deg * (PI / 180.0)), pos)
		var h := size * 0.5
		var c := [Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z),
			Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)]
		var top := col.lightened(0.06)
		var bot := col.darkened(0.25)
		quad(c[4], c[5], c[6], c[7], Vector3(0, 0, 1), col)
		quad(c[1], c[0], c[3], c[2], Vector3(0, 0, -1), col.darkened(0.04))
		quad(c[5], c[1], c[2], c[6], Vector3(1, 0, 0), col.darkened(0.02))
		quad(c[0], c[4], c[7], c[3], Vector3(-1, 0, 0), col.darkened(0.02))
		quad(c[3], c[7], c[6], c[2], Vector3(0, 1, 0), top)
		quad(c[0], c[1], c[5], c[4], Vector3(0, -1, 0), bot)
		x = old

	## Cylinder; axis 0=X 1=Y 2=Z. r2 < 0 means same radius at both ends (cone otherwise).
	func cyl(r: float, length: float, pos: Vector3, axis: int, col: Color, seg := 12, r2 := -1.0, caps := true) -> void:
		if r2 < 0.0: r2 = r
		var old := x
		var b := Basis()
		if axis == 0: b = Basis(Vector3(0, 0, 1), -PI * 0.5)
		elif axis == 2: b = Basis(Vector3(1, 0, 0), PI * 0.5)
		x = x * Transform3D(b, pos)
		var hl := length * 0.5
		var slope := (r - r2) / maxf(length, 0.001)
		for i in seg:
			var a0 := TAU * i / seg
			var a1 := TAU * (i + 1) / seg
			var d0 := Vector3(cos(a0), 0, sin(a0))
			var d1 := Vector3(cos(a1), 0, sin(a1))
			var n := ((d0 + d1) * 0.5 + Vector3(0, slope, 0)).normalized()
			var shade := col.darkened(0.08 * (1.0 - absf(cos((a0 + a1) * 0.5 - 1.0))))
			quad(d0 * r + Vector3(0, -hl, 0), d1 * r + Vector3(0, -hl, 0), d1 * r2 + Vector3(0, hl, 0), d0 * r2 + Vector3(0, hl, 0), n, shade)
			if caps:
				tri(Vector3(0, hl, 0), d0 * r2 + Vector3(0, hl, 0), d1 * r2 + Vector3(0, hl, 0), Vector3.UP, col.lightened(0.04))
				tri(Vector3(0, -hl, 0), d1 * r + Vector3(0, -hl, 0), d0 * r + Vector3(0, -hl, 0), Vector3.DOWN, col.darkened(0.2))
		x = old

	## Extrude a convex-ish 2D polygon. plane "zy": polygon points are (z, y), extruded along X by width (centred).
	## plane "xz": points are (x, z), extruded along Y from y0 up by height, top scaled by top_scale (sloped sides).
	func extrude(poly: PackedVector2Array, plane: String, depth: float, pos: Vector3, col: Color, top_scale := 1.0) -> void:
		var old := x
		x = x * Transform3D(Basis(), pos)
		var n := poly.size()
		var a: Array[Vector3] = []
		var b: Array[Vector3] = []
		var ctr := Vector2.ZERO
		for p in poly: ctr += p
		ctr /= float(n)
		for p in poly:
			if plane == "zy":
				a.append(Vector3(-depth * 0.5, p.y, p.x))
				b.append(Vector3(depth * 0.5, p.y, p.x))
			else:
				var q := ctr + (p - ctr) * top_scale
				a.append(Vector3(p.x, 0.0, p.y))
				b.append(Vector3(q.x, depth, q.y))
		var c3 := Vector3.ZERO
		for v in a: c3 += v
		for v in b: c3 += v
		c3 /= float(2 * n)
		for i in n:
			var j := (i + 1) % n
			var nn := (b[i] - a[i]).cross(a[j] - a[i]).normalized()
			var mid := (a[i] + a[j] + b[i] + b[j]) * 0.25
			if nn.dot(mid - c3) < 0.0: nn = -nn
			var shade := col
			if nn.y > 0.5: shade = col.lightened(0.05)
			elif nn.y < -0.3: shade = col.darkened(0.22)
			else: shade = col.darkened(0.06 * (1.0 - nn.z))
			quad(a[i], a[j], b[j], b[i], nn, shade)
		var na := (a[1] - a[0]).cross(a[2] - a[0]).normalized()
		var ca := Vector3.ZERO
		for v in a: ca += v
		ca /= float(n)
		if na.dot(ca - c3) < 0.0: na = -na
		var cb := Vector3.ZERO
		for v in b: cb += v
		cb /= float(n)
		for i in n:
			var j := (i + 1) % n
			tri(ca, a[i], a[j], na, col.darkened(0.03))
			tri(cb, b[i], b[j], -na, col.lightened(0.03))
		x = old

	func mesh() -> ArrayMesh:
		if count == 0: return null
		return st.commit()

	## Commit into a MeshInstance3D under parent (one draw call).
	func commit(parent: Node3D, mat: Material, nm := "") -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh()
		mi.material_override = mat
		if nm != "": mi.name = nm
		parent.add_child(mi)
		return mi
