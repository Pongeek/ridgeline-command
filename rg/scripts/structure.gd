class_name Structure
extends Unit
## OWNER: core agent. Base buildings (HQ, barracks, vehicle factory, helipad) built from Teardown-style
## colored blocks (one MultiMesh per structure). Destructible: blocks fall off as it takes damage,
## collapses with debris and fire when destroyed. Produces units (Game asks spawn_point()).

enum SType { HQ, BARRACKS, FACTORY, HELIPAD, DEPOT, ARMORY, TOWER }
const NAMES := ["Headquarters", "Barracks", "Vehicle factory", "Helipad", "Supply depot", "Armory", "Gun tower"]
static var HP: Array = Config.list("units", "health", "structures", [])
const FOOT := [8.0, 8.0, 8.5, 9.0, 6.0, 7.0, 3.2]      # half size used when placing
static var TOWER_GUN := Defs.Weapon.load_from("tower_gun")
static var TOWER_ROCKET := Defs.Weapon.load_from("tower_rocket")

var progress := 1.0              # 0..1 while under construction
var build_time := 0.0
var _shown := 0
var _gun: Node3D
var _gun_cd := 0.0
var _rocket_cd := 4.0
var _burst := 0
var _think := 0.0
var _tgt = null
var _shots := 0
var _dust_t := 0.0

var stype := 0
var hp := 1000.0
var max_hp := 1000.0
var size := Vector3(10, 6, 10)
var mm: MultiMesh
var mmi: MultiMeshInstance3D
var _blocks: Array = []          # Array of [Vector3 pos, Color, Vector3 scale]
var _alive := PackedByteArray()
var _left := 0
var spawn_local := Vector3(0, 0, 10)
var _burning := false
var _fire_t := 0.0
var _smoke_t := 0.0
var team_flag: MeshInstance3D
var _rng := RandomNumberGenerator.new()
var _alert_t := -100.0

func setup_structure(t: int, st: int, yaw_deg: float) -> void:
	team = t
	stype = st
	kind = Kind.STRUCTURE
	title = NAMES[st]
	max_hp = HP[st]
	hp = max_hp
	spotted = true
	rotation.y = deg_to_rad(yaw_deg)
	collision_layer = U.L_VEHICLE
	collision_mask = 0
	_rng.seed = 1000 + t * 10 + st
	match st:
		SType.HQ: _build_hq()
		SType.BARRACKS: _build_barracks()
		SType.FACTORY: _build_factory()
		SType.HELIPAD: _build_helipad()
		SType.DEPOT: _build_depot()
		SType.ARMORY: _build_armory()
		SType.TOWER: _build_tower()
	_blocks.sort_custom(func(a, b): return a[0].y < b[0].y)
	_make_multimesh()

## Unit has no setup() with this signature; keep the generic name too.
func setup(t: int) -> void:
	setup_structure(t, stype, rad_to_deg(rotation.y))

func radius() -> float: return maxf(size.x, size.z) * 0.55
func aim_point() -> Vector3: return global_position + Vector3(0, size.y * 0.45, 0)
func is_active() -> bool: return alive
## Finished and standing: can produce, research and give its bonus.
func is_ready() -> bool: return alive and progress >= 1.0

func start_construction(t: float) -> void:
	progress = 0.0
	build_time = maxf(t, 0.1)
	hp = max_hp * 0.2
	_shown = 0
	for i in _blocks.size():
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), _blocks[i][0]))
	if _gun != null: _gun.visible = false

