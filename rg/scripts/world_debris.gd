class_name WorldDebris
extends Node3D
## OWNER: world agent. Falling building chunks, flying block chips and knocked trees as rigid bodies
## (layer U.L_DEBRIS) with a global budget. Old pieces shrink away.

static var I: WorldDebris
const MAX_PIECES := 190
const MAX_CHIPS_PER_BURST := 20

var pieces: Array = []        # {body, t, life, chip, crush, wet}
var _crush_t := 0.0
var _thud := 0.0

func _init() -> void:
	I = self

func count() -> int: return pieces.size()

func _make_room(n: int) -> bool:
	# evict oldest chips first, then oldest pieces; never evict more than needed
	var guard := 0
	while pieces.size() + n > MAX_PIECES and guard < 200:
		guard += 1
		var victim := -1
		for i in pieces.size():
			if pieces[i].chip: victim = i; break
		if victim < 0: victim = 0
		if victim >= pieces.size(): return false
		_free_piece(victim)
	return pieces.size() + n <= MAX_PIECES

func _free_piece(i: int) -> void:
	var p: Dictionary = pieces[i]
	if is_instance_valid(p.body):
		if p.chip and _chips.size() < 90:
			# chips go back to the pool instead of being freed
			var b: RigidBody3D = p.body
			b.freeze = true
			b.visible = false
			b.collision_layer = 0; b.collision_mask = 0
			b.linear_damp = 0.0; b.angular_damp = 0.0
			_chips.append(b)
		else: p.body.queue_free()
	pieces.remove_at(i)

var _chips: Array = []           # sleeping chip bodies, ready to fly again

func _new_body(mass: float) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.collision_layer = U.L_DEBRIS
	body.collision_mask = U.L_WORLD | U.L_DEBRIS | U.L_VEHICLE
	body.mass = mass
	body.can_sleep = true
	body.continuous_cd = false
	var pm := PhysicsMaterial.new()
	pm.friction = 0.9
	pm.bounce = 0.05
	body.physics_material_override = pm
	return body

## A chunk of fallen building cells (Array of cell ids, all from building b) becomes one rigid body.
func spawn_piece(b: Building, cells: Array, vel := Vector3.ZERO) -> void:
	if cells.is_empty(): return
	if not _make_room(1):
		_dust(b.global_transform * b.cell_center(cells[0]), 1.5)
		return
	var lo := Vector3(1e9, 1e9, 1e9)
	var hi := -lo
	var sum := Vector3.ZERO
	for c in cells:
		var p := b.cell_center(c)
		sum += p
		lo = lo.min(p); hi = hi.max(p)
	var lc := sum / cells.size()
	var body := _new_body(clampf(cells.size() * 45.0, 25.0, 3000.0))
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = (hi - lo) + Vector3.ONE * Building.S * 0.96
	cs.shape = bs
	cs.position = (lo + hi) * 0.5 - lc
	body.add_child(cs)
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.use_colors = true
	m.use_custom_data = true
	m.mesh = Building.block_mesh()
	m.instance_count = cells.size()
	for t in cells.size():
		var c: int = cells[t]
		m.set_instance_transform(t, Transform3D(Basis(), b.cell_center(c) - lc))
		var cc := b.col[c].darkened(0.06)
		m.set_instance_color(t, cc)
		var mat: int = b.cell[c]
		m.set_instance_custom_data(t, Color(Building.ROUGH[mat], Building.METALLIC[mat], float(mat), randf()))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = m
	mi.material_override = Building.block_material()
	body.add_child(mi)
	add_child(body)
	body.global_transform = b.global_transform * Transform3D(Basis(), lc)
	body.linear_velocity = vel + Vector3(randf_range(-0.6, 0.6), randf_range(-0.5, 0.2), randf_range(-0.6, 0.6))
	body.angular_velocity = Vector3(randf_range(-0.8, 0.8), randf_range(-0.5, 0.5), randf_range(-0.8, 0.8))
	pieces.append({body = body, t = 0.0, life = randf_range(70.0, 110.0), chip = false, crush = cells.size() >= 4, wet = false, of = b})

## Flying chips from a blast: a few of the removed cells (cell ids) fly away from local point lp.
func burst(b: Building, cells: PackedInt32Array, lp: Vector3, power: float) -> void:
	var n := mini(cells.size(), MAX_CHIPS_PER_BURST)
	if n <= 0: return
	var speed := clampf(power / 40.0, 3.0, 16.0)
	var step := maxf(float(cells.size()) / n, 1.0)
	var f := 0.0
	for t in n:
		var c := cells[int(f) % cells.size()]
		f += step
		if not _make_room(1): break
		var p := b.cell_center(c)
		var out := (p - lp)
		if out.length_squared() < 0.01: out = Vector3(randf_range(-1, 1), 1.0, randf_range(-1, 1))
		out = out.normalized()
		var vw := b.global_transform.basis * (out * speed * randf_range(0.5, 1.2)) + Vector3(0, randf_range(1.5, 5.0), 0)
		var sz := randf_range(0.45, 0.75)
		var body := _chip(sz, b.col[c])
		body.global_transform = b.global_transform * Transform3D(Basis(), p)
		body.reset_physics_interpolation()
		body.linear_velocity = vw
		body.angular_velocity = Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9))
		pieces.append({body = body, t = 0.0, life = randf_range(8.0, 16.0), chip = true, crush = false, wet = false})

