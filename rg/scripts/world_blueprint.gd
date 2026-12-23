class_name WorldBlueprint
## OWNER: world agent. Block layouts for Building: houses, town blocks with shops/balconies, barn, church with
## tower, watermill, bunker, bridges (stone arch / steel truss), field walls, sandbags, cars.
## Lattice: Building.S = 0.5 m. A storey is 6 layers (slab + 2.5 m clear). Floor f slab at layer 6f.


const PLASTERS := [Color(0.88, 0.81, 0.66), Color(0.86, 0.66, 0.40), Color(0.86, 0.58, 0.48), Color(0.56, 0.68, 0.78),
	Color(0.62, 0.76, 0.62), Color(0.91, 0.89, 0.84), Color(0.88, 0.67, 0.66), Color(0.93, 0.83, 0.50), Color(0.78, 0.47, 0.34),
	Color(0.70, 0.74, 0.58), Color(0.80, 0.72, 0.86)]
const BRICKS := [Color(0.62, 0.30, 0.22), Color(0.55, 0.27, 0.20), Color(0.70, 0.40, 0.28), Color(0.50, 0.33, 0.28)]
const STONES := [Color(0.60, 0.58, 0.54), Color(0.67, 0.61, 0.50), Color(0.52, 0.52, 0.50)]
const WOODS := [Color(0.46, 0.31, 0.19), Color(0.39, 0.27, 0.18), Color(0.52, 0.45, 0.36), Color(0.58, 0.22, 0.16)]
const ROOFS := [Color(0.66, 0.26, 0.17), Color(0.50, 0.21, 0.16), Color(0.30, 0.32, 0.37), Color(0.34, 0.42, 0.32), Color(0.58, 0.33, 0.20)]
const SHUTTERS := [Color(0.24, 0.46, 0.30), Color(0.25, 0.38, 0.60), Color(0.64, 0.22, 0.18), Color(0.20, 0.52, 0.52), Color(0.85, 0.85, 0.80)]
const CARS := [Color(0.78, 0.16, 0.14), Color(0.16, 0.34, 0.70), Color(0.92, 0.76, 0.18), Color(0.90, 0.90, 0.88), Color(0.18, 0.55, 0.50), Color(0.30, 0.32, 0.30), Color(0.55, 0.62, 0.35)]
const AWNINGS := [Color(0.80, 0.18, 0.16), Color(0.18, 0.48, 0.30), Color(0.20, 0.36, 0.66), Color(0.90, 0.60, 0.14)]

static func _pick(r: RandomNumberGenerator, a: Array) -> Color: return a[r.randi() % a.size()]

static func _begin(b: Building, r: RandomNumberGenerator, x: int, y: int, z: int, kind: String) -> void:
	b.rng.seed = r.randi()
	b.kind = kind
	b.setup_grid(x, y, z)
	b.pal = {
		Building.PLASTER: _pick(r, PLASTERS), Building.BRICK: _pick(r, BRICKS), Building.STONE: _pick(r, STONES), Building.WOOD: _pick(r, WOODS),
		Building.ROOF: _pick(r, ROOFS), Building.CONCRETE: Color(0.62, 0.61, 0.58), Building.STAIR: Color(0.58, 0.55, 0.50), Building.FOUND: Color(0.45, 0.43, 0.40),
		Building.SANDBAG: Color(0.64, 0.56, 0.40), Building.METAL: Color(0.40, 0.42, 0.44), Building.TRIM: Color(0.92, 0.90, 0.85), Building.DARK: Color(0.10, 0.10, 0.11),
		Building.ROAD: Color(0.36, 0.35, 0.34), Building.PAINT: _pick(r, CARS), Building.CLOTH: _pick(r, AWNINGS)}

static func _ring(b: Building, x0: int, x1: int, z0: int, z1: int, j: int, m: int, c := Color(-1, 0, 0)) -> void:
	for i in range(x0, x1 + 1):
		b.put(i, j, z0, m, c); b.put(i, j, z1, m, c)
	for k in range(z0 + 1, z1):
		b.put(x0, j, k, m, c); b.put(x1, j, k, m, c)

## Wall cell of face f (0 front -z, 1 back +z, 2 left -x, 3 right +x) at position t along the face.
static func _face_cell(f: int, t: int, x0: int, x1: int, z0: int, z1: int) -> Vector2i:
	match f:
		0: return Vector2i(t, z0)
		1: return Vector2i(t, z1)
		2: return Vector2i(x0, t)
		_: return Vector2i(x1, t)

static func _face_out(f: int) -> Vector3i:
	match f:
		0: return Vector3i(0, 0, -1)
		1: return Vector3i(0, 0, 1)
		2: return Vector3i(-1, 0, 0)
		_: return Vector3i(1, 0, 0)

## Window 2 cells wide on face f starting at t, storey base layer `base`. Adds sill, lintel, shutters, garrison spot.
static func _window(b: Building, f: int, t: int, base: int, x0: int, x1: int, z0: int, z1: int, shutter: Color, tall := false) -> void:
	var o := _face_out(f)
	var jlo := base + (1 if tall else 3)
	var jhi := base + 4
	var ins := Vector3i(-o.x, 0, -o.z)
	for q in 2:
		var w := _face_cell(f, t + q, x0, x1, z0, z1)
		for j in range(jlo, jhi + 1): b.put(w.x, j, w.y, Building.EMPTY)
		b.put(w.x, base + 5, w.y, Building.TRIM)
		if not tall: b.put(w.x, base + 2, w.y, Building.TRIM)
	if shutter.r >= 0.0 and not tall:
		for s in [-1, 2]:
			var w2 := _face_cell(f, t + s, x0, x1, z0, z1)
			for j in range(jlo, jhi + 1): b.put(w2.x + o.x, j, w2.y + o.z, Building.WOOD, b.jit(shutter, 0.05))
	var w0 := _face_cell(f, t, x0, x1, z0, z1)
	var w1 := _face_cell(f, t + 1, x0, x1, z0, z1)
	var cx := (w0.x + w1.x + 1) * 0.5
	var cz := (w0.y + w1.y + 1) * 0.5
	var pos := Vector3(cx * Building.S, (base + 1) * Building.S, cz * Building.S) + Vector3(ins) * (Building.S * 0.5 + 0.6)
	var fc := b.idx(w0.x + ins.x, base, w0.y + ins.z)
	b.windows.append([pos, Vector3(o), fc, b.idx(w0.x, jlo, w0.y)])
	b.panes.append([Vector3(cx * Building.S, (jlo + jhi + 1) * 0.5 * Building.S, cz * Building.S), Vector3(o), Vector2(2, jhi + 1 - jlo) * Building.S,
		PackedInt32Array([b.idx(w0.x, base + 5, w0.y), b.idx(w1.x, base + 5, w1.y), b.idx(w0.x, jlo - 1, w0.y)])])

