class_name Tank
extends Unit
## OWNER: vehicle agent. Heavy main battle tank: detailed procedural model, terrain-following suspension,
## sloped armour by facing + impact angle, modules (engine, tracks, turret ring, gun), crew, AP/HE main gun,
## coaxial MG, smoke launchers, crushing props/walls/infantry, cook-off with the turret thrown off.
##
## Player API: drive_input(throttle -1..1, steer -1 left..+1 right, dt), aim_turret(yaw_world_deg, pitch_deg),
##   fire_main()->bool, fire_coax(held), select_ammo(i 0=AP 1=HE), pop_smoke()->bool,
##   camera_anchor() gunner sight (looks down its -Z along the gun), third_person_anchor().
## HUD helpers: status_text(), reload_progress() 0..1, ammo_name(), gun_dir(), modules, crew, hp, HP_MAX.

signal fired(ammo_kind: int)

const AI_GUN_REACH := 115.0      # crews open fire inside this distance (m)
var HP_MAX: float = Config.num("units", "health", "tank", 1000.0)
var MAX_FWD: float = Config.num("units", "speed", "tank", 14.0)           # m/s (~50 km/h)
var MAX_REV := 4.5
var ACCEL := 2.3
var BRAKE := 7.5
var TURN_RATE := 32.0         # deg/s neutral steer
var TRAVERSE := 26.0          # deg/s
var ELEVATE := 9.0
var PITCH_MIN := -8.0
var PITCH_MAX := 20.0
const MAX_CLIMB := 34.0         # deg
const FORD_DEPTH := 1.3         # m of water a tank can wade
const RING_POS := Vector3(0, 1.66, -0.25)
var ring_p := RING_POS
var WHEELED := false           # wheels need to roll to turn (LightVehicle)
var _hull_c := Vector3(0, 1.22, 0.05)
var _tur_c := Vector3(0, 0.37, 0)
const TRUNNION := Vector3(0, 0.42, 1.75)
const CUPOLA := Vector3(0.55, 0.85, -0.4)
const TRACK_X := 1.45
const WHEEL_Z := [-2.55, -1.53, -0.51, 0.51, 1.53, 2.55]
const WHEEL_R := 0.38
const AMMO_NAMES := ["AP", "HE"]

## aliases read by Player / HUD
var ammo_idx: int:
	get: return ammo_sel
var reload_left: float:
	get: return maxf(reload_t, 0.0) if loaded < 0 else 0.0
var main_weapon: Defs.Weapon:
	get: return Defs.TANK_AP if ammo_sel == 0 else Defs.TANK_HE

var turret_yaw := 0.0           # degrees, relative to hull
var gun_pitch := 0.0            # degrees, + up
var yaw_deg := 0.0
var hp := HP_MAX
var max_hp := HP_MAX
var armor_mult := 1.0           # campaign / difficulty upgrades
var reload_mult := 1.0
var speed := 0.0                # m/s along hull forward
var yaw_rate := 0.0             # deg/s, + = turning left (toward +X)
var throttle := 0.0
var steer := 0.0
var aim_dir := Vector3.FORWARD  # world direction the gunner wants
var ammo_sel := 0
var ammo := [30, 20]
var ammo_max := [30, 20]
var loaded := 0                 # -1 = gun empty
var reload_t := 0.0
var reload_total := 6.5
var coax_mag := 250
var coax_spare := 6
var smoke_charges := 2
var modules := {"engine": 100.0, "tracks_l": 100.0, "tracks_r": 100.0, "turret_ring": 100.0, "gun": 100.0}
var crew := {"driver": true, "gunner": true, "commander": true}
var buttoned := false
# last_attacker lives on Unit
var catastrophic := false
var engine_fire := 0.0

# internals
var _input_t := 1.0
var _coax_held := false
var _coax_cd := 0.0
var _coax_reload := 0.0
var _coax_shots := 0
var _hit_t := 99.0               # seconds since last hit
var _swap_t := 0.0
var _repair_t := 0.0
var _ext_used := false
var _cook_t := -1.0
var _burn_t := 0.0
var _smoke_t := 0.0
var _crush_t := 0.0
var _prev_speed := 0.0
var _sp_pitch := 0.0
var _sp_pitch_v := 0.0
var _sp_roll := 0.0
var _sp_roll_v := 0.0
var _gnd_normal := Vector3.UP
var _recoil := 0.0
var _track_off := [0.0, 0.0]
var _wheel_ang := [0.0, 0.0]
var _side_v := [0.0, 0.0]
var _excl: Array = []
var _engine_snd: AudioStreamPlayer3D
var _track_snd: AudioStreamPlayer3D
var _fire_snd: AudioStreamPlayer3D
var _anim_skip := 0
var _pf := 0
var _gy := 0.0
var _gn_target := Vector3.UP
var _settled := false
var _wet := false
var _on_terrain := false
var _path := PackedVector3Array()
var _path_i := 0
var _base := Vector3.ZERO
var _col_key := Vector4(99, 99, 99, 99)

# AI
var _ai_t := 0.0
var _ai_heading := 0.0
var _ai_threat := Vector3.ZERO
var _ai_has_threat := false
var _ai_los := false
var _ai_forced := false
var _ai_burst := 0.0
var _ai_stuck := 0.0
var _ai_reverse := 0.0
var _ai_last_pos := Vector3.ZERO
var _ai_check_t := 0.0
var _ai_fire_delay := 0.0
var _ai_detour := 0.0
var _ai_detour_t := 0.0
var _ram_t := 0.0

const TRACK_PHASES := 24
static var _track_cache: Array = []      # PackedFloat32Array per phase (shared by all tanks)

# nodes
var tilt: Node3D
var hull: Node3D
var turret: Node3D
var gun: Node3D
var barrel: Node3D
var muzzle: Node3D
var coax_muzzle: Node3D
var sight: Node3D
var tp_anchor: Node3D
var hatch: Node3D
var commander_fig: Node3D
var antennas: Array = []
var col_hull: CollisionShape3D
var col_turret: CollisionShape3D
var col_cmdr: CollisionShape3D
var cmdr_area: Area3D
var track_mm: Array = []         # MultiMeshInstance3D per side
var wheel_mm: MultiMeshInstance3D
var sprocket_mm: MultiMeshInstance3D
var _track_pts: Array = []       # [PackedVector2Array (z,y), PackedFloat32Array cumulative]
var _track_len := 1.0
var _links := 0
var dust_l: CPUParticles3D
var dust_r: CPUParticles3D
var exhaust: CPUParticles3D
var _model_built := false

func setup(t: int) -> void:
	team = t
	kind = Kind.TANK
	title = "Battle tank"
	if not _model_built: _build()

func _ready() -> void:
	kind = Kind.TANK
	if not _model_built: _build()
	collision_layer = U.L_VEHICLE
	collision_mask = U.L_WORLD | U.L_VEHICLE
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	yaw_deg = rad_to_deg(rotation.y)
	_ai_heading = yaw_deg
	aim_dir = U.dir_yaw(yaw_deg)
	_excl = [get_rid()]
	_ai_last_pos = global_position
	_ai_t = randf() * 0.4
	if exhaust != null and alive: exhaust.emitting = true
	if FX.I != null:
		_engine_snd = FX.I.loop("engine_tank", self)
		_track_snd = FX.I.loop("tracks", self)

