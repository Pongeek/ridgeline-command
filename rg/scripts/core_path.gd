class_name Paths
extends Node
## A* pathfinding on two grids laid over the battlefield (Godot's native AStarGrid2D).
##   fine:   1 m cells for soldiers. Walls, structures, trees, deep water and cliffs are closed; low walls and fences cost extra (they climb).
##   coarse: 4 m cells for long trips and for vehicles.
## Soldiers ask steer_point() about three times a second, so they walk round walls and react when a wall falls or a building goes up.
## River crossings and the way through doors and stairs stay with World.route_full; this fills in everything between.

static var I: Paths
const H := 400
const C := 4
const LOCAL := 46.0                 # longest fine search

var ready_ := false
var fine := AStarGrid2D.new()
var foot := AStarGrid2D.new()       # coarse, on foot
var veh := AStarGrid2D.new()        # coarse, vehicles
var _solid := PackedByteArray()     # per fine cell: 0 open, 1 closed, 2 closed for vehicles too (houses, structures, water)
var _cnt := PackedInt32Array()      # closed fine cells per coarse cell
var _vcnt := PackedInt32Array()
var _jobs: Array = []               # cells waiting for a probe
var _dirty := {}                    # coarse cells to refresh
var _seen := {}                     # building -> alive cells at the last probe
var _structs := {}                  # structure -> cells it closed
var _pocket := {}                   # fine cell -> closed in on all sides (cached)
var _t := 0.0
var _low := BoxShape3D.new()
var _q := PhysicsShapeQueryParameters3D.new()
var searches := 0                   # for tests and timing
var search_us := 0

func _init() -> void: I = self
func _exit_tree() -> void:
	if I == self: I = null

static func cell(p: Vector3) -> Vector2i: return Vector2i(clampi(int(floor(p.x)), -H, H - 1), clampi(int(floor(p.z)), -H, H - 1))
static func big(p: Vector3) -> Vector2i: return Vector2i(clampi(int(floor(p.x / C)), -H / C, H / C - 1), clampi(int(floor(p.z / C)), -H / C, H / C - 1))
static func _k(c: Vector2i) -> int: return (c.y + H) * (H * 2) + c.x + H
static func _bk(c: Vector2i) -> int: return (c.y + H / C) * (H * 2 / C) + c.x + H / C
static func _pos(c: Vector2i) -> Vector3: return Vector3(c.x + 0.5, World.height(c.x + 0.5, c.y + 0.5), c.y + 0.5)

func build(w: World) -> void:
	for g in [fine, foot, veh]:
		var s: int = 1 if g == fine else C
		g.region = Rect2i(-H / s, -H / s, H * 2 / s, H * 2 / s)
		g.cell_size = Vector2(s, s)
		g.offset = Vector2(s, s) * 0.5
		g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		g.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		g.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		g.update()
	_solid.resize(H * H * 4)
	_cnt.resize(H * H * 4 / (C * C)); _vcnt.resize(_cnt.size())
	fine.fill_weight_scale_region(fine.region, 1.15)
	_low.size = Vector3(0.96, 1.3, 0.96)
	_q.shape = _low
	_q.collision_mask = U.L_WORLD
	var ex: Array[RID] = []
	for g in w.get_children():
		if g is Gate: ex.append(g.get_rid())
	_q.exclude = ex                 # gates open for everybody
	# ground: water, cliffs, roads
	var n := World.N + 1
	for z in H * 2:
		for x in H * 2:
			var k := z * n + x
			var y := w.h[k]
			if y < World.WATER_Y - 0.4:
				if y < World.WATER_Y - 1.1: _mark(Vector2i(x - H, z - H), 2)
				else: fine.set_point_weight_scale(Vector2i(x - H, z - H), 4.0)
			elif absf(w.h[k + 1] - y) > 1.15 or absf(w.h[k + n] - y) > 1.15: _mark(Vector2i(x - H, z - H), 1)
			elif w.rd[k] < 3.0: fine.set_point_weight_scale(Vector2i(x - H, z - H), 1.0)
	for t in w.trees: _mark(cell(t.global_position), 1)
	for b in w.buildings: _queue_building(b)
	for it in w.props.items:
		if it.owner < 0: continue
		var r := ceili(float(it.r))
		for z in range(-r, r + 1):
			for x in range(-r, r + 1): _jobs.append([cell(it.pos + Vector3(x, 0, z)), it.kind if it.kind in ["rock", "container", "fuel"] else null])
	_flush()

func _queue_building(b: Building) -> void:
	if b.is_bridge: return
	_seen[b] = b.alive_cells
	var ext := Vector3(b.nx, 0, b.nz) * Building.S
	var gt := b.global_transform
	var lo := Vector2(1e9, 1e9); var hi := Vector2(-1e9, -1e9)
	for c in [Vector3.ZERO, Vector3(ext.x, 0, 0), Vector3(0, 0, ext.z), ext]:
		var p: Vector3 = gt * c
		lo = lo.min(Vector2(p.x, p.z)); hi = hi.max(Vector2(p.x, p.z))
	var inv := gt.affine_inverse()
	for z in range(int(floor(lo.y)) - 1, int(ceil(hi.y)) + 2):
		for x in range(int(floor(lo.x)) - 1, int(ceil(hi.x)) + 2):
			var l := inv * Vector3(x + 0.5, gt.origin.y, z + 0.5)
			if l.x > -0.9 and l.z > -0.9 and l.x < ext.x + 0.9 and l.z < ext.z + 0.9: _jobs.append([Vector2i(x, z), b])