func _construct(dt: float) -> void:
	progress = minf(progress + dt / build_time, 1.0)
	hp = minf(hp + max_hp * 0.8 * dt / build_time, max_hp)
	var want := int(progress * _blocks.size())
	while _shown < want:
		if _alive[_shown] == 1:
			var b: Array = _blocks[_shown]
			mm.set_instance_transform(_shown, Transform3D(Basis.from_scale(b[2]), b[0]))
		_shown += 1
	_dust_t -= dt
	if _dust_t <= 0.0 and FX.I != null:
		_dust_t = 0.35
		var a := _rng.randf() * TAU
		FX.I.impact(global_position + Vector3(cos(a) * size.x * 0.5, size.y * progress, sin(a) * size.z * 0.5), Vector3.UP, "stone")
	if progress >= 1.0:
		if _gun != null: _gun.visible = true
		if Game.I != null: Game.I.on_built(self)

func set_ghost(ok: bool) -> void:
	var m := mmi.material_override as StandardMaterial3D
	m.albedo_color = Color(0.4, 1.0, 0.55, 0.5) if ok else Color(1.0, 0.3, 0.22, 0.5)

func make_ghost() -> void:
	collision_layer = 0
	set_physics_process(false)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mmi.material_override = m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in get_children():
		if c is CollisionShape3D: c.disabled = true

func _build_depot() -> void:
	size = Vector3(11, 5, 9)
	var cols := [Color(0.42, 0.45, 0.3), Color(0.5, 0.32, 0.2), Color(0.3, 0.38, 0.42), Color(0.55, 0.5, 0.36)]
	var k := 0
	for s in [[-5, 0, -4, 6, 2, 3], [-5, 2, -4, 5, 2, 3], [2, 0, -4, 3, 2, 6], [2, 2, -4, 3, 2, 4], [-5, 0, 1, 3, 2, 3]]:
		_add(Vector3i(s[0], s[1], s[2]), Vector3i(s[0] + s[3], s[1] + s[4], s[2] + s[5]), cols[k % 4], 0.05)
		k += 1
	_add(Vector3i(-1, 0, 2), Vector3i(1, 3, 4), Color(0.72, 0.7, 0.62), 0.03)     # fuel tank
	_add(Vector3i(-5, 4, -4), Vector3i(0, 5, -3), _accent(), 0.02)
	_col_box(Vector3(11, 4, 8), Vector3(0, 2, 0))
	spawn_local = Vector3(0, 0, 8)

func _build_armory() -> void:
	size = Vector3(12, 6, 10)
	var con := Color(0.46, 0.46, 0.42)
	_add(Vector3i(-6, 0, -5), Vector3i(6, 4, 5), con, 0.05, true, func(x, y, z):
		return z == 4 and absi(x) <= 1 and y < 3)
	_add(Vector3i(-6, 4, -5), Vector3i(6, 5, 5), con.darkened(0.2), 0.03)
	_add(Vector3i(-7, 0, -6), Vector3i(-6, 2, 6), Color(0.58, 0.52, 0.38), 0.06)   # sandbag skirt
	_add(Vector3i(6, 0, -6), Vector3i(7, 2, 6), Color(0.58, 0.52, 0.38), 0.06)
	_add(Vector3i(-6, 3, 4), Vector3i(6, 4, 5), _accent(), 0.02)
	_add(Vector3i(3, 5, -4), Vector3i(4, 10, -3), Color(0.25, 0.26, 0.27), 0.02)   # mast
	_add(Vector3i(2, 9, -4), Vector3i(5, 10, -3), Color(0.25, 0.26, 0.27), 0.02)
	_col_box(Vector3(12, 5, 10), Vector3(0, 2.5, 0))
	spawn_local = Vector3(0, 0, 9)