# =====================================================================================  MODEL
func _build() -> void:
	_model_built = true
	var base: Color = Defs.TEAM_VEHICLE[team]
	var mud := Color(0.27, 0.22, 0.16)
	var dark := Color(0.12, 0.12, 0.11)
	var steel := Color(0.30, 0.30, 0.28)
	var camo := base.darkened(0.35).lerp(Color(0.2, 0.17, 0.12), 0.3)
	tilt = U.pivot(self, Vector3.ZERO, "Tilt")
	hull = U.pivot(tilt, Vector3.ZERO, "Hull")

	# ---------- hull paint
	var b := VehicleUtil.Builder.new()
	b.extrude(PackedVector2Array([Vector2(-3.2, 0.5), Vector2(2.6, 0.5), Vector2(3.5, 1.15), Vector2(-3.35, 1.15)]), "zy", 2.2, Vector3.ZERO, base.lerp(mud, 0.45))
	b.extrude(PackedVector2Array([Vector2(-3.4, 1.12), Vector2(2.95, 1.12), Vector2(3.6, 1.18), Vector2(2.35, 1.66), Vector2(-3.15, 1.66), Vector2(-3.45, 1.42)]), "zy", 3.5, Vector3.ZERO, base)
	# glacis applique / weld seams
	b.box(Vector3(3.3, 0.05, 0.05), Vector3(0, 1.38, 3.0), base.darkened(0.2), Vector3(-25, 0, 0))
	b.box(Vector3(0.05, 0.06, 6.2), Vector3(1.0, 1.67, -0.3), base.darkened(0.15))
	b.box(Vector3(0.05, 0.06, 6.2), Vector3(-1.0, 1.67, -0.3), base.darkened(0.15))
	# driver hatch + periscopes
	b.box(Vector3(0.7, 0.07, 0.6), Vector3(0, 1.69, 2.05), base.darkened(0.08))
	for i in 3:
		b.box(Vector3(0.16, 0.1, 0.1), Vector3(-0.22 + i * 0.22, 1.72, 2.4), dark)
	# side skirts: 5 panels per side with per-panel tint (block look), mud on lower edge
	for sx in [-1.0, 1.0]:
		for i in 5:
			var z := -3.0 + i * 1.26
			var c := VehicleUtil.vary(base, 0.06)
			b.box(Vector3(0.07, 0.34, 1.22), Vector3(sx * 1.8, 1.0, z + 0.6), c)
			b.box(Vector3(0.075, 0.1, 1.22), Vector3(sx * 1.8, 0.79, z + 0.6), c.lerp(mud, 0.6))
			b.box(Vector3(0.08, 0.04, 0.04), Vector3(sx * 1.84, 1.12, z + 0.1), steel)
		# fenders front & rear
		b.box(Vector3(0.65, 0.05, 0.55), Vector3(sx * 1.45, 1.2, 3.35), base, Vector3(-18, 0, 0))
		b.box(Vector3(0.65, 0.05, 0.4), Vector3(sx * 1.45, 1.2, -3.45), base)
		# headlights / tail lights
		b.box(Vector3(0.22, 0.16, 0.12), Vector3(sx * 1.1, 1.28, 3.18), dark)
		b.box(Vector3(0.14, 0.1, 0.03), Vector3(sx * 1.1, 1.28, 3.25), Color(0.85, 0.82, 0.65))
		b.box(Vector3(0.12, 0.08, 0.04), Vector3(sx * 1.4, 1.45, -3.46), Color(0.55, 0.08, 0.06))
		# tow hooks
		b.box(Vector3(0.1, 0.2, 0.18), Vector3(sx * 0.75, 0.85, 3.42), steel, Vector3(-30, 0, 0))
		b.box(Vector3(0.1, 0.2, 0.18), Vector3(sx * 0.75, 0.9, -3.4), steel)
		# stowage boxes on rear sponsons
		b.box(Vector3(0.6, 0.38, 1.1), Vector3(sx * 1.45, 1.86, -2.55), VehicleUtil.vary(base, 0.05))
		b.box(Vector3(0.62, 0.04, 1.12), Vector3(sx * 1.45, 2.06, -2.55), base.darkened(0.1))
		# tools: shovel + tow cable on hull side top
		b.box(Vector3(0.05, 0.05, 1.3), Vector3(sx * 1.62, 1.7, 0.6), Color(0.35, 0.25, 0.15))
		b.box(Vector3(0.18, 0.03, 0.28), Vector3(sx * 1.62, 1.7, 1.35), steel)
		b.cyl(0.035, 4.2, Vector3(sx * 1.68, 1.62, -0.7), 2, Color(0.22, 0.2, 0.18), 6)
	# engine deck grilles
	for i in 7:
		b.box(Vector3(2.0, 0.05, 0.12), Vector3(0, 1.68, -1.5 - i * 0.24), dark)
	b.box(Vector3(2.3, 0.08, 0.06), Vector3(0, 1.69, -1.3), base.darkened(0.2))
	# rear plate: exhaust louvres, spare track links, jerry cans
	b.box(Vector3(2.4, 0.18, 0.08), Vector3(0, 1.3, -3.44), dark)
	for i in 4:
		b.box(Vector3(0.55, 0.06, 0.2), Vector3(-0.85 + i * 0.57, 1.05, -3.36), Color(0.16, 0.15, 0.14))
	b.box(Vector3(0.28, 0.4, 0.16), Vector3(1.15, 1.45, -3.5), Color(0.25, 0.3, 0.2))
	b.box(Vector3(0.28, 0.4, 0.16), Vector3(-1.15, 1.45, -3.5), Color(0.25, 0.3, 0.2))
	# turret ring collar
	b.cyl(1.32, 0.12, ring_p + Vector3(0, -0.02, 0), 1, base.darkened(0.25), 20)
	# camo blotches
	for i in 7:
		var z := randf_range(-2.8, 2.2)
		b.box(Vector3(0.02, randf_range(0.2, 0.35), randf_range(0.6, 1.4)), Vector3(1.84, 1.0, z), camo)
		b.box(Vector3(0.02, randf_range(0.2, 0.35), randf_range(0.6, 1.4)), Vector3(-1.84, 1.0, -z), camo)
		b.box(Vector3(randf_range(0.5, 1.1), 0.02, randf_range(0.4, 1.0)), Vector3(randf_range(-1.3, 1.3), 1.665, randf_range(-1.0, 1.0)), camo)
	b.commit(hull, VehicleUtil.paint_mat(0.74, 0.22), "HullPaint")

	# ---------- hull dark metal: return rollers, sprocket covers, suspension arms
	var d := VehicleUtil.Builder.new()
	for sx in [-1.0, 1.0]:
		for z in [-1.6, 0.0, 1.6]:
			d.cyl(0.11, 0.3, Vector3(sx * TRACK_X, 1.03, z), 0, steel, 8)
		for wz in WHEEL_Z:
			d.box(Vector3(0.2, 0.12, 0.5), Vector3(sx * 1.2, 0.55, float(wz) - 0.2), dark, Vector3(25, 0, 0))
	d.commit(hull, VehicleUtil.paint_mat(0.55, 0.55), "HullMetal")

	# ---------- tracks (animated links)
	_make_track_path()
	var link := VehicleUtil.Builder.new()
	link.box(Vector3(0.62, 0.06, 0.16), Vector3.ZERO, Color(0.17, 0.16, 0.15))
	link.box(Vector3(0.56, 0.05, 0.04), Vector3(0, -0.05, 0.0), Color(0.2, 0.18, 0.15))
	link.box(Vector3(0.06, 0.08, 0.08), Vector3(0, 0.06, 0), Color(0.3, 0.29, 0.27))
	var link_mesh := link.mesh()
	for side in 2:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = link_mesh
		mm.instance_count = _links
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = VehicleUtil.paint_mat(0.6, 0.5)
		mmi.position = Vector3(TRACK_X if side == 0 else -TRACK_X, 0, 0)
		hull.add_child(mmi)
		track_mm.append(mmi)
		_update_track(side)

	# ---------- road wheels (multimesh, spin)
	var w := VehicleUtil.Builder.new()
	w.cyl(WHEEL_R, 0.2, Vector3(0.16, 0, 0), 0, Color(0.1, 0.1, 0.1), 14)
	w.cyl(WHEEL_R, 0.2, Vector3(-0.16, 0, 0), 0, Color(0.1, 0.1, 0.1), 14)
	w.cyl(WHEEL_R * 0.8, 0.5, Vector3.ZERO, 0, base.darkened(0.1), 14)
	w.cyl(0.12, 0.58, Vector3.ZERO, 0, steel, 8)
	for i in 5:
		var a := TAU * i / 5.0
		w.box(Vector3(0.6, 0.05, 0.2), Vector3(0, cos(a) * 0.18, sin(a) * 0.18), base.darkened(0.3), Vector3(rad_to_deg(a), 0, 0))
	var wm := MultiMesh.new()
	wm.transform_format = MultiMesh.TRANSFORM_3D
	wm.mesh = w.mesh()
	wm.instance_count = 14
	wheel_mm = MultiMeshInstance3D.new()
	wheel_mm.multimesh = wm
	wheel_mm.material_override = VehicleUtil.paint_mat(0.7, 0.3)
	hull.add_child(wheel_mm)
	var sp := VehicleUtil.Builder.new()
	sp.cyl(0.36, 0.45, Vector3.ZERO, 0, Color(0.2, 0.19, 0.18), 12)
	for i in 10:
		var a := TAU * i / 10.0
		sp.box(Vector3(0.4, 0.09, 0.09), Vector3(0, cos(a) * 0.39, sin(a) * 0.39), Color(0.24, 0.23, 0.21), Vector3(rad_to_deg(a), 0, 0))
	sp.cyl(0.14, 0.55, Vector3.ZERO, 0, steel, 8)
	var sm := MultiMesh.new()
	sm.transform_format = MultiMesh.TRANSFORM_3D
	sm.mesh = sp.mesh()
	sm.instance_count = 2
	sprocket_mm = MultiMeshInstance3D.new()
	sprocket_mm.multimesh = sm
	sprocket_mm.material_override = VehicleUtil.paint_mat(0.55, 0.55)
	hull.add_child(sprocket_mm)
	_update_wheels()

	# ---------- turret
	turret = U.pivot(tilt, ring_p, "Turret")
	var t := VehicleUtil.Builder.new()
	var tpoly := PackedVector2Array([Vector2(-0.6, 2.05), Vector2(0.6, 2.05), Vector2(1.35, 1.05), Vector2(1.45, -1.1),
		Vector2(1.1, -2.0), Vector2(-1.1, -2.0), Vector2(-1.45, -1.1), Vector2(-1.35, 1.05)])
	t.extrude(tpoly, "xz", 0.74, Vector3.ZERO, base, 0.88)
	# bustle basket
	for sx in [-1.0, 1.0]:
		t.box(Vector3(0.05, 0.05, 0.9), Vector3(sx * 1.1, 0.75, -2.35), dark)
		t.box(Vector3(0.05, 0.3, 0.05), Vector3(sx * 1.1, 0.6, -2.8), dark)
	t.box(Vector3(2.25, 0.05, 0.05), Vector3(0, 0.75, -2.8), dark)
	t.box(Vector3(2.2, 0.04, 0.8), Vector3(0, 0.46, -2.4), dark)
	t.box(Vector3(1.0, 0.32, 0.55), Vector3(0.4, 0.64, -2.45), Color(0.3, 0.32, 0.24))
	t.box(Vector3(0.7, 0.28, 0.5), Vector3(-0.5, 0.62, -2.4), Color(0.36, 0.3, 0.2))
	# commander cupola with vision blocks
	t.cyl(0.42, 0.22, CUPOLA + Vector3(0, -0.05, 0), 1, base.darkened(0.05), 14)
	for i in 6:
		var a := TAU * i / 6.0
		t.box(Vector3(0.14, 0.08, 0.05), CUPOLA + Vector3(sin(a) * 0.42, 0.0, cos(a) * 0.42), Color(0.12, 0.16, 0.2), Vector3(0, rad_to_deg(a), 0))
	# loader hatch, gunner sight box, roof vents
	t.box(Vector3(0.55, 0.06, 0.55), Vector3(-0.55, 0.77, -0.5), base.darkened(0.1))
	t.box(Vector3(0.4, 0.32, 0.45), Vector3(-0.6, 0.9, 1.05), base.darkened(0.05))
	t.box(Vector3(0.3, 0.2, 0.03), Vector3(-0.6, 0.92, 1.28), Color(0.08, 0.12, 0.18))
	t.cyl(0.12, 0.1, Vector3(0.1, 0.78, -1.3), 1, dark, 8)
	# smoke launcher clusters
	for sx in [-1.0, 1.0]:
		for i in 4:
			t.cyl(0.055, 0.32, Vector3(sx * (1.25 + 0.02 * i), 0.52 + (i % 2) * 0.12, 0.9 - (i / 2) * 0.13), 2, dark, 6)
		# team stripe + side applique blocks
		t.box(Vector3(0.025, 0.12, 1.8), Vector3(sx * 1.43, 0.42, -0.3), Defs.TEAM_MAIN[team].darkened(0.15))
		for i in 3:
			t.box(Vector3(0.1, 0.42, 0.55), Vector3(sx * 1.42, 0.35, 0.55 - i * 0.62), VehicleUtil.vary(base, 0.07), Vector3(0, sx * 8.0, 0))
	for i in 5:
		t.box(Vector3(randf_range(0.4, 0.9), 0.02, randf_range(0.3, 0.8)), Vector3(randf_range(-0.9, 0.9), 0.745, randf_range(-1.6, 1.2)), camo)
	t.commit(turret, VehicleUtil.paint_mat(0.74, 0.22), "TurretPaint")
	# hatch (opens) + commander figure
	hatch = U.pivot(turret, CUPOLA + Vector3(0, 0.08, -0.38), "Hatch")
	var hb := VehicleUtil.Builder.new()
	hb.cyl(0.36, 0.07, Vector3(0, 0, 0.38), 1, base.darkened(0.06), 12)
	hb.box(Vector3(0.08, 0.06, 0.3), Vector3(0, 0.06, 0.38), steel)
	hb.commit(hatch, VehicleUtil.paint_mat(0.7, 0.25))
	commander_fig = U.pivot(turret, CUPOLA, "Commander")
	var cf := VehicleUtil.Builder.new()
	cf.box(Vector3(0.48, 0.42, 0.3), Vector3(0, 0.25, 0), Defs.TEAM_UNIFORM[team])
	cf.box(Vector3(0.2, 0.22, 0.22), Vector3(0, 0.58, 0.02), Color(0.78, 0.6, 0.48))
	cf.box(Vector3(0.28, 0.14, 0.3), Vector3(0, 0.72, 0.0), Defs.TEAM_UNIFORM_DARK[team])
	cf.box(Vector3(0.22, 0.04, 0.03), Vector3(0, 0.66, 0.13), Color(0.1, 0.1, 0.1))
	cf.commit(commander_fig, VehicleUtil.paint_mat(0.9, 0.0))
	# antennas (sway)
	for sx in [-1.0, 1.0]:
		var ap := U.pivot(turret, Vector3(sx * 0.9, 0.78, -1.75), "Antenna")
		var ab := VehicleUtil.Builder.new()
		ab.cyl(0.04, 0.12, Vector3(0, 0.06, 0), 1, dark, 6)
		ab.cyl(0.012, 2.4, Vector3(0, 1.3, 0), 1, Color(0.1, 0.1, 0.1), 4)
		ab.commit(ap, VehicleUtil.paint_mat(0.5, 0.4))
		antennas.append(ap)
	# turret number
	var num := "%d%d" % [team + 1, randi_range(10, 49)]
	for sx in [-1.0, 1.0]:
		var lb := Label3D.new()
		lb.text = num
		lb.font_size = 64
		lb.pixel_size = 0.004
		lb.modulate = Color(0.85, 0.83, 0.75, 0.9)
		lb.outline_size = 0
		lb.position = Vector3(sx * 1.46, 0.3, -1.25)
		lb.rotation.y = sx * PI * 0.5
		lb.double_sided = false
		turret.add_child(lb)

	# ---------- gun (pitches) + barrel (recoils)
	gun = U.pivot(turret, TRUNNION, "Gun")
	var g := VehicleUtil.Builder.new()
	g.box(Vector3(1.0, 0.62, 0.42), Vector3(0, 0.0, 0.32), base.darkened(0.05))
	g.box(Vector3(0.84, 0.5, 0.1), Vector3(0, 0.0, 0.56), base.darkened(0.12))
	g.cyl(0.05, 0.35, Vector3(-0.36, 0.04, 0.6), 2, dark, 6)
	g.box(Vector3(0.18, 0.16, 0.2), Vector3(0.36, 0.14, 0.55), dark)
	g.commit(gun, VehicleUtil.paint_mat(0.72, 0.25), "Mantlet")
	barrel = U.pivot(gun, Vector3.ZERO, "Barrel")
	var br := VehicleUtil.Builder.new()
	br.cyl(0.2, 0.6, Vector3(0, 0, 0.85), 2, base.darkened(0.08), 12)
	br.cyl(0.115, 2.0, Vector3(0, 0, 2.15), 2, VehicleUtil.vary(base, 0.04), 12, 0.11)
	br.cyl(0.16, 0.62, Vector3(0, 0, 3.0), 2, base.darkened(0.1), 12)
	br.cyl(0.108, 2.2, Vector3(0, 0, 4.4), 2, VehicleUtil.vary(base, 0.04), 12, 0.1)
	for z in [1.6, 2.6, 3.55, 4.6]:
		br.cyl(0.125, 0.04, Vector3(0, 0, z), 2, base.darkened(0.25), 12)
	br.cyl(0.14, 0.45, Vector3(0, 0, 5.7), 2, Color(0.2, 0.2, 0.19), 10)
	br.box(Vector3(0.38, 0.06, 0.12), Vector3(0, 0, 5.62), Color(0.15, 0.15, 0.14))
	br.box(Vector3(0.38, 0.06, 0.12), Vector3(0, 0, 5.8), Color(0.15, 0.15, 0.14))
	br.commit(barrel, VehicleUtil.paint_mat(0.6, 0.35), "BarrelMesh")
	muzzle = U.pivot(barrel, Vector3(0, 0, 6.0), "Muzzle")
	coax_muzzle = U.pivot(gun, Vector3(-0.36, 0.04, 0.85), "CoaxMuzzle")
	sight = U.pivot(gun, Vector3(-0.6, 0.48, 0.7), "GunnerSight")
	sight.rotation.y = PI
	tp_anchor = U.pivot(turret, Vector3(0, 3.6, -10.5), "ThirdPerson")
	tp_anchor.rotation = Vector3(deg_to_rad(-11.0), PI, 0)

	# ---------- collision (follows the tilted hull / turret)
	col_hull = VehicleUtil.add_box_shape(self, Vector3(3.55, 0.9, 6.8), Vector3(0, 1.22, 0.05))
	col_turret = VehicleUtil.add_box_shape(self, Vector3(2.8, 0.75, 4.0), ring_p + Vector3(0, 0.37, 0))
	cmdr_area = Area3D.new()
	cmdr_area.name = "CommanderHitbox"
	cmdr_area.collision_layer = U.L_HITBOX
	cmdr_area.collision_mask = 0
	cmdr_area.monitoring = false
	cmdr_area.monitorable = true
	cmdr_area.set_meta("unit", self)
	cmdr_area.set_meta("part", HitInfo.Part.HEAD)
	turret.add_child(cmdr_area)
	col_cmdr = VehicleUtil.add_box_shape(cmdr_area, Vector3(0.6, 0.7, 0.6), CUPOLA + Vector3(0, 0.35, 0))

	# ---------- particles
	dust_l = VehicleUtil.dust(self, Vector3(TRACK_X, 0.3, -3.4), Color(0.48, 0.41, 0.31), 30, 1.8, 1.6)
	dust_r = VehicleUtil.dust(self, Vector3(-TRACK_X, 0.3, -3.4), Color(0.48, 0.41, 0.31), 30, 1.8, 1.6)
	exhaust = VehicleUtil.dust(tilt, Vector3(0, 1.4, -3.55), Color(0.14, 0.14, 0.14), 16, 1.4, 0.6)
	exhaust.direction = Vector3(0, 0.5, -1)
	_set_buttoned(false)