func _mark(c: Vector2i, v: int, weight := 0.0) -> void:
	if c.x < -H or c.y < -H or c.x >= H or c.y >= H: return
	var k := _k(c)
	var o := _solid[k]
	if weight > 0.0 and v == 0: fine.set_point_weight_scale(c, weight)
	if o == v: return
	_solid[k] = v
	if (o > 0) != (v > 0): fine.set_point_solid(c, v > 0)
	var bc := Vector2i(floori(float(c.x) / C), floori(float(c.y) / C))
	var bk := _bk(bc)
	_cnt[bk] += int(v > 0) - int(o > 0)
	_vcnt[bk] += int(v == 2) - int(o == 2)
	_dirty[bc] = true

func _hits(c: Vector2i, y: float) -> bool:
	_q.transform = Transform3D(Basis(), Vector3(c.x + 0.5, y, c.y + 0.5))
	return not U.space.intersect_shape(_q, 1).is_empty()

func _probe(c: Vector2i, b) -> void:
	if _solid[_k(c)] == 2 and World.water_depth(c.x + 0.5, c.y + 0.5) > 1.0: return
	var y := World.height(c.x + 0.5, c.y + 0.5)
	if b is String:                 # rocks and tanks: nobody climbs them
		if _hits(c, y + 0.95): _mark(c, 1)
		return
	var bb: Building = b if b != null and is_instance_valid(b) else null
	var house: bool = bb != null and bb.inner.size != Vector3.ZERO
	if house and bb.alive_cells > bb.total_cells * 0.45 and bb.contains_point(Vector3(c.x + 0.5, bb.global_position.y + 1.2, c.y + 0.5)):
		_mark(c, 2)                  # rooms are walked by the building's own door and stair routes
		return
	if not _hits(c, y + 1.05): _mark(c, 0, 1.6 if bb != null else 1.15)
	elif not house and not _hits(c, y + 2.45): _mark(c, 0, 5.0)      # low wall or fence: climb, but rather go round
	else: _mark(c, 2 if house else 1)

func _flush() -> void:
	for c in _dirty:
		if c.x < -H / C or c.y < -H / C or c.x >= H / C or c.y >= H / C: continue
		var k := _bk(c)
		foot.set_point_solid(c, _cnt[k] >= 11)
		foot.set_point_weight_scale(c, 1.0 + _cnt[k] * 0.5)
		veh.set_point_solid(c, _vcnt[k] > 0)
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var e: Vector2i = c + d
			if veh.is_in_boundsv(e): veh.set_point_weight_scale(e, 5.0 if _near_house(e) else 1.0)
		veh.set_point_weight_scale(c, 5.0 if _near_house(c) else 1.0)
	_dirty.clear()
	_pocket.clear()

func _near_house(c: Vector2i) -> bool:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var e: Vector2i = c + d
		if veh.is_in_boundsv(e) and _vcnt[_bk(e)] > 0: return true
	return false

func _physics_process(dt: float) -> void:
	if U.space == null: return
	if not _jobs.is_empty():
		var end := Time.get_ticks_usec() + (2000 if ready_ else 9000)
		while not _jobs.is_empty() and Time.get_ticks_usec() < end:
			for i in mini(20, _jobs.size()):
				var j: Array = _jobs.pop_back()
				_probe(j[0], j[1])
		if _jobs.is_empty():
			_flush()
			ready_ = true
	_t -= dt
	if _t > 0.0 or not ready_: return
	_t = 0.8
	# holes blown in walls open new ways; new structures close them
	for b in _seen:
		if not is_instance_valid(b): _seen.erase(b); break
		if absi(int(_seen[b]) - b.alive_cells) > 6: _queue_building(b)
	if Game.I == null: return
	for t in 2:
		for s in Game.I.structures[t]:
			if not is_instance_valid(s) or s.stype == Structure.SType.HELIPAD: continue
			if s.alive and not _structs.has(s): _structs[s] = _block_structure(s)
	for s in _structs.keys():
		if not is_instance_valid(s) or not s.alive:
			for c in _structs[s]: _mark(c, 0)
			_structs.erase(s)
			_flush()

func _block_structure(s) -> Array:
	var out: Array = []
	var hx: float = s.size.x * 0.5 + 0.4
	var hz: float = s.size.z * 0.5 + 0.4
	var inv: Transform3D = s.global_transform.affine_inverse()
	var r := ceili(Vector2(hx, hz).length())
	var o := cell(s.global_position)
	for z in range(-r, r + 1):
		for x in range(-r, r + 1):
			var c := o + Vector2i(x, z)
			var l: Vector3 = inv * Vector3(c.x + 0.5, s.global_position.y, c.y + 0.5)
			if absf(l.x) < hx and absf(l.z) < hz and _solid[_k(c)] == 0:
				_mark(c, 2)
				out.append(c)
	_flush()
	return out

