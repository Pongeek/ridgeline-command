class_name WorldLayout
## OWNER: world agent. Where everything goes on the map: roads, flatten zones, fields, the island town,
## villages, farms, bridges, walls, sandbags, cars, props and vegetation.
## Coordinates: x east, z north. Blue base south (z -322), red base north (z +322). River runs west-east
## near z 0 and splits around the island town (Old Town) at x -100..100.

const S := Building.S
const ORCHARDS := [[Vector2(190, -100), 0.2], [Vector2(-190, 100), 0.2], [Vector2(270, -150), -0.3], [Vector2(-270, 150), -0.3]]

# ---------------------------------------------------------------- helpers
static func _road(w: World, pts: Array) -> void:
	var p := PackedVector2Array()
	for q in pts: p.append(q)
	w.roads.append(p)

static func _zone(c: Vector2, hx: float, hz: float, margin: float, y := NAN, yaw := 0.0, circle := false) -> Dictionary:
	return {c = c, hx = hx, hz = hz, margin = margin, y = y, yaw = yaw, circle = circle}

## Yaw so the building's front (local -Z) faces `target`.
static func face(c: Vector2, target: Vector2) -> float:
	var d := target - c
	return atan2(-d.x, -d.y)

## Yaw so local +X runs along dir.
static func along(dir: Vector2) -> float:
	return atan2(-dir.y, dir.x)

static func road_dist(w: World, p: Vector2) -> float:
	var best := 1e9
	for road in w.roads:
		var pl: PackedVector2Array = road
		for i in pl.size() - 1:
			var a := pl[i]; var b := pl[i + 1]
			var ab := b - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
			best = minf(best, p.distance_to(a + ab * t))
	return best

static func _free(w: World, c: Vector2, r: float, road_clear := 5.0) -> bool:
	for s in w.specs:
		var b: Building = s.b
		var rr := maxf(b.nx, b.nz) * S * 0.5
		if (s.c as Vector2).distance_to(c) < r + rr * 0.8: return false
	if road_dist(w, c) < r * 0.75 + road_clear: return false
	if World.river_d(c.x, c.y) < World.river_w(c.x) + r + 4.0: return false
	if c.distance_to(World.LAKE) < World.LAKE_R + 14.0 + r: return false
	for bs in World.BASES:
		if c.distance_to(bs) < 62.0 + r: return false
	return absf(c.x) < 330.0 - r and absf(c.y) < 330.0 - r

static func _add(w: World, b: Building, c: Vector2, yaw: float, flatten := true, extra := {}) -> Dictionary:
	var s := {b = b, c = c, yaw = yaw, flatten = flatten, y = NAN, zone = null, sink = 0.3, foot = Vector2.ZERO, foot_off = Vector2.ZERO, yard = true}
	s.merge(extra, true)
	w.specs.append(s)
	return s

static func _house(w: World, r: RandomNumberGenerator, c: Vector2, yaw: float, wm: int, dm: int, floors: int, flat: bool, o := {}) -> Dictionary:
	var b := Building.new()
	WorldBlueprint.house(b, wm, dm, floors, r, flat, o)
	return _add(w, b, c, yaw)