static func _door(b: Building, f: int, t: int, width: int, x0: int, x1: int, z0: int, z1: int, base := 0) -> void:
	var o := _face_out(f)
	for q in width:
		var w := _face_cell(f, t + q, x0, x1, z0, z1)
		for j in range(base + 1, base + 5): b.put(w.x, j, w.y, Building.EMPTY)
		b.put(w.x, base + 5, w.y, Building.TRIM)
	if base == 0:
		var w0 := _face_cell(f, t, x0, x1, z0, z1)
		var c := Vector3((w0.x + 0.5) * Building.S, Building.S, (w0.y + 0.5) * Building.S)
		var along := Vector3(0.0 if f >= 2 else 1.0, 0.0, 1.0 if f >= 2 else 0.0)
		var mid := c + along * (width * 0.5 - 0.5) * Building.S
		b.doors.append(mid + Vector3(o) * 1.2)
		b.door_in.append(mid - Vector3(o) * 1.1)

## Straight stair flight from storey `base` up 3 m. dir +1/-1 along x, xs = first step cell (bottom), lane k0..k1.
static func _flight(b: Building, base: int, xs: int, dir: int, k0: int, k1: int, hole := true) -> void:
	var cells := PackedInt32Array()
	for s in 5:
		var ia := xs + 2 * s * dir
		for q in 2:
			var i := ia + q * dir
			for j in range(base + 1, base + 2 + s):
				for k in range(k0, k1 + 1):
					b.put(i, j, k, Building.STAIR)
					cells.append(b.idx(i, j, k))
	if hole:
		for q in 10:
			for k in range(k0, k1 + 1): b.put(xs + q * dir, base + 6, k, Building.EMPTY)
	var zc := (k0 + k1 + 1) * 0.5 * Building.S
	var edge := xs if dir > 0 else xs + 1
	var a := Vector3(edge * Building.S - 0.6 * dir, (base + 1) * Building.S, zc)
	var top := Vector3((edge + 10 * dir) * Building.S, (base + 7) * Building.S, zc)
	b.add_ramp(a, top, (k1 - k0 + 1) * Building.S - 0.1, cells)

## Gable roof over the rectangle (outer walls x0..x1, z0..z1) starting at layer j0. ridge_x: ridge runs along x.
static func _gable(b: Building, x0: int, x1: int, z0: int, z1: int, j0: int, ridge_x: bool, wall: int, chimney := true) -> void:
	var a0 := z0 if ridge_x else x0
	var a1 := z1 if ridge_x else x1
	var l0 := (x0 if ridge_x else z0) - 1
	var l1 := (x1 if ridge_x else z1) + 1
	var base_c: Color = b.pal[Building.ROOF]
	var r_ := 0
	while true:
		var ka := a0 - 1 + r_
		var kb := a1 + 1 - r_
		if ka > kb: break
		var j := j0 + r_
		var rowc := base_c.darkened(0.08 if r_ % 2 == 0 else 0.0)
		for l in range(l0, l1 + 1):
			for k in [ka, ka + 1, kb - 1, kb]:
				if k < ka or k > kb: continue
				if ridge_x: b.put(l, j, k, Building.ROOF, b.jit(rowc, 0.05))
				else: b.put(k, j, l, Building.ROOF, b.jit(rowc, 0.05))
		for k in range(ka + 2, kb - 1):
			if ridge_x:
				b.put(l0 + 1, j, k, wall); b.put(l1 - 1, j, k, wall)
			else:
				b.put(k, j, l0 + 1, wall); b.put(k, j, l1 - 1, wall)
		if kb - ka <= 3: break
		r_ += 1
	# little attic vents in the gables
	var mid := (a0 + a1) / 2
	if ridge_x:
		b.put(l0 + 1, j0 + 2, mid, Building.EMPTY); b.put(l1 - 1, j0 + 2, mid, Building.EMPTY)
	else:
		b.put(mid, j0 + 2, l0 + 1, Building.EMPTY); b.put(mid, j0 + 2, l1 - 1, Building.EMPTY)
	if chimney:
		var ci := l0 + 3 + b.rng.randi_range(0, 2)
		var ck := (a0 + a1) / 2 + (2 if b.rng.randf() < 0.5 else -3)
		var hgt := (a1 - a0) / 2 + 3
		b.chimney = (Vector3(ci + 1, j0 + hgt, ck + 1) if ridge_x else Vector3(ck + 1, j0 + hgt, ci + 1)) * Building.S
		for j in range(j0, j0 + hgt):
			for dq in 2:
				for dk in 2:
					if ridge_x: b.put(ci + dq, j, ck + dk, Building.BRICK)
					else: b.put(ck + dk, j, ci + dq, Building.BRICK)

