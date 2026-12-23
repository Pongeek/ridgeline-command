class_name Soldier
extends Unit
## OWNER: soldier agent. Infantry: procedural articulated body + procedural animation, Tarkov-like health
## (BodyHealth), gore (Gore), inventory and looting (Inventory), player-control API and squad AI
## (formation moves, cover, suppression, medics, dragging, looting, garrison, retreat, grenades).

signal damaged(h)                # HitInfo (also blasts, with explosive = true)
signal fired(w)                  # Defs.Weapon, for recoil / camera kick
signal med_done(kind, target)    # finished a treatment
signal downed_changed(is_down)
signal action_started(act, time) # "reload" "switch" "throw" "med" "loot"

enum { STAND, CROUCH, PRONE }
enum { ORD_NONE, ORD_MOVE, ORD_ATTACK, ORD_GARRISON, ORD_RETREAT, ORD_BOARD }

const SEG_HIPS := 0
const SEG_SPINE := 1
const SEG_CHEST := 2
const SEG_HEAD := 3
const SEG_UARM_L := 4
const SEG_FARM_L := 5
const SEG_UARM_R := 6
const SEG_FARM_R := 7
const SEG_THIGH_L := 8
const SEG_SHIN_L := 9
const SEG_THIGH_R := 10
const SEG_SHIN_R := 11

const HIP_Y := 0.94
static var WALK: float = Config.num("units", "soldier", "walk", 1.6)
static var RUN: float = Config.num("units", "soldier", "run", 3.3)
static var MARCH: float = Config.num("units", "soldier", "march", 4.9)          # AI jog on long moves with no enemy contact
static var SPRINT: float = Config.num("units", "soldier", "sprint", 5.4)
static var CROUCH_SPD: float = Config.num("units", "soldier", "crouch", 1.35)
static var PRONE_SPD: float = Config.num("units", "soldier", "prone", 0.55)
const DRAG_SPD := 1.1
const DOWNED_SPD := 0.3
const GRAV := 16.0
const STEP := 0.42
const EYE := [1.62, 1.12, 0.34]
const MED_TIME := {"bandage": 3.0, "tourniquet": 3.5, "splint": 5.0, "medkit": 5.5, "painkillers": 1.5}
const UPPER := 0.3
const LOWER := 0.3

## When true the soldier plays its own muzzle flash + gunshot sound for each shot (combat may turn this off
## if Ballistics.fire already does both).
static var FX_ON_FIRE := true
static var _gar_claims := {}       # spot key -> soldier
static var _med_claims := {}       # downed soldier instance id -> helper
static var downed_count := [0, 0]
static var _snap: Array = []        # alive, not-in-vehicle units, rebuilt once per physics frame
static var _snap_frame := -1

static func _units_snapshot() -> Array:
	var f := Engine.get_physics_frames()
	if f != _snap_frame and Game.I != null:
		_snap_frame = f
		_snap.clear()
		for u in Game.I.units:
			if is_instance_valid(u) and u.alive and u.vehicle == null: _snap.append(u)
	return _snap

func _squad_leader():
	if squad == null: return null
	for m in squad.members:
		if is_instance_valid(m) and m.alive: return m
	return null  # downed soldiers per team (medic AI skips scans when 0)

# ---------- public state ----------
var role := 0
var body := BodyHealth.new()
var inventory: Inventory
var yaw_deg := 0.0
var pitch_deg := 0.0
var stance := STAND
var suppression := 0.0
var weapons: Array = []          # Inventory.WSlot list (non-null slots)
var weapon_idx := 0
var dragging = null              # Soldier we drag
var dragged_by = null            # Soldier dragging us
var ads := false                 # set by Player
var lean := 0.0                  # -1 left .. 1 right, set by Player
var stamina := 100.0
var sprinting := false
var knocked_t := 0.0
var skin := 0
var last_hit: HitInfo = null
var shots_fired := 0
var order_kind := ORD_NONE
var fire_mode := "AUTO"          # "AUTO" "BURST" "SEMI" (Player may set it; semi-only weapons ignore AUTO)
var speed_mult := 1.0            # country, gear set and special forces
var reload_mult := 1.0           # campaign upgrades
var reloading: bool:
	get: return _act == "reload"

# ---------- gore / ragdoll state (used by Gore) ----------
var rig: Node3D
var ragdolled := false
var gibbed := false
var rag_bodies: Array = []
var rag_joints: Array = []
var seg_severed: Array = []
var wound_n := 0
var dead_t := 0.0
var blast_frame := -1
var weapon_mesh: MeshInstance3D
var weapon_drop_body: RigidBody3D

# ---------- rig ----------
var hips: Node3D
var spine: Node3D
var chest: Node3D
var neck: Node3D
var aim: Node3D
var wpn: Node3D
var sh_l: Node3D
var el_l: Node3D
var sh_r: Node3D
var el_r: Node3D
var th_l: Node3D
var kn_l: Node3D
var th_r: Node3D
var kn_r: Node3D
var head_mi: MeshInstance3D
var helmet_mi: MeshInstance3D
var _stow_back: MeshInstance3D
var _stow_launcher: MeshInstance3D
var _stow_hip: MeshInstance3D
var _fp_hide: Array = []
var _hitboxes: Array = []
var _hb_rids: Array = []
var _col: CollisionShape3D
var _cap: CapsuleShape3D
var _built := false
var _wdata := {}

# ---------- motion ----------
var _wish := Vector3.ZERO
var _wish_t := 0.0
var _want_sprint := false
var _air_vy := 0.0
var _was_floor := true
var _eye_h := 1.62
var _phase := 0.0
var _rig_pitch := 0.0
var _hip_h := HIP_Y
var _wlow := 0.0
var _recoil := 0.0
var _flinch := 0.0
var _anim_t := 0.0
var _anim_skip := 0
var _anim_acc := 0.0
var _drag_dist := 0.0
var _bleed_t := 0.0
var _trigger_prev := false
var _fire_buf := 0.0
var _fire_buf_dir := Vector3.FORWARD
var _burst_left := 0
var _route: PackedVector3Array = PackedVector3Array()
var _route_i := 0
var _gar_door := Vector3.INF
var _gar_dir := Vector3.ZERO
var _fire_cd := 0.0
var _home := Vector3.ZERO

# ---------- actions ----------
var _act := ""
var _act_t := 0.0
var _act_total := 1.0
var _act_data := {}

# ---------- AI ----------
var _think_t := 0.0
var _los := false
var _react := 0.0
var _aim_err := 3.0
var _burst := 0
var _burst_pause := 0.0
var _threat_pos := Vector3.ZERO
var _threat_t := 0.0
var _hit_t := 0.0
var _task := ""
var _task_target = null
var _task_t := 0.0
var _nav_goal := Vector3.ZERO
var _nav_on := false
var _nav_sprint := false
var _nav_exact := false
var _in_cover := false
var _cover_cd := 0.0
var _nade_cd := 0.0
var _loot_cd := 0.0
var _stuck_t := 0.0
var _stuck_n := 0
var _stuck_pos := Vector3.ZERO
var _detour := Vector3.ZERO
var _detour_t := 0.0
var _avoid := Vector3.ZERO
var _avoid_hold := 0.0
var _avoid_side := 1.0
var _prog_best := 1e9
var _prog_t := 0.0
var _avoid_f := 0
var _gar_spot := Vector3.ZERO
var _gar_key := ""
var _gar_out := Vector3.ZERO
var _gar_wait := 0.0
var _gar_passed_door := true
var _board_heli = null
var _forced_target = null

# ======================================================================
# setup
# ======================================================================
static func spawn(t: int, r: int, sq: Squad, pos: Vector3, parent: Node = null) -> Soldier:
	var s := Soldier.new()
	s.setup(t, r, sq)
	var p: Node = parent if parent != null else U.root
	p.add_child(s)
	if s.is_inside_tree(): s.global_position = pos
	else: s.position = pos
	s._home = pos
	if Game.I != null and not Game.I.units.has(s): Game.I.add_unit(s)
	return s

func setup(t: int, r: int, sq: Squad) -> void:
	team = t
	role = r
	squad = sq
	kind = Unit.Kind.SOLDIER
	title = Defs.role_name(r)
	if sq != null and not sq.members.has(self): sq.members.append(self)
	skin = randi() % SoldierMesh.SKINS.size()
	body = BodyHealth.new()
	inventory = Inventory.new(self, body)
	inventory.setup_for_role(r)
	_refresh_weapons()
	_build()

func _ready() -> void:
	if inventory == null:
		inventory = Inventory.new(self, body)
		inventory.setup_for_role(role)
		_refresh_weapons()
	_build()
	collision_layer = U.L_UNIT
	collision_mask = U.L_WORLD | U.L_VEHICLE
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.45
	floor_stop_on_slope = true
	safe_margin = 0.02
	add_to_group("soldiers")
	_home = global_position
	_nade_cd = randf_range(6.0, 20.0)
	_think_t = randf() * 0.4
	yaw_deg = rad_to_deg(rotation.y)

func _piv(parent: Node3D, pos: Vector3, nm := "") -> Node3D:
	var n := U.pivot(parent, pos, nm)
	n.set_meta("pivot", true)
	return n

func _build() -> void:
	if _built: return
	_built = true
	seg_severed.resize(12); seg_severed.fill(false)
	rag_bodies.resize(12); rag_joints.resize(12)
	_cap = CapsuleShape3D.new()
	_cap.radius = 0.3
	_cap.height = 1.75
	_col = CollisionShape3D.new()
	_col.shape = _cap
	_col.position = Vector3(0, 0.875, 0)
	add_child(_col)
	rig = _piv(self, Vector3.ZERO, "Rig")
	hips = _piv(rig, Vector3(0, HIP_Y, 0), "Hips")
	spine = _piv(hips, Vector3(0, 0.04, 0), "Spine")
	chest = _piv(spine, Vector3(0, 0.22, 0), "Chest")
	neck = _piv(chest, Vector3(0, 0.31, 0), "Neck")
	aim = _piv(chest, Vector3(0, 0.25, 0), "Aim")
	wpn = _piv(aim, Vector3(-0.1, -0.05, 0.1), "Weapon")
	sh_l = _piv(chest, Vector3(0.2, 0.26, 0), "ShL")
	el_l = _piv(sh_l, Vector3(0, -UPPER, 0), "ElL")
	sh_r = _piv(chest, Vector3(-0.2, 0.26, 0), "ShR")
	el_r = _piv(sh_r, Vector3(0, -UPPER, 0), "ElR")
	th_l = _piv(hips, Vector3(0.1, -0.02, 0), "ThL")
	kn_l = _piv(th_l, Vector3(0, -0.44, 0), "KnL")
	th_r = _piv(hips, Vector3(-0.1, -0.02, 0), "ThR")
	kn_r = _piv(th_r, Vector3(0, -0.44, 0), "KnR")
	# meshes
	SoldierMesh.instance(hips, SoldierMesh.pelvis(team, role))
	SoldierMesh.instance(spine, SoldierMesh.stomach(team, role))
	var chest_mi := SoldierMesh.instance(chest, SoldierMesh.chest(team, role), "gear")
	head_mi = SoldierMesh.instance(neck, SoldierMesh.head(team, skin), "skin")
	helmet_mi = SoldierMesh.instance(neck, SoldierMesh.helmet(team, role), "gear")
	var ua_l := SoldierMesh.instance(sh_l, SoldierMesh.upper_arm(team, true, role))
	var fa_l := SoldierMesh.instance(el_l, SoldierMesh.forearm(team, skin))
	var ua_r := SoldierMesh.instance(sh_r, SoldierMesh.upper_arm(team, false, role))
	var fa_r := SoldierMesh.instance(el_r, SoldierMesh.forearm(team, skin))
	SoldierMesh.instance(th_l, SoldierMesh.thigh(team))
	SoldierMesh.instance(kn_l, SoldierMesh.shin(team))
	SoldierMesh.instance(th_r, SoldierMesh.thigh(team))
	SoldierMesh.instance(kn_r, SoldierMesh.shin(team))
	weapon_mesh = MeshInstance3D.new()
	weapon_mesh.material_override = SoldierMesh.mat("metal")
	weapon_mesh.layers = 1 << (SoldierMesh.VIS_LAYER - 1)
	wpn.add_child(weapon_mesh)
	_stow_back = SoldierMesh.instance(chest, null, "metal", Vector3(0.02, 0.17, -0.22))
	_stow_back.rotation = Vector3(deg_to_rad(-90), 0, deg_to_rad(40))
	_stow_launcher = SoldierMesh.instance(chest, null, "metal", Vector3(-0.05, 0.1, -0.26))
	_stow_launcher.rotation = Vector3(deg_to_rad(-75), 0, deg_to_rad(-30))
	_stow_hip = SoldierMesh.instance(hips, null, "metal", Vector3(-0.2, -0.05, 0.0))
	_stow_hip.rotation = Vector3(deg_to_rad(100), 0, 0)
	_fp_hide = [head_mi, helmet_mi, ua_l, fa_l, ua_r, fa_r, weapon_mesh, chest_mi]
	# hitboxes
	_hitbox(neck, HitInfo.Part.HEAD, _sphere(0.125), Vector3(0, 0.13, 0.01))
	_hitbox(chest, HitInfo.Part.THORAX, _boxs(Vector3(0.42, 0.34, 0.29)), Vector3(0, 0.15, 0))
	_hitbox(spine, HitInfo.Part.STOMACH, _boxs(Vector3(0.36, 0.24, 0.25)), Vector3(0, 0.1, 0))
	_hitbox(hips, HitInfo.Part.STOMACH, _boxs(Vector3(0.36, 0.2, 0.25)), Vector3(0, -0.04, 0))
	_hitbox(sh_l, HitInfo.Part.LARM, _capsule(0.065, 0.34), Vector3(0, -0.15, 0))
	_hitbox(el_l, HitInfo.Part.LARM, _capsule(0.055, 0.36), Vector3(0, -0.17, 0))
	_hitbox(sh_r, HitInfo.Part.RARM, _capsule(0.065, 0.34), Vector3(0, -0.15, 0))
	_hitbox(el_r, HitInfo.Part.RARM, _capsule(0.055, 0.36), Vector3(0, -0.17, 0))
	_hitbox(th_l, HitInfo.Part.LLEG, _capsule(0.085, 0.48), Vector3(0, -0.21, 0))
	_hitbox(kn_l, HitInfo.Part.LLEG, _capsule(0.07, 0.5), Vector3(0, -0.24, 0.02))
	_hitbox(th_r, HitInfo.Part.RLEG, _capsule(0.085, 0.48), Vector3(0, -0.21, 0))
	_hitbox(kn_r, HitInfo.Part.RLEG, _capsule(0.07, 0.5), Vector3(0, -0.24, 0.02))
	_refresh_weapon_visuals()

func _sphere(r: float) -> Shape3D:
	var s := SphereShape3D.new(); s.radius = r; return s
func _boxs(sz: Vector3) -> Shape3D:
	var s := BoxShape3D.new(); s.size = sz; return s
func _capsule(r: float, h: float) -> Shape3D:
	var s := CapsuleShape3D.new(); s.radius = r; s.height = h; return s

func _hitbox(parent: Node3D, part: int, shape: Shape3D, pos: Vector3) -> void:
	var a := Area3D.new()
	a.collision_layer = U.L_HITBOX
	a.collision_mask = 0
	a.monitoring = false
	a.monitorable = true
	a.set_meta("unit", self)
	a.set_meta("part", part)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = pos
	a.add_child(cs)
	parent.add_child(a)
	_hitboxes.append(a)
	_hb_rids.append(a.get_rid())

## Ragdoll description used by Gore: {node, parent, size, center, mass, kind}
func rag_segments() -> Array:
	return [
		{node = hips, parent = -1, size = Vector3(0.34, 0.22, 0.22), center = Vector3(0, -0.03, 0), mass = 12.0, kind = "root"},
		{node = spine, parent = 0, size = Vector3(0.32, 0.22, 0.2), center = Vector3(0, 0.11, 0), mass = 9.0, kind = "spine"},
		{node = chest, parent = 1, size = Vector3(0.4, 0.32, 0.26), center = Vector3(0, 0.15, 0), mass = 18.0, kind = "spine"},
		{node = neck, parent = 2, size = Vector3(0.2, 0.26, 0.22), center = Vector3(0, 0.13, 0), mass = 5.0, kind = "neck"},
		{node = sh_l, parent = 2, size = Vector3(0.11, 0.3, 0.11), center = Vector3(0, -0.15, 0), mass = 2.5, kind = "shoulder"},
		{node = el_l, parent = 4, size = Vector3(0.1, 0.32, 0.1), center = Vector3(0, -0.16, 0), mass = 2.0, kind = "elbow"},
		{node = sh_r, parent = 2, size = Vector3(0.11, 0.3, 0.11), center = Vector3(0, -0.15, 0), mass = 2.5, kind = "shoulder"},
		{node = el_r, parent = 6, size = Vector3(0.1, 0.32, 0.1), center = Vector3(0, -0.16, 0), mass = 2.0, kind = "elbow"},
		{node = th_l, parent = 0, size = Vector3(0.15, 0.44, 0.15), center = Vector3(0, -0.22, 0), mass = 8.0, kind = "hip"},
		{node = kn_l, parent = 8, size = Vector3(0.12, 0.46, 0.14), center = Vector3(0, -0.23, 0.02), mass = 5.0, kind = "knee"},
		{node = th_r, parent = 0, size = Vector3(0.15, 0.44, 0.15), center = Vector3(0, -0.22, 0), mass = 8.0, kind = "hip"},
		{node = kn_r, parent = 10, size = Vector3(0.12, 0.46, 0.14), center = Vector3(0, -0.23, 0.02), mass = 5.0, kind = "knee"},
	]

# ======================================================================
# Unit overrides
# ======================================================================
func aim_point() -> Vector3:
	if body.downed or stance == PRONE:
		return global_position + Vector3(0, 0.25, 0) + U.dir_yaw(yaw_deg) * (0.35 if stance == PRONE and not body.downed else -0.35)
	return global_position + Vector3(0, 1.3 if stance == STAND else 0.95, 0)

func radius() -> float: return 0.45

func is_downed() -> bool: return alive and body.downed

func in_pain() -> bool: return alive and body.in_pain()

func is_lootable() -> bool:
	return not alive and inventory != null and not inventory.is_empty() and not is_queued_for_deletion()

func loot_title() -> String:
	return "%s (%s)" % [Defs.role_name(role), Defs.TEAM_NAMES[team]]