# ---------------------------------------------------------------- plan (before terrain)
static func plan(w: World) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 20261221
	w.hills = [[Vector2(-115, -215), 12.0, 52.0], [Vector2(115, 215), 12.0, 52.0], [Vector2(-300, 190), 17.0, 66.0], [Vector2(300, -190), 17.0, 66.0],
		[Vector2(-55, 230), 7.0, 32.0], [Vector2(55, -230), 7.0, 32.0], [Vector2(240, 190), 9.0, 45.0], [Vector2(-240, -260), 8.0, 40.0]]
	# ---- roads
	_road(w, [Vector2(0, -292), Vector2(10, -220), Vector2(-8, -150), Vector2(0, -92), Vector2(0, -62)])
	_road(w, [Vector2(0, -30), Vector2(0, 30)])
	_road(w, [Vector2(0, 62), Vector2(0, 92), Vector2(8, 150), Vector2(-10, 220), Vector2(0, 292)])
	_road(w, [Vector2(-80, 0), Vector2(80, 0)])
	_road(w, [Vector2(25, -300), Vector2(100, -250), Vector2(180, -170), Vector2(225, -80), Vector2(232, -42)])
	_road(w, [Vector2(232, -42), Vector2(200, -15), Vector2(152, -6), Vector2(150, 2)])
	_road(w, [Vector2(150, 38), Vector2(146, 60), Vector2(140, 140), Vector2(100, 240), Vector2(25, 300)])
	_road(w, [Vector2(-25, 300), Vector2(-100, 250), Vector2(-180, 170), Vector2(-225, 80), Vector2(-232, 42)])
	_road(w, [Vector2(-232, 42), Vector2(-195, 18), Vector2(-152, 6), Vector2(-150, 2)])
	_road(w, [Vector2(-150, -42), Vector2(-146, -62), Vector2(-140, -140), Vector2(-100, -240), Vector2(-25, -300)])
	_road(w, [Vector2(0, 92), Vector2(-70, 84), Vector2(-140, 60), Vector2(-195, 18)])
	_road(w, [Vector2(0, -92), Vector2(70, -84), Vector2(140, -60), Vector2(200, -15)])
	_road(w, [Vector2(0, -92), Vector2(-70, -86), Vector2(-146, -62)])
	_road(w, [Vector2(0, 92), Vector2(70, 86), Vector2(146, 60)])
	# ---- flatten zones
	for bs in World.BASES: w.zones.append(_zone(bs, 56.0, 56.0, 36.0, 10.0, 0.0, true))
	w.zones.append(_zone(Vector2.ZERO, 46.0, 27.0, 8.0, World.DECK_Y))
	w.zones.append(_zone(Vector2.ZERO, 76.0, 13.0, 8.0, World.DECK_Y))
	for e in [Vector2(0, -67), Vector2(0, 67), Vector2(-150, -47), Vector2(-150, 7)]:
		w.zones.append(_zone(e, 5.0, 5.0, 18.0, World.DECK_Y, 0.0, true))
	for e in [Vector2(0, -30), Vector2(0, 30)]:
		w.zones.append(_zone(e, 6.0, 6.0, 8.0, World.DECK_Y, 0.0, true))
	w.zones.append(_zone(World.POINTS[0], 14.0, 14.0, 18.0, NAN, 0.0, true))
	w.zones.append(_zone(World.POINTS[2], 14.0, 14.0, 18.0, NAN, 0.0, true))
	# ---- fields: {c, hx, hz, yaw, kind}
	w.fields = [
		{c = Vector2(-290, 112), hx = 28.0, hz = 18.0, yaw = 0.15, kind = "field_wheat"},
		{c = Vector2(290, -112), hx = 28.0, hz = 18.0, yaw = 0.15, kind = "field_wheat"},
		{c = Vector2(-150, 140), hx = 20.0, hz = 15.0, yaw = -0.1, kind = "field_plowed"},
		{c = Vector2(150, -140), hx = 20.0, hz = 15.0, yaw = -0.1, kind = "field_plowed"},
		{c = Vector2(-302, 32), hx = 16.0, hz = 20.0, yaw = 0.0, kind = "field_sun"},
		{c = Vector2(302, -32), hx = 16.0, hz = 20.0, yaw = 0.0, kind = "field_lavender"},
		{c = Vector2(-80, 172), hx = 26.0, hz = 16.0, yaw = 0.3, kind = "field_green"},
		{c = Vector2(80, -172), hx = 26.0, hz = 16.0, yaw = 0.3, kind = "field_wheat"},
		{c = Vector2(-60, -180), hx = 18.0, hz = 12.0, yaw = -0.4, kind = "field_plowed"},
		{c = Vector2(60, 180), hx = 18.0, hz = 12.0, yaw = -0.4, kind = "field_green"}]
	# ---- town on the island
	w.paved = [{c = Vector2.ZERO, hx = 10.0, hz = 10.0, yaw = 0.0, kind = "plaza"},
		{c = Vector2.ZERO, hx = 80.0, hz = 4.6, yaw = 0.0, kind = "paved"},
		{c = Vector2.ZERO, hx = 4.6, hz = 33.0, yaw = 0.0, kind = "paved"}]
	_house(w, r, Vector2(16.5, 14.5), 0.0, 14, 12, 3, true, {shop = true, balconies = true})
	_house(w, r, Vector2(-16.5, 14.5), 0.0, 14, 12, 3, true, {shop = true, balconies = true, wall = Building.BRICK})
	_house(w, r, Vector2(16.5, -14.5), PI, 14, 12, 3, true, {shop = true, balconies = true})
	_house(w, r, Vector2(-16.5, -14.5), PI, 14, 12, 2, true, {shop = true, balconies = true})
	_house(w, r, Vector2(35.5, 13.0), 0.0, 12, 11, 2, true, {shop = true})
	_house(w, r, Vector2(35.5, -13.5), PI, 12, 11, 3, true, {balconies = true, wall = Building.BRICK})
	_house(w, r, Vector2(52.5, 11.0), 0.0, 10, 9, 2, false, {shutters = true})
	_house(w, r, Vector2(52.5, -11.0), PI, 10, 9, 2, false, {shutters = true, ruin = true})
	_house(w, r, Vector2(-38.0, -13.5), PI, 12, 10, 2, true, {shop = true})
	_house(w, r, Vector2(-56.5, -10.5), PI, 9, 8, 1, false, {})
	_house(w, r, Vector2(-64.0, 10.0), 0.0, 8, 7, 1, false, {shutters = true})
	var ch := Building.new()
	WorldBlueprint.church(ch, r)
	_add(w, ch, Vector2(-42.0, 14.5), -PI / 2.0)
	var fo := Building.new()
	WorldBlueprint.fountain(fo, r)
	_add(w, fo, Vector2(0.0, 0.0), 0.0, false, {sink = 0.15, yard = false})
	for cp in [[Vector2(27, -3.2), 0.0], [Vector2(-27, 3.2), PI], [Vector2(44, 3.2), PI], [Vector2(-3.2, 22), PI / 2.0], [Vector2(62, -3.4), 0.0]]:
		var car := Building.new()
		WorldBlueprint.car(car, r, false)
		_add(w, car, cp[0], cp[1], false, {sink = 0.0, yard = false})
	# ---- bridges (local +X along the span -> world +Z: yaw -PI/2)
	_bridge(w, r, Vector2(0, -47.0), 64, 14, false)
	_bridge(w, r, Vector2(0, 47.0), 64, 14, false)
	_bridge(w, r, Vector2(-150, -20.0), 84, 14, true)
	# crossings for routing: a/b ends with their sides
	w.crossings = [
		{a = Vector3(0, 0, -70), b = Vector3(0, 0, -27), sa = -1, sb = 0, bridge = w.specs[w.specs.size() - 3].b, ok = true},
		{a = Vector3(0, 0, 27), b = Vector3(0, 0, 70), sa = 0, sb = 1, bridge = w.specs[w.specs.size() - 2].b, ok = true},
		{a = Vector3(-150, 0, -50), b = Vector3(-150, 0, 10), sa = -1, sb = 1, bridge = w.specs[w.specs.size() - 1].b, ok = true},
		{a = Vector3(World.FORD_X, 0, -4), b = Vector3(World.FORD_X, 0, 42), sa = -1, sb = 1, bridge = null, ok = true}]
	# ---- villages
	_village(w, r, World.POINTS[0], 1)
	_village(w, r, World.POINTS[2], -1)
	# watermill on the Millbrook bank (local +X -> world -Z: yaw PI/2)
	var ml := Building.new()
	WorldBlueprint.mill(ml, r)
	var mx := -212.0
	_add(w, ml, Vector2(mx, World.river_z(mx) + World.river_w(mx) + 7.0), PI / 2.0, true, {foot = Vector2(5.0, 4.5), foot_off = Vector2(-1.5, 0.0)})
	# ---- farmsteads
	for f in [[Vector2(-92, 204), 1.0], [Vector2(92, -204), -1.0]]:
		var fc: Vector2 = f[0]
		var sg: float = f[1]
		_house(w, r, fc + Vector2(-9, 4) * sg, face(fc + Vector2(-9, 4) * sg, fc), 9, 8, 2, false, {shutters = true})
		var bn := Building.new()
		WorldBlueprint.barn(bn, r)
		_add(w, bn, fc + Vector2(12, 2) * sg, along(Vector2(0, 1)))
		var wl := Building.new()
		WorldBlueprint.well(wl, r)
		_add(w, wl, fc + Vector2(1, -8) * sg, 0.0, false, {sink = 0.2, yard = false})
		w.paved.append({c = fc, hx = 18.0, hz = 13.0, yaw = 0.0, kind = "yard"})
	# lone ruined houses and a barn out in the fields
	for p in [[Vector2(-180, -120), true], [Vector2(180, 120), true], [Vector2(-260, -60), false], [Vector2(260, 60), false]]:
		var pc: Vector2 = p[0]
		if p[1]:
			_house(w, r, pc, r.randf() * TAU, 9, 8, 2, false, {ruin = true})
		else:
			var bn2 := Building.new()
			WorldBlueprint.barn(bn2, r)
			_add(w, bn2, pc, r.randf() * TAU)
	# ---- bunkers overlooking the island bridges
	for bp in [[Vector2(26, -86), PI], [Vector2(-26, 86), 0.0], [Vector2(-120, -58), PI], [Vector2(120, 58), 0.0]]:
		var bk := Building.new()
		WorldBlueprint.bunker(bk, r)
		_add(w, bk, bp[0], bp[1], true, {sink = 0.5})
	# ---- sandbags: [pos, yaw (front faces -Z rotated)]
	var bags := [[Vector2(6, -26), 0.0], [Vector2(-6, 26), PI], [Vector2(9, -76), PI], [Vector2(-9, 76), 0.0],
		[Vector2(-139, -52), PI], [Vector2(-161, 12), 0.0], [Vector2(162, -10), PI], [Vector2(138, 48), 0.0],
		[Vector2(-10, -6), PI / 2.0], [Vector2(10, 6), -PI / 2.0],
		[World.POINTS[0] + Vector2(10, -10), face(World.POINTS[0], World.POINTS[1])], [World.POINTS[2] + Vector2(-10, 10), face(World.POINTS[2], World.POINTS[1])],
		[World.BASES[0] + Vector2(-14, 52), 0.0], [World.BASES[0] + Vector2(14, 52), 0.0], [World.BASES[1] + Vector2(-14, -52), PI], [World.BASES[1] + Vector2(14, -52), PI]]
	for bg in bags:
		var sb := Building.new()
		WorldBlueprint.sandbags(sb, r, 8 + r.randi_range(0, 4), 4, 2)
		_add(w, sb, bg[0], bg[1] + PI, false, {sink = 0.1, yard = false})
	# ---- field walls around villages and farms
	for wl2 in [[Vector2(-262, 18), Vector2(-262, 72)], [Vector2(-255, 82), Vector2(-205, 92)], [Vector2(262, -18), Vector2(262, -72)], [Vector2(255, -82), Vector2(205, -92)],
		[Vector2(-120, 186), Vector2(-60, 194)], [Vector2(120, -186), Vector2(60, -194)], [Vector2(-170, 158), Vector2(-130, 162)], [Vector2(170, -158), Vector2(130, -162)],
		[Vector2(-40, -60), Vector2(-18, -62)], [Vector2(40, 60), Vector2(18, 62)], [Vector2(-320, 84), Vector2(-262, 92)], [Vector2(320, -84), Vector2(262, -92)]]:
		_wall_line(w, r, wl2[0], wl2[1])
	_countryside(w)
	# wrecked cars on roads
	for cp2 in [[Vector2(60, -88), 0.4], [Vector2(-70, 87), -0.3], [Vector2(-142, -100), 1.5], [Vector2(143, 100), 1.6]]:
		var cr := Building.new()
		WorldBlueprint.car(cr, r, true)
		_add(w, cr, cp2[0] + Vector2(4.5, 0).rotated(cp2[1]), cp2[1], false, {sink = 0.05, yard = false})