## Generic house / town block. o keys: wall (material), shutters (bool), shop (bool), balconies (bool), ruin (bool)
static func house(b: Building, w_m: int, d_m: int, floors: int, r: RandomNumberGenerator, flat: bool, o := {}) -> void:
	floors = clampi(floors, 1, 4)
	var W := maxi(w_m * 2, 12)
	var D := maxi(d_m * 2, 10)
	var flights := floors if flat else floors - 1
	if flights >= 1: W = maxi(W, 16)
	if flights >= 2: W = maxi(W, 18)
	var top := 6 * floors
	var R := D / 2 + 2
	var ny := top + 1 + (R + 2 if not flat else 8)
	var M := Building.M
	_begin(b, r, W + 2 * M, ny, D + 2 * M, "townhouse" if o.get("shop", false) else "house")
	var wall: int = o.get("wall", Building.PLASTER if r.randf() < 0.62 else (Building.BRICK if r.randf() < 0.65 else Building.STONE))
	var x0 := M; var x1 := M + W - 1; var z0 := M; var z1 := M + D - 1
	b.floors = floors if flat else floors
	b.inner = AABB(Vector3((x0 + 1) * Building.S, 0.0, (z0 + 1) * Building.S), Vector3((W - 2) * Building.S, (6 * floors + 2) * Building.S, (D - 2) * Building.S))
	var trim: Color = b.pal[Building.TRIM] if wall != Building.PLASTER else (b.pal[Building.PLASTER] as Color).darkened(0.25)
	if r.randf() < 0.4: trim = Color(0.92, 0.90, 0.85)
	b.pal[Building.TRIM] = trim
	var floor_c := _pick(r, WOODS).lightened(0.15)
	# slabs
	for f in floors + 1:
		var j := 6 * f
		if f == 0: b.fill(x0, 0, z0, x1, 0, z1, Building.FOUND)
		elif f == floors and flat: b.fill(x0, j, z0, x1, j, z1, Building.CONCRETE, Color(-1, 0, 0))
		else: b.fill(x0, j, z0, x1, j, z1, Building.WOOD, Color(-1, 0, 0))
		if f > 0 and not (f == floors and flat):
			for jj in [j]:
				for k in range(z0 + 1, z1):
					for i in range(x0 + 1, x1):
						b.put(i, jj, k, Building.WOOD, b.jit(floor_c.darkened(0.12 if (i / 2) % 2 == 0 else 0.0), 0.04))
		if f == floors and flat:
			for k in range(z0 + 1, z1):
				for i in range(x0 + 1, x1):
					b.put(i, j, k, Building.CONCRETE, b.jit(Color(0.40, 0.38, 0.37), 0.05))
	# walls
	for j in range(1, top):
		if j % 6 == 0: continue
		_ring(b, x0, x1, z0, z1, j, wall)
	_ring(b, x0, x1, z0, z1, 1, Building.STONE)
	for f in range(1, floors + 1): _ring(b, x0, x1, z0, z1, 6 * f, Building.TRIM)
	# stairs: lanes along the back wall, switchback
	var xs := x0 + 3
	var laneA := Vector2i(z1 - 3, z1 - 1)
	var laneB := Vector2i(z1 - 6, z1 - 4)
	for f in flights:
		if f % 2 == 0: _flight(b, 6 * f, xs, 1, laneA.x, laneA.y)
		else: _flight(b, 6 * f, xs + 11, -1, laneB.x, laneB.y)
	var shop: bool = o.get("shop", false)
	var dx := clampi(x0 + W / 2 - 1 + r.randi_range(-3, 3), x0 + 2, x1 - 4)
	if shop: dx = x0 + W / 2 - 1
	# interior partition between front rooms and the stair hall
	var kp := z0 + (D - 7) / 2
	if D >= 14 and kp + 1 < laneB.x - (1 if flights >= 2 else -2):
		for f in floors:
			var base := 6 * f
			b.fill(x0 + 1, base + 1, kp, x1 - 1, base + 5, kp, Building.PLASTER, Color(-1, 0, 0))
			for i in range(x0 + 1, x1):
				for j in range(base + 1, base + 6): b.put(i, j, kp, Building.PLASTER, b.jit(Color(0.86, 0.84, 0.78), 0.04))
			var gx := r.randi_range(x0 + 2, x1 - 4)
			b.carve(gx, base + 1, kp, gx + 2, base + 4, kp)
			b.partitions.append({floor = f, axis = "z", c = (kp + 0.5) * Building.S, lo = (x0 + 1) * Building.S, hi = x1 * Building.S, gap = Vector3((gx + 1.5) * Building.S, (base + 1) * Building.S, (kp + 0.5) * Building.S)})
			if W >= 22:
				var xp := dx + 6 if dx + 6 < x1 - 3 else dx - 4
				for k in range(z0 + 1, kp):
					for j in range(base + 1, base + 6): b.put(xp, j, k, Building.PLASTER, b.jit(Color(0.84, 0.82, 0.76), 0.04))
				var gz := r.randi_range(z0 + 2, maxi(z0 + 2, kp - 4))
				b.carve(xp, base + 1, gz, xp, base + 4, gz + 2)
				b.partitions.append({floor = f, axis = "x", c = (xp + 0.5) * Building.S, lo = (z0 + 1) * Building.S, hi = kp * Building.S, gap = Vector3((xp + 0.5) * Building.S, (base + 1) * Building.S, (gz + 1.5) * Building.S)})
	# doors
	_door(b, 0, dx, 3, x0, x1, z0, z1)
	if W >= 18 and xs + 14 < x1 - 3:
		_door(b, 1, x1 - 4, 2, x0, x1, z0, z1)
	elif r.randf() < 0.5:
		_door(b, 3, z0 + 2, 2, x0, x1, z0, z1)
	# shop front: wide openings + striped awning
	if shop:
		var aw: Color = b.pal[Building.CLOTH]
		for sx in [x0 + 2, x1 - 5]:
			if absi(sx - dx) < 5: continue
			b.carve(sx, 1, z0, sx + 3, 4, z0)
		for i in range(x0, x1 + 1):
			var cc := aw if (i / 2) % 2 == 0 else Color(0.93, 0.92, 0.88)
			b.put(i, 5, z0 - 1, Building.CLOTH, b.jit(cc, 0.03))
			b.put(i, 5, z0 - 2, Building.CLOTH, b.jit(cc.darkened(0.1), 0.03))
	# windows
	var shut: Color = _pick(r, SHUTTERS) if o.get("shutters", r.randf() < 0.55) else Color(-1, 0, 0)
	var balcony: bool = o.get("balconies", false)
	var stair_lo := xs - 1
	var stair_hi := xs + 13
	for f in floors:
		var base := 6 * f
		for face in 4:
			var lo := (x0 + 2) if face < 2 else (z0 + 2)
			var hi := (x1 - 3) if face < 2 else (z1 - 3)
			var t := lo + 1
			while t <= hi - 1:
				var skip := false
				if f == 0 and face == 0 and (t + 1 >= dx - 1 and t <= dx + 3): skip = true
				if f == 0 and face == 0 and shop: skip = true
				if face == 1 and flights > 0 and t + 1 >= stair_lo and t <= stair_hi: skip = true
				if face == 1 and f == 0 and t >= x1 - 6: skip = true
				if face == 3 and f == 0 and t <= z0 + 4: skip = true
				if not skip:
					var tall := balcony and f > 0 and face == 0 and r.randf() < 0.6
					_window(b, face, t, base, x0, x1, z0, z1, shut, tall)
					if tall:
						# balcony slab + railing in front of the tall window
						for i in range(t - 1, t + 3):
							b.put(i, base, z0 - 1, Building.CONCRETE); b.put(i, base, z0 - 2, Building.CONCRETE)
							b.put(i, base + 1, z0 - 2, Building.METAL, Color(0.18, 0.18, 0.2))
						b.put(t - 1, base + 1, z0 - 1, Building.METAL, Color(0.18, 0.18, 0.2))
						b.put(t + 2, base + 1, z0 - 1, Building.METAL, Color(0.18, 0.18, 0.2))
				t += 5 if face < 2 else 4
	# roof
	if flat:
		for i in range(x0 - 1, x1 + 2):
			b.put(i, top, z0 - 1, Building.TRIM); b.put(i, top, z1 + 1, Building.TRIM)
		for k in range(z0, z1 + 1):
			b.put(x0 - 1, top, k, Building.TRIM); b.put(x1 + 1, top, k, Building.TRIM)
		_ring(b, x0, x1, z0, z1, top + 1, wall)
		# stair house over the roof hatch
		var last := flights - 1
		var lane := laneA if last % 2 == 0 else laneB
		var hx0 := xs - 1
		var hx1 := xs + 12
		for j in range(top + 1, top + 6):
			_ring(b, hx0, hx1, lane.x - 1, mini(lane.y + 1, z1), j, wall)
		b.fill(hx0, top + 6, lane.x - 1, hx1, top + 6, mini(lane.y + 1, z1), Building.CONCRETE, Color(0.42, 0.40, 0.38))
		var ddx := (xs + 10) if last % 2 == 0 else xs
		b.carve(ddx, top + 1, lane.x - 1, ddx + 1, top + 4, lane.x - 1)
		b.roof_door = Vector3((ddx + 1) * Building.S, (top + 1) * Building.S, (lane.x - 2) * Building.S - 0.4)
		# landing spot and roof garrison spots
		var xc := (x0 + x1 + 1) / 2
		var zc := (z0 + 1 + lane.x - 2) / 2
		b.roofs.append([Vector3(xc * Building.S, (top + 1) * Building.S, zc * Building.S), b.idx(xc, top, zc)])
		var rspots := [[Vector3(xc * Building.S, (top + 1) * Building.S, (z0 + 1) * Building.S + 0.6), Vector3(0, 0, -1), b.idx(xc, top, z0 + 1)],
			[Vector3((x0 + 1) * Building.S + 0.6, (top + 1) * Building.S, zc * Building.S), Vector3(-1, 0, 0), b.idx(x0 + 1, top, zc)],
			[Vector3(x1 * Building.S - 0.6, (top + 1) * Building.S, zc * Building.S), Vector3(1, 0, 0), b.idx(x1 - 1, top, zc)]]
		for s in rspots: b.windows.append([s[0], s[1], s[2], s[2]])
	else:
		_gable(b, x0, x1, z0, z1, top + 1, W >= D, wall, r.randf() < 0.8)
	if o.get("ruin", false): _ruin(b, r)