func _make_track_path() -> void:
	var raw := PackedVector2Array([Vector2(-2.55, 0.0), Vector2(2.55, 0.0), Vector2(2.95, 0.12), Vector2(3.3, 0.45),
		Vector2(3.47, 0.8), Vector2(3.38, 1.05), Vector2(3.15, 1.13), Vector2(2.5, 1.1), Vector2(0.0, 1.05),
		Vector2(-2.5, 1.1), Vector2(-3.15, 1.15), Vector2(-3.45, 1.02), Vector2(-3.52, 0.78), Vector2(-3.35, 0.45),
		Vector2(-2.95, 0.12)])
	var cum := PackedFloat32Array([0.0])
	var total := 0.0
	for i in raw.size():
		total += raw[i].distance_to(raw[(i + 1) % raw.size()])
		cum.append(total)
	_track_pts = [raw, cum]
	_track_len = total
	_links = int(total / 0.2)

func _track_at(s: float) -> Array:
	var raw: PackedVector2Array = _track_pts[0]
	var cum: PackedFloat32Array = _track_pts[1]
	s = fposmod(s, _track_len)
	var n := raw.size()
	for i in n:
		if s <= cum[i + 1]:
			var a := raw[i]
			var bb := raw[(i + 1) % n]
			var f := (s - cum[i]) / maxf(cum[i + 1] - cum[i], 0.001)
			return [a.lerp(bb, f), (bb - a).normalized()]
	return [raw[0], Vector2(1, 0)]

func _update_track(side: int) -> void:
	var mm: MultiMesh = (track_mm[side] as MultiMeshInstance3D).multimesh
	if _track_cache.is_empty(): _build_track_cache()
	var pitch := _track_len / float(_links)
	var ph := int(fposmod(float(_track_off[side]), pitch) / pitch * TRACK_PHASES) % TRACK_PHASES
	var buf: PackedFloat32Array = _track_cache[ph]
	if mm.buffer.size() == buf.size():
		var vis := mm.visible_instance_count
		mm.buffer = buf
		mm.visible_instance_count = vis
	else:
		# renderer without buffers (headless): per-instance path
		for i in _links:
			var k := i * 12
			mm.set_instance_transform(i, Transform3D(Vector3(buf[k], buf[k + 4], buf[k + 8]), Vector3(buf[k + 1], buf[k + 5], buf[k + 9]),
				Vector3(buf[k + 2], buf[k + 6], buf[k + 10]), Vector3(buf[k + 3], buf[k + 7], buf[k + 11])))

## Link transforms for every phase of one link pitch, computed once for all tanks (row-major 3x4 per instance,
## the MultiMesh buffer layout), so animating a track is one buffer write per frame.
func _build_track_cache() -> void:
	var pitch := _track_len / float(_links)
	for ph in TRACK_PHASES:
		var off := pitch * ph / float(TRACK_PHASES)
		var buf := PackedFloat32Array()
		buf.resize(_links * 12)
		for i in _links:
			var r := _track_at(i * pitch + off)
			var p: Vector2 = r[0]
			var tg: Vector2 = r[1]
			var zax := Vector3(0, tg.y, tg.x)
			var yax := zax.cross(Vector3(1, 0, 0))
			var xax := Vector3(1, 0, 0)
			var o := Vector3(0, p.y + 0.04, p.x)
			var k := i * 12
			buf[k] = xax.x; buf[k + 1] = yax.x; buf[k + 2] = zax.x; buf[k + 3] = o.x
			buf[k + 4] = xax.y; buf[k + 5] = yax.y; buf[k + 6] = zax.y; buf[k + 7] = o.y
			buf[k + 8] = xax.z; buf[k + 9] = yax.z; buf[k + 10] = zax.z; buf[k + 11] = o.z
		_track_cache.append(buf)

func _update_wheels() -> void:
	var mm := wheel_mm.multimesh
	var i := 0
	for side in 2:
		var sx := TRACK_X if side == 0 else -TRACK_X
		var a: float = _wheel_ang[side]
		for wz in WHEEL_Z:
			mm.set_instance_transform(i, Transform3D(Basis(Vector3(1, 0, 0), a), Vector3(sx, WHEEL_R + 0.05, wz)))
			i += 1
		mm.set_instance_transform(i, Transform3D(Basis(Vector3(1, 0, 0), a * 1.15).scaled(Vector3(1, 0.85, 0.85)), Vector3(sx, 0.8, 3.15)))
		i += 1
		sprocket_mm.multimesh.set_instance_transform(side, Transform3D(Basis(Vector3(1, 0, 0), a * 1.05), Vector3(sx, 0.78, -3.15)))