## Hamlets, roadside houses, sheds and barns between the villages, so the whole map can be fought over.
static func _countryside(w: World) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 77120
	# small hamlets: a few houses round a yard, one with a barn
	for h in [Vector2(-68, -128), Vector2(172, -112), Vector2(-196, -196), Vector2(196, -262), Vector2(-250, -140), Vector2(76, -262),
			Vector2(-120, 28), Vector2(-312, -30), Vector2(60, -128)]:
		for m in [1.0, -1.0]:
			var p: Vector2 = h * m
			var n := 0
			var want := r.randi_range(3, 5)
			for t in 60:
				if n >= want: break
				var a := r.randf() * TAU
				var c := p + Vector2(cos(a), sin(a)) * r.randf_range(8.0, 30.0)
				var barn := n == 1 and r.randf() < 0.6
				if not _free(w, c, 9.5 if barn else 6.5, 3.5) or _on_field(w, c, 6.0): continue
				_country_house(w, r, c, face(c, p) + r.randf_range(-0.2, 0.2), barn)
				n += 1
			if n >= 2 and _free(w, p, 1.5, 1.0):
				var wl := Building.new()
				WorldBlueprint.well(wl, r)
				_add(w, wl, p, 0.0, false, {sink = 0.2, yard = false})
	# single houses along every road
	for road in w.roads.duplicate():
		var pl: PackedVector2Array = road
		var acc := 18.0
		for i in pl.size() - 1:
			var d := (pl[i + 1] - pl[i])
			var l := d.length()
			d = d.normalized()
			while acc < l:
				var side := 1.0 if r.randf() < 0.5 else -1.0
				var q := pl[i] + d * acc
				var c2 := q + Vector2(-d.y, d.x) * side * r.randf_range(12.0, 17.0)
				if r.randf() < 0.62 and _free(w, c2, 6.5, 3.0) and not _on_field(w, c2, 5.0):
					_country_house(w, r, c2, face(c2, q), false)
				acc += r.randf_range(30.0, 44.0)
			acc -= l