## Punch random holes into the upper parts (pre-damaged ruins).
static func _ruin(b: Building, r: RandomNumberGenerator) -> void:
	for n in r.randi_range(3, 6):
		var c := Vector3(r.randf_range(0, b.nx), r.randf_range(b.ny * 0.35, b.ny), r.randf_range(0, b.nz)) * Building.S
		var rad := r.randf_range(1.2, 2.6)
		for j in b.ny:
			for k in b.nz:
				for i in b.nx:
					if Vector3((i + 0.5) * Building.S, (j + 0.5) * Building.S, (k + 0.5) * Building.S).distance_to(c) < rad: b.put(i, j, k, Building.EMPTY)

static func barn(b: Building, r: RandomNumberGenerator) -> void:
	var W := 2 * r.randi_range(11, 13)
	var D := 2 * r.randi_range(7, 8)
	var M := Building.M
	var top := 9
	_begin(b, r, W + 2 * M, top + D / 2 + 5, D + 2 * M, "barn")
	b.pal[Building.WOOD] = [Color(0.60, 0.20, 0.15), Color(0.48, 0.34, 0.22), Color(0.36, 0.40, 0.30)][r.randi() % 3]
	b.pal[Building.ROOF] = [Color(0.34, 0.36, 0.38), Color(0.55, 0.24, 0.17), Color(0.42, 0.40, 0.32)][r.randi() % 3]
	var x0 := M; var x1 := M + W - 1; var z0 := M; var z1 := M + D - 1
	b.fill(x0, 0, z0, x1, 0, z1, Building.FOUND)
	var wc: Color = b.pal[Building.WOOD]
	for j in range(1, top + 1):
		for i in range(x0, x1 + 1):
			var cc := wc.darkened(0.12 if i % 2 == 0 else 0.0)
			b.put(i, j, z0, Building.WOOD, b.jit(cc, 0.04)); b.put(i, j, z1, Building.WOOD, b.jit(cc, 0.04))
		for k in range(z0 + 1, z1):
			var cc2 := wc.darkened(0.12 if k % 2 == 0 else 0.0)
			b.put(x0, j, k, Building.WOOD, b.jit(cc2, 0.04)); b.put(x1, j, k, Building.WOOD, b.jit(cc2, 0.04))
	_ring(b, x0, x1, z0, z1, 1, Building.STONE)
	# corner posts and white trim
	for j in range(1, top + 1):
		for p in [Vector2i(x0, z0), Vector2i(x1, z0), Vector2i(x0, z1), Vector2i(x1, z1)]:
			b.put(p.x, j, p.y, Building.WOOD, Color(0.88, 0.86, 0.80))
	# big doors on both ends, hayloft hatch
	var dm := (z0 + z1) / 2 - 2
	b.carve(x0, 1, dm, x0, 5, dm + 4)
	b.carve(x1, 1, dm, x1, 7, dm + 4)
	b.doors.append(Vector3((x0 - 2) * Building.S, Building.S, (dm + 2.5) * Building.S))
	b.doors.append(Vector3((x1 + 3) * Building.S, Building.S, (dm + 2.5) * Building.S))
	b.door_in.append(Vector3((x0 + 3) * Building.S, Building.S, (dm + 2.5) * Building.S))
	b.door_in.append(Vector3((x1 - 2) * Building.S, Building.S, (dm + 2.5) * Building.S))
	b.floors = 1
	b.inner = AABB(Vector3((x0 + 1) * Building.S, 0.0, (z0 + 1) * Building.S), Vector3((W - 2) * Building.S, (top + 3) * Building.S, (D - 2) * Building.S))
	# man-sized side doors, so nobody has to walk round to the ends
	_door(b, 0, x0 + 3, 3, x0, x1, z0, z1)
	_door(b, 1, x1 - 6, 3, x0, x1, z0, z1)
	# hayloft with real stairs along the back wall
	var L := W - 15
	b.fill(x0 + 1, 6, z0 + 1, x0 + L, 6, z1 - 1, Building.WOOD)
	_flight(b, 0, x0 + L + 10, -1, z1 - 2, z1 - 1, false)
	for k in range(z0 + 1, z1 - 3): b.put(x0 + L, 7, k, Building.WOOD, wc.darkened(0.3))
	# firing slots downstairs, on the side without the stairs
	for i in range(x0 + 8, x1 - 2, 5):
		b.carve(i, 4, z0, i + 1, 5, z0)
		b.windows.append([Vector3((i + 1) * Building.S, Building.S, (z0 + 2) * Building.S), Vector3(0, 0, -1), b.idx(i, 0, z0 + 2), b.idx(i, 4, z0)])
	# stalls and feed crates: cover inside
	for i in range(x0 + 8, x1 - 4, 5):
		b.fill(i, 1, z0 + 1, i, 2, z0 + 3, Building.WOOD, wc.darkened(0.35))
	b.fill(x1 - 3, 1, z0 + 1, x1 - 2, 2, z0 + 2, Building.WOOD, Color(0.56, 0.44, 0.28))
	_gable(b, x0, x1, z0, z1, top + 1, true, Building.WOOD, false)
	# loft hatch over the back doors
	b.carve(x0, 9, dm + 1, x0, 11, dm + 3)
	for q in [dm + 1, dm + 3]:
		b.windows.append([Vector3((x0 + 2) * Building.S, 7 * Building.S, (q + 0.5) * Building.S), Vector3(-1, 0, 0), b.idx(x0 + 2, 6, q), b.idx(x0, 9, q)])
	b.support_k = 12

