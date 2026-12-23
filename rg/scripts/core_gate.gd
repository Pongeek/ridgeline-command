class_name Gate
extends StaticBody3D
## A gate in a fence. Swings open by itself for anyone who walks or drives up, closes behind them.
## Stops bullets a little, breaks when a tank rolls through or a charge goes off next to it.

var width := 3.0
var tall := 1.2
var steel := false
var health := 160.0
var open := 0.0                  # 0 shut .. 1 open
var _want := 0.0
var _hold := 0.0
var _t := 0.0
var _side := 1.0
var _leaf: Array = []
var _cs: CollisionShape3D
var _down := false

static func place(parent: Node3D, a: Vector3, b: Vector3, steel_: bool) -> Gate:
	var g := Gate.new()
	g.steel = steel_
	g.width = U.flat(b - a).length()
	g.tall = 2.1 if steel_ else 1.2
	g.health = 420.0 if steel_ else 160.0
	var d := U.flat(b - a).normalized()
	g.transform = Transform3D(Basis(d, Vector3.UP, d.cross(Vector3.UP)), (a + b) * 0.5)
	parent.add_child(g)
	return g

func _ready() -> void:
	collision_layer = U.L_WORLD
	collision_mask = 0
	add_to_group("gate")
	add_to_group("blastable")
	_t = randf() * 0.25
	var c := Color(0.27, 0.32, 0.30) if steel else Color(0.50, 0.38, 0.25)
	for s in [-1.0, 1.0]:
		var post := _box(self, Vector3(0.2, tall + 0.35, 0.2), Vector3(s * width * 0.5, (tall + 0.35) * 0.5 - 0.1, 0), c.darkened(0.25))
		post.set_meta("post", true)
		var h := Node3D.new()
		h.position = Vector3(s * (width * 0.5 - 0.1), 0.1, 0)
		add_child(h)
		var l := width * 0.5 - 0.15
		if steel:
			for y in [0.05, tall * 0.5, tall - 0.12]: _box(h, Vector3(l, 0.08, 0.06), Vector3(-s * l * 0.5, y + 0.05, 0), c)
			for i in int(l / 0.22) + 1: _box(h, Vector3(0.04, tall - 0.1, 0.04), Vector3(-s * (0.03 + i * 0.22), tall * 0.5, 0), c.lightened(0.08))
			_box(h, Vector3(0.5, 0.35, 0.03), Vector3(-s * l * 0.5, tall * 0.62, 0.05), Color(0.86, 0.68, 0.12))
		else:
			for y in [0.12, 0.45, 0.78, 1.0]: _box(h, Vector3(l, 0.13, 0.05), Vector3(-s * l * 0.5, y, 0), c.lightened(randf() * 0.08))
			_box(h, Vector3(0.12, 1.05, 0.07), Vector3(-s * 0.06, 0.55, 0), c)
			_box(h, Vector3(0.12, 1.05, 0.07), Vector3(-s * (l - 0.06), 0.55, 0), c)
		_leaf.append([h, s])
	_cs = CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(width - 0.2, tall, 0.14)
	_cs.shape = bx
	_cs.position = Vector3(0, tall * 0.5 + 0.1, 0)
	add_child(_cs)

func _box(p: Node3D, size: Vector3, pos: Vector3, c: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	var mt := StandardMaterial3D.new()
	mt.albedo_color = c
	mt.roughness = 0.5 if steel else 0.9
	mt.metallic = 0.5 if steel else 0.0
	bm.material = mt
	m.mesh = bm
	m.position = pos
	m.visibility_range_end = 260.0
	p.add_child(m)
	return m

func _physics_process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 0.2
		var near := false
		for u in UnitGrid.near(global_position, 9.0):
			if not is_instance_valid(u) or not u.alive or u.vehicle != null or u.kind == Unit.Kind.STRUCTURE or u.kind == Unit.Kind.HELI: continue
			var r := 8.5 if u.kind == Unit.Kind.TANK else 3.6
			if u.global_position.distance_to(global_position) > r + width * 0.3: continue
			near = true
			if _want == 0.0: _side = -1.0 if (u.global_position - global_position).dot(global_basis.z) > 0.0 else 1.0
		if near: _hold = 1.6
		var w := 1.0 if _hold > 0.0 else 0.0
		if w != _want:
			_want = w
			if FX.I != null: FX.I.sound_key("bolt" if steel else "debris", global_position, 0.35, 0.55)
	_hold -= dt
	if open == _want: return
	open = move_toward(open, _want, dt * 2.4)
	_cs.disabled = open > 0.12
	var a := Ease.out_back(open, 0.9) if _want > 0.0 else Ease.in_out(open)
	for l in _leaf: l[0].rotation.y = a * 1.65 * l[1] * _side

func surface_of(_s: int, _p: Vector3) -> String: return "metal" if steel else "wood"

## Bullets: wood lets them through, steel bars mostly too.
func hit_block(_s: int, _p: Vector3, damage: float, _d := Vector3.ZERO) -> bool:
	health -= damage * (0.4 if steel else 1.0)
	if health <= 0.0: smash(_p - _d * 1.0)
	return false

func blast(pos: Vector3, r: float, power: float) -> void:
	if global_position.distance_to(pos) < r + 2.5 and power > 60.0: smash(pos)

func crush(pos: Vector3, _r := 2.5) -> void: smash(pos + U.flat(pos - global_position).normalized() * 2.0)

## The leaves fly off as loose bodies.
func smash(from: Vector3) -> void:
	if _down: return
	_down = true
	remove_from_group("blastable")
	_cs.set_deferred("disabled", true)
	set_physics_process(false)
	if FX.I != null: FX.I.sound_key("debris", global_position, 1.0, 0.9)
	for l in _leaf:
		var h: Node3D = l[0]
		var rb := RigidBody3D.new()
		rb.collision_layer = U.L_DEBRIS
		rb.collision_mask = U.L_WORLD
		rb.mass = 60.0 if steel else 25.0
		var xf := h.global_transform
		get_parent().add_child(rb)
		rb.global_transform = xf
		h.reparent(rb)
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(width * 0.45, tall * 0.9, 0.1)
		cs.shape = bx
		cs.position = Vector3(-l[1] * width * 0.23, tall * 0.5, 0)
		rb.add_child(cs)
		var d := (xf.origin - from).normalized()
		rb.linear_velocity = d * randf_range(5.0, 9.0) + Vector3(0, randf_range(2.0, 4.5), 0)
		rb.angular_velocity = Vector3(randf_range(-5, 5), randf_range(-5, 5), randf_range(-5, 5))
		get_tree().create_timer(45.0).timeout.connect(rb.queue_free)