# =====================================================================================  API
func is_active() -> bool: return alive and vehicle == null
func radius() -> float: return 3.4
func aim_point() -> Vector3:
	if tilt == null: return global_position + Vector3(0, 1.4, 0)
	return tilt.global_transform * Vector3(0, 1.45, 0)
func spot_range() -> float: return 190.0

func drive_input(t: float, s: float, _dt: float = 0.0) -> void:
	throttle = clampf(t, -1.0, 1.0)
	steer = clampf(s, -1.0, 1.0)
	_input_t = 0.0

func aim_turret(yaw_world: float, pitch: float) -> void:
	aim_dir = U.dir_yaw_pitch(yaw_world, pitch)

## Aim the turret at a world point (AI or player helper).
func aim_at(p: Vector3) -> void:
	var o := gun.global_position if gun != null else global_position
	if (p - o).length_squared() > 0.01: aim_dir = (p - o).normalized()

func gun_dir() -> Vector3:
	return gun.global_basis.z.normalized() if gun != null else U.dir_yaw(yaw_deg)

func muzzle_pos() -> Vector3:
	return muzzle.global_position if muzzle != null else global_position

func camera_anchor() -> Node3D: return sight
func third_person_anchor() -> Node3D: return tp_anchor

func select_ammo(i: int) -> void:
	i = clampi(i, 0, 1)
	if i == ammo_sel and loaded == i: return
	ammo_sel = i
	if loaded < 0: return
	if loaded != i and alive:
		if loaded >= 0: ammo[loaded] += 1      # put the round back in the rack
		loaded = -1
		reload_t = _reload_time()
		reload_total = reload_t

func ammo_name() -> String: return AMMO_NAMES[ammo_sel]

func reload_progress() -> float:
	if loaded >= 0: return 1.0
	return clampf(1.0 - reload_t / maxf(reload_total, 0.01), 0.0, 1.0)

func can_fire_main() -> bool:
	return alive and loaded >= 0 and float(modules.gun) > 0.0 and _has_gunner()

func fire_main() -> bool:
	if not can_fire_main(): return false
	var w: Defs.Weapon = Defs.TANK_AP if loaded == 0 else Defs.TANK_HE
	var dir := gun_dir()
	var sp := 0.04 + absf(speed) * 0.025 + absf(yaw_rate) * 0.004
	if not possessed: sp += 0.12 - rank * 0.03
	if not crew.commander: sp += 0.05
	dir = U.spread(dir, sp)
	var mp := muzzle_pos()
	if Ballistics.I != null: Ballistics.I.fire(mp, dir, w, self, true)
	var kind_fired := loaded
	loaded = -1
	reload_t = _reload_time()
	reload_total = reload_t
	_recoil = 1.0
	# hull rocks back along the gun line
	var ty := deg_to_rad(turret_yaw)
	_sp_pitch_v -= cos(ty) * 0.22
	_sp_roll_v += sin(ty) * 0.18
	if FX.I != null:
		FX.I.smoke(mp + dir * 1.5, 2.5, 2.5)
		var gp := VehicleUtil.surface_below(mp, 6.0, _excl)
		if gp.hit: FX.I.smoke(gp.pos + Vector3.UP * 0.3, 4.5, 2.0)
		if possessed: FX.I.add_shake(0.55)
	fired.emit(kind_fired)
	return true

func fire_coax(held: bool) -> void:
	_coax_held = held

## Fire the smoke grenade launchers: a wall of smoke 25-30 m ahead of the turret.
func pop_smoke() -> bool:
	if not alive or smoke_charges <= 0: return false
	smoke_charges -= 1
	var f := U.flat(turret.global_basis.z).normalized()
	var r := f.cross(Vector3.UP)
	if FX.I != null:
		FX.I.sound(Defs.Snd.GRENADE, turret.global_position, 0.8, 1.3)
		for i in 5:
			var p := global_position + f * 26.0 + r * (i - 2) * 7.0
			p.y = VehicleUtil.terrain_y(p.x, p.z) + 2.0
			FX.I.smoke(p, 9.0, 28.0)
	return true

func crew_alive() -> int:
	var n := 0
	for k in crew: if crew[k]: n += 1
	return n

func status_text() -> String:
	var s := "HULL %d%%  %s %s  AMMO AP %d HE %d  MG %d/%d" % [int(hp / max_hp * 100.0), AMMO_NAMES[ammo_sel],
		("LOADED" if loaded >= 0 else "RELOADING %d%%" % int(reload_progress() * 100.0)), ammo[0], ammo[1], coax_mag, coax_spare]
	var bad: Array = []
	if float(modules.engine) <= 0.0: bad.append("ENGINE DEAD")
	elif float(modules.engine) < 50.0: bad.append("ENGINE DAMAGED")
	if float(modules.tracks_l) <= 0.0 or float(modules.tracks_r) <= 0.0: bad.append("TRACK BROKEN")
	if float(modules.turret_ring) < 50.0: bad.append("TURRET RING JAMMED")
	if float(modules.gun) <= 0.0: bad.append("GUN DESTROYED")
	for k in crew:
		if not crew[k]: bad.append(String(k).to_upper() + " KIA")
	if engine_fire > 0.0: bad.append("FIRE!")
	if bad.size() > 0: s += "\n" + "  ".join(bad)
	return s

# ---------- orders
var _cross := {}                 # path indices that end a bridge or ford run
var _replan := 2.0
func _set_path(p: Vector3) -> void:
	_cross.clear()
	_path = World.I.route_astar(global_position, p, true, _cross) if World.I != null else PackedVector3Array([p])
	_replan = 2.0
	_path_i = 0

## True while driving from a bridge/ford entry to its exit (route pairs: [entry, exit, entry, exit, ..., goal]).
func _crossing() -> bool:
	return has_goal and _cross.has(_path_i) and _path_i < _path.size() - 1

## Current waypoint (bridge/ford entries first, then the goal).
func _waypoint() -> Vector3:
	if _path_i < _path.size() - 1: return _path[_path_i]
	return move_goal

func order_move(p: Vector3) -> void:
	super.order_move(p)
	_set_path(p)
	_ai_forced = false
	_ai_stuck = 0.0
	_ai_reverse = 0.0
	_ai_t = 0.0

func order_attack(u) -> void:
	target = u
	_ai_forced = u != null
	_ai_t = 0.0

func order_stop() -> void:
	super.order_stop()
	_ai_forced = false
	throttle = 0.0
	steer = 0.0

func on_possess() -> void:
	possessed = true
	has_goal = false
	_coax_held = false
	if ring != null: ring.visible = false

func on_release() -> void:
	possessed = false
	throttle = 0.0
	steer = 0.0
	_coax_held = false
	if ring != null: ring.visible = selected

# =====================================================================================  PHYSICS
func _physics_process(dt: float) -> void:
	if tilt == null: return
	if not alive:
		_dead_process(dt)
		return
	_hit_t += dt
	_input_t += dt
	if possessed:
		if _input_t > 0.3:
			throttle = move_toward(throttle, 0.0, dt * 3.0)
			steer = move_toward(steer, 0.0, dt * 3.0)
	else:
		_ai(dt)
	if stunned():
		throttle = 0.0; steer = 0.0
	_drive(dt)
	if not stunned():
		_turret_step(dt)
		_weapons(dt)
	_modules_step(dt)
	_springs(dt)
	if not alive: return
	_sounds()
	if get_tree().physics_interpolation: _anim_nodes(dt)

func _mobile() -> bool:
	return float(modules.engine) > 0.0 and float(modules.tracks_l) > 0.0 and float(modules.tracks_r) > 0.0 and crew.driver

func _has_gunner() -> bool: return crew.gunner