static func church(b: Building, r: RandomNumberGenerator) -> void:
	var W := 22
	var D := 38
	var T := 10                 # tower size in cells
	var M := Building.M
	var nave_top := 14
	var tower_top := 44
	_begin(b, r, W + 2 * M, tower_top + 15, D + T + 2 * M, "church")
	b.pal[Building.STONE] = Color(0.72, 0.66, 0.56)
	b.pal[Building.ROOF] = Color(0.30, 0.33, 0.38)
	var x0 := M; var x1 := M + W - 1
	var tz0 := M; var tz1 := M + T - 1
	var z0 := tz1 + 1; var z1 := z0 + D - 1
	b.inner = AABB(Vector3((x0 + 1) * Building.S, 0.0, (z0 + 1) * Building.S), Vector3((W - 2) * Building.S, 7.0, (D - 2) * Building.S))
	b.fill(x0, 0, z0, x1, 0, z1, Building.FOUND)
	for k in range(z0 + 1, z1):
		for i in range(x0 + 1, x1):
			b.put(i, 0, k, Building.STONE, b.jit(Color(0.55, 0.30, 0.24) if (i + k) % 2 == 0 else Color(0.82, 0.78, 0.70), 0.04))
	for j in range(1, nave_top + 1): _ring(b, x0, x1, z0, z1, j, Building.STONE)
	# buttresses
	for k in range(z0 + 3, z1 - 1, 6):
		for j in range(1, nave_top - 2):
			b.put(x0 - 1, j, k, Building.STONE); b.put(x1 + 1, j, k, Building.STONE)
	# tall arched windows
	for k in range(z0 + 4, z1 - 3, 6):
		for side in [x0, x1]:
			b.carve(side, 4, k, side, 10, k + 1)
			b.put(side, 11, k, Building.STONE, Color(0.86, 0.82, 0.74)); b.put(side, 11, k + 1, Building.STONE, Color(0.86, 0.82, 0.74))
			var o := 1 if side == x1 else -1
			b.windows.append([Vector3((side - o + 0.5) * Building.S + (-o) * 0.4, Building.S, (k + 1) * Building.S), Vector3(o, 0, 0), b.idx(side - o, 0, k), b.idx(side, 4, k)])
	# rose window in the back
	var mx := (x0 + x1) / 2
	for dz in range(-2, 3):
		for dy in range(-2, 3):
			if dz * dz + dy * dy <= 5: b.put(mx + dz, 10 + dy, z1, Building.EMPTY)
	# side door
	_door(b, 3, z1 - 8, 3, x0, x1, z0, z1)
	# tower in front
	for j in range(0, tower_top + 1):
		_ring(b, x0 + (W - T) / 2, x0 + (W - T) / 2 + T - 1, tz0, tz1, j, Building.STONE)
	var tx0 := x0 + (W - T) / 2
	var tx1 := tx0 + T - 1
	b.fill(tx0, 0, tz0, tx1, 0, tz1, Building.FOUND)
	for fl in [12, 24, 36]: b.fill(tx0, fl, tz0, tx1, fl, tz1, Building.WOOD)
	# main door through the tower into the nave
	var dmx := (tx0 + tx1) / 2 - 1
	b.carve(dmx, 1, tz0, dmx + 2, 6, tz0)
	b.carve(dmx, 1, tz1, dmx + 2, 6, z0)
	b.doors.append(Vector3((dmx + 1.5) * Building.S, Building.S, (tz0 - 2) * Building.S))
	b.door_in.append(Vector3((dmx + 1.5) * Building.S, Building.S, (z0 + 2) * Building.S))
	# belfry openings
	for face in 4:
		for j in range(38, 43):
			match face:
				0: b.carve(tx0 + 3, j, tz0, tx0 + 6, j, tz0)
				1: b.carve(tx0 + 3, j, tz1, tx0 + 6, j, tz1)
				2: b.carve(tx0, j, tz0 + 3, tx0, j, tz0 + 6)
				_: b.carve(tx1, j, tz0 + 3, tx1, j, tz0 + 6)
	# clock faces
	for i in range(tx0 + 3, tx0 + 7):
		for j in range(28, 32):
			b.put(i, j, tz0 - 1, Building.PAINT, Color(0.92, 0.90, 0.82) if (i + j) % 3 != 0 else Color(0.12, 0.12, 0.12))
	# pyramid spire
	for s in range(0, T + 2):
		var j := tower_top + 1 + s
		var a := s / 2
		if tx0 + a >= tx1 - a:
			b.put((tx0 + tx1) / 2, j, (tz0 + tz1) / 2, Building.METAL, Color(0.75, 0.62, 0.25))
			b.put((tx0 + tx1) / 2, j + 1, (tz0 + tz1) / 2, Building.METAL, Color(0.75, 0.62, 0.25))
			break
		_ring(b, tx0 + a, tx1 - a, tz0 + a, tz1 - a, j, Building.ROOF)
	# nave roof along z
	_gable(b, x0, x1, z0, z1, nave_top + 1, false, Building.STONE, false)
	b.support_k = 12