func _build_tower() -> void:
	size = Vector3(5, 8, 5)
	var con := Color(0.5, 0.49, 0.45)
	_add(Vector3i(-3, 0, -3), Vector3i(3, 1, 3), Color(0.58, 0.52, 0.38), 0.06)
	_add(Vector3i(-2, 1, -2), Vector3i(2, 5, 2), con, 0.05)
	_add(Vector3i(-3, 5, -3), Vector3i(3, 6, 3), con.darkened(0.15), 0.04)
	_add(Vector3i(-3, 6, -3), Vector3i(3, 7, 3), Color(0.58, 0.52, 0.38), 0.06, true)
	_add(Vector3i(-2, 4, 2), Vector3i(2, 5, 3), _accent(), 0.02)
	_col_box(Vector3(4, 7, 4), Vector3(0, 3.5, 0))
	_gun = Node3D.new()
	add_child(_gun)
	_gun.position = Vector3(0, 7.6, 0)
	var g := Color(0.12, 0.12, 0.13)
	U.box(_gun, Vector3(0.5, 0.5, 1.0), Vector3(0, 0, -0.1), g, 0.4, 0.6)
	U.box(_gun, Vector3(1.5, 0.9, 0.12), Vector3(0, 0.05, 0.45), Defs.TEAM_VEHICLE[team], 0.7)
	for x in [-0.13, 0.13]: U.box(_gun, Vector3(0.09, 0.09, 1.7), Vector3(x, 0, 1.2), g, 0.35, 0.7)
	U.box(_gun, Vector3(0.35, 0.35, 0.9), Vector3(0.75, 0.25, 0.0), Color(0.27, 0.31, 0.22), 0.7)
	spawn_local = Vector3(0, 0, 5)

func _tower_tick(dt: float) -> void:
	_gun_cd -= dt; _rocket_cd -= dt; _think -= dt
	if _think <= 0.0:
		_think = 0.4
		_tgt = _tower_target()
	if _tgt == null or not is_instance_valid(_tgt) or not _tgt.alive: return
	var from := _gun.global_position
	var to: Vector3 = _tgt.aim_point() - from
	var want := _gun.global_basis.z.slerp(to.normalized(), clampf(dt * 5.0, 0.0, 1.0)) if _gun.global_basis.z.dot(to.normalized()) > -0.98 else to.normalized()
	_gun.global_basis = Basis.looking_at(-want.normalized(), Vector3.UP)
	if want.angle_to(to) > 0.12 or Ballistics.I == null: return
	var mz := from + want.normalized() * 2.3
	if _tgt.kind != Kind.SOLDIER and _rocket_cd <= 0.0 and Game.I.tech_level(team, "towers") > 0:
		_rocket_cd = 7.0
		Ballistics.I.fire(mz, U.spread(to, 0.4), TOWER_ROCKET, self)
	elif _tgt.kind != Kind.TANK and _gun_cd <= 0.0:
		_burst += 1
		_shots += 1
		_gun_cd = 0.115 if _burst % 9 != 0 else randf_range(0.7, 1.3)
		Ballistics.I.fire(mz, U.spread(to, 1.5), TOWER_GUN, self, _shots % 3 == 0)

func _tower_target():
	var best = null
	var bd := 115.0
	for u in UnitGrid.near(global_position, bd):
		if not is_instance_valid(u) or not u.alive or u.team == team or u.kind == Kind.STRUCTURE or not u.is_active() or not u.spotted: continue
		if u.kind == Kind.TANK and Game.I.tech_level(team, "towers") == 0: continue
		if u.kind == Kind.SOLDIER and u.is_downed(): continue
		var d: float = u.global_position.distance_to(global_position)
		if d >= bd: continue
		if not U.ray(_gun.global_position, u.aim_point(), U.L_WORLD).is_empty(): continue
		bd = d
		best = u
	return best

## World position where produced units appear (in front of the door), on the ground.
func spawn_point() -> Vector3:
	var p := global_transform * spawn_local
	p.y = World.height(p.x, p.z) + 0.2
	return p

func hp_frac() -> float: return clampf(hp / max_hp, 0.0, 1.0)

