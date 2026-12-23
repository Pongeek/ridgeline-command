class_name Yards
## Fills the land between the points: fenced house yards with gates, wire-fenced depots full of fuel and ammunition,
## and stores of explosives inside some houses.

static func build(w: World) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 90210
	var gates := 0; var stores := 0; var depots := 0
	for s in w.specs:
		var b: Building = s.b
		if b.is_bridge or b.inner.size == Vector3.ZERO: continue
		if b.kind != "barn" and r.randf() < 0.85 and s.get("yard", true):
			for m in [r.randf_range(3.5, 5.0), 2.6, 1.6]:
				var made := _yard(w, s, r, m)
				gates += made
				if made > 0: break
		if r.randf() < 0.32: stores += _store(w, b, r)
	# depots, mirrored for both sides
	var tries := 0
	while depots < 6 and tries < 900:
		tries += 1
		var c := Vector2(r.randf_range(-300, 300), r.randf_range(-300, 300))
		if not _open(w, c, 15.0) or not _open(w, -c, 15.0): continue
		_depot(w, c, r); _depot(w, -c, r)
		depots += 2
	print("  yards: %d gates, %d explosive stores indoors, %d depots" % [gates + depots * 2, stores, depots])

static var taken: Array = []

static func _open(w: World, c: Vector2, r: float) -> bool:
	if World.river_d(c.x, c.y) < World.river_w(c.x) + r + 6.0 or c.distance_to(World.LAKE) < World.LAKE_R + r + 6.0: return false
	if WorldLayout.road_dist(w, c) < r + 2.0 or WorldLayout.road_dist(w, c) > 60.0 or WorldLayout._near_building(w, c.x, c.y, r + 3.0) or WorldLayout._on_field(w, c, r): return false
	for b in World.BASES:
		if c.distance_to(b) < 75.0 + r: return false
	for p in World.POINTS:
		if c.distance_to(p) < 34.0 + r: return false
	for t in taken:
		if c.distance_to(t) < 60.0: return false
	var lo := 1e9; var hi := -1e9
	for x in range(-2, 3):
		for z in range(-2, 3):
			var y := World.height(c.x + x * r * 0.5, c.y + z * r * 0.5)
			lo = minf(lo, y); hi = maxf(hi, y)
	return hi - lo < 3.2

# ---------------------------------------------------------------- yards
static func _yard(w: World, s: Dictionary, r: RandomNumberGenerator, m: float) -> int:
	var b: Building = s.b
	var gt := b.global_transform
	var ex := b.nx * Building.S; var ez := b.nz * Building.S
	var cs: Array = []
	for l in [Vector3(-m, 0, -m), Vector3(ex + m, 0, -m), Vector3(ex + m, 0, ez + m), Vector3(-m, 0, ez + m)]:
		var p: Vector3 = gt * l
		cs.append(Vector2(p.x, p.z))
	# room for it?
	for i in 4:
		for k in 7:
			var q: Vector2 = cs[i].lerp(cs[(i + 1) % 4], k / 6.0)
			if WorldLayout.road_dist(w, q) < 3.4 or World.river_d(q.x, q.y) < World.river_w(q.x) + 3.0: return 0
			for o in w.specs:
				if o.b == b: continue
				var h: Vector3 = (o.b as Building).global_transform.affine_inverse() * Vector3(q.x, 0, q.y)
				if h.x > -1.5 and h.z > -1.5 and h.x < o.b.nx * Building.S + 1.5 and h.z < o.b.nz * Building.S + 1.5: return 0
	# gate in the side nearest the front door
	var door: Vector3 = gt * (b.doors[0] as Vector3) if not b.doors.is_empty() else gt.origin
	var best := 0; var bd := 1e9
	for i in 4:
		var d: float = Geometry2D.get_closest_point_to_segment(Vector2(door.x, door.z), cs[i], cs[(i + 1) % 4]).distance_to(Vector2(door.x, door.z))
		if d < bd: bd = d; best = i
	var c: Color = [Color(0.52, 0.42, 0.30), Color(0.88, 0.87, 0.82), Color(0.40, 0.33, 0.26), Color(0.36, 0.46, 0.38)][r.randi() % 4]
	var n := 0
	for i in 4:
		var a: Vector2 = cs[i]; var e: Vector2 = cs[(i + 1) % 4]
		if i == best:
			n += _gated(w, a, e, Geometry2D.get_closest_point_to_segment(Vector2(door.x, door.z), a, e), r, c, 2.6)
		else: _picket(w, a, e, r, c)
	if r.randf() < 0.35:
		var q: Vector2 = cs[(best + 2) % 4].lerp(Vector2(b.center_w.x, b.center_w.z), 0.12)
		if r.randf() < 0.6: w.props.barrel(World.ground(q.x, q.y), true)
		else: w.props.gas_bottles(World.ground(q.x, q.y), r.randf() * TAU)
	return n