func _drive(dt: float) -> void:
	var mobile := _mobile()
	var thr := throttle if mobile else 0.0
	var st := steer if mobile else 0.0
	var ef := 1.0 if float(modules.engine) >= 50.0 else 0.5
	var fwd := U.dir_yaw(yaw_deg)
	var right := Vector3(-fwd.z, 0, fwd.x)
	# slope along heading from the smoothed ground normal
	var slope := rad_to_deg(asin(clampf(-_gnd_normal.dot(fwd), -1.0, 1.0)))
	var tgt := 0.0
	if boosted(): ef *= 1.45
	if thr > 0.02: tgt = MAX_FWD * thr * ef
	elif thr < -0.02: tgt = MAX_REV * thr * ef
	var acc := ACCEL * ef
	if signf(tgt) != signf(speed) and absf(speed) > 0.2: acc = BRAKE
	elif absf(tgt) < absf(speed): acc = BRAKE * 0.5 if absf(thr) < 0.02 else BRAKE * 0.7
	speed = move_toward(speed, tgt, acc * dt)
	if absf(thr) > 0.02:
		speed -= 9.81 * sin(deg_to_rad(slope)) * 0.45 * dt
	if slope > MAX_CLIMB and speed > 0.0: speed = move_toward(speed, -0.6, 6.0 * dt)
	if slope < -MAX_CLIMB and speed < 0.0: speed = move_toward(speed, 0.6, 6.0 * dt)
	# water: wade shallow fords, refuse deep water (front edge and a bit beyond)
	if absf(speed) > 0.01 and (possessed or _pf % 3 == 0 or _wet):
		var sg := signf(speed)
		var here := VehicleUtil.water_depth(global_position.x, global_position.z, global_position.y)
		var worst := 0.0
		for dist in [2.8, 4.4]:
			var ahead: Vector3 = global_position + fwd * sg * float(dist)
			if not VehicleUtil.is_water(ahead.x, ahead.z): continue
			var sb := VehicleUtil.surface_below(ahead + Vector3.UP * 3.0, 10.0, _excl)
			worst = maxf(worst, VehicleUtil.water_depth(ahead.x, ahead.z, sb.y))
		_wet = worst > 0.0 or here > 0.0 or VehicleUtil.is_water(global_position.x + fwd.x * 8.0 * sg, global_position.z + fwd.z * 8.0 * sg)
		if worst > FORD_DEPTH and worst >= here - 0.05:
			speed = 0.0
		elif worst > 0.2 or here > 0.2:
			speed = clampf(speed, -MAX_REV, MAX_FWD * 0.45)
			if FX.I != null and randf() < dt * 4.0:
				FX.I.impact(global_position + fwd * 3.6 * sg + Vector3.UP * 0.3, Vector3.UP, "water")
	# steering (tracked: pivot in place, slower at speed)
	var turn := TURN_RATE * (1.0 - 0.45 * absf(speed) / MAX_FWD) * ef
	if WHEELED: turn *= clampf(absf(speed) / 3.5, 0.3, 1.0)
	yaw_rate = move_toward(yaw_rate, -st * turn, (190.0 if WHEELED else 70.0) * dt)
	if not mobile: yaw_rate = move_toward(yaw_rate, 0.0, 120.0 * dt)
	yaw_deg = wrapf(yaw_deg + yaw_rate * dt, -180.0, 180.0)
	rotation.y = deg_to_rad(yaw_deg)
	fwd = U.dir_yaw(yaw_deg)
	right = Vector3(-fwd.z, 0, fwd.x)   # = local -X (model's right)
	# idle tanks sleep: no rays, no move_and_slide (re-check the ground twice a second)
	_pf += 1
	var idle := absf(speed) < 0.02 and absf(yaw_rate) < 0.05 and absf(thr) < 0.02 and absf(st) < 0.02 and _settled
	if idle and _pf % 30 != 0:
		velocity = Vector3.ZERO
		_side_v[0] = 0.0
		_side_v[1] = 0.0
		dust_l.emitting = false
		dust_r.emitting = false
		return
	# ground: four contact samples (front, back, left, right); every 2nd tick for AI tanks
	var p := global_position
	if possessed or _pf % 2 == 0 or not _settled:
		# one ray tells whether we stand on terrain (then sample the heightfield analytically, cheap)
		# or on a bridge / roof / rubble (then 4 down-rays)
		if _pf % 6 == 0 or not _settled or possessed:
			var c := VehicleUtil.surface_below(Vector3(p.x, p.y + 2.6, p.z), 7.0, _excl)
			_on_terrain = not c.hit or absf(float(c.y) - VehicleUtil.terrain_y(p.x, p.z)) < 0.25
			if VehicleUtil.world() == null: _on_terrain = false
		var ys := [0.0, 0.0, 0.0, 0.0]
		var pts := [p + fwd * 2.6, p - fwd * 2.6, p - right * 1.4, p + right * 1.4]
		var lead := 0 if speed >= 0.0 else 1          # the sample in the travel direction is always ray-cast (steps, slabs, ramps)
		for i in 4:
			var q: Vector3 = pts[i]
			if _on_terrain and i != lead: ys[i] = VehicleUtil.terrain_y(q.x, q.z)
			else: ys[i] = float(VehicleUtil.surface_below(Vector3(q.x, p.y + 2.6, q.z), 7.0, _excl).y)
		_gy = maxf((float(ys[0]) + float(ys[1])) * 0.5, (float(ys[2]) + float(ys[3])) * 0.5)
		var pf: Vector3 = pts[0]; pf.y = ys[0]
		var pb: Vector3 = pts[1]; pb.y = ys[1]
		var pl: Vector3 = pts[2]; pl.y = ys[2]
		var pr: Vector3 = pts[3]; pr.y = ys[3]
		var n := (pr - pl).cross(pf - pb).normalized()
		if n.y < 0.0: n = -n
		if n.y < 0.3: n = Vector3.UP
		_gn_target = n
	_gnd_normal = _gnd_normal.lerp(_gn_target, clampf(dt * 7.0, 0.0, 1.0)).normalized()
	velocity = fwd * speed
	var dy := _gy - p.y
	_settled = absf(dy) < 0.06
	velocity.y = clampf(dy * 10.0, -14.0, 9.0) if dy > -0.6 else maxf(velocity.y - 9.81 * dt, -25.0)
	var want := speed
	move_and_slide()
	# collisions: crush props, smash walls, shove debris
	var hit_wall := false
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var col = c.get_collider()
		if col == null or col == self: continue
		if absf(c.get_normal().y) > 0.7: continue
		if absf(speed) > 2.0:
			var ram := 0.0
			# only a head-on hit on a real wall (contact well above the tracks) smashes blocks: never deck lips / kerbs
			var head_on := -c.get_normal().dot(fwd * signf(speed)) > 0.55
			var ch := c.get_position().y - global_position.y
			var wall_high := ch > 1.0 and ch < 2.6
			if absf(speed) > 3.5 and _ram_t <= 0.0 and head_on and wall_high:
				ram = 150.0 + 40.0 * absf(speed)
				_ram_t = 0.15
			var res := VehicleUtil.crush(col, c.get_collider_shape_index(), c.get_position(), global_position, 9000.0 * absf(speed) / MAX_FWD, ram)
			if res == 2:
				speed *= 0.7
				if FX.I != null: FX.I.add_shake(0.25 if possessed else 0.0)
			elif res <= 1: hit_wall = true
		else:
			hit_wall = true
		if col is Unit and col != self:
			var ou := col as Unit
			if absf(speed) > 6.0 and ou.has_method("apply_blast"):
				speed *= 0.3
	if hit_wall:
		var real := get_real_velocity().dot(fwd)
		if absf(real) < absf(want) * 0.5: speed = real * 0.5
	_crush_t -= dt
	_ram_t -= dt
	if absf(speed) > 1.0 and _pf % 3 == 0:
		VehicleUtil.world_crush(global_position + fwd * signf(speed) * 3.6 + Vector3.UP * 0.6, 2.2, global_position)
	if _crush_t <= 0.0 and absf(speed) > 1.5:
		_crush_t = 0.12
		_crush_ahead(fwd)
	# track side speeds for animation and dust
	var w := deg_to_rad(yaw_rate) * TRACK_X
	_side_v[0] = speed - w
	_side_v[1] = speed + w
	var moving := absf(speed) > 1.5 or absf(yaw_rate) > 8.0
	dust_l.emitting = moving and float(modules.tracks_l) > 0.0
	dust_r.emitting = moving and float(modules.tracks_r) > 0.0

## Own soldiers on foot in the way jump aside; they are never run over.
func _warn_friends(fwd: Vector3) -> void:
	var way := fwd * signf(speed)
	var side := Vector3(way.z, 0, -way.x)
	var ahead := 4.5 + absf(speed) * 0.7
	var half := radius() * 0.5 + 0.8
	for u in UnitGrid.near(global_position, ahead):
		if not is_instance_valid(u) or not u.alive or u.team != team or u.kind != Kind.SOLDIER or u.vehicle != null: continue
		var to: Vector3 = u.global_position - global_position
		if absf(to.y) > 2.5: continue
		var along := to.dot(way)
		var off := to.dot(side)
		if along < -3.5 or along > ahead or absf(off) > half: continue
		u.jump_aside(side * (1.0 if off >= 0.0 else -1.0))

## Flatten what is in front: trees, fences, small props, enemy infantry, debris.
func _crush_ahead(fwd: Vector3) -> void:
	_warn_friends(fwd)
	var c := global_position + fwd * signf(speed) * 3.9 + Vector3.UP * 0.9
	var hits := U.sphere_query(c, 1.6, U.L_UNIT | U.L_DEBRIS | (U.L_WORLD if VehicleUtil.world() == null or not VehicleUtil.world().has_method("crush") else 0), false, 16)
	for h in hits:
		var col = h.collider
		if col == null or col == self or not is_instance_valid(col): continue
		if col is Unit:
			var u := col as Unit
			if u.kind == Kind.SOLDIER and u.alive and absf(speed) > 2.0 and u.vehicle == null and u.team != team:
				var hi := HitInfo.make(u.global_position + Vector3.UP * 0.5, fwd * signf(speed), 400.0, self)
				hi.part = HitInfo.Part.STOMACH
				hi.pen = 60.0
				hi.vehicle_pen = 0.0
				hi.explosive = true
				u.take_hit(hi)
				var h2 := HitInfo.make(u.global_position + Vector3.UP * 0.2, fwd * signf(speed), 300.0, self)
				h2.part = HitInfo.Part.LLEG if randf() < 0.5 else HitInfo.Part.RLEG
				h2.pen = 60.0
				u.take_hit(h2)
				if FX.I != null: FX.I.blood(u.global_position + Vector3.UP * 0.4, Vector3.UP, 3.0)
			continue
		if col is TreeProp or col is RigidBody3D or (col is Node and (col as Node).get_parent() is TreeProp):
			VehicleUtil.crush(col, int(h.shape), c, global_position, 9000.0 * absf(speed) / MAX_FWD, 0.0)
		else:
			VehicleUtil.crush(col, int(h.shape), c, global_position, 9000.0, 0.0)

func _turret_step(dt: float) -> void:
	var ring_f := 1.0
	var rv: float = modules.turret_ring
	if rv <= 0.0: ring_f = 0.12
	elif rv < 50.0: ring_f = 0.35
	if not crew.gunner: ring_f *= 0.0 if not crew.commander else 0.5
	var loc := tilt.global_basis.inverse() * aim_dir
	var want_yaw := rad_to_deg(atan2(loc.x, loc.z))
	var want_pitch := clampf(rad_to_deg(asin(clampf(loc.y, -1.0, 1.0))), PITCH_MIN, PITCH_MAX)
	turret_yaw = wrapf(U.move_angle(turret_yaw, want_yaw, TRAVERSE * ring_f * dt), -180.0, 180.0)
	var ev := ELEVATE * (1.0 if crew.gunner else 0.5)
	gun_pitch = move_toward(gun_pitch, want_pitch, ev * dt)
	turret.rotation.y = deg_to_rad(turret_yaw)
	gun.rotation.x = -deg_to_rad(gun_pitch)

func _reload_time() -> float:
	var t := Defs.TANK_AP.reload
	if not crew.commander: t *= 1.35
	if not crew.gunner: t *= 1.6
	return t * (1.0 - 0.05 * rank) * reload_mult

## Campaign / difficulty upgrades from Game: {armor: 0..3, reload: 0..3}
func apply_upgrades(d: Dictionary) -> void:
	var a := int(d.get("armor", 0))
	var r := int(d.get("reload", 0))
	armor_mult = 1.0 + 0.08 * a
	max_hp = HP_MAX * (1.0 + 0.1 * a)
	hp = max_hp
	reload_mult = 1.0 - 0.07 * r