func current_weapon():
	if weapons.is_empty(): return null
	return weapons[clampi(weapon_idx, 0, weapons.size() - 1)]

# ======================================================================
# player-control API
# ======================================================================
## World-space wish direction (length <= 1). Call every frame while possessed.
func move_input(dir_world: Vector3, sprint: bool, _dt: float) -> void:
	var d := Vector3(dir_world.x, 0.0, dir_world.z)
	if d.length() > 1.0: d = d.normalized()
	_wish = d
	_wish_t = 0.15
	_want_sprint = sprint

## Climb onto or vault over whatever stands in front (0.45 to 2.1 m). True when the climb starts.
var _mant_t := -1.0
var _mant_len := 0.6
var _mant_a := Vector3.ZERO
var _mant_b := Vector3.ZERO
var _mant_top := 0.0

func try_mantle(dir: Vector3, max_h := 2.1) -> bool:
	if not alive or body.downed or vehicle != null or dragging != null or _mant_t >= 0.0 or knocked_t > 0.0 or stamina < 8.0: return false
	dir = U.flat(dir)
	if dir.length() < 0.1: return false
	dir = dir.normalized()
	var o := global_position
	var mask := U.L_WORLD | U.L_VEHICLE
	var wall := {}
	for h in [0.55, 1.0, 1.5]:
		var r := U.ray(o + Vector3(0, h, 0), o + Vector3(0, h, 0) + dir * 1.05, mask, [get_rid()])
		if not r.is_empty() and r.normal.y < 0.5 and (wall.is_empty() or r.position.distance_to(o) < wall.position.distance_to(o)): wall = r
	if wall.is_empty(): return false
	var reach := U.flat(wall.position - o).length()
	var tp := o + dir * (reach + 0.22)
	# highest free ledge we can reach
	var top := {}
	for up in [2.5, 2.0, 1.7, 1.2]:
		if U.ray(tp + Vector3(0, up, 0), tp + Vector3(0, up + 0.05, 0), mask).is_empty() and U.ray(o + Vector3(0, up, 0), tp + Vector3(0, up, 0), mask, [get_rid()]).is_empty():
			var q := U.ray(tp + Vector3(0, up, 0), tp + Vector3(0, 0.3, 0), mask)
			if not q.is_empty() and q.normal.y > 0.7:
				top = q
				break
	if top.is_empty(): return false
	var hgt: float = top.position.y - o.y
	if hgt < 0.45 or hgt > max_h: return false
	var p: Vector3 = top.position
	if not U.ray(p + Vector3(0, 0.1, 0), p + Vector3(0, 0.85, 0), mask).is_empty(): return false
	# is there free ground right behind it? then go over (low walls, sandbags, window sills)
	var over := p + dir * 0.95
	var to := p + dir * 0.2
	if U.ray(p + Vector3(0, 0.45, 0), over + Vector3(0, 0.45, 0), mask).is_empty():
		var g := U.ray(over + Vector3(0, 0.45, 0), over - Vector3(0, 2.6, 0), mask)
		if not g.is_empty() and g.position.y < p.y - 0.35 and U.ray(g.position + Vector3(0, 0.1, 0), g.position + Vector3(0, 1.2, 0), mask).is_empty(): to = g.position
	if to.y > p.y - 0.3 and not U.ray(to + Vector3(0, 0.1, 0), to + Vector3(0, 1.15, 0), mask).is_empty(): return false
	_mant_a = o
	_mant_b = to + Vector3(0, 0.03, 0)
	_mant_top = p.y
	_mant_len = (0.38 + 0.24 * hgt) / maxf(body.move_mult(), 0.5)
	_mant_t = 0.0
	stamina = maxf(0.0, stamina - 5.0 - 4.0 * hgt)
	velocity = Vector3.ZERO
	if stance == PRONE:
		stance = CROUCH
		_apply_stance_shape()
	if FX.I != null: FX.I.sound(Defs.Snd.STEP, o, 1.0, 0.8)
	return true

func mantling() -> bool: return _mant_t >= 0.0

func _mantle_tick(dt: float) -> void:
	_mant_t += dt / _mant_len
	var k := clampf(_mant_t, 0.0, 1.0)
	var top := maxf(_mant_top + 0.04, maxf(_mant_a.y, _mant_b.y))
	var y := lerpf(_mant_a.y, top, smoothstep(0.0, 0.55, k)) if k < 0.6 else lerpf(top, _mant_b.y, pow((k - 0.6) / 0.4, 2.0))
	var h := smoothstep(0.35, 1.0, k)
	global_position = Vector3(lerpf(_mant_a.x, _mant_b.x, h), y, lerpf(_mant_a.z, _mant_b.z, h))
	velocity = Vector3.ZERO
	_air_vy = 0.0
	_air_top = -INF
	if k >= 1.0:
		_mant_t = -1.0
		if stance == STAND and not _can_rise(STAND):
			stance = CROUCH
			_apply_stance_shape()
		if FX.I != null: FX.I.sound(Defs.Snd.STEP, global_position, 1.2, 0.7)

func jump() -> void:
	if not alive or body.downed or vehicle != null or dragging != null: return
	if stance != STAND:
		set_stance(STAND)
		return
	if is_on_floor() and stamina > 12.0 and knocked_t <= 0.0:
		velocity.y = 4.6
		stamina -= 12.0

func set_stance(s: int) -> void:
	if not alive or body.downed or knocked_t > 0.0: return
	s = clampi(s, STAND, PRONE)
	if s == stance: return
	if s < stance and not _can_rise(s): return
	stance = s
	_apply_stance_shape()

func _can_rise(s: int) -> bool:
	var h: float = [1.75, 1.2, 0.64][s]
	var r := U.ray(global_position + Vector3(0, 0.5, 0), global_position + Vector3(0, h + 0.05, 0), U.L_WORLD)
	return r.is_empty()

func _apply_stance_shape() -> void:
	if _cap == null: return
	var lying := body.downed or stance == PRONE
	var h := 0.64 if lying else (1.2 if stance == CROUCH else 1.75)
	_cap.height = h
	_col.position = Vector3(0, h * 0.5, 0)

## Fire (held = trigger down this frame). aim_dir is the world direction (camera forward).
func fire_trigger(held: bool, aim_dir: Vector3) -> bool:
	var did := false
	var s = current_weapon()
	var edge := held and not _trigger_prev
	_fire_buf_dir = aim_dir
	if s != null:
		var mode := fire_mode if s.w.auto else "SEMI"
		if edge and mode == "BURST": _burst_left = 3
		if held and mode == "AUTO":
			did = _shoot(aim_dir, true)
		elif edge or _burst_left > 0 or (_fire_buf > 0.0 and mode != "AUTO"):
			did = _shoot(aim_dir, true)
			if did:
				_fire_buf = 0.0
				if _burst_left > 0: _burst_left -= 1
			elif edge:
				_fire_buf = 0.15      # buffered click: fires as soon as the cool-down ends
		if edge and not did and s.loaded <= 0:
			_burst_left = 0
			if FX.I != null: FX.I.sound(Defs.Snd.CLICK, global_position, 0.6)
	_trigger_prev = held
	return did

func is_reloading() -> bool: return _act == "reload"
func ammo_in_mag() -> int:
	var s = current_weapon()
	return 0 if s == null else s.loaded
func ammo_spare() -> int:
	var s = current_weapon()
	return 0 if s == null else s.mags * s.w.mag

## Short line for the FPS HUD about what this soldier is doing / needs.
func prompt_text() -> String:
	if body.downed:
		if dragged_by != null: return "Being dragged to cover"
		return "DOWNED  -  bleeding out in %d s  (bandage / tourniquet yourself, wait for a medic)" % int(body.downed_t)
	if dragging != null: return "Dragging %s  -  release to treat" % dragging.title
	match _act:
		"reload": return "Reloading"
		"med": return "Treating (%s)" % _act_data.get("kind", "")
		"loot": return "Searching"
		"throw": return "Throwing"
	if body.heavy_limb() >= 0 and inventory.has_med("tourniquet"): return "Heavy bleeding  -  use a tourniquet"
	if body.light_count() > 0 and inventory.has_med("bandage"): return "Bleeding  -  bandage"
	return ""

## Campaign upgrades: {"armor": 0..3 (+1 vest class each), "reload": 0..3 (-10% each), "medic": 0..2 (extra meds)}
func apply_upgrades(d: Dictionary) -> void:
	var a := int(d.get("armor", 0))
	if a > 0 and body != null:
		body.set_armor(mini(6, maxi(body.armor_class, 2) + a))
	reload_mult = 1.0 - 0.1 * clampi(int(d.get("reload", 0)), 0, 3)
	var m := int(d.get("medic", 0))
	if m > 0 and inventory != null:
		inventory.meds["bandage"] = int(inventory.meds["bandage"]) + m
		inventory.meds["tourniquet"] = int(inventory.meds["tourniquet"]) + 1
		if role == Defs.Role.MEDIC: inventory.meds["medkit"] = int(inventory.meds["medkit"]) + m

func can_fire() -> bool:
	return alive and not body.downed and vehicle == null and dragging == null and _act == "" \
		and knocked_t <= 0.0 and not sprinting and dragged_by == null

func start_reload() -> bool:
	var s = current_weapon()
	if s == null or _act != "" or not alive or vehicle != null: return false
	if s.loaded >= s.w.mag or s.mags <= 0: return false
	if body.downed or dragging != null: return false
	_start_act("reload", s.w.reload * body.reload_mult() * reload_mult, {slot = s})
	ads = false
	if FX.I != null: FX.I.sound(Defs.Snd.RELOAD, global_position, 0.7)
	call_out("reload", 0.45)
	return true

func switch_weapon(i: int) -> bool:
	if not alive or body.downed or i < 0 or i >= weapons.size() or i == weapon_idx: return false
	if _act != "" and _act != "reload": return false
	_cancel_act()
	_start_act("switch", 0.65, {to = i})
	ads = false
	return true

## Throw along dir (camera forward). smoke = true throws a smoke grenade.
func throw_grenade(dir: Vector3, smoke := false) -> bool:
	var d := dir.normalized()
	var vel := d * 15.0 + Vector3(0, 2.5, 0) + velocity * 0.5
	return _throw(vel, smoke)

func _throw(vel: Vector3, smoke: bool) -> bool:
	if not alive or body.downed or _act != "" or vehicle != null or dragging != null or knocked_t > 0.0: return false
	if smoke and inventory.smokes <= 0: return false
	if not smoke and inventory.frags <= 0: return false
	_start_act("throw", 0.95, {vel = vel, smoke = smoke, released = false})
	call_out("grenade")
	ads = false
	return true

## kind: "bandage" "tourniquet" "splint" "medkit" "painkillers"; target null = self.
func use_med(kind: String, target_soldier = null) -> bool:
	var t = self if target_soldier == null else target_soldier
	if not alive or vehicle != null or _act != "" or knocked_t > 0.0: return false
	if not MED_TIME.has(kind) or not inventory.has_med(kind): return false
	if t == null or not is_instance_valid(t) or not t.alive: return false
	if t != self and global_position.distance_to(t.global_position) > 2.4: return false
	if body.downed and (t != self or not (kind == "bandage" or kind == "tourniquet")): return false
	if not t.body.needs(kind): return false
	var time: float = MED_TIME[kind]
	if kind == "medkit" and t.body.downed: time = 7.0
	if body.arm_broken(): time *= 1.3
	stop_drag()
	_start_act("med", time, {kind = kind, target = t})
	ads = false
	return true

## Grab a downed teammate (or any downed soldier) and drag them.
func start_drag(other) -> bool:
	if other == null or not is_instance_valid(other) or other == self or not (other is Soldier): return false
	if not alive or body.downed or vehicle != null or dragging != null: return false
	if not other.alive or not other.body.downed or other.dragged_by != null: return false
	if global_position.distance_to(other.global_position) > 2.6: return false
	_cancel_act()
	dragging = other
	other.dragged_by = self
	add_collision_exception_with(other)
	other.add_collision_exception_with(self)
	ads = false
	if stance == PRONE: set_stance(CROUCH)
	return true

func stop_drag() -> void:
	if dragging != null and is_instance_valid(dragging):
		dragging.dragged_by = null
		remove_collision_exception_with(dragging)
		dragging.remove_collision_exception_with(self)
		dragging.velocity = Vector3.ZERO
	dragging = null

func eye_position() -> Vector3:
	var p := global_position + Vector3(0, _eye_h, 0)
	if body.downed:
		p += U.dir_yaw(yaw_deg) * -0.65
	elif stance == PRONE:
		p += U.dir_yaw(yaw_deg) * 0.7
	if absf(lean) > 0.01 and not body.downed:
		p += U.dir_yaw(yaw_deg - 90.0) * lean * (0.38 if stance != PRONE else 0.2) - Vector3(0, absf(lean) * 0.08, 0)
	return p

## Aim direction from yaw/pitch.
func aim_dir() -> Vector3: return U.dir_yaw_pitch(yaw_deg, pitch_deg)

func muzzle_position() -> Vector3:
	if weapon_mesh != null and is_instance_valid(weapon_mesh) and _wdata.has("muzzle"):
		return weapon_mesh.global_transform * Vector3(_wdata.muzzle)
	return eye_position() + aim_dir() * 0.6

func on_possess() -> void:
	possessed = true
	_wish = Vector3.ZERO
	_nav_on = false
	_task = ""
	for mi in _fp_hide:
		if mi != null and is_instance_valid(mi): mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	if ring != null: ring.visible = false

func on_release() -> void:
	possessed = false
	ads = false
	lean = 0.0
	_wish = Vector3.ZERO
	sprinting = false
	for mi in _fp_hide:
		if mi != null and is_instance_valid(mi): mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if ring != null: ring.visible = selected

# ---------- vehicles ----------
func enter_vehicle(v) -> void:
	if not alive or v == null: return
	stop_drag()
	if dragged_by != null and is_instance_valid(dragged_by): dragged_by.stop_drag()
	_cancel_act()
	vehicle = v
	visible = true
	velocity = Vector3.ZERO
	stance = STAND
	ads = false
	_nav_on = false
	has_goal = false
	order_kind = ORD_NONE
	_release_claims()
	_col.set_deferred("disabled", true)
	for a in _hitboxes:
		if is_instance_valid(a): a.collision_layer = 0

func exit_vehicle(pos: Vector3) -> void:
	if vehicle == null: return
	vehicle = null
	visible = true
	global_position = pos
	velocity = Vector3.ZERO
	_air_vy = 0.0
	_air_top = -INF
	_col.set_deferred("disabled", false)
	for a in _hitboxes:
		if is_instance_valid(a): a.collision_layer = U.L_HITBOX

func _ride_tick(_dt: float) -> void:
	if not is_instance_valid(vehicle):
		var p := global_position
		vehicle = null
		exit_vehicle(p)
		return
	if not vehicle.has_method("seat_transform"):
		var p2: Vector3 = vehicle.global_position
		if vehicle.has_method("seat_position"): p2 = vehicle.seat_position(self)
		global_position = p2
	yaw_deg = rad_to_deg(global_rotation.y)
	if not vehicle.alive:
		var v = vehicle
		exit_vehicle(v.global_position + Vector3(randf_range(-2, 2), 0.5, randf_range(-2, 2)))
		apply_blast(v.global_position, 7.0, 260.0, null)

# ---------- looting ----------
func drop_weapon_pickup(slot) -> WeaponPickup:
	var p := WeaponPickup.spawn(slot, global_position + Vector3(0, 1.0, 0) + U.dir_yaw(yaw_deg) * 0.4,
		velocity + U.dir_yaw(yaw_deg) * 1.5 + Vector3(0, 1.0, 0))
	return p

func on_inventory_changed() -> void:
	_refresh_weapons()
	if not alive and inventory.slots[Inventory.SLOT_PRIMARY] == null and weapon_drop_body != null and is_instance_valid(weapon_drop_body):
		weapon_drop_body.queue_free()
		weapon_drop_body = null

## Nearest dead body or weapon pickup with loot within radius (or null).
static func lootable_near(pos: Vector3, rad := 2.5, exclude = null) -> Node3D:
	if U.root == null or not U.root.is_inside_tree(): return null
	var best: Node3D = null
	var bd := rad * rad
	for n in U.root.get_tree().get_nodes_in_group("lootable"):
		if n == exclude or not is_instance_valid(n) or not n.is_lootable(): continue
		var d: float = n.global_position.distance_squared_to(pos)
		if d < bd:
			bd = d
			best = n
	return best

func _refresh_weapons() -> void:
	if inventory == null: return
	var cur = current_weapon()
	weapons = inventory.weapon_list()
	var i := weapons.find(cur)
	weapon_idx = i if i >= 0 else 0
	if _built: _refresh_weapon_visuals()

func _refresh_weapon_visuals() -> void:
	if weapon_mesh == null or not is_instance_valid(weapon_mesh): return
	var cur = current_weapon()
	if cur == null or not alive:
		weapon_mesh.mesh = null
		_wdata = {}
	else:
		_wdata = SoldierMesh.weapon(cur.w)
		weapon_mesh.mesh = _wdata.mesh
	var prim = inventory.slots[Inventory.SLOT_PRIMARY]
	var pist = inventory.slots[Inventory.SLOT_SECONDARY]
	var lau = inventory.slots[Inventory.SLOT_LAUNCHER]
	if _stow_back != null and is_instance_valid(_stow_back):
		_stow_back.mesh = SoldierMesh.weapon(prim.w).mesh if prim != null and prim != cur else null
	if _stow_launcher != null and is_instance_valid(_stow_launcher):
		_stow_launcher.mesh = SoldierMesh.weapon(lau.w).mesh if lau != null and lau != cur else null
	if _stow_hip != null and is_instance_valid(_stow_hip):
		_stow_hip.mesh = SoldierMesh.weapon(pist.w).mesh if pist != null and pist != cur else null

# ======================================================================
# orders
# ======================================================================
func order_move(p: Vector3) -> void:
	order_move_exact(p + _formation_offset(p))

func order_move_exact(p: Vector3) -> void:
	tac = ""
	super.order_move(p)
	order_kind = ORD_MOVE
	hunt = false
	rush = false
	_hunt_c = 0.0
	_forced_target = null
	_release_gar()
	_task = "" if _task == "cover" else _task
	_in_cover = false
	_nav_to(p, false, true)
	_stuck_n = 0

func order_attack(u) -> void:
	super.order_attack(u)
	_forced_target = u
	_forced_squad = u.squad if u is Soldier else null
	order_kind = ORD_ATTACK
	_release_gar()
	_react = randf_range(0.3, 0.7)