# ------------------------------------------------------------------ searching
## Nearest open cell within r, or (9999, 0).
static func _open(g: AStarGrid2D, c: Vector2i, r: int) -> Vector2i:
	if g.is_in_boundsv(c) and not g.is_point_solid(c): return c
	for i in range(1, r + 1):
		var best := Vector2i(9999, 0)
		var bd := 1e9
		for z in range(-i, i + 1):
			for x in range(-i, i + 1):
				if maxi(absi(x), absi(z)) != i: continue
				var e := c + Vector2i(x, z)
				var d := float(x * x + z * z)
				if d < bd and g.is_in_boundsv(e) and not g.is_point_solid(e): bd = d; best = e
		if best.x != 9999: return best
	return Vector2i(9999, 0)

## A cell walled in on all sides would make A* search the whole map for nothing.
func _closed_in(c: Vector2i) -> bool:
	if _pocket.has(c): return _pocket[c]
	var seen := {c: true}
	var q: Array = [c]
	var i := 0
	while i < q.size() and q.size() < 60:
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var e: Vector2i = q[i] + d
			if not seen.has(e) and fine.is_in_boundsv(e) and not fine.is_point_solid(e):
				seen[e] = true
				q.append(e)
		i += 1
	_pocket[c] = q.size() < 60
	return _pocket[c]

## Straight walk between two points without touching a closed or climb-only cell (0.35 m shoulders).
func clear(a: Vector3, b: Vector3) -> bool:
	var d := U.flat(b - a)
	var l := d.length()
	if l < 0.6: return true
	d /= l
	var s := Vector3(-d.z, 0, d.x) * 0.35
	var n := int(l / 0.6) + 1
	var a2 := cell(a)
	for i in range(1, n + 1):
		var p := a + d * (l * i / n)
		for q in [p + s, p - s]:
			var c := cell(q)
			if not fine.is_in_boundsv(c): return false      # off the map
			if absi(c.x - a2.x) <= 1 and absi(c.y - a2.y) <= 1 and _solid[_k(c)] == 0: continue      # already standing next to it
			if _solid[_k(c)] > 0 or fine.get_point_weight_scale(c) > 3.9: return false
	return true

## Where to walk right now to reach `to` cleanly: the furthest corner of the A* path that is in a straight free line.
func steer_point(from: Vector3, to: Vector3) -> Vector3:
	var d := U.flat(to - from)
	if d.length() > LOCAL: to = from + d.normalized() * LOCAL
	if clear(from, to): return to
	var t0 := Time.get_ticks_usec()
	var a := _open(fine, cell(from), 2)
	var b := _open(fine, cell(to), 5)
	if a.x == 9999 or b.x == 9999 or a == b: return to
	if World.I.side_of(from.x, from.z) != World.I.side_of(to.x, to.z) or _closed_in(a) or _closed_in(b): return to
	var p := fine.get_id_path(a, b)
	searches += 1
	var out := to
	if p.size() > 1:
		out = _pos(p[1])
		var i := p.size() - 1
		while i > 1:
			var q := _pos(p[i])
			if clear(from, q): out = q; break
			i = i - maxi(1, i / 6)
	search_us += Time.get_ticks_usec() - t0
	return out

## Long trip on the 4 m grid: corner points from a to b (b included). Both ends must be on the same side of the river.
## The next open metre toward `to`, for somebody wedged in a corner.
func free_step(from: Vector3, to: Vector3) -> Vector3:
	var a := _open(fine, cell(from), 3); var b := _open(fine, cell(to), 5)
	if a.x == 9999 or b.x == 9999 or _closed_in(a) or _closed_in(b): return from
	var p := fine.get_id_path(a, b)
	return _pos(p[mini(2, p.size() - 1)]) if not p.is_empty() else _pos(a)

func leg(from: Vector3, to: Vector3, vehicle := false) -> PackedVector3Array:
	var out := PackedVector3Array()
	if ready_ and U.flat(to - from).length() > (10.0 if vehicle else 34.0):
		var g := veh if vehicle else foot
		var a := _open(g, big(from), 3)
		var b := _open(g, big(to), 4)
		if a.x != 9999 and b.x != 9999 and a != b:
			var t0 := Time.get_ticks_usec()
			var p := g.get_id_path(a, b)
			searches += 1
			search_us += Time.get_ticks_usec() - t0
			# keep only the corners
			for i in range(1, p.size() - 1):
				if p[i] - p[i - 1] != p[i + 1] - p[i]:
					var q := Vector3(p[i].x * C + C * 0.5, 0, p[i].y * C + C * 0.5)
					if not vehicle:      # the middle of a coarse cell may be inside a wall: use the nearest walkable metre
						var f := _open(fine, cell(q), 3)
						if f.x == 9999 or _closed_in(f): continue
						q = _pos(f)
					q.y = World.height(q.x, q.z)
					if out.is_empty() or out[out.size() - 1].distance_to(q) > 7.0: out.append(q)
	out.append(to)
	return out