func _weapons(dt: float) -> void:
	if loaded < 0:
		if float(modules.gun) > 0.0 and (crew.gunner or crew.commander):
			reload_t -= dt
			if reload_t <= 0.0:
				var k := ammo_sel
				if ammo[k] <= 0: k = 1 - k
				if ammo[k] > 0:
					ammo[k] -= 1
					loaded = k
					ammo_sel = k
					if FX.I != null: FX.I.sound(Defs.Snd.RELOAD, turret.global_position, 0.7, 0.65)
				else:
					reload_t = 1.0
	_coax_cd -= dt
	if _coax_reload > 0.0:
		_coax_reload -= dt
		if _coax_reload <= 0.0 and coax_spare > 0:
			coax_spare -= 1
			coax_mag = Defs.TANK_MG.mag
	if _coax_held and _coax_cd <= 0.0 and _coax_reload <= 0.0 and (crew.gunner or crew.commander):
		if coax_mag > 0:
			var w := Defs.TANK_MG
			_coax_cd = 60.0 / w.rpm
			coax_mag -= 1
			_coax_shots += 1
			var dir := U.spread(gun_dir(), w.spread_ads if possessed else w.ai_spread * 0.5)
			var mp := coax_muzzle.global_position
			if Ballistics.I != null: Ballistics.I.fire(mp, dir, w, self, w.tracer_every > 0 and _coax_shots % w.tracer_every == 0)
		elif coax_spare > 0:
			_coax_reload = Defs.TANK_MG.reload

func _modules_step(dt: float) -> void:
	# crew swap: commander takes the gunner's (then driver's) seat after a delay
	if crew.commander and (not crew.gunner or not crew.driver):
		_swap_t += dt
		if _swap_t > 7.0:
			_swap_t = 0.0
			crew.commander = false
			if not crew.gunner: crew.gunner = true
			else: crew.driver = true
			_set_buttoned(true)
	# engine fire
	if engine_fire > 0.0:
		engine_fire -= dt
		hp -= 7.0 * dt
		_burn_t -= dt
		if _burn_t <= 0.0:
			_burn_t = 0.9
			if FX.I != null:
				var ep := tilt.global_transform * Vector3(0, 1.8, -2.4)
				FX.I.fire_at(ep, 1.4, 1.2)
				FX.I.smoke(ep + Vector3.UP, 2.0, 4.0)
		if not _ext_used and engine_fire < 8.0 and crew_alive() > 0:
			_ext_used = true
			if randf() < 0.6: engine_fire = 0.0
		if hp <= 0.0:
			_destroy(randf() < 0.5)
			return
	# field repairs (one module at a time, not while under fire)
	if _pf % 60 == 1 or _base == Vector3.ZERO: _base = VehicleUtil.base_pos(team)
	var base_d := global_position.distance_to(_base)
	var at_base := base_d < 45.0
	if _hit_t > 8.0 and crew_alive() >= 2:
		var rate := 3.0 if at_base else 1.0
		for m in ["tracks_l", "tracks_r", "engine", "gun", "turret_ring"]:
			var v: float = modules[m]
			var cap := 100.0 if at_base else 40.0
			if v < cap and (v <= 0.0 or at_base or m == "turret_ring"):
				modules[m] = minf(cap, v + dt * rate * 2.0)
				_repair_t += dt
				if _repair_t > 2.5:
					_repair_t = 0.0
					if FX.I != null: FX.I.sound(Defs.Snd.CLICK, global_position, 0.5, 0.6)
				break
	if at_base:
		hp = minf(max_hp, hp + 6.0 * dt)
		for k in 2:
			if ammo[k] < ammo_max[k] and randf() < dt * 0.5: ammo[k] += 1
		if coax_spare < 6 and randf() < dt * 0.2: coax_spare += 1
		if smoke_charges < 2 and randf() < dt * 0.05: smoke_charges += 1
	# commander pops his head out when it is quiet
	var want_closed: bool = _hit_t < 18.0 or possessed or not crew.commander
	if want_closed != buttoned: _set_buttoned(want_closed)

func _set_buttoned(b: bool) -> void:
	buttoned = b
	if hatch != null: hatch.rotation.x = 0.0 if b else deg_to_rad(-105.0)
	if commander_fig != null: commander_fig.visible = not b and crew.commander
	if col_cmdr != null: col_cmdr.set_deferred("disabled", b or not crew.commander)

func _springs(dt: float) -> void:
	var acc := (speed - _prev_speed) / maxf(dt, 0.001)
	_prev_speed = speed
	var tp := acc * 0.010                                  # accelerate -> nose up (negative x rot)
	var tr := deg_to_rad(yaw_rate) * speed * 0.006           # lean out of turns
	_sp_pitch_v += ((-tp - _sp_pitch) * 38.0 - _sp_pitch_v * 6.5) * dt
	_sp_roll_v += ((tr - _sp_roll) * 38.0 - _sp_roll_v * 6.5) * dt
	_sp_pitch += _sp_pitch_v * dt
	_sp_roll += _sp_roll_v * dt
	_sp_pitch = clampf(_sp_pitch, -0.08, 0.08)
	_sp_roll = clampf(_sp_roll, -0.07, 0.07)
	var nl := global_basis.inverse() * _gnd_normal
	var rx := atan2(nl.z, nl.y) + _sp_pitch
	var rz := atan2(-nl.x, nl.y) + _sp_roll
	tilt.rotation = Vector3(rx, 0, rz)
	var key := Vector4(rx, rz, turret_yaw * 0.0174533, 0.0)
	if (key - _col_key).length() < 0.006: return
	_col_key = key
	col_hull.transform = tilt.transform * Transform3D(Basis(), _hull_c)
	col_turret.transform = tilt.transform * turret.transform * Transform3D(Basis(), _tur_c)

func _sounds() -> void:
	var sv := absf(speed) / MAX_FWD
	if _engine_snd != null and is_instance_valid(_engine_snd):
		var run := float(modules.engine) > 0.0
		_engine_snd.pitch_scale = (0.55 + sv * 0.5 + absf(throttle) * 0.2 + absf(yaw_rate) * 0.004) if run else 0.3
		_engine_snd.volume_db = (-6.0 + sv * 6.0 + absf(throttle) * 3.0) if run else -40.0
	if _track_snd != null and is_instance_valid(_track_snd):
		var tv := maxf(absf(_side_v[0]), absf(_side_v[1])) / MAX_FWD
		_track_snd.pitch_scale = 0.6 + tv * 0.8
		_track_snd.volume_db = -30.0 + minf(tv * 4.0, 1.0) * 26.0

## Barrel recoil and antenna sway. Node transforms: run per physics tick when physics interpolation is on
## (so Godot interpolates them), else per rendered frame.
func _anim_nodes(dt: float) -> void:
	_recoil = move_toward(_recoil, 0.0, dt * 1.6)
	barrel.position.z = -0.55 * ease(_recoil, 0.4)
	for i in antennas.size():
		var a: Node3D = antennas[i]
		a.rotation.x = clampf(_sp_pitch * 5.0 + sin(Time.get_ticks_msec() * 0.006 + i) * absf(speed) * 0.004, -0.5, 0.5)
		a.rotation.z = clampf(-_sp_roll * 5.0, -0.5, 0.5)

# purely visual animation at render rate (track links / wheels are MultiMesh instance data, fine per frame)
func _process(dt: float) -> void:
	if tilt == null or not alive: return
	if exhaust != null:
		exhaust.emitting = float(modules.engine) > 0.0
		exhaust.speed_scale = 0.6 + absf(throttle) * 1.4
	if not get_tree().physics_interpolation: _anim_nodes(dt)
	if absf(_side_v[0]) < 0.01 and absf(_side_v[1]) < 0.01: return
	# distance LOD for the animated tracks
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null: return
	if true:
		var dist := cam.global_position.distance_to(global_position)
		if dist > 260.0: return
		if dist > 90.0:
			_anim_skip = (_anim_skip + 1) % 3
			if _anim_skip != 0: return
			dt *= 3.0
	for side in 2:
		var v: float = _side_v[side]
		var broken := float(modules["tracks_l" if side == 0 else "tracks_r"]) <= 0.0
		if broken: continue
		_track_off[side] = float(_track_off[side]) - v * dt
		_wheel_ang[side] = float(_wheel_ang[side]) + v / WHEEL_R * dt
		_update_track(side)
	_update_wheels()

# =====================================================================================  DAMAGE
func take_hit(h: HitInfo) -> void:
	if tilt == null: return
	if not alive: return
	if h.source != null and is_instance_valid(h.source) and h.source is Unit and h.source != self:
		last_attacker = h.source
	_hit_t = 0.0
	var lp := tilt.global_transform.affine_inverse() * h.point
	var ld := (tilt.global_basis.inverse() * h.dir).normalized()
	# exposed commander
	if not buttoned and crew.commander:
		var cp := ring_p + Basis(Vector3.UP, deg_to_rad(turret_yaw)) * (CUPOLA + Vector3(0, 0.45, 0))
		if lp.distance_to(cp) < 0.6:
			_kill_crew("commander")
			if FX.I != null: FX.I.blood(h.point, h.dir, 1.5)
			_set_buttoned(true)
			return
	var z := _zone(lp)
	var plate: Array = _plate(z, lp)
	var t_nom: float = float(plate[0]) * armor_mult * (1.5 if boosted() else 1.0)
	var n_loc: Vector3 = plate[1]
	var cosang := -ld.dot(n_loc)
	var t_eff := t_nom / maxf(cosang, 0.12)
	var pen := h.vehicle_pen * randf_range(0.9, 1.1)
	if h.vehicle_pen <= 0.0:
		# small arms: sparks, chip the hp a hair
		hp -= h.damage * 0.002
		return
	var ricochet := cosang < 0.3 and pen < t_eff * 1.6 and h.vehicle_pen > 150.0 and not h.explosive
	if ricochet:
		if FX.I != null: FX.I.sound(Defs.Snd.IMPACT, h.point, 1.0, 1.6)
		hp -= h.damage * 0.02
		return
	if pen >= t_eff:
		var dmg := h.damage * 1.5 + minf(pen - t_eff, 300.0) * 0.4
		if h.explosive: dmg *= 1.25
		hp -= dmg
		if FX.I != null:
			FX.I.sound(Defs.Snd.IMPACT, h.point, 1.2, 0.6)
			if h.explosive: FX.I.explosion(h.point - h.dir * 0.2, 1.2)
			else: FX.I.impact(h.point, -h.dir, "metal")
		if _internal(z, lp, h, pen - t_eff): return
	else:
		# non-penetrating: heavy shells still bend things outside
		hp -= h.damage * (0.06 if h.explosive else 0.03)
		if FX.I != null: FX.I.sound(Defs.Snd.IMPACT, h.point, 1.0, 1.1)
		if lp.y < 1.05 and absf(lp.x) > 1.15 and (h.explosive or h.vehicle_pen > 100.0):
			_damage_module("tracks_l" if lp.x > 0.0 else "tracks_r", h.damage * 0.6)
		if z == "t_front" and h.damage > 100.0 and randf() < 0.2:
			_damage_module("gun", 40.0)
	if hp <= 0.0: _destroy(randf() < 0.45)