static func _on_field(w: World, c: Vector2, pad: float) -> bool:
	for f in w.fields:
		var l: Vector2 = (c - (f.c as Vector2)).rotated(f.yaw)
		if absf(l.x) < f.hx + pad and absf(l.y) < f.hz + pad: return true
	for o in ORCHARDS:
		if c.distance_to(o[0]) < 18.0 + pad: return true
	return false

static func _country_house(w: World, r: RandomNumberGenerator, c: Vector2, yaw: float, barn: bool) -> void:
	if barn:
		var bn := Building.new()
		WorldBlueprint.barn(bn, r)
		_add(w, bn, c, yaw + PI * 0.5)
		return
	var k := r.randf()
	if k < 0.25: _house(w, r, c, yaw, 6, 5, 1, false, {wall = Building.WOOD})
	elif k < 0.4: _house(w, r, c, yaw, r.randi_range(8, 10), 7, 2, false, {ruin = true})
	else: _house(w, r, c, yaw, r.randi_range(7, 10), r.randi_range(6, 8), r.randi_range(1, 2), false, {shutters = r.randf() < 0.6})

static func _bridge(w: World, r: RandomNumberGenerator, c: Vector2, length: int, width: int, steel: bool) -> void:
	var b := Building.new()
	var bottom := World.WATER_Y - 3.6
	var deck_top := int(ceil((World.DECK_Y - bottom) / S))
	var y0 := World.DECK_Y - deck_top * S
	var water_layer := int((World.WATER_Y - y0) / S)
	WorldBlueprint.bridge(b, r, length, width, deck_top, water_layer, steel)
	_add(w, b, c, -PI / 2.0, false, {y_abs = y0, yard = false})