# ------------------------------------------------------------------ building blocks
func _add(region_min: Vector3i, region_max: Vector3i, c: Color, vary := 0.06, hollow := false, skip := Callable()) -> void:
	for x in range(region_min.x, region_max.x):
		for y in range(region_min.y, region_max.y):
			for z in range(region_min.z, region_max.z):
				if hollow:
					var edge := x == region_min.x or x == region_max.x - 1 or z == region_min.z or z == region_max.z - 1
					if not edge: continue
				if skip.is_valid() and skip.call(x, y, z): continue
				var j := _rng.randf_range(-vary, vary)
				var cc := Color(clampf(c.r + j, 0, 1), clampf(c.g + j, 0, 1), clampf(c.b + j * 0.9, 0, 1))
				_blocks.append([Vector3(x + 0.5, y + 0.5, z + 0.5), cc, Vector3.ONE])

func _add_free(pos: Vector3, scl: Vector3, c: Color) -> void:
	_blocks.append([pos, c, scl])

func _col_box(sz: Vector3, center: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	cs.position = center
	add_child(cs)

func _accent() -> Color: return Defs.TEAM_MAIN[team].darkened(0.25)

func _build_hq() -> void:
	size = Vector3(14, 8, 12)
	var wall := Color(0.62, 0.6, 0.55)
	var glass := Color(0.16, 0.2, 0.26)
	var hx := 7; var hz := 6
	# two-storey hollow shell, windows every 3 blocks, door in front (+z face)
	_add(Vector3i(-hx, 0, -hz), Vector3i(hx, 7, hz), wall, 0.05, true, func(x, y, z):
		var front: bool = z == hz - 1
		if front and absi(x) <= 1 and y < 3: return true          # door
		if (y == 1 or y == 2 or y == 4 or y == 5) and (posmod(x, 3) == 1 or posmod(z, 3) == 1) and y != 3:
			var on_x_face: bool = x == -hx or x == hx - 1
			var on_z_face: bool = z == -hz or z == hz - 1
			if (on_z_face and posmod(x, 3) == 1) or (on_x_face and posmod(z, 3) == 1): return true
		return false)
	# window glass panes (slightly inset)
	for x in range(-hx, hx):
		if posmod(x, 3) != 1 or absi(x) <= 1: continue
		for y in [1, 4]:
			_add_free(Vector3(x + 0.5, y + 1.0, hz - 0.6), Vector3(0.9, 1.9, 0.15), glass)
			_add_free(Vector3(x + 0.5, y + 1.0, -hz + 0.6), Vector3(0.9, 1.9, 0.15), glass)
	_add(Vector3i(-hx, 3, -hz), Vector3i(hx, 4, hz), wall.darkened(0.1), 0.04)        # 2nd floor slab
	_add(Vector3i(-hx, 7, -hz), Vector3i(hx, 8, hz), Color(0.36, 0.35, 0.33), 0.04)  # roof
	_add(Vector3i(-hx, 8, -hz), Vector3i(hx, 9, hz), Color(0.5, 0.48, 0.44), 0.04, true) # parapet
	_add(Vector3i(-hx, 6, hz - 1), Vector3i(hx, 7, hz), _accent(), 0.02)              # team stripe
	# antenna mast + dish on the roof
	_add_free(Vector3(4, 11, -3), Vector3(0.25, 6.0, 0.25), Color(0.5, 0.5, 0.52))
	_add_free(Vector3(4, 13.6, -3), Vector3(1.6, 0.12, 0.12), Color(0.5, 0.5, 0.52))
	_add_free(Vector3(-3, 9.6, -2), Vector3(1.8, 1.2, 0.3), Color(0.82, 0.82, 0.8))
	# sandbag ring in front
	for k in 9:
		_add_free(Vector3(-5 + k * 1.25, 0.35, hz + 3.5), Vector3(1.1, 0.7, 0.6), Color(0.5, 0.45, 0.32))
	_col_box(Vector3(14, 9, 12), Vector3(0, 4.5, 0))
	# team flag on the mast
	team_flag = U.box(self, Vector3(1.6, 1.0, 0.05), Vector3(5.1, 12.4, -3), Defs.TEAM_MAIN[team], 0.9)
	team_flag.scale = Vector3(1.35, 1.35, 1.0)
	team_flag.material_override = _flag_mat()
	spawn_local = Vector3(0, 0, hz + 7)

## The country flag, uv mapped so the whole flag shows on both sides of the box.
func _flag_mat() -> Material:
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode cull_disabled;\nuniform sampler2D tex : source_color, filter_nearest_mipmap;\nvarying vec3 p;\nvoid vertex(){ p = VERTEX; VERTEX.z += sin(TIME * 4.0 + VERTEX.x * 3.0) * 0.12 * (VERTEX.x + 0.8); }\nvoid fragment(){ ALBEDO = texture(tex, vec2(p.x / 1.6 + 0.5, 0.5 - p.y)).rgb; ROUGHNESS = 0.9; }"
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("tex", Nations.flag(Nations.team[clampi(team, 0, 1)]))
	return m

func _build_barracks() -> void:
	size = Vector3(16, 5, 8)
	var wall := Color(0.55, 0.5, 0.42)
	_add(Vector3i(-8, 0, -4), Vector3i(8, 4, 4), wall, 0.06, true, func(x, y, z):
		if z == 3 and (x == -4 or x == -5 or x == 3 or x == 4) and y < 3: return true
		if y == 2 and posmod(x, 3) == 0 and (z == -4 or z == 3): return true
		return false)
	# sloped corrugated roof as stepped slabs
	for i in 5:
		_add(Vector3i(-8, 4 + i / 2, -4 + i), Vector3i(8, 5 + i / 2, -3 + i), Color(0.35, 0.38, 0.33), 0.03)
		_add(Vector3i(-8, 4 + i / 2, 3 - i), Vector3i(8, 5 + i / 2, 4 - i), Color(0.35, 0.38, 0.33), 0.03)
	_add(Vector3i(-8, 3, 3), Vector3i(8, 4, 4), _accent(), 0.02)
	for k in 6:
		_add_free(Vector3(-7 + k * 2.8, 0.5, 6.0), Vector3(0.6, 1.0, 0.6), Color(0.3, 0.35, 0.28))  # crates
	_col_box(Vector3(16, 6, 8), Vector3(0, 3, 0))
	spawn_local = Vector3(0, 0, 10)

func _build_factory() -> void:
	size = Vector3(16, 9, 16)
	var wall := Color(0.5, 0.52, 0.53)
	_add(Vector3i(-8, 0, -8), Vector3i(8, 8, 8), wall, 0.05, true, func(x, y, z):
		if z == 7 and absi(x) <= 3 and y < 6: return true         # big vehicle door
		if y == 6 and posmod(x, 2) == 0 and (z == -8): return true # clerestory windows
		return false)
	_add(Vector3i(-8, 8, -8), Vector3i(8, 9, 8), Color(0.38, 0.39, 0.41), 0.03)
	_add(Vector3i(-8, 6, 7), Vector3i(8, 7, 8), _accent(), 0.02)
	# chimney
	_add(Vector3i(5, 9, -6), Vector3i(7, 14, -4), Color(0.45, 0.3, 0.25), 0.05)
	_col_box(Vector3(16, 9, 16), Vector3(0, 4.5, 0))
	spawn_local = Vector3(0, 0, 13)

func _build_helipad() -> void:
	size = Vector3(16, 4, 16)
	var con := Color(0.48, 0.48, 0.46)
	# flat pad (visual only so helis land on the ground under it)
	for x in range(-8, 8):
		for z in range(-8, 8):
			var c := con
			var lx := x + 0.5; var lz := z + 0.5
			var is_h := (absf(lx + 2.5) < 0.6 or absf(lx - 2.5) < 0.6) and absf(lz) < 4.0
			is_h = is_h or (absf(lz) < 0.6 and absf(lx) < 2.5)
			if is_h: c = Color(0.92, 0.92, 0.88)
			elif x == -8 or x == 7 or z == -8 or z == 7: c = Color(0.85, 0.7, 0.2)
			var j := _rng.randf_range(-0.04, 0.04)
			_add_free(Vector3(lx, 0.06, lz), Vector3(0.98, 0.12, 0.98), Color(c.r + j, c.g + j, c.b + j))
	# small control tower at a corner
	_add(Vector3i(9, 0, -8), Vector3i(12, 4, -5), Color(0.6, 0.58, 0.52), 0.05, true, func(x, y, z):
		return y == 2 and (x == 10 or z == -7))
	_add(Vector3i(9, 4, -8), Vector3i(12, 5, -5), _accent(), 0.02)
	_col_box(Vector3(3, 5, 3), Vector3(10.5, 2.5, -6.5))
	# landing lights
	for c in [Vector3(-7.5, 0.25, -7.5), Vector3(7.5, 0.25, -7.5), Vector3(-7.5, 0.25, 7.5), Vector3(7.5, 0.25, 7.5)]:
		var l := U.sphere(self, 0.18, c, Color.WHITE)
		l.material_override = U.glow(Color(1.0, 0.55, 0.2), 4.0)
	spawn_local = Vector3(0, 0, 0)

func _make_multimesh() -> void:
	mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm := BoxMesh.new()
	bm.size = Vector3(0.97, 0.97, 0.97)
	mm.mesh = bm
	mm.instance_count = _blocks.size()
	_alive.resize(_blocks.size())
	for i in _blocks.size():
		var b: Array = _blocks[i]
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(b[2]), b[0]))
		mm.set_instance_color(i, b[1])
		_alive[i] = 1
	_left = _blocks.size()
	mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = U.vcol_mat(0.92)
	add_child(mmi)