## Move and fight: stop to shoot whenever an enemy is in range, then push on.
func order_advance(p: Vector3) -> void:
	order_move_exact(p)
	hunt = true

## Run there and do not stop.
func order_rush(p: Vector3) -> void:
	order_move_exact(p)
	rush = true
	_nav_to(p, true, true)

func order_follow(u) -> void:
	order_stop()
	order_kind = ORD_FOLLOW
	_lead_u = u

const ORD_FOLLOW := 20
var hunt := false
var rush := false
var _hunt_c := 0.0
var _lead_u = null
var _forced_squad = null

func _next_in(sq):
	if sq == null: return null
	var best = null
	var bd := 70.0
	for m in sq.alive_members():
		if m.body.downed: continue
		var d: float = m.global_position.distance_to(global_position)
		if d < bd: bd = d; best = m
	return best

func order_stop() -> void:
	super.order_stop()
	order_kind = ORD_NONE
	_forced_target = null
	_nav_on = false
	_release_gar()

## Send the soldier to a free window spot of a building (World.building_spots()).
func order_garrison(building) -> bool:
	_release_gar()
	order_kind = ORD_GARRISON
	_in_cover = false
	var spots: Array = []
	if World.I != null and World.I.has_method("building_spots"):
		spots = World.I.building_spots()
	var best = null
	var bd := 1e18
	for sp in spots:
		if typeof(sp) != TYPE_DICTIONARY or sp.get("building") != building: continue
		var key := _spot_key(sp.pos)
		if _gar_claims.has(key) and is_instance_valid(_gar_claims[key]) and _gar_claims[key] != self and _gar_claims[key].alive: continue
		var d: float = global_position.distance_squared_to(sp.pos)
		if d < bd:
			bd = d; best = sp
	if best == null:
		if building != null and building is Node3D:
			order_move(building.global_position)
		return false
	_gar_spot = best.pos
	_gar_door = best.get("door", Vector3.INF)
	_gar_dir = best.get("dir", Vector3.ZERO)
	_gar_passed_door = _gar_door == Vector3.INF or building.door_in.size() == building.doors.size() or U.flat(_gar_door - global_position).length() < 1.5
	_gar_key = _spot_key(best.pos)
	_gar_wait = 0.0
	_gar_claims[_gar_key] = self
	var c: Vector3 = building.global_position if building is Node3D else _gar_spot
	_gar_out = U.flat(_gar_spot - c).normalized()
	if _gar_dir != Vector3.ZERO and U.flat(_gar_dir).length() > 0.1: _gar_out = U.flat(_gar_dir).normalized()
	has_goal = true
	move_goal = _gar_spot
	_nav_to(_gar_spot, false, true)
	_stuck_n = 0
	return true

## Fall back to the team base.
func order_retreat() -> void:
	_release_gar()
	order_kind = ORD_RETREAT
	_forced_target = null
	_task = ""
	_in_cover = false
	var base := _home
	if World.I != null and World.BASES.size() > team:
		var b: Vector2 = World.BASES[team]
		base = Vector3(b.x, global_position.y, b.y)
		var r := U.ray(Vector3(b.x, 300, b.y), Vector3(b.x, -100, b.y), U.L_WORLD)
		if not r.is_empty(): base = r.position
	base += _formation_offset(base) * 0.6
	move_goal = base
	has_goal = true
	_nav_to(base, true, false)
	if inventory.smokes > 0 and _threat_t > 0.0 and randf() < 0.5:
		var to := _threat_pos - global_position
		_throw(U.flat(to).normalized() * 9.0 + Vector3(0, 4, 0), true)

## Walk to a heli and get in (calls heli.board(self)).
func order_board(heli) -> void:
	_release_gar()
	order_kind = ORD_BOARD
	_board_heli = heli
	if heli != null and is_instance_valid(heli):
		_nav_to(heli.global_position, true, true)

func _spot_key(p: Vector3) -> String: return "%d_%d_%d" % [int(p.x * 4), int(p.y * 4), int(p.z * 4)]

func _release_gar() -> void:
	if _gar_key != "" and _gar_claims.get(_gar_key) == self: _gar_claims.erase(_gar_key)
	_gar_key = ""

func _release_claims() -> void:
	_release_gar()
	if _task_target != null:
		var k: int = _task_target.get_instance_id() if is_instance_valid(_task_target) else 0
		if _med_claims.get(k) == self: _med_claims.erase(k)
	_task = ""
	_task_target = null

func _formation_offset(p: Vector3) -> Vector3:
	if squad == null: return Vector3.ZERO
	var idx: int = squad.members.find(self)
	if idx <= 0: return Vector3.ZERO
	var lead = _squad_leader()
	var from: Vector3 = lead.global_position if lead != null and is_instance_valid(lead) and lead != self else global_position
	var f := U.flat(p - from)
	f = f.normalized() if f.length() > 0.5 else U.dir_yaw(yaw_deg)
	var r := Vector3(-f.z, 0, f.x)
	var offs := [Vector2(0, 0), Vector2(-3, -2.5), Vector2(3, -2.5), Vector2(-5.5, -5), Vector2(5.5, -5), Vector2(0, -5),
		Vector2(-8, -7.5), Vector2(8, -7.5), Vector2(-3, -8), Vector2(3, -8)]
	var o: Vector2 = offs[idx % offs.size()] * (1.0 + 0.4 * int(idx / offs.size()))
	return r * o.x + f * o.y

# ======================================================================
# damage
# ======================================================================
func take_hit(h: HitInfo) -> void:
	if boosted(): h.damage *= 0.6
	if h == null: return
	if not alive:
		if ragdolled: Gore.corpse_hit(self, h)
		return
	if h.part == HitInfo.Part.NONE or h.part < 0: h.part = _part_from_point(h.point)
	last_hit = h
	if h.source != null and is_instance_valid(h.source) and h.source != self: set("last_attacker", h.source)
	var res := body.apply(h)
	if h.weapon == Defs.FLAMETHROWER: ignite(h.source)
	elif vehicle == null:
		var pn := _part_node(h.part, h.point)
		Gore.bullet_hit(self, pn, h, res == "blocked")
		if h.part == HitInfo.Part.HEAD and res == "blocked" and body.helmet_dur <= 0.0 and helmet_mi != null:
			_knock_helmet(h.dir)
	_flinch = 1.0
	_hit_t = 4.0
	suppress(0.45, h.point - h.dir * 20.0)
	if h.source != null and is_instance_valid(h.source):
		_threat_pos = h.source.global_position
		_threat_t = 8.0
		if not possessed and (target == null or not _los) and h.source is Unit and h.source.team != team:
			target = h.source
	damaged.emit(h)
	# many hits in one limb, or the shot that kills, can take it off too
	if res != "blocked" and not h.explosive and h.damage >= 25.0 and h.damage < 95.0 and h.part != HitInfo.Part.THORAX and h.part != HitInfo.Part.STOMACH:
		_limb_dmg[h.part] = float(_limb_dmg.get(h.part, 0.0)) + h.damage
		if (_limb_dmg[h.part] > 130.0 and randf() < 0.55) or (body.dead and h.damage >= 45.0 and randf() < 0.3): _sever_part(h.part, h.point, h.dir, maxf(h.damage, 100.0 if body.dead else 0.0))
	# big rounds tear limbs and heads off
	if res != "blocked" and h.damage >= 95.0 and h.part != HitInfo.Part.THORAX and h.part != HitInfo.Part.STOMACH:
		var chance := clampf((h.damage - 80.0) / 160.0, 0.12, 0.85)
		if h.part == HitInfo.Part.HEAD: chance *= 0.8
		if randf() < chance:
			_sever_part(h.part, h.point, h.dir, h.damage)
	_after_damage(h, h.explosive and h.damage >= 350.0, h.point)

var _limb_dmg := {}
var burn_t := 0.0
var _burn_tick := 0.0
var _burn_src = null
var _burn_fx: CPUParticles3D
static var _char_mat: StandardMaterial3D

## Set on fire: keeps burning for a few seconds, AI soldiers panic and run.
func ignite(src) -> void:
	burn_t = 4.5
	_burn_src = src
	if _burn_fx != null or FX.I == null: return
	_burn_fx = CPUParticles3D.new()
	_burn_fx.amount = 22
	_burn_fx.lifetime = 0.6
	_burn_fx.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(0.45, 0.6)
	_burn_fx.mesh = q
	_burn_fx.material_override = CombatFlame.solid_fire()
	_burn_fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_burn_fx.emission_sphere_radius = 0.32
	_burn_fx.direction = Vector3.UP
	_burn_fx.spread = 18.0
	_burn_fx.gravity = Vector3(0, 2.5, 0)
	_burn_fx.initial_velocity_min = 0.8
	_burn_fx.initial_velocity_max = 2.0
	_burn_fx.angle_max = 360.0
	_burn_fx.color = Color(1.5, 0.5, 0.08, 0.85)
	_burn_fx.position = Vector3(0, 0.95, 0)
	add_child(_burn_fx)

func _burn(dt: float) -> void:
	burn_t -= dt
	_burn_tick -= dt
	if _burn_tick <= 0.0 and alive:
		_burn_tick = 0.4
		var src = _burn_src if _burn_src != null and is_instance_valid(_burn_src) else null
		var h := HitInfo.make(aim_point(), Vector3.UP, 9.0, src)
		h.pen = 100.0
		h.part = HitInfo.Part.THORAX if randf() < 0.5 else HitInfo.Part.STOMACH
		body.apply(h)
		_flinch = maxf(_flinch, 0.7)
		_after_damage(h, false, aim_point())
		if not alive and src != null and Player.I != null and Player.I.unit == src: Player.I.on_hit_confirmed(self, true, false)
	if burn_t <= 0.0 and _burn_fx != null:
		_burn_fx.emitting = false
		var f := _burn_fx
		_burn_fx = null
		get_tree().create_timer(1.0).timeout.connect(func(): if is_instance_valid(f): f.queue_free())

func _charred() -> void:
	if _char_mat == null:
		_char_mat = StandardMaterial3D.new()
		_char_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_char_mat.albedo_color = Color(0.025, 0.02, 0.018, 0.82)
		_char_mat.roughness = 1.0
	for m in find_children("*", "MeshInstance3D", true, false):
		if not m.has_meta("gore"): m.material_overlay = _char_mat

func _after_damage(h: HitInfo, gib: bool, center: Vector3) -> void:
	if body.dead:
		_kill(h, gib, center)
	elif body.downed and not _was_down:
		_enter_downed()

var _was_down := false

func suppress(amount: float, from := Vector3.ZERO) -> void:
	if not alive: return
	var k := 1.0
	if order_kind == ORD_RETREAT: k = 0.4
	if _in_cover: k *= 0.6
	if boosted(): k *= 0.35
	suppression = minf(1.6, suppression + amount * k * Nations.mod(team, "nerve"))
	if from != Vector3.ZERO:
		_threat_pos = from
		_threat_t = maxf(_threat_t, 6.0)

func apply_blast(pos: Vector3, rad: float, damage: float, src) -> void:
	var fr := Engine.get_physics_frames()
	if blast_frame == fr: return
	blast_frame = fr
	if not alive:
		if ragdolled: Gore.corpse_blast(self, pos, rad, damage)
		return
	if vehicle != null: return
	var c := global_position + Vector3(0, 0.9 if stance == STAND and not body.downed else 0.4, 0)
	var d := c.distance_to(pos)
	if d > rad:
		if d < rad * 2.5: suppress(0.6 * (1.0 - d / (rad * 2.5)), pos)
		return
	var f := 1.0 - d / rad
	var covered := not U.ray(pos + Vector3(0, 0.25, 0), c, U.L_WORLD).is_empty()
	if covered: f *= 0.3
	if stance == PRONE or body.downed: f *= 0.65
	var total := damage * pow(f, 1.4) * (0.55 if boosted() else 1.0)
	var away := c - pos
	away.y = maxf(away.y, 0.25)
	away = away.normalized()
	var n := 2 + int(f * 6.0)
	var summary := HitInfo.make(c, away, total, src)
	summary.explosive = true
	summary.pen = 25.0
	summary.part = HitInfo.Part.THORAX
	last_hit = summary
	if src != null and is_instance_valid(src) and src != self: set("last_attacker", src)
	var weights := [0.08, 0.2, 0.15, 0.1, 0.1, 0.18, 0.19]
	for i in n:
		var r := randf()
		var part := 1
		for k in 7:
			r -= weights[k]
			if r <= 0.0:
				part = k
				break
		var hh := HitInfo.make(c, away, total / n * randf_range(0.7, 1.3), src)
		hh.explosive = true
		hh.pen = 25.0
		hh.part = part
		body.apply(hh)
		if i < 3 and total > 15.0:
			var pn := _part_node(part, c)
			if pn != null:
				Gore.wound(self, pn, pn.global_position + Vector3(randf_range(-0.06, 0.06), randf_range(-0.15, 0.05), randf_range(-0.06, 0.06)), -away)
	if total > 10.0: Gore.spray(c, away + Vector3.UP * 0.5, clampf(total / 60.0, 0.6, 2.5))
	suppress(0.6 + f, pos)
	_hit_t = 5.0
	_flinch = 1.0
	# dismemberment
	var gib := false
	if total > 150.0 and d < rad * 0.5:
		gib = true
		body.kill("blown apart")
	elif total > 65.0:
		var tries := 1 + int(total / 120.0)
		for t in tries:
			if randf() < clampf((total - 55.0) / 220.0, 0.08, 0.75):
				var part: int = [HitInfo.Part.LARM, HitInfo.Part.RARM, HitInfo.Part.LLEG, HitInfo.Part.RLEG, HitInfo.Part.HEAD][randi() % (5 if total > 150.0 else 4)]
				_sever_part(part, c, away, total)
	# knock down + push
	if not body.dead and f > 0.25:
		knocked_t = maxf(knocked_t, 0.8 + f * 2.0)
		stance = PRONE
		_apply_stance_shape()
		_cancel_act()
	velocity += away * f * 6.0
	damaged.emit(summary)
	_after_damage(summary, gib, pos)
	if not alive and not gib and ragdolled and total > 85.0 and randf() < 0.45: Gore.sever(self, SEG_SPINE, away, 9.0 + total * 0.03)      # torn in half

## Explode.blast calls this on nodes in group "blastable" (dead soldiers join it): tears corpses apart.
func blast(pos: Vector3, br: float, power: float) -> int:
	if alive or not ragdolled: return 0
	var fr := Engine.get_physics_frames()
	if blast_frame == fr: return 0
	blast_frame = fr
	Gore.corpse_blast(self, pos, maxf(br * 3.2, 3.0), power / 1.5)
	return 0

func _sever_part(part: int, point: Vector3, dir: Vector3, dmg: float) -> void:
	if not alive: return
	var seg := -1
	match part:
		HitInfo.Part.HEAD: seg = SEG_HEAD
		HitInfo.Part.LARM: seg = SEG_UARM_L if (randf() < 0.5 or point.distance_to(el_l.global_position) > point.distance_to(sh_l.global_position)) else SEG_FARM_L
		HitInfo.Part.RARM: seg = SEG_UARM_R if (randf() < 0.5 or point.distance_to(el_r.global_position) > point.distance_to(sh_r.global_position)) else SEG_FARM_R
		HitInfo.Part.LLEG: seg = SEG_THIGH_L if randf() < 0.5 else SEG_SHIN_L
		HitInfo.Part.RLEG: seg = SEG_THIGH_R if randf() < 0.5 else SEG_SHIN_R
	if seg < 0 or seg_severed[seg]: return
	if Gore.sever(self, seg, dir, clampf(dmg * 0.05, 4.0, 16.0)):
		body.sever(part)
		if part == HitInfo.Part.HEAD and dmg >= 100.0: Gore.head_burst(self, point, dir)
		if part == HitInfo.Part.LARM or part == HitInfo.Part.RARM:
			if weapon_mesh != null and is_instance_valid(weapon_mesh): weapon_mesh.visible = false

func _knock_helmet(dir: Vector3) -> void:
	if helmet_mi == null or not is_instance_valid(helmet_mi): return
	var rb := RigidBody3D.new()
	rb.top_level = true
	rb.collision_layer = U.L_DEBRIS
	rb.collision_mask = U.L_WORLD | U.L_DEBRIS
	rb.mass = 1.4
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.13
	cs.shape = sh
	cs.position = Vector3(0, 0.2, 0)
	rb.add_child(cs)
	add_child(rb)
	rb.global_transform = helmet_mi.global_transform
	helmet_mi.reparent(rb, true)
	rb.linear_velocity = velocity + dir.normalized() * 3.0 + Vector3(0, 2.5, 0)
	rb.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))
	_fp_hide.erase(helmet_mi)
	helmet_mi = null
	if Gore.I != null: Gore.I._track_chunk(rb)

func _part_from_point(p: Vector3) -> int:
	var l := to_local(p)
	if stance == PRONE or body.downed:
		var z := l.z * (-1.0 if body.downed else 1.0)
		if z > 0.55: return HitInfo.Part.HEAD
		if z > 0.2: return HitInfo.Part.THORAX
		if z > -0.1: return HitInfo.Part.STOMACH
		return HitInfo.Part.LLEG if l.x > 0.0 else HitInfo.Part.RLEG
	var top := 1.75 if stance == STAND else 1.25
	var y := l.y / top
	if y > 0.86: return HitInfo.Part.HEAD
	if absf(l.x) > 0.22 and y > 0.5: return HitInfo.Part.LARM if l.x > 0.0 else HitInfo.Part.RARM
	if y > 0.68: return HitInfo.Part.THORAX
	if y > 0.5: return HitInfo.Part.STOMACH
	return HitInfo.Part.LLEG if l.x > 0.0 else HitInfo.Part.RLEG

func _part_node(part: int, p: Vector3) -> Node3D:
	var a: Node3D
	var b: Node3D
	match part:
		HitInfo.Part.HEAD: return neck
		HitInfo.Part.THORAX: return chest
		HitInfo.Part.STOMACH: a = spine; b = hips
		HitInfo.Part.LARM: a = sh_l; b = el_l
		HitInfo.Part.RARM: a = sh_r; b = el_r
		HitInfo.Part.LLEG: a = th_l; b = kn_l
		HitInfo.Part.RLEG: a = th_r; b = kn_r
		_: return chest
	var ia := [spine, hips, sh_l, el_l, sh_r, el_r, th_l, kn_l, th_r, kn_r].find(a)
	var segs := [SEG_SPINE, SEG_HIPS, SEG_UARM_L, SEG_FARM_L, SEG_UARM_R, SEG_FARM_R, SEG_THIGH_L, SEG_SHIN_L, SEG_THIGH_R, SEG_SHIN_R]
	var sa: int = segs[ia]
	var sb: int = segs[ia + 1]
	if seg_severed[sa] and seg_severed[sb]: return chest
	if seg_severed[sb]: return a
	if seg_severed[sa]: return b
	var ca := a.global_position + a.global_basis.y * -0.15
	var cb := b.global_position + b.global_basis.y * -0.15
	return a if ca.distance_squared_to(p) < cb.distance_squared_to(p) else b