static func _wall_line(w: World, r: RandomNumberGenerator, a: Vector2, e: Vector2) -> void:
	var dir := (e - a)
	var total := dir.length()
	dir = dir.normalized()
	var t := 0.0
	while t < total - 1.0:
		var seg := minf(r.randf_range(6.0, 11.0), total - t)
		if r.randf() < 0.18:
			t += seg * 0.6
			continue
		var cells := int(seg / S)
		var c := a + dir * (t + seg * 0.5)
		if road_dist(w, c) > seg * 0.5 + 3.0 and World.river_d(c.x, c.y) > World.river_w(c.x) + 4.0:
			var b := Building.new()
			WorldBlueprint.wall(b, r, cells, 3, r.randf() < 0.8)
			_add(w, b, c, along(dir), false, {sink = 0.55, yard = false, wall = true})
		t += seg

static func _village(w: World, r: RandomNumberGenerator, p: Vector2, sg: int) -> void:
	w.paved.append({c = p, hx = 12.0, hz = 12.0, yaw = 0.0, kind = "plaza"})
	var wl := Building.new()
	WorldBlueprint.well(wl, r)
	_add(w, wl, p + Vector2(3, 3) * sg, 0.0, false, {sink = 0.2, yard = false})
	var placed := 0
	var tries := 0
	var flats := 0
	while placed < 9 and tries < 160:
		tries += 1
		var a := r.randf() * TAU
		var rad := r.randf_range(19.0, 40.0)
		var c := p + Vector2(cos(a), sin(a)) * rad
		var wm := r.randi_range(8, 11)
		var dm := r.randi_range(7, 9)
		if not _free(w, c, maxf(wm, dm) * 0.6 + 2.0, 4.0): continue
		var flat := flats < 2 and r.randf() < 0.35
		if flat: flats += 1
		var floors := r.randi_range(1, 2) if not flat else 2
		_house(w, r, c, face(c, p) + r.randf_range(-0.25, 0.25), wm, dm, floors, flat, {})
		placed += 1
	var bc := p + Vector2(-38, 30) * sg
	for k in 12:
		if _free(w, bc, 9.0, 4.0): break
		bc += Vector2(r.randf_range(-12, 12), r.randf_range(-12, 12))
	var bn := Building.new()
	WorldBlueprint.barn(bn, r)
	_add(w, bn, bc, face(bc, p))
	for k in 2:
		var cc := p + Vector2(r.randf_range(-9, 9), r.randf_range(-9, 9))
		var car := Building.new()
		WorldBlueprint.car(car, r, r.randf() < 0.3)
		_add(w, car, cc, r.randf() * TAU, false, {sink = 0.0, yard = false})

# ---------------------------------------------------------------- footprints (after base terrain + roads)
static func footprints(w: World) -> Array:
	var out: Array = []
	for s in w.specs:
		if not s.flatten: continue
		var b: Building = s.b
		var hx: float = (b.nx - 2 * Building.M) * S * 0.5 + 1.2
		var hz: float = (b.nz - 2 * Building.M) * S * 0.5 + 1.2
		var foot: Vector2 = s.foot
		if foot != Vector2.ZERO:
			hx = foot.x; hz = foot.y
		var c: Vector2 = s.c + (s.foot_off as Vector2).rotated(-s.yaw)
		var z := _zone(c, hx, hz, 5.0, NAN, s.yaw)
		s.zone = z
		out.append(z)
	return out