static func mill(b: Building, r: RandomNumberGenerator) -> void:
	# stone house with a wooden water wheel on its +x side (the river side)
	var W := 16
	var D := 14
	var M := Building.M
	var extra := 6
	_begin(b, r, W + 2 * M + extra, 26, D + 2 * M, "mill")
	b.pal[Building.STONE] = Color(0.62, 0.58, 0.50)
	var x0 := M; var x1 := M + W - 1; var z0 := M; var z1 := M + D - 1
	b.fill(x0, 0, z0, x1, 0, z1, Building.FOUND)
	b.fill(x0, 6, z0, x1, 6, z1, Building.WOOD)
	for j in range(1, 12):
		if j == 6: continue
		_ring(b, x0, x1, z0, z1, j, Building.STONE)
	_ring(b, x0, x1, z0, z1, 12, Building.TRIM)
	b.fill(x0, 12, z0, x1, 12, z1, Building.WOOD)
	_door(b, 0, x0 + 3, 3, x0, x1, z0, z1)
	b.floors = 1
	b.inner = AABB(Vector3((x0 + 1) * Building.S, 0.0, (z0 + 1) * Building.S), Vector3((W - 2) * Building.S, 6.0, (D - 2) * Building.S))
	_flight(b, 0, x0 + 2, 1, z1 - 2, z1 - 1)
	for f in 2:
		_window(b, 0, x0 + 9, 6 * f, x0, x1, z0, z1, Color(0.35, 0.25, 0.18))
		_window(b, 2, z0 + 5, 6 * f, x0, x1, z0, z1, Color(0.35, 0.25, 0.18))
	_gable(b, x0, x1, z0, z1, 13, true, Building.STONE, true)
	# wheel: vertical disc in the z-y plane, axle through the wall
	var cx := x1 + 3
	var cj := 6
	var cz := (z0 + z1) / 2
	var wood := Color(0.40, 0.28, 0.18)
	for i in range(x1 + 1, cx + 2):
		b.put(i, cj, cz, Building.WOOD, Color(0.25, 0.22, 0.2))
	for dj in range(-6, 7):
		for dk in range(-6, 7):
			var d := sqrt(float(dj * dj + dk * dk))
			var spoke := (dj == 0 or dk == 0 or absi(dj) == absi(dk)) and d < 5.5
			if (d >= 4.6 and d < 6.0) or spoke:
				for i in range(cx, cx + 2):
					b.put(i, cj + dj, cz + dk, Building.WOOD, b.jit(wood.darkened(0.15 if (dj + dk) % 2 == 0 else 0.0), 0.04))
	b.support_k = 10