func _enter_downed() -> void:
	if not _was_down and team >= 0 and team < 2: downed_count[team] += 1
	_was_down = true
	_cancel_act()
	stop_drag()
	ads = false
	sprinting = false
	stance = PRONE
	_apply_stance_shape()
	_nav_on = false
	_release_gar()
	Gore.blood_pool(global_position, 0.9 + body.heavy_count() * 0.3, 0.02)
	downed_changed.emit(true)
	call_out("hit")
	if squad != null:
		for m in squad.alive_members():
			if m != self and not m.body.downed: m.call_out("down"); break
	if Game.I != null and team == 0 and randf() < 0.5: Game.I.msg("%s is down!" % title)

func _on_revived() -> void:
	if _was_down and team >= 0 and team < 2: downed_count[team] = maxi(0, downed_count[team] - 1)
	_was_down = false
	stance = CROUCH
	_apply_stance_shape()
	knocked_t = 1.0
	downed_changed.emit(false)

func _kill(h: HitInfo, gib := false, center := Vector3.ZERO) -> void:
	if not alive: return
	if _was_down and team >= 0 and team < 2: downed_count[team] = maxi(0, downed_count[team] - 1)
	_was_down = false
	_cancel_act()
	stop_drag()
	if dragged_by != null and is_instance_valid(dragged_by): dragged_by.stop_drag()
	dragged_by = null
	_release_claims()
	if vehicle != null: exit_vehicle(global_position)
	body.kill(body.cause if body.cause != "" else "killed")
	dead_t = 0.0
	ads = false
	_col.set_deferred("disabled", true)
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	if ring != null: ring.visible = false
	die()
	var by = h.source if h != null else null
	if by != null and is_instance_valid(by) and by is Soldier and by.team != team and by.alive: by.call_out("kill", 0.6)
	elif squad != null and randf() < 0.6:
		for m in squad.alive_members():
			if m != self: m.call_out("down"); break
	add_to_group("lootable")
	add_to_group("blastable")
	var dir := Vector3.UP
	var force := 2.0
	if h != null:
		dir = h.dir
		force = clampf(h.damage * (0.06 if h.explosive else 0.035), 1.5, 16.0)
	if gib: Gore.gib(self, center, 10.0 + (h.damage * 0.06 if h != null else 10.0))
	else: Gore.ragdoll(self, dir, force)
	if burn_t > 0.0:
		burn_t = 9.0
		_charred()
	if FX.I != null: FX.I.sound(Defs.Snd.HIT_FLESH, global_position + Vector3(0, 1, 0), 1.0, randf_range(0.6, 0.8))

# ======================================================================
# per-frame
# ======================================================================
var _cam_d2 := 1e12
var _lod_acc := 0.0
var _lod_k := 1.0
@onready var _lod_odd := randi() % 2

var _lod_n := 0
func _physics_process(dt: float) -> void:
	if not _built: return
	if not alive:
		_corpse_tick(dt)
		return
	if vehicle != null:
		_ride_tick(dt)
		return
	# LOD: AI soldiers far from the camera think and move at 30 Hz, very far ones at 20 Hz (staggered)
	_lod_k = 1.0
	if not possessed and dragging == null and dragged_by == null and _cam_d2 > 35.0 * 35.0 and knocked_t <= 0.0:
		var n := 3 if _cam_d2 > 130.0 * 130.0 else 2
		_lod_n += 1
		_lod_acc += dt
		if (Engine.get_physics_frames() + _lod_odd) % n != 0 and _lod_n < n: return
		_lod_k = float(_lod_n)
		dt = _lod_acc
	_lod_n = 0
	_lod_acc = 0.0
	_timers(dt)
	if burn_t > 0.0:
		_burn(dt)
		if not alive: return
	_health_tick(dt)
	if not alive: return
	if possessed:
		_wish_t -= dt
		if _wish_t <= 0.0: _wish = Vector3.ZERO
	else:
		_ai_tick(dt)
	if dragged_by == null or not is_instance_valid(dragged_by):
		dragged_by = null
		_move(dt)
	_drag_tick(dt)
	_eye_h = lerpf(_eye_h, (0.3 if body.downed else float(EYE[stance])), 1.0 - exp(-10.0 * dt))

func _corpse_tick(dt: float) -> void:
	dead_t += dt
	if burn_t > 0.0:
		_burn(dt)
		if _burn_fx != null: _burn_fx.position.y = 0.25
	if rag_bodies.size() > 2:
		var c = rag_bodies[SEG_CHEST]
		if c == null or not is_instance_valid(c): c = rag_bodies[SEG_HIPS]
		if c != null and is_instance_valid(c) and not c.freeze:
			global_position = c.global_position - Vector3(0, 0.2, 0)

func _timers(dt: float) -> void:
	_fire_cd = maxf(0.0, _fire_cd - dt)
	if _fire_buf > 0.0:
		_fire_buf -= dt
		if possessed and _fire_cd <= 0.0 and _shoot(_fire_buf_dir, true): _fire_buf = 0.0
	if _burst_left > 0 and possessed and _fire_cd <= 0.0:
		if _shoot(_fire_buf_dir, true): _burst_left -= 1
		elif current_weapon() == null or current_weapon().loaded <= 0 or not can_fire(): _burst_left = 0
	_react = maxf(0.0, _react - dt)
	_burst_pause = maxf(0.0, _burst_pause - dt)
	_aim_err = maxf(0.0, _aim_err - dt * 1.4)
	_threat_t = maxf(0.0, _threat_t - dt)
	_hit_t = maxf(0.0, _hit_t - dt)
	_cover_cd = maxf(0.0, _cover_cd - dt)
	_nade_cd = maxf(0.0, _nade_cd - dt)
	_loot_cd = maxf(0.0, _loot_cd - dt)
	_recoil = maxf(0.0, _recoil - dt * 6.0)
	_flinch = maxf(0.0, _flinch - dt * 3.0)
	suppression = maxf(0.0, suppression - dt * (0.14 if _threat_t > 0.0 else 0.3))
	if knocked_t > 0.0:
		knocked_t -= dt
		if knocked_t <= 0.0 and not body.downed and not possessed:
			stance = CROUCH
			_apply_stance_shape()
	# stamina
	var moving := Vector2(velocity.x, velocity.z).length() > 0.5
	if sprinting and moving:
		stamina = maxf(0.0, stamina - dt * 13.0)
	else:
		stamina = minf(100.0, stamina + dt * (5.5 if moving else 10.0) * (0.6 if body.in_pain() else 1.0))
	# actions
	if _act != "":
		_act_t -= dt
		_act_tick()
		if _act != "" and _act_t <= 0.0: _finish_act()

var _hp_acc := 0.0
var _bleed_lvl := 0

func _health_tick(dt: float) -> void:
	_hp_acc += dt
	if _hp_acc >= 0.1:
		_bleed_lvl = body.tick(_hp_acc)
		_hp_acc = 0.0
	var lvl := _bleed_lvl
	if body.dead:
		_kill(last_hit, false)
		return
	if body.downed and not _was_down: _enter_downed()
	elif not body.downed and _was_down: _on_revived()
	if lvl > 0:
		_bleed_t -= dt
		if _bleed_t <= 0.0:
			_bleed_t = randf_range(0.25, 0.6) if lvl == 2 else randf_range(0.9, 1.8)
			var p := global_position + Vector3(randf_range(-0.15, 0.15), 0.6 if stance == STAND and not body.downed else 0.2, randf_range(-0.15, 0.15))
			Gore.drip(p, lvl == 2)

var _idle_f := 0
var _eng_t := 0.0
var chute: Node3D = null         # open parachute (paradrop)
var _rest_t := 0.0

func open_chute() -> void:
	chute = Node3D.new()
	add_child(chute)
	chute.position = Vector3(0, 1.4, 0)
	var c: Color = Defs.TEAM_UNIFORM[team].lightened(0.25)
	for i in 5:      # stepped block canopy
		var w := 4.2 - absf(i - 2) * 0.5
		U.box(chute, Vector3(0.95, 0.22, w), Vector3((i - 2) * 0.93, 3.6 - absf(i - 2) * 0.28, 0), c if i % 2 == 0 else c.darkened(0.25), 0.9)
	for x in [-1.8, 1.8]:
		for z in [-1.4, 1.4]:
			var l := U.box(chute, Vector3(0.02, 3.6, 0.02), Vector3(x * 0.5, 1.6, z * 0.5), Color(0.1, 0.1, 0.1))
			l.basis = Basis.looking_at(Vector3(x, 3.2, z).normalized(), Vector3.RIGHT) * Basis(Vector3.RIGHT, PI * 0.5)

## Slow healing for the Field medicine research and the repair power.
func heal(amount: float) -> void:
	if not alive: return
	body.heal_all(amount)

## A friendly vehicle is coming: hop out of its way. dir is flat, to the side of the vehicle.
const ASIDE_SPD := 6.5
var _aside_t := 0.0
var _aside := Vector3.ZERO
func jump_aside(dir: Vector3) -> void:
	if _aside_t <= 0.0: _aside = dir      # keep the first side, no zigzag
	_aside_t = 0.3

func _move(dt: float) -> void:
	if role == Defs.Role.ENGINEER:
		_eng_t -= dt
		if _eng_t <= 0.0:
			_eng_t = 0.3
			if Game.I != null and Game.I.started: _engineer_tick()
	if _mant_t >= 0.0:
		_mantle_tick(dt)
		return
	# standing still on the floor: skip the (costly) slide most frames
	if _was_floor and _wish == Vector3.ZERO and _aside_t <= 0.0 and knocked_t <= 0.0 and absf(velocity.x) + absf(velocity.z) < 0.05 and velocity.y <= 0.0:
		_idle_f += 1
		if _idle_f % 8 != 0:
			velocity.x = 0.0
			velocity.z = 0.0
			return
	else:
		_idle_f = 0
	var spd := _max_speed() * CoreWeather.footing
	var wish := _wish
	if knocked_t > 0.0: wish = Vector3.ZERO
	sprinting = _want_sprint and wish.length() > 0.3 and stance == STAND and not body.downed and dragging == null \
		and body.can_sprint() and stamina > (1.0 if sprinting else 20.0) and _act != "med" and not ads
	if sprinting: spd = SPRINT * body.move_mult()
	var target_v := wish * spd
	if _aside_t > 0.0:
		_aside_t -= dt
		target_v = _aside * ASIDE_SPD
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	var on_floor := is_on_floor()
	var acc := 9.0 if on_floor else 1.5
	hv = hv.lerp(target_v, 1.0 - exp(-acc * dt))
	velocity.x = hv.x
	velocity.z = hv.z
	if not on_floor:
		velocity.y -= GRAV * dt
		if chute != null:
			velocity.y = maxf(velocity.y, -7.0)
			chute.rotation.z = sin(Time.get_ticks_msec() * 0.0017 + get_instance_id() % 7) * 0.12
		_air_vy = minf(_air_vy, velocity.y)
		_air_top = maxf(_air_top, global_position.y)
	else:
		if not _was_floor and chute == null and _air_vy < 0.0:
			_fall_damage(-_air_vy, _air_top - global_position.y)
		_air_vy = 0.0
		_air_top = global_position.y
		if chute != null:
			chute.queue_free()
			chute = null
		if velocity.y < 0.0: velocity.y = -0.5
	_was_floor = on_floor
	if _lod_k != 1.0:
		velocity *= _lod_k
		move_and_slide()
		velocity /= _lod_k
	else:
		move_and_slide()
	if is_on_floor() and target_v.length() > 0.2 and is_on_wall():
		_try_step(hv * dt)
	if global_position.y < -200.0:
		body.kill("fell")
		_kill(null)

func _max_speed() -> float:
	if body.downed: return DOWNED_SPD
	if dragging != null: return DRAG_SPD * body.move_mult()
	var s := RUN
	match stance:
		CROUCH: s = CROUCH_SPD
		PRONE: s = PRONE_SPD
		_:
			s = WALK if ads or _act == "med" else RUN
			if not possessed and _nav_on and target == null and suppression < 0.2 and s == RUN: s = MARCH
	if role == Defs.Role.BREACHER: s *= 1.12
	s *= speed_mult
	if boosted(): s *= 1.3
	if _act == "reload" or _act == "loot": s = minf(s, WALK)
	if suppression > 1.0 and not sprinting: s *= 0.8
	if not possessed and _flinch > 0.25: s *= 0.35       # a hit breaks their stride
	return s * body.move_mult()

func _try_step(motion: Vector3) -> void:
	var t := global_transform
	var up := Vector3(0, STEP, 0)
	if test_move(t, up): return
	t.origin += up
	var fwd := motion.normalized() * 0.15
	if fwd.length() < 0.01: return
	if test_move(t, fwd): return
	t.origin += fwd
	var col := KinematicCollision3D.new()
	if test_move(t, -up - Vector3(0, 0.05, 0), col):
		t.origin += col.get_travel()
		global_transform = t

const FALL_SAFE := 5.0           # metres: no damage up to here
const FALL_BREAK := 7.0          # metres: light damage up to here, broken legs above
var _air_top := -INF             # highest point since the feet left the ground

func _fall_damage(speed: float, drop: float) -> void:
	# far soldiers move in long steps and gain a bit too much speed: never more than the drop gives
	speed = minf(speed, sqrt(2.0 * GRAV * maxf(drop, 0.0)))
	drop = speed * speed / (2.0 * GRAV)
	if drop <= FALL_SAFE: return
	var breaks := drop > FALL_BREAK
	var dmg := (speed - 7.5) * 11.0 if breaks else 4.0 + (drop - FALL_SAFE) * 4.0
	for p in [HitInfo.Part.LLEG, HitInfo.Part.RLEG]:
		var h := HitInfo.make(global_position, Vector3.DOWN, dmg * randf_range(0.8, 1.2))
		h.part = p
		h.pen = 100.0
		var was: bool = body.fracture[p]
		body.apply(h)
		if breaks and randf() < 0.6: body.fracture[p] = true
		elif not breaks: body.fracture[p] = was      # a short drop never breaks a leg
	if speed > 17.0:
		var h2 := HitInfo.make(global_position, Vector3.DOWN, (speed - 17.0) * 14.0)
		h2.part = HitInfo.Part.THORAX
		h2.pen = 100.0
		body.apply(h2)
	if dmg > 30.0: Gore.splat(global_position, Vector3.UP, 0.4)
	if FX.I != null: FX.I.sound(Defs.Snd.STEP, global_position, 1.3, 0.6)
	var h3 := HitInfo.make(global_position, Vector3.DOWN, dmg)
	h3.part = HitInfo.Part.LLEG
	damaged.emit(h3)
	last_hit = h3
	_after_damage(h3, false, global_position)

func _drag_tick(_dt: float) -> void:
	if dragging == null: return
	var o = dragging
	if not is_instance_valid(o) or not o.alive or not o.body.downed or body.downed or not alive:
		stop_drag()
		return
	var off: Vector3 = U.flat(o.global_position - global_position)
	if off.length() < 0.1: off = -U.dir_yaw(yaw_deg)
	var want := global_position + off.normalized() * 1.15
	want.y = global_position.y
	var moved: float = (want - o.global_position).length()
	o.global_position = want
	o.velocity = velocity
	o.yaw_deg = U.yaw_of(o.global_position - global_position)
	o.rotation.y = deg_to_rad(o.yaw_deg)
	o._drag_dist += moved
	if o._drag_dist > 0.5:
		o._drag_dist = 0.0
		if o.body.bleed_level() > 0 or randf() < 0.3:
			Gore.smear(o.global_position + U.dir_yaw(o.yaw_deg) * -0.3, off, randf_range(0.45, 0.8))

# ---------- actions ----------
func _start_act(a: String, time: float, data: Dictionary) -> void:
	_act = a
	_act_t = time
	_act_total = maxf(time, 0.01)
	_act_data = data
	action_started.emit(a, time)

func _cancel_act() -> void:
	_act = ""
	_act_t = 0.0
	_act_data = {}

func action() -> String: return _act
func action_progress() -> float: return 0.0 if _act == "" else clampf(1.0 - _act_t / _act_total, 0.0, 1.0)

func _act_tick() -> void:
	match _act:
		"throw":
			if not _act_data.released and _act_t < _act_total * 0.5:
				_act_data.released = true
				var smoke: bool = _act_data.smoke
				if smoke: inventory.smokes -= 1
				else: inventory.frags -= 1
				var hp := global_position + Vector3(0, 1.6 if stance == STAND else (1.0 if stance == CROUCH else 0.4), 0) + U.dir_yaw(yaw_deg) * 0.3
				if Ballistics.I != null: Ballistics.I.grenade(hp, _act_data.vel, self, smoke)
				if FX.I != null: FX.I.sound(Defs.Snd.GRENADE, hp, 0.6)
		"med":
			var t = _act_data.target
			if t == null or not is_instance_valid(t) or not t.alive or (t != self and global_position.distance_to(t.global_position) > 3.0):
				_cancel_act()
			elif body.downed and t != self:
				_cancel_act()
		"loot":
			var n = _act_data.get("node")
			if n == null or not is_instance_valid(n) or global_position.distance_to(n.global_position) > 3.0:
				_cancel_act()