# ---------------------------------------------------------------- paint (after colors)
static func paint(w: World) -> void:
	for f in w.fields: w.paint_rect(f.c, f.hx, f.hz, f.yaw, f.kind, 1.2)
	for bs in World.BASES:
		w.paint_rect(bs, 44.0, 44.0, 0.0, "base", 10.0)
	for t in 2:
		var hp := World.helipad(t)
		w.paint_rect(Vector2(hp.x, hp.z), 9.0, 9.0, 0.0, "concrete", 1.0)
		var b2: Vector2 = World.BASES[t]
		w.paint_rect(b2, 14.0, 14.0, 0.0, "concrete", 1.0)
	for p in w.paved: w.paint_rect(p.c, p.hx, p.hz, p.yaw, p.kind, 1.5 if p.kind != "yard" else 5.0)
	for oc in ORCHARDS: w.paint_rect(oc[0], 16.0, 11.0, oc[1], "orchard", 3.0)
	for s in w.specs:
		if not s.yard: continue
		var b: Building = s.b
		var hx: float = (b.nx - 2 * Building.M) * S * 0.5 + 1.5
		var hz: float = (b.nz - 2 * Building.M) * S * 0.5 + 1.5
		w.paint_rect(s.c, hx, hz, s.yaw, "yard", 2.5)

# ---------------------------------------------------------------- spawn
static func spawn(w: World) -> void:
	for s in w.specs:
		var b: Building = s.b
		var yaw: float = s.yaw
		var basis := Basis(Vector3.UP, yaw)
		var c: Vector2 = s.c
		var y := 0.0
		if s.has("y_abs"):
			y = s.y_abs
		elif s.zone != null:
			y = (s.zone as Dictionary).y - 0.4
		else:
			# no flatten: sit on the lowest ground under the footprint, sunk a bit
			var lo := 1e9
			var hx := b.nx * S * 0.5
			var hz := b.nz * S * 0.5
			for o in [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(-hx, hz), Vector2(hx, hz), Vector2.ZERO]:
				var q: Vector2 = c + (o as Vector2).rotated(-yaw)
				lo = minf(lo, World.height(q.x, q.y))
			y = lo - (s.sink as float)
		var center_local := Vector3(b.nx * S * 0.5, 0.0, b.nz * S * 0.5)
		b.transform = Transform3D(basis, Vector3(c.x, y, c.y) - basis * center_local)
		w.add_child(b)
		b.finalize()
		w.buildings.append(b)
		if b.is_bridge: w.bridges.append(b)
	for cr in w.crossings:
		cr.a = World.ground(cr.a.x, cr.a.z)
		cr.b = World.ground(cr.b.x, cr.b.z)
		if cr.bridge != null:
			cr.a.y = maxf(cr.a.y, World.DECK_Y)
			cr.b.y = maxf(cr.b.y, World.DECK_Y)
	_props(w)

