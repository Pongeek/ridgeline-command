class_name UnitGrid
## Spatial hash: units sorted into 24 m squares, so "who is near this point" looks at a few squares, not at everybody.
## Rebuilt at most once every 3 physics ticks; results are a little wide, callers check the exact distance themselves.
const CELL := 24.0
const PAD := 3.0                 # units move less than this between rebuilds
static var _g := {}
static var _frame := -99
static var _count := -1

static func dirty() -> void: _frame = -99

static func _fresh() -> void:
	var f := Engine.get_physics_frames()
	if Game.I == null: _g.clear(); return
	if f >= _frame and f - _frame < 3 and _count == Game.I.units.size(): return
	_frame = f
	_count = Game.I.units.size()
	_g.clear()
	for u in Game.I.units:
		if not is_instance_valid(u): continue
		var p: Vector3 = u.global_position
		var k := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
		if _g.has(k): _g[k].append(u)
		else: _g[k] = [u]

## Units (dead ones too) within about r metres of p on the map. Add the size of big things to r.
static func near(p: Vector3, r: float) -> Array:
	_fresh()
	r += PAD
	var x0 := floori((p.x - r) / CELL); var x1 := floori((p.x + r) / CELL)
	var z0 := floori((p.z - r) / CELL); var z1 := floori((p.z + r) / CELL)
	var out: Array = []
	if (x1 - x0 + 1) * (z1 - z0 + 1) > _g.size():
		for k in _g:
			if k.x >= x0 and k.x <= x1 and k.y >= z0 and k.y <= z1: out.append_array(_g[k])
		return out
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			var a = _g.get(Vector2i(x, z))
			if a != null: out.append_array(a)
	return out