func _finish_act() -> void:
	var a := _act
	var data := _act_data
	_act = ""
	match a:
		"reload":
			var s = data.slot
			if s != null and s.mags > 0:
				s.mags -= 1
				s.loaded = s.w.mag
		"switch":
			weapon_idx = clampi(int(data.to), 0, maxi(weapons.size() - 1, 0))
			_refresh_weapon_visuals()
		"med":
			var t = data.target
			var kind: String = data.kind
			if t == null or not is_instance_valid(t) or not t.alive: return
			if not inventory.consume_med(kind): return
			var was_down: bool = t.body.downed
			match kind:
				"bandage": t.body.bandage()
				"tourniquet": t.body.apply_tourniquet()
				"splint": t.body.splint()
				"medkit": t.body.medkit()
				"painkillers": t.body.painkillers()
			if was_down and not t.body.downed:
				t._on_revived()
				if Game.I != null and team == 0: Game.I.msg("%s revived %s" % [title, t.title])
			med_done.emit(kind, t)
		"loot":
			var n = data.get("node")
			if n != null and is_instance_valid(n) and n.get("inventory") != null:
				var inv: Inventory = n.inventory
				inv.take_supplies(inventory)
				if inv.body != null and inventory.body != null:
					if Inventory._armor_score(inv.body.armor_class, inv.body.armor_dur, inv.body.armor_max) > Inventory._armor_score(body.armor_class, body.armor_dur, body.armor_max) + 0.8:
						inv.take(Inventory.ID_ARMOR, inventory)
					if Inventory._armor_score(inv.body.helmet_class, inv.body.helmet_dur, inv.body.helmet_max) > Inventory._armor_score(body.helmet_class, body.helmet_dur, body.helmet_max) + 0.8:
						inv.take(Inventory.ID_HELMET, inventory)
				if inventory.slots[Inventory.SLOT_PRIMARY] == null:
					inv.take_all(inventory)

# ---------- shooting ----------
func _shoot(dir: Vector3, player: bool) -> bool:
	var s = current_weapon()
	if s == null or not can_fire() or _fire_cd > 0.0: return false
	if seg_severed[SEG_UARM_R] or seg_severed[SEG_FARM_R]: return false
	if s.loaded <= 0:
		if not player: start_reload()
		return false
	var w: Defs.Weapon = s.w
	_fire_cd = 60.0 / maxf(w.rpm, 1.0)
	s.loaded -= 1
	shots_fired += 1
	var d := dir.normalized()
	var origin: Vector3
	if player:
		var sp := (w.spread_ads if ads else w.spread_hip) * body.sway_mult()
		sp *= [1.0, 0.85, 0.65][stance]
		if not ads and Vector2(velocity.x, velocity.z).length() > 1.0: sp *= 1.5
		d = U.spread(d, sp)
		origin = eye_position() + d * 0.25
	else:
		origin = eye_position() + d * 0.45
	var tracer := w.tracer_every > 0 and shots_fired % w.tracer_every == 0
	if w.cls == Defs.WClass.FLAMER:
		CombatFlame.of(self).spray(origin, d, muzzle_position())
		if possessed and Player.I != null: Player.I.on_shot(w)
	elif Ballistics.I != null:
		Ballistics.I.fire(origin, d, w, self, tracer)
		for i in w.pellets - 1: Ballistics.I.fire(origin, U.spread(d, 2.6), w, self, false, true)
	if w.cls == Defs.WClass.GL and FX.I != null: FX.I.sound_key("thoomp", muzzle_position(), 1.3, randf_range(0.93, 1.07) * (0.7 if w == Defs.MORTAR_TUBE else 1.0))
	if w.cls == Defs.WClass.SHOTGUN and FX.I != null: FX.I.sound_key("punch", muzzle_position(), 1.0, 1.2)
	if FX_ON_FIRE and FX.I != null:
		var mz := muzzle_position()
		FX.I.muzzle(mz, d, w.cls == Defs.WClass.LAUNCHER)
		FX.I.sound(w.sound, mz, 1.0, randf_range(0.95, 1.05))
	_recoil = 1.0
	fired.emit(w)
	_suppress_along(origin, d, w)
	if w.cls == Defs.WClass.LAUNCHER and s.loaded <= 0 and s.mags <= 0 and weapons.size() > 1:
		pass
	if s.loaded <= 0 and not player: start_reload()
	return true

## Bullets passing near enemies suppress them (cheap line test).
func _suppress_along(origin: Vector3, d: Vector3, w: Defs.Weapon) -> void:
	if Game.I == null: return
	var amt := 0.07 * clampf(w.damage / 45.0, 0.6, 2.2)
	if w.ex_damage > 0.0: amt *= 3.0
	var rng := w.range_m * 1.3
	for u in UnitGrid.near(origin + d * minf(rng, 160.0) * 0.5, minf(rng, 160.0) * 0.5 + 4.0):
		if not is_instance_valid(u) or not u.alive or u.team == team or not (u is Soldier) or u.vehicle != null: continue
		var rel: Vector3 = u.global_position + Vector3(0, 0.8, 0) - origin
		var t := rel.dot(d)
		if t < 2.0 or t > rng: continue
		var perp := (rel - d * t).length()
		if perp < 4.0:
			u.suppress(amt * (1.0 - perp / 4.0), origin)

# ======================================================================
# AI
# ======================================================================
func _ai_tick(dt: float) -> void:
	_think_t -= dt
	if _think_t <= 0.0:
		_think_t = randf_range(0.25, 0.4)
		_think()
	if dragged_by != null: return
	_ai_combat(dt)
	_ai_steer(dt)

# ------------------------------------------------------------------ behaviour tree
## One shared tree for every soldier. Top to bottom: what cannot wait comes first. The leaf that ran is kept in `doing`.
static var _tree
var _bb := {}
var doing := ""
var tac := ""                    # set by SquadBrain: "", fire, flank, assault
var tac_pos := Vector3.ZERO

static func _make_tree() -> void:
	_tree = BT.Selector.new([
		BT.Leaf.new("knocked", func(s, _b): return s.knocked_t > 0.0),
		BT.Leaf.new("wounded", func(s, _b):
			if not s.body.downed: return false
			s._think_downed()
			return true),
		BT.Leaf.new("burning", func(s, _b): return s._think_burning()),
		BT.Check.new(func(s, _b): s._update_target(); s._ai_stance(); return false),      # senses, always runs on
		BT.Leaf.new("busy", func(s, _b): return s._act != ""),
		BT.Leaf.new("hiding", func(s, _b): return s._hide_when_hurt()),
		BT.Leaf.new("job", func(s, _b): return s._run_task()),
		BT.Leaf.new("healing", func(s, _b): return s._try_self_heal()),
		BT.Leaf.new("helping", func(s, _b): return s._try_medic()),
		BT.Leaf.new("looting", func(s, _b): return s._try_loot()),
		BT.Check.new(func(s, _b): s._try_grenade(); s._ai_reload_idle(); return false),
		BT.Leaf.new("role", func(s, _b): return s._role_job()),
		BT.Leaf.new("tactic", func(s, _b): return s._do_tactic()),
		BT.Leaf.new("fighting", func(s, _b):
			if not (s._los and s.target != null): return false
			s._choose_position()
			return true),
		BT.Leaf.new("patrol", func(s, _b): return s._patrol()),
		BT.Leaf.new("position", func(s, _b): s._choose_position(); return true),
	])

## Badly hurt with enemies about: break contact, get behind something solid, then patch up there.
var _hide_to := Vector3.INF
var _hide_t := 0.0
func _hide_when_hurt() -> bool:
	if order_kind in [ORD_RETREAT, ORD_BOARD, ORD_GARRISON] or _task in ["medic", "drag"]: return false
	var hurt: bool = body.total() < body.max_total() * 0.5 or body.heavy_limb() >= 0 or body.heavy_torso()
	if not hurt or (_threat_t <= 0.0 and not _los):
		_hide_to = Vector3.INF
		return false
	var now := Game.I.time if Game.I != null else 0.0
	if _hide_to == Vector3.INF:
		if now < _hide_t: return false                       # tried lately: fight on instead of running about
		_hide_t = now + 12.0
		var from: Vector3 = target.global_position if target != null and is_instance_valid(target) else _threat_pos
		var c = _find_cover(from, 18.0)
		if c == null: return false
		_hide_to = c
		_task = ""
		if inventory.smokes > 0 and suppression > 0.5 and randf() < 0.5: _throw(U.flat(from - global_position).normalized() * 8.0 + Vector3(0, 4.5, 0), true)
	if U.flat(_hide_to - global_position).length() < 1.4 or now > _hide_t - 5.0:
		_hide_to = Vector3.INF
		_in_cover = true
		_nav_on = false
		return false                                         # safe: the healing branch below takes over
	_nav_to(_hide_to, true, true)
	return true

## Nothing to shoot at and no order: the enemy's squads walk a loose beat round the place they hold.
var _beat := Vector3.INF
var _beat_t := 0.0
func _patrol() -> bool:
	if Game.I == null or team == Game.I.player_team or not Game.I.started or squad == null: return false
	if order_kind != ORD_NONE or _threat_t > 0.0 or suppression > 0.05 or _squad_leader() != self:
		_beat = Vector3.INF
		return false
	if _beat == Vector3.INF:
		_beat = global_position
		_beat_t = Game.I.time + randf_range(3.0, 8.0)
	if _nav_on: return true
	if Game.I.time > _beat_t:
		_beat_t = Game.I.time + randf_range(9.0, 18.0)
		var a := randf() * TAU
		var p := _beat + Vector3(cos(a), 0, sin(a)) * randf_range(8.0, 20.0)
		if not World.is_water(p.x, p.z): _nav_to(Game.ground_at(p.x, p.z), false, false)
	return true

func _think() -> void:
	if _tree == null: _make_tree()
	_tree.tick(self, _bb)
	doing = _bb.get("leaf", "")

func _think_burning() -> bool:
	if burn_t <= 0.0: return false
	target = null
	if not _nav_on or randf() < 0.3: _nav_to(global_position + U.dir_yaw(randf() * 360.0) * 9.0, true, true)
	return true

## The task states: medic, drag, loot. Each one runs until it clears `_task` itself.
func _run_task() -> bool:
	if dragging != null and _task != "drag": stop_drag()
	match _task:
		"medic": _do_medic()
		"drag": _do_drag()
		"loot": _do_loot()
		_: return false
	return true

## Squad tactics from SquadBrain. A scared or hit soldier looks for cover first.
func _do_tactic() -> bool:
	if tac == "" or order_kind in [ORD_RETREAT, ORD_GARRISON, ORD_BOARD, ORD_FOLLOW] or rush: return false
	if suppression > 0.95 or _task == "cover": return false
	match tac:
		"fire":
			# base of fire: stay put and shoot; without a view, move up until there is one
			if _los and target != null:
				_nav_on = false
				return true
			return false
		"flank":
			_in_cover = false
			if U.flat(tac_pos - global_position).length() < 5.0:
				_nav_on = false
				return true
			_nav_to(tac_pos, U.flat(tac_pos - global_position).length() > 14.0 and suppression < 0.4, true)
			return true
		"search":
			# careful steps to where he was last seen, rifle up
			if _los and target != null:
				_nav_on = false
				return true
			if U.flat(tac_pos - global_position).length() < 3.0:
				_nav_on = false
				return true
			_in_cover = false
			_nav_to(tac_pos, false, true)
			return true
		"assault":
			_in_cover = false
			if _los and target != null and is_instance_valid(target) and target.global_position.distance_to(global_position) < 9.0:
				_nav_on = false
				return true
			_nav_to(tac_pos, suppression < 0.3 and not _los, true)
			return true
	return false

## Shouts go through Voice (cooldowns, subtitles, radio).
func call_out(id: String, chance := 1.0) -> void: Voice.shout(self, id, chance)

var _job_cd := 0.0
var _fix = null                  # damaged vehicle/building an engineer is working on

## Special work per role. True = the job decides where to stand this tick.
func _role_job() -> bool:
	match role:
		Defs.Role.FLAMER, Defs.Role.BREACHER:
			# close the distance: these weapons are useless far away
			if target != null and is_instance_valid(target) and _los and target.kind == Unit.Kind.SOLDIER and order_kind != ORD_RETREAT and order_kind != ORD_GARRISON and suppression < 0.9:
				var d := global_position.distance_to(target.global_position)
				var reach := 11.0 if role == Defs.Role.FLAMER else 18.0
				if d > reach and d < 65.0:
					_nav_to(target.global_position, d > 25.0, true)
					return true
				if d <= reach and _nav_on and order_kind != ORD_MOVE: _nav_on = false
		Defs.Role.ENGINEER:
			if _los or suppression > 0.4 or order_kind != ORD_NONE: return false
			if _fix == null or not is_instance_valid(_fix) or not _needs_fix(_fix): _fix = _find_fix(48.0)
			if _fix == null: return false
			if U.flat(_fix.global_position - global_position).length() > _fix.radius() + 3.5:
				var side: Vector3 = U.flat(global_position - _fix.global_position).normalized() * (_fix.radius() + 2.4)
				_nav_to(_fix.global_position + side, true, true)
			else: _nav_on = false
			return true
		Defs.Role.MORTAR:
			if not _nav_on and order_kind != ORD_RETREAT and Vector2(velocity.x, velocity.z).length() < 0.5 and Game.I.time > _job_cd: _mortar_shot()
	return false

func _needs_fix(u) -> bool:
	return u.alive and u.team == team and (("progress" in u and u.progress < 1.0) or u.hp < u.max_hp * 0.98)

func _find_fix(r: float):
	var best = null
	for u in UnitGrid.near(global_position, r + 12.0):
		if not is_instance_valid(u) or u.kind == Unit.Kind.SOLDIER or not _needs_fix(u): continue
		var d: float = u.global_position.distance_to(global_position) - u.radius()
		if d < r: r = d; best = u
	return best

## Engineers standing next to something damaged fix it, also when the player rides one.
func _engineer_tick() -> void:
	if Vector2(velocity.x, velocity.z).length() > 1.0 or body.downed or vehicle != null: return
	var u = _find_fix(4.5)
	if u == null: return
	if "progress" in u and u.progress < 1.0: u._construct(0.3)
	else: u.hp = minf(u.hp + u.max_hp * 0.006 * Nations.mod(team, "support"), u.max_hp)
	if u.kind == Unit.Kind.TANK:
		for m in u.modules: u.modules[m] = minf(float(u.modules[m]) + 2.0, 100.0)
	if FX.I != null and randf() < 0.4:
		var to: Vector3 = (u.aim_point() - global_position)
		FX.I.impact(global_position + Vector3(0, 1.0, 0) + to.normalized() * 1.0, -to.normalized(), "metal")

## High-arc shot at anything the team can see, 45 to 330 m, no line of sight needed.
func _mortar_shot() -> void:
	var slot = inventory.slots[Inventory.SLOT_LAUNCHER]
	if slot == null or slot.total() <= 0 or slot.w != Defs.MORTAR_TUBE: return
	_job_cd = Game.I.time + randf_range(4.5, 7.0)
	var best = null
	var bs := -1.0
	for u in Game.I.units:
		if not is_instance_valid(u) or not u.alive or u.team == team or not u.is_active() or u.kind == Unit.Kind.HELI: continue
		if not (u.spotted or u.kind == Unit.Kind.STRUCTURE): continue
		var d: float = u.global_position.distance_to(global_position)
		if d < 45.0 or d > 210.0: continue
		var near_friend := false
		for f in UnitGrid.near(u.global_position, 15.0):
			if is_instance_valid(f) and f.alive and f.team == team and f.global_position.distance_squared_to(u.global_position) < 200.0: near_friend = true; break
		if near_friend: continue
		var sc := (1.0 if u.kind == Unit.Kind.STRUCTURE else 3.0) + randf()
		if sc > bs: bs = sc; best = u
	if best == null: return
	if slot.loaded > 0: slot.loaded -= 1
	else: slot.mags -= 1
	var p: Vector3 = best.global_position + Vector3(randfn(0, 4.5), 0, randfn(0, 4.5))
	if best is CharacterBody3D: p += best.velocity * 5.0
	var o := global_position + Vector3(0, 1.1, 0)
	var flat := U.flat(p - o)
	var x := flat.length()
	var y := p.y - o.y
	var v: float = slot.w.velocity
	var gr: float = slot.w.gravity
	var disc := v * v * v * v - gr * (gr * x * x + 2.0 * y * v * v)
	if disc < 0.0: return
	var ang := atan2(v * v + sqrt(disc), gr * x)
	yaw_deg = U.yaw_of(flat)
	Ballistics.I.fire(o, flat.normalized() * cos(ang) + Vector3.UP * sin(ang), slot.w, self)
	shots_fired += 1
	if FX.I != null: FX.I.sound_key("thoomp", o, 1.6, 0.7)

func _think_downed() -> void:
	_wish = Vector3.ZERO
	if dragged_by != null: return
	if _act == "":
		if body.heavy_limb() >= 0 and inventory.has_med("tourniquet") and randf() < 0.5:
			use_med("tourniquet")
			return
		if body.light_count() > 0 and inventory.has_med("bandage") and randf() < 0.3:
			use_med("bandage")
			return
	# crawl a little toward the nearest friend
	if randf() < 0.3:
		var f = _nearest_friend(20.0)
		if f != null and global_position.distance_to(f.global_position) > 2.0:
			_nav_to(f.global_position, false, false)
			return
	_nav_on = false

func _nearest_friend(maxd: float):
	if Game.I == null: return null
	var best = null
	var bd := maxd * maxd
	for u in UnitGrid.near(global_position, maxd):
		if u == self or not is_instance_valid(u) or not u.alive or u.team != team or not (u is Soldier) or u.body.downed or u.vehicle != null: continue
		var d: float = u.global_position.distance_squared_to(global_position)
		if d < bd: bd = d; best = u
	return best

func _weapon_range() -> float:
	var s = current_weapon()
	if s == null: return 50.0
	return engage_range(s.w) * (1.0 + 0.05 * rank)

## Distance at which soldiers open fire on their own. Aimed shots by the player can go further.
static func engage_range(w) -> float:
	return w.engage

func _visible(u) -> bool:
	var from := eye_position()
	var to: Vector3 = u.aim_point()
	var ex: Array = _hb_rids.duplicate()
	ex.append(get_rid())
	if u is CollisionObject3D and u.kind != Unit.Kind.SOLDIER: ex.append(u.get_rid())
	var r := U.ray(from, to, U.L_WORLD | U.L_HITBOX | U.L_VEHICLE, ex, true)
	if r.is_empty(): return true
	var c = r.collider
	if c == u: return true
	if c is Area3D and c.has_meta("unit"):
		var o = c.get_meta("unit")
		return o == u or (is_instance_valid(o) and o.team != team)
	return false