static func _props(w: World) -> void:
	var p := w.props
	var r := RandomNumberGenerator.new()
	r.seed = 777
	# fences around fields (with gaps)
	for f in w.fields:
		var c: Vector2 = f.c
		var hx: float = f.hx + 1.5
		var hz: float = f.hz + 1.5
		var yaw: float = f.yaw
		var corners := [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]
		for i in 4:
			var a: Vector2 = c + (corners[i] as Vector2).rotated(-yaw)
			var e: Vector2 = c + (corners[(i + 1) % 4] as Vector2).rotated(-yaw)
			p.fence_line(a, e, r, Color(0.52, 0.44, 0.34) if r.randf() < 0.7 else Color(0.85, 0.84, 0.80))
		# hay bales on wheat
		if f.kind == "field_wheat" or f.kind == "field_green":
			for k in r.randi_range(4, 9):
				var q: Vector2 = c + Vector2(r.randf_range(-f.hx, f.hx), r.randf_range(-f.hz, f.hz)).rotated(-yaw)
				p.haybale(World.ground(q.x, q.y), r.randf() * TAU)
	# farm yard fences
	for s in w.specs:
		var b: Building = s.b
		if b.kind == "barn" and r.randf() < 0.8:
			var c2: Vector2 = s.c + Vector2(0, 14).rotated(-s.yaw)
			var yaw2: float = s.yaw
			var cs := [Vector2(-9, -5), Vector2(9, -5), Vector2(9, 5), Vector2(-9, 5)]
			for i in 3:
				var a2: Vector2 = c2 + (cs[i] as Vector2).rotated(-yaw2)
				var e2: Vector2 = c2 + (cs[i + 1] as Vector2).rotated(-yaw2)
				if road_dist(w, (a2 + e2) * 0.5) > 6.0: p.fence_line(a2, e2, r, Color(0.48, 0.40, 0.30))
			for k in 3:
				var q2: Vector2 = s.c + Vector2(r.randf_range(-6, 6), r.randf_range(9, 12)).rotated(-s.yaw)
				p.haybale(World.ground(q2.x, q2.y), r.randf() * TAU)
	# telephone poles along the main roads
	for ri in [0, 2, 4, 6, 7, 9, 10, 11]:
		var road: PackedVector2Array = w.roads[ri]
		var pts: Array = []
		var acc := 0.0
		for i in road.size() - 1:
			var a3 := road[i]; var b3 := road[i + 1]
			var len3 := a3.distance_to(b3)
			var dir3 := (b3 - a3) / maxf(len3, 0.01)
			var side := Vector2(-dir3.y, dir3.x) * 5.5
			var t3 := 30.0 - acc
			while t3 < len3:
				var q3 := a3 + dir3 * t3 + side
				if World.river_d(q3.x, q3.y) > World.river_w(q3.x) + 3.0: pts.append(World.ground(q3.x, q3.y))
				t3 += 30.0
			acc = fmod(acc + len3, 30.0)
		p.pole_line(pts)
	# street lamps in town
	for x in range(-72, 73, 14):
		if absi(x) < 10: continue
		p.lamp(World.ground(x, 5.0) - Vector3(0, 0.05, 0))
		p.lamp(World.ground(x + 7, -5.0) - Vector3(0, 0.05, 0))
	for z in [-24, 24]:
		p.lamp(World.ground(5.0, z)); p.lamp(World.ground(-5.0, z))
	# crates and barrels in town, villages, bases
	var spots := [Vector2(8, 8), Vector2(-8, -8), Vector2(28, 6), Vector2(-30, -5), Vector2(47, -5), World.POINTS[0] + Vector2(6, -4), World.POINTS[2] + Vector2(-6, 4),
		World.BASES[0] + Vector2(-40, 50), World.BASES[0] + Vector2(44, 46), World.BASES[1] + Vector2(40, -50), World.BASES[1] + Vector2(-44, -46)]
	for sp in spots:
		var cnt := r.randi_range(2, 5)
		for k in cnt:
			var q4: Vector2 = sp + Vector2(r.randf_range(-2.5, 2.5), r.randf_range(-2.5, 2.5))
			var gp := World.ground(q4.x, q4.y)
			if r.randf() < 0.55: p.crate(gp, r.randf() * TAU, r.randf_range(0.8, 1.2))
			else: p.barrel(gp, r.randf() < 0.35)
	# tank traps and barriers at bridge heads and the ford banks
	for tp in [Vector2(-14, -72), Vector2(14, -70), Vector2(-14, 72), Vector2(14, 70), Vector2(-162, -50), Vector2(-138, 12), Vector2(162, -8), Vector2(136, 46),
		Vector2(170, -6), Vector2(128, 50), Vector2(-20, -74), Vector2(20, 74)]:
		p.tank_trap(World.ground(tp.x, tp.y), r.randf() * TAU)
	for bp in [[Vector2(4.5, -72), 0.0], [Vector2(-4.5, 72), 0.0], [Vector2(-145, -50), 0.0], [Vector2(-155, 10), 0.0]]:
		var q5: Vector2 = bp[0]
		p.barrier(World.ground(q5.x, q5.y), bp[1])
	Yards.build(w)
	# rocks
	var placed := 0
	var tries := 0
	while placed < 150 and tries < 3000:
		tries += 1
		var x := r.randf_range(-375, 375); var z := r.randf_range(-375, 375)
		var g := _surf_at(w, x, z)
		if g == World.G_WATER or g == World.G_FIELD or g == World.G_PAVED or g == World.G_BASE or g == World.G_DIRT: continue
		if w.rd[_k(x, z)] < 6.0: continue
		var e := maxf(absf(x), absf(z))
		if e < 300.0 and g != World.G_ROCK and g != World.G_FOREST and r.randf() < 0.6: continue
		var sz := r.randf_range(0.8, 2.6) * (1.6 if e > 330.0 else 1.0)
		p.rock(World.ground(x, z), sz, r)
		placed += 1
		if r.randf() < 0.35:
			for k in r.randi_range(1, 3):
				p.rock(World.ground(x + r.randf_range(-3, 3), z + r.randf_range(-3, 3)), sz * r.randf_range(0.3, 0.6), r)

static func _k(x: float, z: float) -> int:
	return clampi(int(round(z + World.HALF)), 0, World.N) * (World.N + 1) + clampi(int(round(x + World.HALF)), 0, World.N)

static func _surf_at(w: World, x: float, z: float) -> int:
	return w.surf[_k(x, z)]

static func _near_building(w: World, x: float, z: float, d: float) -> bool:
	for s in w.specs:
		var b: Building = s.b
		var rr := maxf(b.nx, b.nz) * S * 0.55
		if (s.c as Vector2).distance_to(Vector2(x, z)) < rr + d: return true
	return false