## Which armour face the point lies on (hull-local coordinates).
func _zone(lp: Vector3) -> String:
	var tl := lp - ring_p
	if tl.y > -0.05 and Vector2(tl.x, tl.z).length() < 2.3:
		var q := Basis(Vector3.UP, -deg_to_rad(turret_yaw)) * tl
		var ax := absf(q.x) / 1.4
		var az := absf(q.z) / 2.0
		var ay := (q.y - 0.2) / 0.5
		if ay > ax and ay > az: return "t_roof"
		if az >= ax: return "t_front" if q.z > 0.0 else "t_rear"
		return "t_side"
	var hx := absf(lp.x) / 1.75
	var hz := absf(lp.z - 0.05) / 3.45
	var hy := (lp.y - 1.1) / 0.55
	if absf(hy) > hx and absf(hy) > hz: return "top" if hy > 0.0 else "belly"
	if hz >= hx: return "front" if lp.z > 0.0 else "rear"
	return "side"

## [nominal thickness mm, outward plate normal in hull-local space]
func _plate(z: String, lp: Vector3) -> Array:
	var tb := Basis(Vector3.UP, deg_to_rad(turret_yaw))
	match z:
		"front":
			if lp.y > 1.12: return [255.0, Vector3(0, 0.62, 0.78).normalized()]
			return [210.0, Vector3(0, -0.5, 0.86).normalized()]
		"side":
			var sk := 22.0 if lp.y > 0.7 and lp.y < 1.15 else 0.0
			return [80.0 + sk, Vector3(signf(lp.x), 0, 0)]
		"rear": return [45.0, Vector3(0, 0, -1)]
		"top": return [32.0, Vector3.UP]
		"belly": return [25.0, Vector3.DOWN]
		"t_front": return [360.0, tb * Vector3(0, 0.12, 1).normalized()]
		"t_side":
			var q := tb.inverse() * (lp - ring_p)
			return [150.0, tb * Vector3(signf(q.x), 0.12, 0.25 if q.z > 0.0 else 0.0).normalized()]
		"t_rear": return [70.0, tb * Vector3(0, 0, -1)]
		"t_roof": return [42.0, Vector3.UP]
	return [80.0, Vector3.UP]

## Spall and module damage after a penetration. Returns true if the tank was destroyed.
func _internal(z: String, lp: Vector3, h: HitInfo, over: float) -> bool:
	var k := 1.3 if h.explosive else 1.0
	k *= 1.0 + clampf(over / 300.0, 0.0, 0.6)
	_set_buttoned(true)
	match z:
		"front":
			if randf() < 0.55 * k: _kill_crew("driver")
			_damage_module("engine", 35.0 * k)
			if randf() < 0.12 * k: return _destroy(true)
		"side":
			if lp.z > 1.0:
				if randf() < 0.5 * k: _kill_crew("driver")
			elif lp.z > -0.9:
				if randf() < 0.35 * k: return _destroy(true)    # hull ammo rack
				if randf() < 0.3 * k: _kill_crew("gunner")
			else:
				_damage_module("engine", 70.0 * k)
				if randf() < 0.3 * k: _start_fire()
			if lp.y < 1.05: _damage_module("tracks_l" if lp.x > 0.0 else "tracks_r", 60.0 * k)
		"rear":
			_damage_module("engine", 85.0 * k)
			if randf() < 0.45 * k: _start_fire()
		"top", "belly":
			if lp.z < -1.0:
				_damage_module("engine", 60.0 * k)
				if randf() < 0.3: _start_fire()
			elif randf() < 0.25 * k: return _destroy(true)
		"t_front":
			_damage_module("gun", 70.0 * k)
			if randf() < 0.5 * k: _kill_crew("gunner")
			if randf() < 0.25 * k: _kill_crew("commander")
		"t_side":
			if randf() < 0.45 * k: _kill_crew("gunner")
			if randf() < 0.45 * k: _kill_crew("commander")
			_damage_module("turret_ring", 55.0 * k)
			if randf() < 0.18 * k: return _destroy(true)
		"t_rear":
			if randf() < 0.45 * k: return _destroy(true)      # bustle ammo
			_damage_module("turret_ring", 40.0 * k)
		"t_roof":
			if randf() < 0.6 * k: _kill_crew("commander")
			if randf() < 0.4 * k: _kill_crew("gunner")
			if randf() < 0.15 * k: return _destroy(true)
	if crew_alive() == 0: return _destroy(false)
	return false

func _damage_module(m: String, amount: float) -> void:
	var v: float = modules[m]
	modules[m] = maxf(0.0, v - amount)
	if v > 0.0 and float(modules[m]) <= 0.0 and FX.I != null:
		FX.I.sound(Defs.Snd.DEBRIS, global_position, 0.8, 0.8)
		if m.begins_with("tracks"):
			if not track_mm.is_empty():
				var tm: MultiMeshInstance3D = track_mm[0 if m == "tracks_l" else 1]
				tm.multimesh.visible_instance_count = int(_links * 0.62)
			if Game.I != null and (possessed or selected): Game.I.msg("Wheels shot out!" if WHEELED else "Track broken!")

func _kill_crew(c: String) -> void:
	if not crew[c]: return
	crew[c] = false
	if c == "commander": _set_buttoned(true)
	if Game.I != null and (possessed or selected): Game.I.msg("%s killed" % c.capitalize())

func _start_fire() -> void:
	if engine_fire <= 0.0:
		engine_fire = randf_range(12.0, 20.0)
		_burn_t = 0.0

func apply_blast(pos: Vector3, rad: float, damage: float, src) -> void:
	if not alive or tilt == null: return
	var lp := tilt.global_transform.affine_inverse() * pos
	var q := Vector3(clampf(lp.x, -1.75, 1.75), clampf(lp.y, 0.5, 2.4), clampf(lp.z, -3.4, 3.5))
	var d := lp.distance_to(q)
	var f := clampf(1.0 - d / maxf(rad, 0.1), 0.0, 1.0)
	if f <= 0.0: return
	if src != null and is_instance_valid(src) and src is Unit and src != self: last_attacker = src
	_hit_t = 0.0
	if damage >= 380.0: hp -= damage * f * 0.8           # aircraft bombs and guided shells crack any armor
	if lp.y > 1.6:
		hp -= damage * f * 0.3
		if not buttoned and crew.commander and f > 0.25: _kill_crew("commander")
		if lp.z < -1.0 and f > 0.5: _damage_module("engine", damage * f * 0.3)
		if damage >= 250.0 and f > 0.7:
			if randf() < 0.3: _kill_crew("gunner")
			if randf() < 0.15: _start_fire()
	else:
		hp -= damage * f * 0.16
		if lp.y < 1.2 and absf(lp.x) > 1.0:
			_damage_module("tracks_l" if lp.x > 0.0 else "tracks_r", damage * f * 0.45)
	_set_buttoned(true)
	if hp <= 0.0: _destroy(randf() < 0.5)

## Knock the tank out. catastrophic = ammo detonation now; else it burns and cooks off a few seconds later.
func _destroy(cat: bool) -> bool:
	if not alive: return true
	catastrophic = cat
	hp = 0.0
	speed = 0.0
	velocity = Vector3.ZERO
	_coax_held = false
	if dust_l != null: dust_l.emitting = false
	if dust_r != null: dust_r.emitting = false
	if exhaust != null: exhaust.emitting = false
	if commander_fig != null: commander_fig.visible = false
	if col_cmdr != null: col_cmdr.set_deferred("disabled", true)
	if _engine_snd != null and is_instance_valid(_engine_snd): _engine_snd.queue_free()
	if _track_snd != null and is_instance_valid(_track_snd): _track_snd.queue_free()
	if FX.I != null: _fire_snd = FX.I.loop("fire", self)
	die()
	if cat: _cook_off()
	else:
		_cook_t = randf_range(4.0, 10.0)
		if FX.I != null: FX.I.explosion(aim_point(), 2.5)
	return true

func die() -> void:
	if not alive: return
	for k in crew: crew[k] = false
	super.die()

func _cook_off() -> void:
	_cook_t = -1.0
	var p := aim_point()
	if FX.I != null:
		FX.I.explosion(p + Vector3.UP * 0.8, 7.0)
		FX.I.sound(Defs.Snd.BIG_EXPLOSION, p, 1.4, 0.8)
		FX.I.fire_at(p + Vector3.UP * 1.0, 25.0, 3.0)
		FX.I.smoke(p + Vector3.UP * 3.0, 6.0, 30.0)
		FX.I.add_shake(0.3)
	Explode.blast(p, 7.0, 160.0, last_attacker if is_instance_valid(last_attacker) else null, false)
	if catastrophic or randf() < 0.6: _throw_turret()
	VehicleUtil.char_model(tilt)
	_burn_t = 0.0
	_smoke_t = 140.0

func _throw_turret() -> void:
	if turret == null or turret.get_parent() != tilt: return
	var xf := turret.global_transform
	var wr := VehicleWreck.new()
	VehicleUtil.spawn_parent(self).add_child(wr)
	wr.global_transform = xf
	turret.get_parent().remove_child(turret)
	wr.add_child(turret)
	turret.transform = Transform3D.IDENTITY
	wr.reset_physics_interpolation()
	wr.setup(Vector3(2.8, 0.8, 4.0), Vector3(0, 0.4, 0), 18.0, 50.0, [self], 1.8)
	var up := randf_range(13.0, 22.0)
	wr.linear_velocity = Vector3(randf_range(-3, 3), up, randf_range(-3, 3))
	wr.angular_velocity = Vector3(randf_range(-4, 4), randf_range(-6, 6), randf_range(-4, 4))
	col_turret.disabled = true
	VehicleUtil.char_model(turret)

func _dead_process(dt: float) -> void:
	if _cook_t > 0.0:
		_cook_t -= dt
		_burn_t -= dt
		if _burn_t <= 0.0:
			_burn_t = 0.7
			if FX.I != null:
				FX.I.fire_at(aim_point() + Vector3.UP * 0.6, 1.2, 1.6)
				if randf() < 0.3: FX.I.sound(Defs.Snd.DEBRIS, aim_point(), 0.6, randf_range(1.3, 1.8))
		if _cook_t <= 0.0: _cook_off()
		return
	if _smoke_t > 0.0:
		_smoke_t -= dt
		_burn_t -= dt
		if _burn_t <= 0.0:
			_burn_t = 4.0
			if FX.I != null:
				var p := tilt.global_transform * Vector3(0, 2.0, -0.6)
				FX.I.smoke(p + Vector3.UP * 2.0, 4.0, 9.0)
				if _smoke_t > 40.0: FX.I.fire_at(p, 4.5, 1.8)
				if randf() < 0.25 and _smoke_t > 100.0:
					FX.I.explosion(p + Vector3(randf_range(-1, 1), 0.5, randf_range(-1, 1)), 1.0)
		if _smoke_t <= 0.0 and _fire_snd != null and is_instance_valid(_fire_snd): _fire_snd.queue_free()