static func _gated(w: World, a: Vector2, e: Vector2, at: Vector2, r: RandomNumberGenerator, c: Color, wide: float, wire := false) -> int:
	var l := a.distance_to(e)
	var d := (e - a) / l
	var t := clampf((at - a).dot(d), wide * 0.5 + 0.6, l - wide * 0.5 - 0.6)
	var g0 := a + d * (t - wide * 0.5); var g1 := a + d * (t + wide * 0.5)
	for seg in [[a, g0], [g1, e]]:
		if (seg[0] as Vector2).distance_to(seg[1]) > 0.8:
			if wire: w.props.wire_fence(seg[0], seg[1])
			else: _picket(w, seg[0], seg[1], r, c)
	Gate.place(w, World.ground2(g0), World.ground2(g1), wire)
	return 1

static func _picket(w: World, a: Vector2, e: Vector2, r: RandomNumberGenerator, c: Color) -> void:
	w.props.fence_line(a, e, r, c)

# ---------------------------------------------------------------- explosives indoors
static func _store(w: World, b: Building, r: RandomNumberGenerator) -> int:
	var gt := b.global_transform
	var big := r.randf() < 0.4
	var avoid: Array = b.door_in.duplicate()
	avoid.append_array(b.doors)
	for p in b.partitions:
		if p.floor == 0: avoid.append(p.gap)
	for rp in b.ramps: avoid.append(rp.a); avoid.append(rp.b)
	var spots: Array = []
	var fy := b.inner.position.y + Building.S       # the lowest layer is the foundation
	for x in [b.inner.position.x + 0.65, b.inner.end.x - 0.65]:
		for z in [b.inner.position.z + 0.65, b.inner.end.z - 0.65]:
			var l := Vector3(x, fy + 0.05, z)
			var ok := true
			for q in avoid:
				if U.flat((q as Vector3) - l).length() < 1.5: ok = false
			for j in 3:
				for o in [Vector2(-0.4, -0.4), Vector2(0.4, -0.4), Vector2(-0.4, 0.4), Vector2(0.4, 0.4)]:
					if b.at(int((x + o.x) / Building.S), int((fy + 0.3) / Building.S) + j, int((z + o.y) / Building.S)) != Building.EMPTY: ok = false
			if ok: spots.append(l)
	if spots.is_empty(): return 0
	for i in mini(spots.size(), 3 if big else 1):
		var p: Vector3 = gt * (spots[i] as Vector3)
		match r.randi() % 3:
			0: w.props.gas_bottles(p, r.randf() * TAU)
			1: w.props.barrel(p, true)
			_: w.props.ammo_crate(p, b.global_rotation.y, big)
	# a store worth hitting shows it: hazard board next to the door
	if big and not b.doors.is_empty() and not b.door_in.is_empty():
		var dr: Vector3 = b.doors[0]
		var out: Vector3 = U.flat(dr - (b.door_in[0] as Vector3)).normalized()
		var side := Vector3(-out.z, 0, out.x)
		var at: Vector3 = gt * (dr + side * 1.5)
		w.props.sign_board(World.ground(at.x, at.z), atan2((gt.basis * out).x, (gt.basis * out).z))
	return 1

# ---------------------------------------------------------------- depots
static func _depot(w: World, c: Vector2, r: RandomNumberGenerator) -> void:
	taken.append(c)
	var yaw := r.randf() * PI
	var hx := 13.0; var hz := 10.0
	var P := func(x: float, z: float) -> Vector2: return c + Vector2(x, z).rotated(-yaw)
	var cs := [P.call(-hx, -hz), P.call(hx, -hz), P.call(hx, hz), P.call(-hx, hz)]
	for i in 4:
		if i % 2 == 0: _gated(w, cs[i], cs[i + 1], (cs[i] + cs[i + 1]) * 0.5, r, Color.WHITE, 5.0, true)
		else: w.props.wire_fence(cs[i], cs[(i + 1) % 4])
	var g := func(x: float, z: float) -> Vector3:
		var q: Vector2 = P.call(x, z)
		return World.ground(q.x, q.y)
	w.props.fuel_tank(g.call(-8.5, 5.5), yaw)
	w.props.fuel_tank(g.call(-8.5, 1.8), yaw)
	w.props.container(g.call(8.5, -5.0), yaw, r)
	w.props.container(g.call(8.5, 5.0), yaw, r)
	for i in 3: w.props.ammo_crate(g.call(-9.0 + i * 1.6, -6.5), yaw, true)
	for i in 5: w.props.barrel(g.call(-4.5 + (i % 3) * 0.75, 6.8 - (i / 3) * 0.75), true)
	for i in 3: w.props.crate(g.call(5.0 + i * 1.3, 0.2), yaw + i * 0.3, 1.0)
	w.props.sign_board(g.call(4.0, -hz - 0.6), yaw + PI)
	w.props.lamp(g.call(-hx + 1.0, -hz + 1.0)); w.props.lamp(g.call(hx - 1.0, hz - 1.0))