func _update_target() -> void:
	if Game.I == null: return
	if _forced_target != null and (not is_instance_valid(_forced_target) or not _forced_target.alive):
		_forced_target = null
		if order_kind == ORD_ATTACK:
			order_kind = ORD_NONE
			var nx = _next_in(_forced_squad)
			if nx != null: order_attack(nx)
	var at: bool = role == Defs.Role.ANTITANK and inventory.slots[Inventory.SLOT_LAUNCHER] != null \
		and inventory.slots[Inventory.SLOT_LAUNCHER].total() > 0
	var rng := maxf(_weapon_range(), 130.0 if at else 45.0)
	var rng2 := rng * rng
	var best: Array = []       # up to 3 [score, unit], ascending
	if _forced_target != null: best.append([-1000.0, _forced_target])
	var my := global_position
	for u in _units_snapshot():
		if u.team == team or u.kind == Unit.Kind.STRUCTURE: continue
		var d2: float = my.distance_squared_to(u.global_position)
		if d2 > rng2: continue
		var d := sqrt(d2)
		var score := d
		if u.kind == Unit.Kind.SOLDIER:
			if u.body.downed: score += 400.0
		elif u.kind == Unit.Kind.TANK:
			if not at and not (u is LightVehicle and u.v == 0): continue
			score -= 80.0 if at else -20.0
		elif u.kind == Unit.Kind.HELI:
			score = d - 30.0 if at else d + 60.0
		if u == target: score -= 25.0
		if best.size() >= 3 and score >= best[2][0]: continue
		var ins := best.size()
		for i in best.size():
			if score < best[i][0]:
				ins = i
				break
		best.insert(ins, [score, u])
		if best.size() > 3: best.resize(3)
	var cands := best
	var found = null
	var checks := 0
	for c in cands:
		if checks >= 3: break
		checks += 1
		if _visible(c[1]):
			found = c[1]
			break
	if found != null:
		if found != target:
			# noticing takes time: longer when far, behind, lying still, or in the dark
			var off := absf(U.angle_diff(yaw_deg, U.yaw_of(found.global_position - my))) / 180.0
			var far := my.distance_to(found.global_position) / 100.0
			_react = randf_range(0.25, 0.7) * (1.0 + suppression) + far * 0.5 + off * 0.9 + (0.35 if CoreWeather.night else 0.0)
			if found.kind == Unit.Kind.SOLDIER and found.stance == PRONE: _react += 0.4
			_react *= 1.0 - 0.12 * rank
			_aim_err = randf_range(2.5, 4.5)
			if found.kind == Unit.Kind.TANK: call_out("tank")
			elif found.kind == Unit.Kind.HELI: call_out("heli")
			elif found.kind == Unit.Kind.SOLDIER: call_out("sniper" if found.role == Defs.Role.SNIPER and randf() < 0.5 else "contact")
		target = found
		_los = true
		_seen_pos = found.aim_point()
		_seen_t = Game.I.time
		found.spotted = true
		found.spotted_t = 5.0
		_threat_pos = found.global_position
		_threat_t = maxf(_threat_t, 4.0)
		_pick_weapon_for(found)
	else:
		_los = false
		if target != null and (not is_instance_valid(target) or not target.alive):
			target = null

func _pick_weapon_for(u) -> void:
	if _act != "": return
	var want := Inventory.SLOT_PRIMARY
	var lau = inventory.slots[Inventory.SLOT_LAUNCHER]
	var gl: bool = lau != null and lau.w == Defs.GRENADE_LAUNCHER and lau.total() > 0
	var ud := global_position.distance_to(u.global_position)
	if lau != null and lau.w == Defs.MORTAR_TUBE: lau = null
	if gl and u.kind != Unit.Kind.HELI and ud > 20.0 and ud < 95.0 and randf() < 0.6:
		want = Inventory.SLOT_LAUNCHER
	elif u.kind != Unit.Kind.SOLDIER and not gl and lau != null and lau.total() > 0:
		want = Inventory.SLOT_LAUNCHER
	elif inventory.slots[Inventory.SLOT_PRIMARY] == null or inventory.slots[Inventory.SLOT_PRIMARY].total() <= 0:
		want = Inventory.SLOT_SECONDARY
	var s = inventory.slots[want]
	if s == null: return
	var i := weapons.find(s)
	if i >= 0 and i != weapon_idx: switch_weapon(i)

var _seen_pos := Vector3.INF     # where the last enemy was before he ducked away
var _seen_t := -99.0
var _blocked := false            # a friend stands in the line of fire

## A friend close to the line between the muzzle and the target.
func _friend_in_line(from: Vector3, to: Vector3) -> bool:
	var d := to - from
	var L := d.length()
	if L < 1.0: return false
	d /= L
	for u in UnitGrid.near(from + d * minf(L, 24.0) * 0.5, minf(L, 24.0) * 0.5 + 2.0):
		if u == self or not is_instance_valid(u) or not u.alive or u.team != team or u.vehicle != null: continue
		var q: Vector3 = u.aim_point() - from
		var k := q.dot(d)
		if k > 0.8 and k < L - 1.0 and (q - d * k).length() < 0.45 + u.radius() * 0.6: return true
	return false

## Nobody in view, but he was right there: keep his head down while the others move.
func _cover_fire(dt: float) -> bool:
	if _seen_pos == Vector3.INF or Game.I == null or _act != "" or sprinting or order_kind == ORD_RETREAT: return false
	var gone := Game.I.time - _seen_t
	var gunner := role == Defs.Role.GUNNER
	if gone > (7.0 if gunner else (4.0 if tac == "fire" else 2.0)): return false
	var s = current_weapon()
	if s == null or not s.w.auto or s.loaded <= 0 or s.w.cls == Defs.WClass.FLAMER: return false
	if s.total() < s.w.mag * 2 and not gunner: return false      # save the last magazines
	var to := _seen_pos - eye_position()
	var dist := to.length()
	if dist > _weapon_range() or dist < 6.0: return false
	yaw_deg = U.move_angle(yaw_deg, U.yaw_of(to), 160.0 * dt)
	pitch_deg = move_toward(pitch_deg, rad_to_deg(atan2(to.y, Vector2(to.x, to.z).length())), 90.0 * dt)
	if absf(U.angle_diff(yaw_deg, U.yaw_of(to))) > 6.0 or _fire_cd > 0.0 or _burst_pause > 0.0: return true
	if _burst <= 0:
		if _friend_in_line(eye_position(), _seen_pos):
			_burst_pause = 0.4
			return true
		_burst = randi_range(4, 9) if gunner else randi_range(2, 4)
	if _shoot(U.spread(to.normalized(), s.w.ai_spread * 1.6 + 1.1), false):
		_burst -= 1
		if _burst <= 0: _burst_pause = randf_range(0.7, 1.6)
	return true

func _ai_combat(dt: float) -> void:
	var t = target
	var engaging: bool = t != null and is_instance_valid(t) and t.alive and _los
	if not engaging:
		if _cover_fire(dt): return
		pitch_deg = move_toward(pitch_deg, 0.0, 60.0 * dt)
		return
	var s = current_weapon()
	if s == null: return
	var w: Defs.Weapon = s.w
	var eye := eye_position()
	var tp: Vector3 = t.aim_point()
	if t.kind == Unit.Kind.SOLDIER and stance != PRONE and randf() < (0.3 if role == Defs.Role.MARKSMAN else (0.5 if role == Defs.Role.SNIPER else 0.08)) and not t.body.downed:
		tp = t.global_position + Vector3(0, 1.62 if t.stance == STAND else 1.1, 0)
	var dist := eye.distance_to(tp)
	if t is CharacterBody3D:
		tp += t.velocity * (dist / maxf(w.velocity, 50.0))
	if w.gravity > 0.0 and w.velocity > 0.0:
		var tof := dist / w.velocity
		tp.y += 0.5 * w.gravity * tof * tof
	var to := tp - eye
	var want_yaw := U.yaw_of(to)
	var want_pitch := rad_to_deg(atan2(to.y, Vector2(to.x, to.z).length()))
	var turn := 160.0 if stance != PRONE else 70.0
	if dragging == null:
		yaw_deg = U.move_angle(yaw_deg, want_yaw, turn * dt)
	pitch_deg = move_toward(pitch_deg, want_pitch, 90.0 * dt)
	if order_kind == ORD_RETREAT and dist > 25.0: return
	if dist > _weapon_range() * 1.1: return           # too far: hold fire and let them come closer
	if sprinting or _react > 0.0 or absf(U.angle_diff(yaw_deg, want_yaw)) > 7.0: return
	if w.cls == Defs.WClass.LAUNCHER and t.kind == Unit.Kind.SOLDIER and dist > 40.0: return
	if w.cls == Defs.WClass.FLAMER and dist > CombatFlame.REACH: return
	if w.cls == Defs.WClass.SHOTGUN and dist > 40.0: return
	if w.cls == Defs.WClass.GL and (dist < 15.0 or w == Defs.MORTAR_TUBE):
		if weapon_idx != 0 and _act == "": switch_weapon(0)
		return
	if _burst <= 0:
		if _burst_pause > 0.0: return
		_blocked = _friend_in_line(eye, tp)
		if _blocked:
			_burst_pause = 0.35
			return
		if w.auto:
			_burst = randi_range(5, 12) if w.cls == Defs.WClass.MG else (randi_range(10, 22) if w.cls == Defs.WClass.FLAMER else randi_range(2, 5))
			# far away: single aimed shots. Very close: hold the trigger
			if w.cls != Defs.WClass.MG and w.cls != Defs.WClass.FLAMER:
				if dist > 40.0: _burst = randi_range(1, 2)
				elif dist < 12.0: _burst = randi_range(5, 9)
		else:
			_burst = 1
	if _fire_cd > 0.0: return
	var moving := Vector2(velocity.x, velocity.z).length() > 0.8
	var spread: float = w.ai_spread * (1.0 + suppression * 1.8) * (1.6 if moving else 1.0) * [1.0, 0.8, 0.6][stance]
	spread *= (1.0 - 0.12 * rank) * body.sway_mult() * Nations.mod(team, "aim")
	spread += _aim_err
	if squad != null and squad.kind == Defs.Buy.RECON and squad.has_role(Defs.Role.SPOTTER): spread *= 0.7
	if t.kind == Unit.Kind.SOLDIER and t.suppression > 0.8 and t.stance == PRONE: spread *= 1.2
	var d := U.spread(to.normalized(), spread)
	if _shoot(d, false):
		_burst -= 1
		if _burst <= 0:
			var base := randf_range(0.35, 1.1)
			if not w.auto: base = randf_range(1.1, 2.2) if w.cls == Defs.WClass.MARKSMAN else randf_range(0.5, 1.2)
			if w.cls == Defs.WClass.LAUNCHER: base = 2.0
			_burst_pause = base * (1.0 + suppression)

func _ai_stance() -> void:
	if knocked_t > 0.0 or dragging != null: return
	var moving := _nav_on
	var want := STAND
	var engaging := target != null and _los
	if moving:
		if suppression > 1.1 and order_kind != ORD_RETREAT and _task == "": want = PRONE
		elif suppression > 0.55 and not _nav_sprint: want = CROUCH
	else:
		if order_kind == ORD_GARRISON and _gar_key != "":
			want = CROUCH if suppression > 0.6 else STAND
		elif suppression > 0.75 and not _in_cover: want = PRONE
		elif _in_cover:
			# up to shoot, down to reload or when the rounds come close; peek over when he is hiding too
			want = CROUCH
			var peek := fmod((Game.I.time if Game.I != null else 0.0) + float(get_instance_id() % 7), 5.0) < 2.2
			if not _los and _threat_t > 0.0 and suppression < 0.5 and _act == "" and peek: want = STAND
		elif engaging:
			var far: bool = target.global_position.distance_to(global_position) > 45.0
			if (role == Defs.Role.GUNNER or role == Defs.Role.MARKSMAN or role == Defs.Role.SNIPER or role == Defs.Role.SPOTTER) and far: want = PRONE
			else: want = CROUCH
	if want != stance:
		if want < stance and not _can_rise(want): return
		stance = want
		_apply_stance_shape()

func _ai_reload_idle() -> void:
	var s = current_weapon()
	if s == null: return
	if (not _los or target == null) and s.loaded < s.w.mag * 0.4 and s.mags > 0:
		start_reload()

func _choose_position() -> void:
	match order_kind:
		ORD_RETREAT:
			if global_position.distance_to(move_goal) < 4.0:
				order_kind = ORD_NONE
				_nav_on = false
			else:
				_nav_to(move_goal, true, false)
			return
		ORD_GARRISON:
			if _gar_key != "":
				if not _gar_passed_door:
					if U.flat(_gar_door - global_position).length() > 1.2:
						_nav_to(_gar_door, suppression > 0.5, true)
						return
					_gar_passed_door = true
				var d := U.flat(_gar_spot - global_position).length()
				var dy := absf(_gar_spot.y - global_position.y)
				if d < 5.0 and (d > 0.6 or dy > 0.8):
					_gar_wait += 0.3
					if _gar_wait > 14.0:
						# could not find the way in (no navmesh): step inside through the door
						global_position = _gar_spot + Vector3(0, 0.05, 0)
						velocity = Vector3.ZERO
						_gar_wait = 0.0
						_nav_on = false
						return
				if d > 0.6 or dy > 0.8:
					_nav_to(_gar_spot, suppression > 0.5, true)
				else:
					_nav_on = false
					if target == null or not _los:
						yaw_deg = U.move_angle(yaw_deg, U.yaw_of(_gar_out), 8.0)
			return
		ORD_BOARD:
			var h = _board_heli
			if h == null or not is_instance_valid(h) or not h.alive:
				order_kind = ORD_NONE
				return
			if global_position.distance_to(h.global_position) < 5.0:
				var ok: bool = h.board(self) if h.has_method("board") else false
				if ok and vehicle == null: enter_vehicle(h)
				order_kind = ORD_NONE
			else:
				_nav_to(h.global_position, true, true)
			return
		ORD_ATTACK:
			var t = _forced_target
			if t != null and is_instance_valid(t) and t.alive:
				var d2 := global_position.distance_to(t.global_position)
				if not _los or d2 > _weapon_range() * 0.8:
					_nav_to(t.global_position, false, false)
					return
				_nav_on = false
	# under fire -> cover
	var pinned := suppression > (0.75 if order_kind == ORD_MOVE else 0.35) or (_hit_t > 0.0 and not _in_cover)
	if pinned and not _in_cover and _cover_cd <= 0.0 and order_kind != ORD_RETREAT:
		_cover_cd = 4.0
		var c = _find_cover(_threat_pos if _threat_t > 0.0 else global_position + U.dir_yaw(yaw_deg) * 30.0, 14.0)
		if c != null:
			_task = "cover"
			_nav_to(c, true, true)
			return
	if _task == "cover":
		if not _nav_on:
			_in_cover = true
			_task = ""
		return
	if _in_cover:
		if _threat_t <= 0.0 and suppression < 0.1 and (order_kind == ORD_MOVE and has_goal):
			_in_cover = false
		else:
			return
	if order_kind == ORD_MOVE and has_goal:
		if U.flat(move_goal - global_position).length() < 1.2:
			has_goal = false
			order_kind = ORD_NONE
			_nav_on = false
		else:
			# advancing: halt and shoot for a while, then bound forward again
			if hunt and _los and target != null and is_instance_valid(target) and target.global_position.distance_to(global_position) < _weapon_range() * 0.9:
				_hunt_c += 0.3
				# two halves: one fires while the other runs, then they swap
				var half := (maxi(squad.members.find(self), 0) % 2) if squad != null else 0
				if fmod((Game.I.time if Game.I != null else _hunt_c) + half * 4.5, 9.0) < 5.4:
					_nav_on = false
					return
			_nav_to(move_goal, rush, true)
		return
	if order_kind == ORD_FOLLOW:
		if _lead_u == null or not is_instance_valid(_lead_u) or not _lead_u.alive:
			order_kind = ORD_NONE
			return
		var lp: Vector3 = _lead_u.global_position + _follow_slot()
		var ld := U.flat(lp - global_position).length()
		if ld > 4.5: _nav_to(lp, ld > 14.0, false)
		elif ld < 2.0: _nav_on = false
		return
	# idle: keep loose spacing with squad, follow the leader a bit
	if squad != null and not possessed:
		var lead = _squad_leader()
		if lead != null and lead != self and is_instance_valid(lead) and lead.order_kind == ORD_NONE and not _nav_on:
			var d3 := global_position.distance_to(lead.global_position)
			if d3 > 25.0 and lead.vehicle == null:
				_nav_to(lead.global_position + _formation_offset(lead.global_position + U.dir_yaw(lead.yaw_deg) * 5.0), false, false)

## Loose wedge behind whoever we follow, turned the way they look.
func _follow_slot() -> Vector3:
	var i := maxi(squad.members.find(self), 0) if squad != null else get_instance_id() % 6
	var y: float = _lead_u.yaw_deg if "yaw_deg" in _lead_u else U.yaw_of(_lead_u.global_basis.z)
	var f := U.dir_yaw(y)
	var r := Vector3(-f.z, 0, f.x)
	var side := -1.0 if i % 2 == 0 else 1.0
	var k: float = _lead_u.radius() if _lead_u.kind != Unit.Kind.SOLDIER else 0.0
	return r * side * (2.2 + 1.3 * (i / 2) + k) - f * (1.2 + 1.5 * (i / 2) + k)

func _find_cover(threat: Vector3, rad: float):
	var best = null
	var bs := 1e9
	var my := global_position
	for i in 12:
		var a := TAU * i / 12.0 + randf() * 0.4
		var r := randf_range(2.5, rad)
		var p := my + Vector3(cos(a) * r, 0, sin(a) * r)
		var fr := U.ray(p + Vector3(0, 3.0, 0), p - Vector3(0, 4.0, 0), U.L_WORLD)
		if fr.is_empty(): continue
		p = fr.position
		if fr.normal.y < 0.7: continue
		if World.I != null and World.I.has_method("is_water") and World.I.is_water(p.x, p.z): continue
		var look := U.ray(p + Vector3(0, 0.7, 0), threat + Vector3(0, 1.0, 0), U.L_WORLD)
		if look.is_empty(): continue
		var cd: float = (look.position - p).length()
		if cd > 3.0: continue
		var score := r + cd * 2.0
		if has_goal: score += U.flat(p - move_goal).length() * 0.3
		score += U.flat(p - threat).length() * -0.05
		if score < bs:
			bs = score
			best = p
	return best

func _covered_from(p: Vector3, threat: Vector3) -> bool:
	var look := U.ray(p + Vector3(0, 0.6, 0), threat + Vector3(0, 1.0, 0), U.L_WORLD)
	return not look.is_empty() and (look.position - p).length() < 4.0