static func bunker(b: Building, r: RandomNumberGenerator) -> void:
	var W := 12
	var D := 10
	var M := Building.M
	_begin(b, r, W + 2 * M, 7, D + 2 * M, "bunker")
	b.pal[Building.CONCRETE] = Color(0.55, 0.55, 0.50)
	var x0 := M; var x1 := M + W - 1; var z0 := M; var z1 := M + D - 1
	b.fill(x0, 0, z0, x1, 0, z1, Building.FOUND)
	for j in range(1, 5): _ring(b, x0, x1, z0, z1, j, Building.CONCRETE)
	for j in range(1, 5):
		for q in 2: _ring(b, x0 + q, x1 - q, z0 + q, z1 - q, j, Building.CONCRETE)
	b.fill(x0, 5, z0, x1, 5, z1, Building.CONCRETE)
	b.fill(x0 + 1, 6, z0 + 1, x1 - 1, 6, z1 - 1, Building.SANDBAG)
	# firing slits front and sides, door at the back
	for face in [0, 2, 3]:
		var lo := (x0 + 3) if face < 2 else (z0 + 3)
		var hi := (x1 - 3) if face < 2 else (z1 - 3)
		for t in range(lo, hi + 1):
			for q in 2:
				match face:
					0: b.put(t, 3, z0 + q, Building.EMPTY)
					2: b.put(x0 + q, 3, t, Building.EMPTY)
					_: b.put(x1 - q, 3, t, Building.EMPTY)
		var mid := (lo + hi) / 2
		var o := _face_out(face)
		var w0 := _face_cell(face, mid, x0, x1, z0, z1)
		var ins := Vector3(-o.x, 0, -o.z)
		b.windows.append([Vector3((w0.x + 0.5) * Building.S, Building.S, (w0.y + 0.5) * Building.S) + ins * 1.4, Vector3(o), b.idx(w0.x + int(ins.x) * 2, 0, w0.y + int(ins.z) * 2), b.idx(w0.x, 3, w0.y)])
	b.carve(x0 + 5, 1, z1 - 1, x0 + 7, 4, z1)
	b.doors.append(Vector3((x0 + 6.5) * Building.S, Building.S, (z1 + 3) * Building.S))
	b.door_in.append(Vector3((x0 + 6.5) * Building.S, Building.S, (z1 - 3) * Building.S))
	b.inner = AABB(Vector3((x0 + 2) * Building.S, 0.0, (z0 + 2) * Building.S), Vector3((W - 4) * Building.S, 2.5, (D - 4) * Building.S))
	b.support_k = 16

## Bridge along local x. length/width in cells, deck_top = layer count from bottom to deck top, steel = truss style.
static func bridge(b: Building, r: RandomNumberGenerator, length: int, width: int, deck_top: int, water_layer: int, steel: bool) -> void:
	var L := length
	var nz := width + 2
	var top := deck_top - 1           # top deck layer index (its top surface = deck_top * S)
	var ny := deck_top + (9 if steel else 3)
	_begin(b, r, L, ny, nz, "bridge")
	b.is_bridge = true
	b.support_k = 7
	var stonec := Color(0.66, 0.62, 0.55) if not steel else Color(0.62, 0.62, 0.60)
	b.pal[Building.STONE] = stonec
	b.pal[Building.METAL] = [Color(0.62, 0.20, 0.15), Color(0.22, 0.42, 0.32), Color(0.24, 0.32, 0.48)][r.randi() % 3]
	var k0 := 1
	var k1 := nz - 2
	# deck (2 layers) with road surface
	b.fill(0, top - 1, k0, L - 1, top, k1, Building.STONE if not steel else Building.CONCRETE)
	for i in L:
		for k in range(k0 + 1, k1):
			var rc := Color(0.40, 0.39, 0.37) if not steel else Color(0.24, 0.24, 0.25)
			if steel and k == (k0 + k1) / 2 and (i / 3) % 2 == 0: rc = Color(0.85, 0.80, 0.50)
			b.put(i, top, k, Building.ROAD, b.jit(rc, 0.05))
	# abutments
	for i in range(0, 4):
		b.fill(i, 0, k0, i, top, k1, Building.STONE)
		b.fill(L - 1 - i, 0, k0, L - 1 - i, top, k1, Building.STONE)
	# piers
	var piers := [L / 3, (2 * L) / 3]
	for p in piers:
		if steel:
			for side in [k0 + 1, k1 - 1]:
				b.fill(p - 1, 0, side - 1, p + 1, top - 2, side + 1, Building.CONCRETE)
			b.fill(p - 1, top - 3, k0, p + 1, top - 2, k1, Building.CONCRETE)
		else:
			b.fill(p - 2, 0, k0, p + 2, top - 2, k1, Building.STONE)
			# cutwaters
			for j in range(0, water_layer + 2):
				b.put(p, j, 0, Building.STONE); b.put(p, j, nz - 1, Building.STONE)
				b.put(p - 1, j, 0, Building.STONE); b.put(p + 1, j, 0, Building.STONE)
				b.put(p - 1, j, nz - 1, Building.STONE); b.put(p + 1, j, nz - 1, Building.STONE)
	if not steel:
		# arches + spandrel walls between supports
		var sup := [3, piers[0] - 2, piers[0] + 2, piers[1] - 2, piers[1] + 2, L - 4]
		for s in range(0, sup.size(), 2):
			var a: int = sup[s]
			var e: int = sup[s + 1]
			var mid := (a + e) * 0.5
			var hs := maxf((e - a) * 0.5, 1.0)
			var spring := maxi(water_layer + 1, top - 2 - int(hs * 0.8))
			for i in range(a + 1, e):
				var u := (i - mid) / hs
				var yu := int(round(spring + (top - 2 - spring) * (1.0 - u * u)))
				yu = clampi(yu, spring, top - 2)
				for j in range(yu, top - 1):
					b.put(i, j, k0, Building.STONE); b.put(i, j, k1, Building.STONE)
				for k in range(k0, k1 + 1): b.put(i, yu, k, Building.STONE, b.jit(stonec.darkened(0.1), 0.05))
		# parapets with caps
		for i in L:
			for k in [k0, k1]:
				b.put(i, top + 1, k, Building.STONE)
				if i % 6 != 3: b.put(i, top + 2, k, Building.STONE, b.jit(stonec.lightened(0.12), 0.04))
	else:
		# steel truss: chords, verticals and stepped diagonals on both sides
		var h := 7
		for k in [k0, k1]:
			for i in range(2, L - 2):
				b.put(i, top + h, k, Building.METAL)
				b.put(i, top + 1, k, Building.METAL)
			var i2 := 2
			while i2 < L - 2:
				for j in range(top + 1, top + h + 1): b.put(i2, j, k, Building.METAL)
				if i2 + 7 < L - 1:
					for s in range(0, h):
						b.put(i2 + s, top + 1 + s, k, Building.METAL)
						b.put(i2 + s + 1, top + 1 + s, k, Building.METAL)
				i2 += 7
		# cross beams on top
		for i in range(2, L - 2, 7):
			for k in range(k0, k1 + 1): b.put(i, top + h, k, Building.METAL)
	var dy := deck_top * Building.S
	b.deck_line = [Vector3(0, dy, nz * 0.5 * Building.S), Vector3(L * Building.S, dy, nz * 0.5 * Building.S)]