# =====================================================================================  AI
func _ai(dt: float) -> void:
	_ai_t -= dt
	if _ai_t <= 0.0:
		_ai_t = 0.35
		_ai_think()
	_ai_drive(dt)
	_ai_weapons(dt)

func _valid_target(u) -> bool:
	return u != null and is_instance_valid(u) and u is Unit and (u as Unit).alive and (u as Unit).is_active() and (u as Unit).team != team

func _gun_origin() -> Vector3:
	return gun.global_position if gun != null else global_position + Vector3.UP * 2.0

func _can_see(u: Unit) -> bool:
	var r := U.ray(_gun_origin(), u.aim_point(), U.L_WORLD, _excl)
	return r.is_empty()

func _ai_think() -> void:
	if not _valid_target(target):
		target = null
		_ai_forced = false
	var g := Game.I
	var see_r := 170.0 if not buttoned else 125.0
	var best = null
	var best_s := 1.0e9
	_ai_has_threat = false
	var threat_d := 1.0e9
	if g != null:
		var cands: Array = []
		for e in g.enemies_of(team):
			if not is_instance_valid(e) or not (e is Unit) or not e.is_active(): continue
			var dd: float = global_position.distance_to(e.global_position)
			if dd < see_r + 40.0: cands.append([dd, e])
		cands.sort_custom(func(a, b): return a[0] < b[0])
		var checks := 0
		for c in cands:
			if checks >= 10: break
			var e: Unit = c[1]
			var dd: float = c[0]
			var rng := see_r + (40.0 if e.kind != Kind.SOLDIER else 0.0)
			if dd > rng: continue
			checks += 1
			if not _can_see(e): continue
			e.spotted = true
			e.spotted_t = maxf(e.spotted_t, 4.0)
			var dangerous := e.kind == Kind.TANK or e.kind == Kind.HELI or (e.kind == Kind.SOLDIER and int(e.get("role")) == Defs.Role.ANTITANK)
			var sc := dd
			if e.kind == Kind.TANK: sc -= 260.0
			elif e.kind == Kind.HELI: sc -= 120.0
			elif dangerous: sc -= 110.0
			if sc < best_s:
				best_s = sc
				best = e
			if dangerous and dd < threat_d:
				threat_d = dd
				_ai_has_threat = true
				_ai_threat = e.global_position
	if not _ai_forced:
		target = best
	_ai_los = target != null and _can_see(target)
	# ammo choice: AP vs armour, HE vs everything else
	if target != null:
		var want := 0 if target.kind == Kind.TANK else 1
		if ammo[want] <= 0 and loaded != want: want = 1 - want
		if want != ammo_sel:
			if target.kind == Kind.TANK and loaded == 1: select_ammo(0)
			else: ammo_sel = want
	# forced target out of sight: drive toward it
	if _ai_forced and target != null and not _ai_los and not has_goal:
		move_goal = target.global_position
		has_goal = true
		_set_path(move_goal)
	if has_goal and not _crossing(): _ai_pick_heading()

func _ai_pick_heading() -> void:
	var to := U.flat(_waypoint() - global_position)
	var base := U.yaw_of(to)
	var best := base
	var best_score := 1.0e9
	var look := clampf(to.length() + 2.0, 6.0, 16.0)
	var cands := [0.0, 20.0, -20.0, 40.0, -40.0, 65.0, -65.0, 95.0, -95.0, 130.0, -130.0]
	for off in cands:
		var o: float = off
		var hdg := base + o + _ai_detour
		var d := U.dir_yaw(hdg)
		var score := absf(o + _ai_detour) * 0.5
		var p1 := global_position + d * 7.0
		var p2 := global_position + d * 14.0
		var s0 := global_position.y
		var s1 := VehicleUtil.surface_below(Vector3(p1.x, s0 + 6.0, p1.z), 20.0, _excl)
		var s2 := VehicleUtil.surface_below(Vector3(p2.x, s0 + 8.0, p2.z), 26.0, _excl)
		# free distance along the ground profile at hull and turret height (slopes are not walls)
		var free := look
		var endy := (float(s2.y) if look > 10.0 else float(s1.y))
		for hgt in [0.9, 2.0]:
			var a := global_position + Vector3.UP * float(hgt)
			var b := global_position + d * look
			b.y = endy + float(hgt)
			var r := U.ray(a, b, U.L_WORLD, _excl)
			if r.is_empty() or r.normal.y >= 0.75: continue
			if r.collider is TreeProp or VehicleUtil.find_with(r.collider, "knock") != null: continue
			free = minf(free, a.distance_to(r.position))
		score += (look - free) * 7.0
		var grade := rad_to_deg(atan(absf(float(s2.y) - float(s1.y)) / 7.0))
		if grade > MAX_CLIMB * 0.85: score += 120.0
		elif grade > MAX_CLIMB * 0.6: score += 25.0
		if VehicleUtil.water_depth(p1.x, p1.z, s1.y) > FORD_DEPTH: score += 250.0
		if VehicleUtil.water_depth(p2.x, p2.z, s2.y) > FORD_DEPTH: score += 150.0
		if float(s1.y) < s0 - 4.0: score += 80.0                  # drop-off
		if score < best_score:
			best_score = score
			best = hdg
		if score < 4.0: break
	_ai_heading = best

func _ai_drive(dt: float) -> void:
	if not _mobile():
		throttle = 0.0; steer = 0.0
		return
	_ai_detour_t -= dt
	if _ai_detour_t <= 0.0: _ai_detour = 0.0
	if _ai_reverse > 0.0:
		_ai_reverse -= dt
		throttle = -0.8
		steer = 0.6 if _ai_detour > 0.0 else -0.6
		return
	if has_goal:
		_replan -= dt
		if _replan <= 0.0 and not _crossing() and _ai_detour_t <= 0.0: _set_path(move_goal)
		var to := U.flat(_waypoint() - global_position)
		var dist := to.length()
		if _path_i < _path.size() - 1 and dist < 6.0:
			_path_i += 1
			_ai_t = 0.0
			return
		if _path_i < _path.size() - 1: dist = 999.0
		if _crossing():
			# bridge / ford: follow the centre line exactly (pure pursuit), no detours
			var a: Vector3 = _path[_path_i - 1]
			var dl := U.flat(_path[_path_i] - a).normalized()
			var along := U.flat(global_position - a).dot(dl)
			var tp := a + dl * (along + 9.0)
			_ai_heading = U.yaw_of(U.flat(tp - global_position))
			_ai_detour = 0.0
			var dfc := U.angle_diff(yaw_deg, _ai_heading)
			steer = clampf(-dfc / 15.0, -1.0, 1.0)
			throttle = 0.15 if absf(dfc) > 30.0 else 0.55
			return
		if dist < 6.0:
			has_goal = false
			throttle = 0.0; steer = 0.0
			return
		var diff := U.angle_diff(yaw_deg, _ai_heading)
		steer = clampf(-diff / 25.0, -1.0, 1.0)
		var t := 1.0
		if absf(diff) > 60.0: t = 0.1
		elif absf(diff) > 25.0: t = 0.45
		if dist < 25.0: t = minf(t, 0.35 + dist / 40.0)
		if target != null and _ai_los and loaded >= 0 and target.kind == Kind.TANK: t = minf(t, 0.25)   # slow for the shot
		throttle = t
		# stuck detection
		_ai_check_t += dt
		if _ai_check_t > 1.0:
			_ai_check_t = 0.0
			var moved := global_position.distance_to(_ai_last_pos)
			_ai_last_pos = global_position
			if moved < 0.6 and throttle > 0.3:
				_ai_stuck += 1.0
				if _ai_stuck >= 3.0:
					_ai_stuck = 0.0
					_ai_reverse = 2.2
					_ai_detour = 55.0 if randf() < 0.5 else -55.0
					_ai_detour_t = 6.0
			else:
				_ai_stuck = 0.0
	else:
		throttle = 0.0
		steer = 0.0
		# keep the thick front armour toward the most dangerous enemy
		if _ai_has_threat:
			var want := U.yaw_of(U.flat(_ai_threat - global_position))
			var diff := U.angle_diff(yaw_deg, want)
			if absf(diff) > 18.0: steer = clampf(-diff / 30.0, -1.0, 1.0)

func _ai_weapons(dt: float) -> void:
	_coax_held = false
	_ai_fire_delay -= dt
	if target == null or not _valid_target(target):
		var rest := U.dir_yaw(yaw_deg)
		if _ai_has_threat: rest = (_ai_threat + Vector3.UP * 1.5 - _gun_origin()).normalized()
		aim_dir = aim_dir.lerp(rest, clampf(dt * 1.5, 0.0, 1.0)).normalized()
		return
	var tu: Unit = target
	var o := _gun_origin()
	var tp := tu.aim_point()
	var w: Defs.Weapon = Defs.TANK_AP if (loaded if loaded >= 0 else ammo_sel) == 0 else Defs.TANK_HE
	var dist := o.distance_to(tp)
	var tt := dist / w.velocity
	var tv := Vector3.ZERO
	if tu is CharacterBody3D: tv = (tu as CharacterBody3D).velocity
	tp += tv * tt + Vector3.UP * 0.5 * w.gravity * tt * tt
	aim_dir = (tp - o).normalized()
	if not _ai_los: return
	var err := rad_to_deg(gun_dir().angle_to(aim_dir))
	var tol := 0.6 if tu.kind == Kind.TANK else 1.6
	if loaded >= 0 and err < tol and _ai_fire_delay <= 0.0 and dist < AI_GUN_REACH:
		if tu.kind != Kind.SOLDIER or dist > 35.0:
			if _clear_line(tp):
				fire_main()
				_ai_fire_delay = randf_range(0.3, 1.2)
	# coax on infantry in bursts
	if tu.kind == Kind.SOLDIER and dist < 65.0 and err < 3.0:
		_ai_burst += dt
		var cyc := fmod(_ai_burst, 2.2)
		_coax_held = cyc < 1.3

func _clear_line(tp: Vector3) -> bool:
	var r := U.ray(muzzle_pos(), tp, U.L_VEHICLE | U.L_UNIT, _excl)
	if r.is_empty(): return true
	var c = r.collider
	if c is Unit and (c as Unit).team == team and (c as Unit).alive: return false
	return true