# ---------------------------------------------------------------- vegetation
static func vegetation(w: World) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 99
	var step := 4.6
	var gz := -372.0
	while gz < 372.0:
		var gx := -372.0
		while gx < 372.0:
			var x := gx + r.randf_range(-2.2, 2.2)
			var z := gz + r.randf_range(-2.2, 2.2)
			gx += step
			var fo := w.n_forest.get_noise_2d(x, z)
			var dense := fo > 0.22
			var river_bank := absf(World.river_d(x, z) - World.river_w(x) - 4.0) < 2.5 and r.randf() < 0.18
			if not dense and not river_bank and r.randf() > 0.012: continue
			if dense and r.randf() > clampf((fo - 0.16) * 2.4, 0.0, 0.8): continue
			var g := _surf_at(w, x, z)
			if g == World.G_WATER or g == World.G_FIELD or g == World.G_PAVED or g == World.G_BASE or g == World.G_DIRT or g == World.G_SAND: continue
			if w.rd[_k(x, z)] < 6.5: continue
			if World.normal_at(x, z).y < 0.78: continue
			var ok := true
			for bs in World.BASES:
				if Vector2(x, z).distance_to(bs) < 75.0: ok = false
			for pt in World.POINTS:
				if Vector2(x, z).distance_to(pt) < 22.0: ok = false
			if not ok or _near_building(w, x, z, 4.0): continue
			var kind := -1
			if river_bank: kind = TreeProp.POPLAR if r.randf() < 0.5 else TreeProp.BIRCH
			var t := TreeProp.new()
			t.setup(World.ground(x, z) - Vector3(0, 0.15, 0), r, kind)
			w.add_child(t)
			w.trees.append(t)
			if dense and r.randf() < 0.5:
				TreeProp.add_bush(World.ground(x + r.randf_range(-2, 2), z + r.randf_range(-2, 2)), r, Color(0.25, 0.38, 0.15).lerp(Color(0.36, 0.46, 0.18), r.randf()))
		gz += step
	# orchards: fruit tree rows
	for oc in ORCHARDS:
		var c: Vector2 = oc[0]
		var yaw: float = oc[1]
		for iz in range(-2, 3):
			for ix in range(-3, 4):
				var q: Vector2 = c + Vector2(ix * 5.5, iz * 5.0).rotated(-yaw)
				if w.rd[_k(q.x, q.y)] < 5.0 or _near_building(w, q.x, q.y, 2.0): continue
				var t2 := TreeProp.new()
				t2.setup(World.ground(q.x, q.y) - Vector3(0, 0.1, 0), r, TreeProp.FRUIT)
				w.add_child(t2)
				w.trees.append(t2)
	# hedgerows along a few field edges and scattered bushes
	for f in w.fields:
		if r.randf() < 0.5: continue
		var c2: Vector2 = f.c
		var a: Vector2 = c2 + Vector2(-f.hx - 3.5, -f.hz).rotated(-f.yaw)
		var e: Vector2 = c2 + Vector2(-f.hx - 3.5, f.hz).rotated(-f.yaw)
		var n := int(a.distance_to(e) / 1.8)
		for i in n:
			var q2 := a.lerp(e, float(i) / n)
			if w.rd[_k(q2.x, q2.y)] < 5.0: continue
			TreeProp.add_bush(World.ground(q2.x, q2.y), r, Color(0.22, 0.36, 0.14))
	for i in 700:
		var x2 := r.randf_range(-370, 370); var z2 := r.randf_range(-370, 370)
		var g2 := _surf_at(w, x2, z2)
		if g2 != World.G_GRASS and g2 != World.G_FOREST: continue
		if w.rd[_k(x2, z2)] < 5.0 or _near_building(w, x2, z2, 2.0): continue
		TreeProp.add_bush(World.ground(x2, z2), r, Color(0.27, 0.40, 0.16).lerp(Color(0.42, 0.48, 0.20), r.randf()))
	w.props.grass(w)
	# flower beds in the villages and the town square
	for fl in [Vector2(-12, 11), Vector2(12, -11), World.POINTS[0] + Vector2(-8, 6), World.POINTS[2] + Vector2(8, -6)]:
		for k in 6:
			var q3: Vector2 = fl + Vector2(r.randf_range(-2, 2), r.randf_range(-1, 1))
			TreeProp.add_bush(World.ground(q3.x, q3.y) - Vector3(0, 0.25, 0), r, [Color(0.85, 0.2, 0.25), Color(0.95, 0.8, 0.2), Color(0.7, 0.4, 0.85), Color(0.95, 0.95, 0.9)][k % 4])