## Low field wall along local x. layers 2-3. ruined top.
static func wall(b: Building, r: RandomNumberGenerator, length: int, layers: int, stone := true) -> void:
	_begin(b, r, length, layers, 1, "wall")
	var c: Color = (_pick(r, STONES) if stone else _pick(r, BRICKS))
	for i in length:
		for j in layers:
			if j == layers - 1 and r.randf() < 0.18: continue
			b.put(i, j, 0, Building.STONE if stone else Building.BRICK, b.jit(c, 0.13))
	b.support_k = 3
	b.crushable = layers <= 2

## Sandbag position: U-shape, open at the back (+z). length cells across, depth cells along sides.
static func sandbags(b: Building, r: RandomNumberGenerator, length := 8, depth := 4, layers := 2) -> void:
	_begin(b, r, length, layers, depth, "sandbags")
	for j in layers:
		for i in length:
			b.put(i, j, 0, Building.SANDBAG, b.jit(Color(0.66, 0.58, 0.42).darkened(0.08 if (i + j) % 2 == 0 else 0.0), 0.06))
		for k in range(1, depth):
			b.put(0, j, k, Building.SANDBAG, b.jit(Color(0.62, 0.55, 0.40), 0.06))
			b.put(length - 1, j, k, Building.SANDBAG, b.jit(Color(0.62, 0.55, 0.40), 0.06))
	b.windows.append([Vector3(length * 0.5 * Building.S, 0.0, 1.0), Vector3(0, 0, -1), b.idx(length / 2, 0, 0), b.idx(length / 2, 0, 0)])
	b.support_k = 3
	b.crushable = true

static func car(b: Building, r: RandomNumberGenerator, wreck := false) -> void:
	_begin(b, r, 10, 4, 4, "car")
	var body: Color = _pick(r, CARS)
	if wreck: body = Color(0.20, 0.17, 0.15)
	var glass := Color(0.12, 0.16, 0.20) if not wreck else Color(0.05, 0.05, 0.05)
	for p in [1, 2, 7, 8]:
		b.put(p, 0, 0, Building.DARK); b.put(p, 0, 3, Building.DARK)
	for i in 10:
		for k in 4:
			b.put(i, 1, k, Building.PAINT, b.jit(body, 0.03))
			if i >= 1 and i <= 8: b.put(i, 2, k, Building.PAINT, b.jit(body, 0.03))
	for i in range(3, 8):
		for k in 4:
			var edge := k == 0 or k == 3 or i == 3 or i == 7
			b.put(i, 3, k, Building.DARK if edge else Building.PAINT, glass if edge else b.jit(body, 0.03))
	if not wreck:
		b.put(0, 1, 0, Building.PAINT, Color(0.95, 0.92, 0.70)); b.put(0, 1, 3, Building.PAINT, Color(0.95, 0.92, 0.70))
		b.put(9, 1, 0, Building.PAINT, Color(0.75, 0.10, 0.08)); b.put(9, 1, 3, Building.PAINT, Color(0.75, 0.10, 0.08))
	b.support_k = 6
	b.crushable = true

## Small stone well.
static func well(b: Building, r: RandomNumberGenerator) -> void:
	_begin(b, r, 5, 6, 5, "well")
	for j in 2: _ring(b, 0, 4, 0, 4, j, Building.STONE)
	for j in range(2, 5):
		b.put(0, j, 2, Building.WOOD); b.put(4, j, 2, Building.WOOD)
	for i in 5:
		for k in range(1, 4): b.put(i, 5, k, Building.ROOF)
	b.support_k = 3
	b.crushable = true

## Fountain for the town square.
static func fountain(b: Building, r: RandomNumberGenerator) -> void:
	_begin(b, r, 11, 6, 11, "fountain")
	b.pal[Building.STONE] = Color(0.78, 0.74, 0.66)
	_ring(b, 0, 10, 0, 10, 0, Building.STONE)
	_ring(b, 0, 10, 0, 10, 1, Building.STONE)
	for k in range(1, 10):
		for i in range(1, 10): b.put(i, 0, k, Building.PAINT, Color(0.20, 0.42, 0.48))
	for j in range(0, 5): b.fill(4, j, 4, 6, j, 6, Building.STONE)
	b.fill(3, 4, 3, 7, 4, 7, Building.STONE)
	b.put(5, 5, 5, Building.STONE)
	b.support_k = 4