func _remove_block(i: int, fling := false) -> void:
	if _alive[i] == 0: return
	_alive[i] = 0
	_left -= 1
	var b: Array = _blocks[i]
	mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(0.001, 0.001, 0.001)), b[0]))
	if fling: _spawn_debris(global_transform * b[0], b[1])

## Remove blocks near a world point (local preference), n blocks.
func _chip(world_p: Vector3, n: int, fling_some := true) -> void:
	if _left <= 0 or n <= 0: return
	var lp := global_transform.affine_inverse() * world_p
	var cand: Array = []
	for i in _blocks.size():
		if _alive[i] == 0: continue
		var b: Array = _blocks[i]
		var bp: Vector3 = b[0]
		if bp.y < 0.6 and stype != SType.HELIPAD: continue      # keep the foundation row
		cand.append([bp.distance_squared_to(lp) + _rng.randf() * 6.0, i])
	cand.sort_custom(func(a, b): return a[0] < b[0])
	for k in mini(n, cand.size()):
		_remove_block(cand[k][1], fling_some and k < 3)

# ------------------------------------------------------------------ damage
func take_hit(h: HitInfo) -> void:
	if not alive: return
	var dmg := h.damage
	if h.explosive or h.vehicle_pen > 100.0:
		dmg = h.damage * 1.2 + h.vehicle_pen * 0.4
	else:
		dmg = h.damage * 0.04           # rifle bullets barely scratch concrete
	if h.source != null and is_instance_valid(h.source) and h.source.team != team: Game.mark_attacker(self, h.source)
	if FX.I != null: FX.I.impact(h.point, h.normal, "stone")
	_damage(dmg, h.point)