# ---------- medic / drag / loot ----------
func _try_medic() -> bool:
	if Game.I == null or team < 0 or team > 1 or downed_count[team] <= 0: return false
	var medic := role == Defs.Role.MEDIC
	var rad := 50.0 if medic else 16.0
	var best = null
	var bd := rad * rad
	for u in UnitGrid.near(global_position, rad):
		if u == self or not is_instance_valid(u) or not u.alive or u.team != team or not (u is Soldier): continue
		if not u.body.downed or u.vehicle != null: continue
		if not medic and u.squad != squad: continue
		var k: int = u.get_instance_id()
		if _med_claims.has(k) and is_instance_valid(_med_claims[k]) and _med_claims[k] != self and _med_claims[k].alive and not _med_claims[k].body.downed:
			continue
		if u.dragged_by != null and u.dragged_by != self: continue
		var d: float = u.global_position.distance_squared_to(global_position)
		if d < bd:
			bd = d; best = u
	if best == null: return false
	if not medic:
		# leave it to a medic who is close enough
		for m in UnitGrid.near(best.global_position, 45.0):
			if is_instance_valid(m) and m.alive and m != self and m.team == team and m is Soldier and m.role == Defs.Role.MEDIC \
					and not m.body.downed and m.global_position.distance_to(best.global_position) < 45.0:
				return false
		if suppression > 1.2: return false
	_med_claims[best.get_instance_id()] = self
	_task = "medic"
	_task_target = best
	_task_t = 0.0
	return true

func _do_medic() -> void:
	var t = _task_target
	_task_t += 0.3
	if t == null or not is_instance_valid(t) or not t.alive or not t.body.downed or _task_t > 60.0:
		_release_claims()
		return
	var d := global_position.distance_to(t.global_position)
	if d > 1.7:
		_nav_to(t.global_position, d > 6.0, true)
		return
	_nav_on = false
	yaw_deg = U.yaw_of(t.global_position - global_position)
	var exposed := (suppression > 0.5 or _threat_t > 0.0) and _threat_t > 0.0 and not _covered_from(t.global_position, _threat_pos)
	if exposed and not t.has_meta("dragged_once"):
		var c = _find_cover(_threat_pos, 12.0)
		if c == null: c = t.global_position + U.flat(t.global_position - _threat_pos).normalized() * 8.0
		if start_drag(t):
			t.set_meta("dragged_once", true)
			_task = "drag"
			_nav_goal = c
			_task_t = 0.0
			if inventory.smokes > 0 and randf() < 0.6:
				var to := _threat_pos - global_position
				_throw(U.flat(to).normalized() * minf(to.length() * 0.5, 12.0) + Vector3(0, 3.5, 0), true)
				stop_drag()
				_task = "medic"
			return
	if inventory.has_med("medkit"):
		if use_med("medkit", t): return
	if t.body.heavy_limb() >= 0 and use_med("tourniquet", t): return
	if t.body.light_count() > 0 and use_med("bandage", t): return
	# nothing more we can do; drag to the medic if we are not one
	_release_claims()

func _do_drag() -> void:
	var t = _task_target
	_task_t += 0.3
	if dragging == null or t == null or not is_instance_valid(t) or not t.alive:
		stop_drag()
		_task = "medic" if t != null and is_instance_valid(t) and t.alive else ""
		return
	var d := U.flat(_nav_goal - global_position).length()
	if d < 1.0 or _task_t > 14.0:
		stop_drag()
		_task = "medic"
		_task_t = 0.0
		return
	_nav_to(_nav_goal, false, true)

func _try_self_heal() -> bool:
	var engaged := target != null and _los
	if body.heavy_limb() >= 0 and inventory.has_med("tourniquet") and suppression < 1.3:
		return use_med("tourniquet")
	if body.heavy_torso() and inventory.has_med("medkit") and suppression < 1.0:
		return use_med("medkit")
	if body.light_count() > 0 and inventory.has_med("bandage") and (not engaged or suppression < 0.3 or body.light_count() > 1):
		return use_med("bandage")
	if body.has_fracture() and inventory.has_med("splint") and not engaged and suppression < 0.4:
		return use_med("splint")
	if body.in_pain() and inventory.has_med("painkillers") and body.painkiller <= 0.0:
		return use_med("painkillers")
	if body.total() < body.max_total() * 0.45 and inventory.has_med("medkit") and not engaged:
		return use_med("medkit")
	return false

func _try_loot() -> bool:
	if _loot_cd > 0.0 or U.root == null: return false
	var need_ammo := inventory.ammo_ratio() < 0.3
	var need_med := not inventory.has_med("bandage") or (role == Defs.Role.MEDIC and not inventory.has_med("medkit"))
	var need_gun := inventory.slots[Inventory.SLOT_PRIMARY] == null
	if not (need_ammo or need_med or need_gun): return false
	if (target != null and _los and suppression > 0.3) or suppression > 0.6: return false
	_loot_cd = 6.0
	var best = null
	var bd := 25.0 * 25.0
	for n in U.root.get_tree().get_nodes_in_group("lootable"):
		if not is_instance_valid(n) or not n.is_lootable(): continue
		var inv: Inventory = n.inventory
		var useful := need_gun and inv.slots[Inventory.SLOT_PRIMARY] != null
		if need_ammo:
			for i in 3:
				if inv.ammo_fits(i, inventory): useful = true
		if need_med and (inv.has_med("bandage") or inv.has_med("medkit")): useful = true
		if not useful: continue
		var d: float = n.global_position.distance_squared_to(global_position)
		if d < bd:
			bd = d; best = n
	if best == null:
		_loot_cd = 15.0
		return false
	_task = "loot"
	_task_target = best
	_task_t = 0.0
	return true

func _do_loot() -> void:
	var n = _task_target
	_task_t += 0.3
	if n == null or not is_instance_valid(n) or not n.is_lootable() or _task_t > 30.0 or (target != null and _los and suppression > 0.8):
		_task = ""
		_task_target = null
		_loot_cd = 20.0
		return
	var d := global_position.distance_to(n.global_position)
	if d > 1.4:
		_nav_to(n.global_position, false, true)
		return
	_nav_on = false
	_start_act("loot", 2.2, {node = n})
	_task = ""
	_task_target = null
	_loot_cd = 25.0
	if stance == STAND: stance = CROUCH; _apply_stance_shape()

func _try_grenade() -> void:
	if _nade_cd > 0.0 or inventory.frags <= 0 or target == null or not _los or target.kind != Unit.Kind.SOLDIER: return
	var to: Vector3 = target.global_position - global_position
	var d := U.flat(to).length()
	if d < 12.0 or d > 32.0 or randf() > 0.35:
		_nade_cd = 3.0
		return
	# friendlies near the target?
	for u in squad.members if squad != null else []:
		if is_instance_valid(u) and u != self and u.alive and u.global_position.distance_to(target.global_position) < 8.0:
			_nade_cd = 5.0
			return
	var ang := deg_to_rad(38.0)
	var g := 9.81
	var v0 := sqrt(d * g / sin(2.0 * ang)) * randf_range(0.93, 1.07)
	var dir := U.flat(to).normalized()
	var vel := dir * cos(ang) * v0 + Vector3.UP * sin(ang) * v0
	if _throw(vel, false):
		_nade_cd = randf_range(14.0, 30.0)
		yaw_deg = U.yaw_of(dir)

# ---------- navigation ----------
var _nav_final := Vector3.INF

func _nav_to(p: Vector3, sprint: bool, exact: bool) -> void:
	_nav_on = true
	_nav_sprint = sprint
	_nav_exact = exact
	if not _route.is_empty() and _nav_final.distance_squared_to(p) < 0.25: return
	_nav_final = p
	_route = PackedVector3Array()
	_route_i = 0
	_prog_best = 1e9
	_prog_t = 0.0
	_stuck_n = 0
	if World.I != null: _route = World.I.route_full(global_position, p)
	if _route.is_empty() or _route[_route.size() - 1].distance_squared_to(p) > 1.0: _route.append(p)
	_nav_goal = _route[0]
	_path_t = 0.0

var _path_t := 0.0               # A* refresh, about three times a second
var _path_pt := Vector3.INF      # corner to walk to right now

## Outdoors the A* grid gives the corner to walk to; indoors and on bridges the waypoint itself is right.
func _astar(goal: Vector3, dt: float) -> Vector3:
	if Paths.I == null or not Paths.I.ready_: return goal
	_path_t -= dt
	if _path_t <= 0.0 or (_path_pt != Vector3.INF and U.flat(_path_pt - global_position).length() < 0.6):
		_path_t = randf_range(0.28, 0.4)
		var out: bool = World.I.building_at(global_position) == null and World.water_depth(global_position.x, global_position.z) < 1.0
		if out and _detour_t <= 0.0 and _route_i < _route.size() - 1 and World.I.building_at(_route[_route_i + 1]) == null \
				and _route[_route_i + 1].distance_to(global_position) < 40.0 and World.I.building_at(goal) == null and Paths.I.clear(global_position, _route[_route_i + 1]):
			_route_i += 1
			_nav_goal = _route[_route_i]
			goal = _nav_goal
			_prog_best = 1e9
		_path_pt = Paths.I.steer_point(global_position, goal) if out else Vector3.INF
	return _path_pt if _path_pt != Vector3.INF else goal

## How close counts as "reached" for a waypoint: tight near doors and stairs.
func _way_r() -> float:
	if absf(_nav_goal.y - global_position.y) > 1.2 and World.I != null and World.I.building_at(_nav_goal) != null: return 0.0
	var a := _route[_route_i + 1]
	if U.flat(a - _nav_goal).length() < 1.9: return 0.3
	if World.I != null and World.I.building_at(_nav_goal) != null: return 0.45
	return 0.6 if U.flat(a - _nav_goal).length() < 9.0 else 3.0

var _apart := Vector3.ZERO
func _ai_steer(dt: float) -> void:
	if not _nav_on or knocked_t > 0.0:
		_wish = Vector3.ZERO
		_want_sprint = false
		if not (target != null and _los) and dragging == null and order_kind != ORD_GARRISON:
			pass
		return
	var goal := _nav_goal
	if _detour_t > 0.0:
		_detour_t -= dt
		goal = _detour
	var to := U.flat(goal - global_position)
	var dist := to.length()
	if _detour_t <= 0.0 and _route_i < _route.size() - 1 and dist < _way_r():
		_prog_best = 1e9
		_route_i += 1
		_nav_goal = _route[_route_i]
		goal = _nav_goal
		to = U.flat(goal - global_position)
		dist = to.length()
	var arrive := 0.45 if (_nav_exact and _route_i >= _route.size() - 1) else 1.5
	if dist < arrive and _detour_t <= 0.0 and _route_i >= _route.size() - 1:
		_nav_on = false
		_wish = Vector3.ZERO
		return
	if dist < arrive:
		_detour_t = 0.0
	var dir := to / maxf(dist, 0.001)
	if _detour_t <= 0.0 and dist > 0.8:
		var sp := U.flat(_astar(goal, dt) - global_position)
		if sp.length() > 0.15: dir = sp.normalized()
	# obstacle avoidance: keep a chosen side for a while so we slide round walls instead of dithering
	var goal_dir := dir
	_avoid_f += 1
	if _avoid_hold > 0.0:
		_avoid_hold -= dt
	elif _avoid_f % 4 == 0:
		_avoid = Vector3.ZERO
		var from := global_position + Vector3(0, 0.6, 0)
		var hit := U.ray(from, from + dir * 1.3, U.L_WORLD | U.L_VEHICLE, [get_rid()])
		var blocked: bool = not hit.is_empty() and hit.normal.y < 0.6
		if blocked:
			# stairs / steep but walkable ground: the floor 1 m ahead is less than 0.8 m higher -> keep going
			var ahead := global_position + dir * 1.0
			var fl := U.ray(ahead + Vector3(0, 1.5, 0), ahead - Vector3(0, 1.0, 0), U.L_WORLD)
			if not fl.is_empty() and fl.position.y - global_position.y < 0.8 and fl.normal.y > 0.6:
				blocked = false
		# low wall, fence, sandbags or a window sill: go over it
		if blocked and stance != PRONE and is_on_floor() and hit.collider is not CharacterBody3D and try_mantle(dir, 1.75): return
		if blocked:
			for ang in [45.0, 90.0, -45.0, -90.0, 135.0, -135.0]:
				var nd := dir.rotated(Vector3.UP, deg_to_rad(ang * _avoid_side))
				if U.ray(from, from + nd * 1.6, U.L_WORLD | U.L_VEHICLE, [get_rid()]).is_empty():
					_avoid = nd
					_avoid_hold = 0.7
					if ang < 0.0: _avoid_side = -_avoid_side
					break
	if _avoid != Vector3.ZERO: dir = (_avoid * 0.85 + dir * 0.15).normalized()
	# keep a little distance to everybody close
	if _avoid_f % 6 == 0:
		_apart = Vector3.ZERO
		for m in UnitGrid.near(global_position, 1.1):
			if m == self or not is_instance_valid(m) or not m.alive or m.team != team or m.kind != Unit.Kind.SOLDIER or m.vehicle != null: continue
			var off: Vector3 = U.flat(global_position - m.global_position)
			var l := off.length()
			if l < 1.1 and l > 0.01: _apart += off / l * (1.1 - l) * 1.5
	dir += _apart
	if dir.length() > 1.0: dir = dir.normalized()
	var slow := 1.0
	if _nav_exact and dist < 2.0: slow = clampf(dist / 2.0, 0.35, 1.0)
	_wish = dir * slow
	_want_sprint = _nav_sprint and stance == STAND and dist > 6.0
	# face movement unless fighting or dragging
	if dragging != null:
		yaw_deg = U.move_angle(yaw_deg, U.yaw_of(-dir), 240.0 * dt)
	elif not (target != null and _los and is_instance_valid(target)):
		yaw_deg = U.move_angle(yaw_deg, U.yaw_of(dir), 300.0 * dt)
	# stuck detection: no real progress toward the current waypoint for ~3 s -> detour to one side
	if _detour_t > 0.0 or _act != "" or dragging != null:
		return
	var wd := U.flat(_nav_goal - global_position).length()
	if wd < _prog_best - 0.7:
		_prog_best = wd
		_prog_t = 0.0
		if _stuck_n > 0 and wd < 2.0: _stuck_n = 0
	else:
		_prog_t += dt
	if _prog_t > 3.0:
		_prog_t = 0.0
		_prog_best = 1e9
		_stuck_n += 1
		if _stuck_n >= 3 and order_kind == ORD_GARRISON and _gar_key != "" and U.flat(_gar_spot - global_position).length() < 18.0:
			global_position = _gar_spot + Vector3(0, 0.05, 0)
			velocity = Vector3.ZERO
			_nav_on = false
			_stuck_n = 0
			return
		if _stuck_n >= 4 and _stuck_n % 2 == 0 and Paths.I != null and Paths.I.ready_ and _cam_d2 > 400.0 and World.I.building_at(global_position) == null:
			var fs := Paths.I.free_step(global_position, _nav_goal)
			if fs.distance_to(global_position) < 5.0:
				global_position = fs + Vector3(0, 0.1, 0)      # wedged where nobody is looking: put him on the path
				velocity = Vector3.ZERO
				return
		if _stuck_n >= 10:
			_nav_on = false
			_stuck_n = 0
			return
		var sd := 1.0 if _stuck_n % 2 == 1 else -1.0
		sd *= _avoid_side
		var side := Vector3(-goal_dir.z, 0, goal_dir.x) * sd
		_detour = global_position + side * (4.0 + 1.5 * _stuck_n) - goal_dir * 1.5
		_detour_t = 2.0 + 0.4 * _stuck_n

# ======================================================================
# animation (visual only)
# ======================================================================
func _process(dt: float) -> void:
	if not alive or rig == null: return
	if vehicle != null:
		_animate_sit(minf(dt, 0.1))
		return
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		_cam_d2 = cam.global_position.distance_squared_to(global_position)
	if cam != null and not possessed:
		var d2 := _cam_d2
		var every := 1
		if not cam.is_position_in_frustum(global_position + Vector3(0, 1.0, 0)) and d2 > 9.0: every = 10
		elif d2 > 300.0 * 300.0: every = 6
		elif d2 > 140.0 * 140.0: every = 4
		elif d2 > 55.0 * 55.0: every = 2
		_lod_look(d2)
		if every > 1:
			_anim_skip += 1
			_anim_acc += dt
			if _anim_skip % every != 0: return
			dt = _anim_acc
	_anim_acc = 0.0
	_animate(minf(dt, 0.1))

# ------------------------------------------------------------------ walk cycle
## Blend weights ease between idle, walk, run, crouch and air. While a foot is planted it moves backwards under the body at exactly the
## speed the body moves forward, so it stands still on the ground. Stride and rhythm come from the real speed, in any direction.
const THIGH := 0.44
const SHIN := 0.475
var _w_move := 0.0
var _w_run := 0.0
var _w_crouch := 0.0
var _w_air := 0.0
var _gait_p := 0.0               # 0..1, left foot lands at 0, right at 0.5
var _stride := 0.8
var _foot_l := Vector3.ZERO      # foot targets relative to the hip centre on the ground
var _foot_r := Vector3.ZERO
var _loco := 1.0
var _hv_prev := Vector3.ZERO
var _lean_a := Vector2.ZERO
var _land := Ease.Spring.new(140.0, 15.0)
var _air_v := 0.0
var _turn_w := 0.0
var _yaw_prev := 0.0
var foot_down := [false, false]  # for tests and dust