func _chip(sz: float, c: Color) -> RigidBody3D:
	var body: RigidBody3D = null
	while body == null and not _chips.is_empty():
		var q = _chips.pop_back()
		if is_instance_valid(q): body = q
	if body == null:
		body = _new_body(10.0)
		var cs := CollisionShape3D.new()
		cs.shape = BoxShape3D.new()
		body.add_child(cs)
		var mi := MeshInstance3D.new()
		mi.mesh = Building.block_mesh()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(mi)
		add_child(body)
	body.mass = 40.0 * sz * sz * sz + 2.0
	(body.get_child(0).shape as BoxShape3D).size = Vector3.ONE * Building.S * sz
	var m: MeshInstance3D = body.get_child(1)
	m.scale = Vector3.ONE * sz
	m.set_meta("s0", sz)
	m.material_override = _chip_mat(c)
	body.collision_layer = U.L_DEBRIS
	body.collision_mask = U.L_WORLD | U.L_DEBRIS | U.L_VEHICLE
	body.freeze = false
	body.sleeping = false
	body.visible = true
	return body

## A falling chunk lands hard: it cracks into smaller blocks and smashes what it fell on.
func _land(i: int, v: float) -> void:
	var p: Dictionary = pieces[i]
	var body: RigidBody3D = p.body
	var pos := body.global_position
	if v > 7.5 and body.mass > 200.0 and World.I != null:
		for b in World.I.buildings_near(pos, 1.6):
			if b != p.get("of"): (b as Building).blast(pos, 1.5, clampf(body.mass * v / 60.0, 60.0, 400.0))
	var mm: MultiMesh = null
	for ch in body.get_children():
		if ch is MultiMeshInstance3D: mm = ch.multimesh
	if mm == null or v < 8.5 or mm.instance_count < 5: return
	var n := mini(mm.instance_count, 9)
	var gt := body.global_transform
	for k in n:
		if pieces.size() >= MAX_PIECES: break
		var t := k * mm.instance_count / n
		var c := _chip(randf_range(0.6, 1.0), mm.get_instance_color(t))
		c.global_transform = gt * mm.get_instance_transform(t)
		c.reset_physics_interpolation()
		c.linear_velocity = Vector3(randf_range(-3, 3), randf_range(1.0, 4.0), randf_range(-3, 3)) + body.linear_velocity * 0.3
		c.angular_velocity = Vector3(randf_range(-7, 7), randf_range(-7, 7), randf_range(-7, 7))
		pieces.append({body = c, t = 0.0, life = randf_range(25.0, 45.0), chip = true, crush = false, wet = false})
	p.t = p.life + 1.5          # the big chunk is gone, its blocks lie around

var _chip_mats := {}
func _chip_mat(c: Color) -> StandardMaterial3D:
	var q := Color(snappedf(c.r, 0.05), snappedf(c.g, 0.05), snappedf(c.b, 0.05))
	if _chip_mats.has(q): return _chip_mats[q]
	var m := StandardMaterial3D.new()
	m.albedo_color = q
	m.roughness = 0.9
	_chip_mats[q] = m
	return m

## Register any rigid body (knocked tree, wreck part) so it obeys the budget and fades away.
func adopt(body: RigidBody3D, life := 40.0) -> void:
	_make_room(1)
	if body.get_parent() == null: add_child(body)
	pieces.append({body = body, t = 0.0, life = life, chip = false, crush = true, wet = false})

func _dust(pos: Vector3, r: float) -> void:
	if FX.I != null: FX.I.smoke(pos, r, 3.0)

func _physics_process(dt: float) -> void:
	_crush_t -= dt
	_thud -= dt
	var do_crush := _crush_t <= 0.0
	if do_crush: _crush_t = 0.1
	var i := pieces.size() - 1
	while i >= 0:
		var p: Dictionary = pieces[i]
		var body: RigidBody3D = p.body
		if not is_instance_valid(body):
			pieces.remove_at(i); i -= 1; continue
		p.t += dt
		var pos := body.global_position
		if pos.y < World.WATER_Y - 30.0:
			_free_piece(i); i -= 1; continue
		if not p.wet and pos.y < World.WATER_Y + 0.2 and World.I != null and World.is_water(pos.x, pos.z):
			p.wet = true
			if FX.I != null: FX.I.impact(Vector3(pos.x, World.WATER_Y, pos.z), Vector3.UP, "water")
			body.linear_damp = 3.0
			body.angular_damp = 3.0
		var vy := body.linear_velocity.y
		if not p.chip and p.t < 12.0:
			var was: float = p.get("vy", 0.0)
			if was < -6.0 and vy > was * 0.45 and FX.I != null:
				_land(i, -was)
				FX.I.impact(pos, Vector3.UP, "stone")
				if _thud <= 0.0:
					_thud = 0.09
					FX.I.sound_key("debris", pos, clampf(body.mass / 900.0, 0.5, 1.5), randf_range(0.6, 0.9))
					FX.I.add_shake_at(pos, clampf(body.mass / 2500.0, 0.1, 0.6), 45.0)
			p.vy = vy
		if p.t > p.life:
			var k: float = clampf(1.0 - (p.t - p.life) / 1.5, 0.0, 1.0)
			for ch in body.get_children():
				if ch is Node3D and not (ch is CollisionShape3D): (ch as Node3D).scale = Vector3.ONE * maxf(k, 0.01) * (ch.get_meta("s0", 1.0) as float)
			if k <= 0.0:
				_free_piece(i); i -= 1; continue
		elif do_crush and p.crush and p.t < 12.0:
			var v := body.linear_velocity
			if v.length_squared() > 30.0 and v.y < -2.0 and Game.I != null:
				var r := 1.2 + body.mass / 1500.0
				for u in UnitGrid.near(pos, r):
					if not is_instance_valid(u) or not u.alive or not u.is_active(): continue
					if u.kind != Unit.Kind.SOLDIER: continue
					if (u.global_position + Vector3(0, 0.9, 0)).distance_to(pos) < r:
						u.apply_blast(pos, r, clampf(body.mass * v.length() / 60.0, 20.0, 160.0), null)
		i -= 1