func apply_blast(pos: Vector3, rad: float, damage: float, src) -> void:
	if not alive: return
	var d := maxf(0.0, pos.distance_to(aim_point()) - radius() * 0.7)
	if d > rad: return
	var f := 1.0 - d / maxf(rad, 0.1)
	if src != null and is_instance_valid(src) and src is Unit and src.team != team: Game.mark_attacker(self, src)
	_damage(damage * f * 2.2, pos)

func _damage(dmg: float, at: Vector3) -> void:
	if dmg <= 0.0 or not alive: return
	var before := hp_frac()
	hp = maxf(hp - dmg, 0.0)
	if Game.I != null and team == Game.I.player_team and dmg > 20.0 and Game.I.time - _alert_t > 25.0:
		_alert_t = Game.I.time
		Game.I.msg("Our %s is under attack! (%d%%)" % [title.to_lower(), int(hp_frac() * 100.0)], Color(1, 0.45, 0.35))
		CoreAudio.ui("alert", -8.0)
	var after := hp_frac()
	# blocks fall off in proportion to damage (up to 45% of the building while standing)
	var want_gone := int((1.0 - after) * 0.45 * _blocks.size())
	var gone := _blocks.size() - _left
	if want_gone > gone: _chip(at, want_gone - gone)
	if before > 0.4 and after <= 0.4 and not _burning:
		_burning = true
		Game.I.msg("%s %s is burning" % [("Our" if team == Game.I.player_team else "Enemy"), title.to_lower()], Color(1, 0.6, 0.3))
	if hp <= 0.0: die()