func _gait(dt: float, hv: Vector3, spd: float) -> void:
	var floor_ := is_on_floor() or _mant_t >= 0.0 or _was_floor
	var b := 1.0 - exp(-10.0 * dt)
	var turn := absf(U.angle_diff(_yaw_prev, yaw_deg)) / maxf(dt, 0.001)
	_yaw_prev = yaw_deg
	_turn_w = lerpf(_turn_w, clampf((turn - 70.0) / 120.0, 0.0, 1.0) if spd < 0.4 else 0.0, 1.0 - exp(-8.0 * dt))      # shuffle when turning on the spot
	_w_move = lerpf(_w_move, clampf(spd / 0.7, 0.0, 1.0), b)
	_w_run = lerpf(_w_run, clampf((spd - 1.9) / 2.4, 0.0, 1.0), b)
	_w_crouch = lerpf(_w_crouch, 1.0 if stance == CROUCH else 0.0, b)
	_w_air = lerpf(_w_air, 0.0 if floor_ else 1.0, 1.0 - exp(-(14.0 if floor_ else 9.0) * dt))
	if not floor_: _air_v = velocity.y
	elif _air_v < -1.5:
		_land.kick(Vector3(0, clampf(-_air_v * 0.22, 0.2, 2.2), 0))
		_air_v = 0.0
	_land.step(dt)
	# part of the cycle a foot is on the ground, and how far the body travels over it
	var duty := lerpf(0.62, 0.36, _w_run)
	var side := absf(hv.dot(Vector3(U.dir_yaw(yaw_deg).z, 0, -U.dir_yaw(yaw_deg).x))) / maxf(spd, 0.1)
	var want := clampf(0.42 + spd * 0.16, 0.45, 0.74) * lerpf(1.0, 0.8, _w_crouch) * lerpf(1.0, 0.78, clampf(side, 0.0, 1.0))
	_stride = lerpf(_stride, want, b)
	var before := _gait_p
	_gait_p = fposmod(_gait_p + dt * (spd * duty / _stride + _turn_w * 1.6), 1.0)
	var ld := hv.normalized() if spd > 0.05 else U.dir_yaw(yaw_deg)
	ld = ld.rotated(Vector3.UP, -deg_to_rad(yaw_deg))
	var n := get_floor_normal() if is_on_floor() else Vector3.UP
	n = n.rotated(Vector3.UP, -deg_to_rad(yaw_deg))
	_foot_l = _foot(0, _gait_p, duty, ld, n, 1.0)
	_foot_r = _foot(1, fposmod(_gait_p + 0.5, 1.0), duty, ld, n, -1.0)
	# steps you can hear, on the frame the foot lands
	if not possessed and spd > 1.0 and floor_ and stance != PRONE and FX.I != null and _cam_d2 < 1400.0:
		if _gait_p < before or (before < 0.5 and _gait_p >= 0.5): FX.I.sound_key("step", global_position, 0.35 + 0.45 * _w_run, randf_range(0.86, 1.12))

func _foot(i: int, p: float, duty: float, d: Vector3, n: Vector3, side: float) -> Vector3:
	var walk: Vector3
	foot_down[i] = p < duty
	if p < duty: walk = d * (_stride * (0.5 - p / duty))
	else:
		var u := (p - duty) / (1.0 - duty)
		walk = d * (_stride * (Ease.in_out(u) - 0.5)) + Vector3(0, sin(u * PI) * lerpf(0.09, 0.27, _w_run) + (1.0 - u) * 0.1 * _w_run, 0)
	var lift := maxf(0.0, sin((p + 0.1) * TAU)) * 0.1 * _turn_w
	var idle := Vector3(side * 0.025, lift, 0.06 * side).lerp(Vector3(side * 0.05, lift, 0.2 * side - 0.03), _w_crouch)
	var f := idle.lerp(walk, _w_move)
	# in the air: knees up while rising, legs reaching down again when falling
	var up := clampf(0.5 + _air_v * 0.12, 0.0, 1.0)
	var air := Vector3(side * 0.03, lerpf(0.1, 0.38, up) + (0.12 if side > 0.0 else 0.0), lerpf(0.1, 0.3, up) * side)
	f = f.lerp(air, _w_air)
	if _w_air < 0.5 and n.y > 0.6: f.y += clampf(-(n.x * f.x + n.z * f.z) / n.y, -0.3, 0.3)       # slope under the foot
	return f

## Two-bone leg: hip pitch, hip roll, knee.
func _leg(f: Vector3, _hip_x: float) -> Vector3:
	var v := Vector3(f.x, f.y - (_hip_h - 0.02), f.z)
	var l := clampf(v.length(), 0.3, THIGH + SHIN - 0.004)
	var kn := PI - acos(clampf((THIGH * THIGH + SHIN * SHIN - l * l) / (2.0 * THIGH * SHIN), -1.0, 1.0))
	var down := THIGH + SHIN * cos(kn)          # the bent leg in its own plane: this far down, SHIN * sin(kn) back
	var roll := asin(clampf(v.x / down, -0.9, 0.9))
	return Vector3(atan2(-v.z, -v.y) - atan2(SHIN * sin(kn), down * cos(roll)), roll, kn)

## Far soldiers lose the parts nobody can make out: slung gear first, then the shadows of small pieces.
var _look_t := 0
func _lod_look(d2: float) -> void:
	var t := 0 if d2 < 70.0 * 70.0 else (1 if d2 < 150.0 * 150.0 else 2)
	if t == _look_t or not alive: return
	_look_t = t
	for m in [_stow_back, _stow_launcher, _stow_hip]: m.visible = t == 0
	for h in [neck, sh_l, sh_r, el_l, el_r, kn_l, kn_r]:
		for c in h.get_children():
			if c is MeshInstance3D: c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if t == 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON

func _animate(dt: float) -> void:
	_anim_t += dt
	rotation.y = deg_to_rad(yaw_deg)
	var k := 1.0 - exp(-12.0 * dt)
	var hv := Vector3(velocity.x, 0, velocity.z)
	var spd := hv.length()
	var fwd := U.dir_yaw(yaw_deg)
	var fdot := hv.dot(fwd)
	var dirsgn := -1.0 if fdot < -0.3 else 1.0
	_gait(dt, hv, spd)
	_phase = _gait_p * TAU
	var lying := body.downed or dragged_by != null
	var dragged := dragged_by != null
	var prone := stance == PRONE and not lying
	var crouch := stance == CROUCH and not lying
	var pr := deg_to_rad(pitch_deg)
	var breathe := sin(_anim_t * (1.7 if stamina > 60.0 else 3.2)) * (0.015 if stamina > 60.0 else 0.04)
	# whole body pitch (prone face down, downed on the back)
	var rp_t := 90.0 if prone else (-88.0 if lying else 0.0)
	_rig_pitch = lerpf(_rig_pitch, rp_t, 1.0 - exp(-7.0 * dt))
	var amp := clampf(spd / 3.2, 0.0, 1.3) * 0.55
	var bob := absf(sin(_phase)) * 0.035 * minf(spd / 3.0, 1.5)
	var hh := HIP_Y - 0.03 - _w_move * (0.03 + 0.025 * _w_run) - bob * 0.8 - _land.x.y
	hh = lerpf(hh, 0.6 + 0.09 * _w_move - _land.x.y * 0.5, _w_crouch)
	if prone or lying: hh = 0.17
	if not is_on_floor() and not lying: hh += 0.0
	_hip_h = lerpf(_hip_h, hh, 1.0 - exp(-9.0 * dt))
	var rb := Basis(Vector3.RIGHT, deg_to_rad(_rig_pitch))
	rig.basis = rb
	rig.position = Vector3(0, _hip_h, 0) - rb * Vector3(0, HIP_Y, 0)
	var s1 := sin(_phase)
	var c1 := cos(_phase)
	# legs
	var tl := Vector3.ZERO
	var tr := Vector3.ZERO
	var kl := 0.05
	var kr := 0.05
	if lying:
		if dragged:
			tl = Vector3(0.05, 0, 0.12); tr = Vector3(0.05, 0, -0.12); kl = 0.1; kr = 0.15
		else:
			var writhe := sin(_anim_t * 2.1) * 0.12
			tl = Vector3(-0.7 + writhe, 0, 0.1); kl = 1.2 + writhe
			tr = Vector3(-0.1 + s1 * 0.3 * minf(spd, 1.0), 0, -0.1); kr = 0.2 + maxf(0.0, c1) * 0.6 * minf(spd, 1.0)
	elif prone:
		var m := minf(spd / 0.5, 1.0)
		tl = Vector3(0.0, 0, 0.18 + maxf(0.0, s1) * 0.55 * m); kl = 0.1 + maxf(0.0, s1) * 1.3 * m
		tr = Vector3(0.0, 0, -0.18 - maxf(0.0, -s1) * 0.55 * m); kr = 0.1 + maxf(0.0, -s1) * 1.3 * m
	else:
		var fl := _leg(_foot_l, 0.1)
		var fr := _leg(_foot_r, -0.1)
		tl = Vector3(fl.x, 0, fl.y); kl = fl.z
		tr = Vector3(fr.x, 0, fr.y); kr = fr.z
	# once the body is up and walking the feet are set exactly, so a planted foot stays where it is on the ground
	_loco = move_toward(_loco, 0.0 if prone or lying else 1.0, dt * 3.0)
	var lk := lerpf(k, 1.0, Ease.in_out(_loco)) if not (prone or lying) else k
	th_l.rotation = th_l.rotation.lerp(tl, lk)
	th_r.rotation = th_r.rotation.lerp(tr, lk)
	kn_l.rotation = kn_l.rotation.lerp(Vector3(kl, 0, 0), lk)
	kn_r.rotation = kn_r.rotation.lerp(Vector3(kr, 0, 0), lk)
	# torso / head
	var sp_t := Vector3(0.05 + breathe, 0, -lean * 0.3)
	var ch_t := Vector3(-pr * 0.25 + breathe * 0.5, 0, -lean * 0.15)
	var nk_t := Vector3(-pr * 0.5, 0, 0)
	# lean into acceleration, twist against the legs, sway from foot to foot
	var acc_l := (hv - _hv_prev) / maxf(dt, 0.001)
	_hv_prev = hv
	_lean_a = _lean_a.lerp(Vector2(acc_l.dot(fwd), acc_l.dot(Vector3(fwd.z, 0, -fwd.x))) * 0.018, 1.0 - exp(-7.0 * dt)).limit_length(0.22)
	var twist := sin(_phase) * (0.05 + 0.1 * _w_run) * _w_move
	sp_t.x += lerpf(0.02, 0.2, _w_run) * _w_move * (1.0 if fdot >= -0.3 else -0.4) + _w_crouch * 0.24 + _lean_a.x - _w_air * 0.1 + _land.x.y * 1.4
	sp_t.z += _lean_a.y * -0.8 + cos(_phase) * 0.03 * _w_move
	sp_t.y += twist
	ch_t.y -= twist * 1.6
	if prone:
		sp_t = Vector3(-0.15, 0, sin(_phase) * 0.08 * minf(spd, 1.0))
		ch_t = Vector3(-0.35 - pr * 0.3, 0, 0)
		nk_t = Vector3(-0.85 - pr * 0.3, 0, 0)
	elif lying:
		sp_t = Vector3(0.0, 0, 0)
		ch_t = Vector3(0.08 + breathe * 2.0, 0, 0)
		nk_t = Vector3(0.25, 0.6 * sin(_anim_t * 0.6), 0) if not dragged else Vector3(-0.3, 0.3, 0)
	sp_t.x += _flinch * 0.42
	if dragging != null: sp_t.x = 0.45
	spine.rotation = spine.rotation.lerp(sp_t, k)
	chest.rotation = chest.rotation.lerp(ch_t, k)
	neck.rotation = neck.rotation.lerp(nk_t, k)
	# aim pivot + weapon
	var engaging := possessed or (target != null and _los) or _act == "reload"
	var low_t := 0.0
	if sprinting: low_t = 1.0
	elif not engaging or dragging != null or _act == "med" or _act == "loot" or _act == "throw": low_t = 0.55
	if lying: low_t = 1.0
	_wlow = lerpf(_wlow, low_t, 1.0 - exp(-8.0 * dt))
	if lying:
		aim.rotation = aim.rotation.lerp(Vector3(1.3, 0.4, 0.3), k)
	else:
		var ad := U.dir_yaw_pitch(yaw_deg, pitch_deg)
		aim.global_basis = Basis.looking_at(ad, Vector3.UP, true)
	var s = current_weapon()
	var cls: int = s.w.cls if s != null else Defs.WClass.RIFLE
	var wp := Vector3(-0.1, -0.05, 0.1)
	if cls == Defs.WClass.PISTOL: wp = Vector3(-0.04, -0.03, 0.34)
	elif cls == Defs.WClass.LAUNCHER: wp = Vector3(-0.17, 0.02, -0.02)
	elif cls == Defs.WClass.MG: wp = Vector3(-0.1, -0.08, 0.08)
	var roll := 0.0
	if _act == "reload": roll = sin(action_progress() * PI) * 0.6
	if _act == "switch": roll = sin(action_progress() * PI) * 0.4
	wpn.position = wp + Vector3(0.04 * _wlow, -0.06 * _wlow, -0.04 * _recoil)
	wpn.rotation = Vector3(0.75 * _wlow - 0.12 * _recoil, -0.55 * _wlow, roll)
	# hands (IK in chest space)
	var gp := wpn.global_position
	var lg: Vector3 = _wdata.get("lgrip", Vector3(0, 0, 0.25))
	var r_t := gp
	var l_t := wpn.global_transform * lg
	var cx := chest.global_transform
	var p := action_progress()
	match _act:
		"reload":
			var mag := wpn.global_transform * Vector3(0, -0.1, 0.1)
			var pouch := cx * Vector3(0.08, 0.12, 0.2)
			if p < 0.25: l_t = l_t.lerp(mag, p / 0.25)
			elif p < 0.5: l_t = mag.lerp(pouch, (p - 0.25) / 0.25)
			elif p < 0.8: l_t = pouch.lerp(mag, (p - 0.5) / 0.3)
			else: l_t = mag.lerp(l_t, (p - 0.8) / 0.2)
		"throw":
			if p < 0.5: r_t = cx * Vector3(-0.28, 0.5, -0.2)
			else: r_t = cx * Vector3(-0.15, 0.45, 0.5)
		"med", "loot":
			var wig := sin(_anim_t * 9.0) * 0.04
			r_t = cx * Vector3(-0.1, -0.25 + wig, 0.45)
			l_t = cx * Vector3(0.1, -0.25 - wig, 0.45)
	if dragging != null and is_instance_valid(dragging) and dragging.chest != null:
		r_t = dragging.chest.global_position + Vector3(0, 0.1, 0)
	if lying:
		if dragged:
			r_t = cx * Vector3(-0.15, 0.75, 0.05)
			l_t = cx * Vector3(0.15, 0.75, 0.05)
		else:
			l_t = cx * Vector3(0.04, 0.1, 0.2)
			r_t = cx * Vector3(-0.38, -0.15, 0.08 + sin(_anim_t * 1.3) * 0.05)
	if _look_t == 2 and not lying: return            # hands stay where they were: too far to see
	if not seg_severed[SEG_UARM_R] and not seg_severed[SEG_FARM_R]:
		_ik(sh_r, el_r, r_t, Vector3(-0.6, -1.0, -0.5), -1.0)
	if not seg_severed[SEG_UARM_L] and not seg_severed[SEG_FARM_L]:
		_ik(sh_l, el_l, l_t, Vector3(0.6, -1.0, -0.5), 1.0)

## Sitting in a heli door: hips on the seat (0.45 m), thighs forward, shins down, weapon across the lap.
func _animate_sit(dt: float) -> void:
	_anim_t += dt
	var k := 1.0 - exp(-10.0 * dt)
	rig.basis = Basis()
	rig.position = Vector3(0, 0.45 - HIP_Y, 0)
	_rig_pitch = 0.0
	_hip_h = 0.45
	var sway := sin(_anim_t * 1.3) * 0.05
	th_l.rotation = th_l.rotation.lerp(Vector3(-1.5, 0, 0.12), k)
	th_r.rotation = th_r.rotation.lerp(Vector3(-1.45, 0, -0.12), k)
	kn_l.rotation = kn_l.rotation.lerp(Vector3(1.45 + sway, 0, 0), k)
	kn_r.rotation = kn_r.rotation.lerp(Vector3(1.4 - sway, 0, 0), k)
	spine.rotation = spine.rotation.lerp(Vector3(0.12, 0, 0), k)
	chest.rotation = chest.rotation.lerp(Vector3(0.05, 0, 0), k)
	neck.rotation = neck.rotation.lerp(Vector3(0.1, sin(_anim_t * 0.4) * 0.5, 0), k)
	aim.rotation = aim.rotation.lerp(Vector3(0.9, 0.0, 0.0), k)
	wpn.position = Vector3(-0.05, -0.1, 0.1)
	wpn.rotation = Vector3(0.0, -1.2, 0.0)
	var r_t := wpn.global_position
	var l_t := wpn.global_transform * Vector3(_wdata.get("lgrip", Vector3(0, 0, 0.25)))
	if not seg_severed[SEG_UARM_R] and not seg_severed[SEG_FARM_R]: _ik(sh_r, el_r, r_t, Vector3(-0.6, -1.0, -0.5), -1.0)
	if not seg_severed[SEG_UARM_L] and not seg_severed[SEG_FARM_L]: _ik(sh_l, el_l, l_t, Vector3(0.6, -1.0, -0.5), 1.0)

## Two-bone IK in the chest's space: upper pivot -Y toward the elbow, lower pivot -Y toward the hand.
func _ik(up: Node3D, lo: Node3D, target_w: Vector3, pole: Vector3, side: float) -> void:
	var t := chest.to_local(target_w)
	var s := up.position
	var d := t - s
	var dl := clampf(d.length(), 0.08, UPPER + LOWER - 0.005)
	var dn := d.normalized() if d.length() > 0.001 else Vector3.DOWN
	var ca := (UPPER * UPPER + dl * dl - LOWER * LOWER) / (2.0 * UPPER * dl)
	var ang := acos(clampf(ca, -1.0, 1.0))
	var pp := pole - dn * dn.dot(pole)
	if pp.length_squared() < 1e-6: pp = Vector3(side, 0, 0)
	pp = pp.normalized()
	var u := (dn * cos(ang) + pp * sin(ang)).normalized()
	var e := s + u * UPPER
	var f := (s + dn * dl - e).normalized()
	var n := dn.cross(pp).normalized()
	if n.x * side < 0.0: n = -n
	up.basis = _down_basis(u, n)
	lo.basis = up.basis.inverse() * _down_basis(f, n)

static func _down_basis(dir: Vector3, hint: Vector3) -> Basis:
	var y := -dir.normalized()
	var x := hint - y * y.dot(hint)
	if x.length_squared() < 1e-6: x = Vector3.RIGHT
	x = x.normalized()
	var z := x.cross(y)
	return Basis(x, y, z)

# ======================================================================
# HUD helpers
# ======================================================================
func ammo_text() -> String:
	var s = current_weapon()
	if s == null: return "--"
	return "%s  %d | %d" % [s.w.name, s.loaded, s.mags]

func status_text() -> String:
	var a: Array = []
	if body.downed: a.append("DOWNED %ds" % int(body.downed_t))
	if body.heavy_count() > 0: a.append("HEAVY BLEED")
	elif body.light_count() > 0: a.append("BLEEDING")
	if body.has_fracture(): a.append("FRACTURE")
	if body.in_pain(): a.append("PAIN")
	if dragging != null: a.append("DRAGGING")
	if dragged_by != null: a.append("BEING DRAGGED")
	return " ".join(a)