func die() -> void:
	if not alive: return
	super()
	# collapse: most blocks fall, debris flies, fireball and long fire
	var n := int(_left * 0.75)
	_chip(aim_point() + Vector3(0, size.y, 0), n, false)
	for i in 22:
		var k := _rng.randi() % _blocks.size()
		var b: Array = _blocks[k]
		_spawn_debris(global_transform * (b[0] as Vector3) + Vector3(0, 1, 0), b[1])
	if FX.I != null:
		FX.I.explosion(aim_point(), maxf(size.x, size.z) * 0.6)
		FX.I.fire_at(aim_point(), 60.0, 2.5)
		FX.I.smoke(aim_point() + Vector3(0, 3, 0), 10.0, 70.0)
		FX.I.shake = maxf(FX.I.shake, 0.6)
	for c in get_children():
		if c is CollisionShape3D: c.set_deferred("disabled", true)
	if team_flag != null: team_flag.visible = false

func _spawn_debris(p: Vector3, c: Color) -> void:
	if Game.I == null or Game.I.debris_count > 60: return
	var rb := RigidBody3D.new()
	rb.collision_layer = U.L_DEBRIS
	rb.collision_mask = U.L_WORLD | U.L_DEBRIS
	rb.mass = 40.0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new(); bs.size = Vector3(0.9, 0.9, 0.9)
	cs.shape = bs
	rb.add_child(cs)
	U.box(rb, Vector3(0.95, 0.95, 0.95), Vector3.ZERO, c, 0.95)
	U.root.add_child(rb)
	rb.global_position = p
	var away := (p - global_position); away.y = 0
	rb.linear_velocity = away.normalized() * _rng.randf_range(3, 11) + Vector3(0, _rng.randf_range(4, 12), 0)
	rb.angular_velocity = Vector3(_rng.randf_range(-6, 6), _rng.randf_range(-6, 6), _rng.randf_range(-6, 6))
	Game.I.debris_count += 1
	var tm := get_tree().create_timer(14.0, false)
	tm.timeout.connect(func():
		if is_instance_valid(rb): rb.queue_free()
		if Game.I != null: Game.I.debris_count -= 1)

func _physics_process(dt: float) -> void:
	if alive and Game.I != null and Game.I.started and not Game.I.over:
		if progress < 1.0: _construct(dt)
		else:
			if stype == SType.TOWER and not stunned(): _tower_tick(dt)
			if hp < max_hp and Game.I.tech_level(team, "crews") > 0: hp = minf(hp + max_hp * 0.006 * dt, max_hp)
	if _burning and hp_frac() > 0.55: _burning = false
	if _burning:
		_fire_t -= dt
		if _fire_t <= 0.0 and FX.I != null:
			_fire_t = 12.0
			FX.I.fire_at(aim_point() + Vector3(_rng.randf_range(-2, 2), size.y * 0.4, _rng.randf_range(-2, 2)), 13.0, 1.4)
			FX.I.smoke(aim_point() + Vector3(0, size.y * 0.6, 0), 4.0, 14.0)
