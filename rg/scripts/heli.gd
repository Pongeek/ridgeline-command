class_name Heli
extends Unit
## OWNER: vehicle agent. Transport gunship: 6 troops, chin cannon, two rocket pods, two door gunners (auto).
## Inertia flight (tilt to accelerate, collective, yaw), ground effect, lands on terrain AND flat roofs,
## inserts troops, tail rotor / engine damage (spin, autorotation), crashes as a burning physics wreck.
##
## Player API: fly_input(move: Vector3 (x strafe +right, y collective +up, z forward +fwd, each -1..1),
##   yaw_rate deg/s, dt), fire_gun(held, dir_world), fire_rockets(dir_world)->bool,
##   (yaw_rate + = yaw_deg increasing = turn LEFT, same sign as U.angle_diff(yaw_deg, wanted_yaw))
##   unload(), camera_anchor() cockpit (looks down -Z), third_person_anchor() chase cam, gun_anchor().
## AI orders: order_move(p), order_land(p), order_insert(p), order_pickup(soldiers, dest=null),
##   order_attack(u), order_stop(). Transport: board(soldier)->bool, unload(), seats_free(), seat_transform(i).

signal touched_down(pos: Vector3)

enum Mode { IDLE, HOVER, MOVE, LAND, INSERT, PICKUP, ATTACK, RTB }

const SEATS := 6
static var HP_MAX: float = Config.num("units", "health", "helicopter", 600.0)
const MAX_TILT := 26.0
const CRUISE_AGL := 38.0
const MAX_SPEED := 62.0
const ROTOR_R := 7.0
const MAST := Vector3(0, 3.55, -0.4)
const TAIL_ROTOR := Vector3(0.28, 3.35, -10.95)
const CHIN := Vector3(0, 0.5, 3.75)
const SEAT_Z := [0.2, -0.65, -1.5]

var yaw_deg := 0.0
var passengers: Array = []
var hp := HP_MAX
var max_hp := HP_MAX
var armor_mult := 1.0
var reload_mult := 1.0
var gun_ammo: int:
	get: return gun_mag
var modules := {"engine": 100.0, "tail_rotor": 100.0, "main_rotor": 100.0}
var pilot_alive := true
var gunners := [true, true]          # door gunners left (+X) / right (-X)
var rotor_rpm := 0.0                 # 0..1
var landed := true
var agl := 0.0
var ground_y := 0.0
var tilt_f := 0.0                    # deg, + = nose down (accelerate forward)
var tilt_s := 0.0                    # deg, + = roll right
var yaw_rate := 0.0                  # deg/s, + = turning left (toward +X)
var hover_assist := true
var gun_mag := 300
var gun_spare := 2
var rockets := 16
var rocket_spare := 1
var gun_yaw := 0.0
var gun_pitch := -8.0
var mode := Mode.IDLE
# last_attacker lives on Unit
var autorot := 1.0

var _mv := Vector3.ZERO
var _yaw_in := 0.0
var _input_t := 1.0
var _gun_held := false
var _gun_dir := Vector3.FORWARD
var _gun_cd := 0.0
var _gun_reload := 0.0
var _gun_shots := 0
var _rocket_cd := 0.0
var _rocket_reload := 0.0
var _pod := 0
var _spin := 0.0
var _excl: Array = []
var _rotor_snd: AudioStreamPlayer3D
var _fire_snd: AudioStreamPlayer3D
var _strike_t := 0.0
var _beacon_t := 0.0
var _rotor_ang := 0.0
var _tail_ang := 0.0
var _crashed := false
var _wreck: VehicleWreck
var _burn_t := 0.0
var _smoke_t := 0.0
var _hit_t := 99.0
var _engine_fire := 0.0

# AI
var _ai_t := 0.0
var _phase := 0
var _phase_t := 0.0
var _dest := Vector3.ZERO
var _spot := Vector3.ZERO
var _spot_ok := false
var _hover := Vector3.ZERO
var _clear_y := 0.0
var _insert_after := false
var _pickup: Array = []
var _pickup_dest = null
var _forced := false
var _orbit := 0.0
var _burst_t := 0.0
var _rocket_salvo := 0
var _dg_t := [0.0, 0.0]
var _dg_target: Array = [null, null]
var _dg_burst := [0.0, 0.0]
var _dg_cd := [0.0, 0.0]
var _prev_mode := Mode.HOVER
var _bad_spots: Array = []
var _strike_abort := false
var _land_gap := 0.0

# nodes
var body: Node3D
var rotor: Node3D
var tail_rotor: Node3D
var rotor_disc: MeshInstance3D
var tail_disc: MeshInstance3D
var blades: Node3D
var chin_turret: Node3D
var chin_gun: Node3D
var chin_muzzle: Node3D
var pods: Array = []
var door_guns: Array = []
var cockpit: Node3D
var chase: Node3D
var gun_view: Node3D
var beacon: MeshInstance3D
var wash: CPUParticles3D
var spray: CPUParticles3D
var _disc_mat: StandardMaterial3D
var _tdisc_mat: StandardMaterial3D
var _shapes: Array = []
var _model_built := false
var _pf := 0

func setup(t: int) -> void:
	team = t
	kind = Kind.HELI
	title = "Gunship"
	if not _model_built: _build()

func _ready() -> void:
	kind = Kind.HELI
	if not _model_built: _build()
	collision_layer = U.L_VEHICLE
	collision_mask = U.L_WORLD | U.L_VEHICLE
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	yaw_deg = rad_to_deg(rotation.y)
	_excl = [get_rid()]
	_hover = global_position
	_ai_t = randf() * 0.4
	var sb := VehicleUtil.surface_below(global_position + Vector3.UP * 1.0, 600.0, _excl)
	ground_y = sb.y
	agl = global_position.y - ground_y
	if agl > 3.0:
		landed = false
		rotor_rpm = 1.0
		mode = Mode.HOVER
	else:
		landed = true
		rotor_rpm = 0.0
	if FX.I != null: _rotor_snd = FX.I.loop("rotor", self)

# =====================================================================================  MODEL
func _build() -> void:
	_model_built = true
	var base: Color = Defs.TEAM_VEHICLE[team]
	var dark := Color(0.1, 0.1, 0.1)
	var steel := Color(0.3, 0.3, 0.29)
	var inner := Color(0.06, 0.06, 0.06)
	var belly := base.darkened(0.18)
	body = U.pivot(self, Vector3.ZERO, "Body")
	var b := VehicleUtil.Builder.new()
	# cockpit section
	b.extrude(PackedVector2Array([Vector2(1.3, 0.62), Vector2(2.4, 0.62), Vector2(3.6, 0.9), Vector2(4.35, 1.4),
		Vector2(4.15, 1.75), Vector2(2.7, 2.55), Vector2(1.3, 2.58)]), "zy", 2.3, Vector3.ZERO, base)
	# rear cabin section
	b.extrude(PackedVector2Array([Vector2(-1.9, 0.62), Vector2(-1.9, 2.6), Vector2(-3.3, 2.15), Vector2(-3.45, 1.2),
		Vector2(-3.1, 0.62)]), "zy", 2.3, Vector3.ZERO, base)
	# cabin floor, roof, dark interior (open doors)
	b.box(Vector3(2.3, 0.26, 3.22), Vector3(0, 0.75, -0.3), belly)
	b.box(Vector3(2.3, 0.36, 3.22), Vector3(0, 2.42, -0.3), base)
	b.box(Vector3(1.55, 1.55, 3.22), Vector3(0, 1.65, -0.3), inner)
	b.box(Vector3(2.2, 0.04, 3.1), Vector3(0, 0.885, -0.3), Color(0.14, 0.14, 0.13))
	# sliding doors pushed back, door rails
	for sx in [-1.0, 1.0]:
		b.box(Vector3(0.05, 1.45, 1.6), Vector3(sx * 1.2, 1.62, -2.5), base.darkened(0.05))
		b.box(Vector3(0.06, 0.05, 4.4), Vector3(sx * 1.19, 2.33, -1.0), steel)
		b.box(Vector3(0.06, 0.05, 4.4), Vector3(sx * 1.19, 0.92, -1.0), steel)
		# crew bench backs inside
		b.box(Vector3(0.1, 0.5, 2.6), Vector3(sx * 0.6, 1.35, -0.45), Color(0.2, 0.22, 0.18))
	# engine housing + intakes + exhausts
	b.extrude(PackedVector2Array([Vector2(-2.8, 2.55), Vector2(1.2, 2.55), Vector2(1.0, 3.05), Vector2(-2.2, 3.15),
		Vector2(-3.2, 2.75)]), "zy", 1.55, Vector3.ZERO, base.darkened(0.04))
	for sx in [-1.0, 1.0]:
		b.cyl(0.27, 0.35, Vector3(sx * 0.5, 2.86, 1.18), 2, dark, 12)
		b.cyl(0.21, 0.05, Vector3(sx * 0.5, 2.86, 1.37), 2, Color(0.03, 0.03, 0.03), 12)
		b.cyl(0.2, 0.55, Vector3(sx * 0.72, 2.85, -2.95), 2, Color(0.12, 0.1, 0.09), 10, 0.24)
		for i in 4:
			b.box(Vector3(0.03, 0.18, 0.4), Vector3(sx * 0.79, 2.85, -0.4 - i * 0.5), dark)
	# rotor mast + swashplate
	b.cyl(0.16, 0.55, Vector3(0, 3.28, -0.4), 1, steel, 10)
	b.cyl(0.32, 0.12, Vector3(0, 3.2, -0.4), 1, dark, 12)
	# tail boom (tapered), fin, stabiliser, skid
	b.cyl(0.48, 7.4, Vector3(0, 2.1, -6.9), 2, base, 12, 0.26)
	b.box(Vector3(0.2, 0.2, 7.0), Vector3(0, 2.5, -6.6), base.darkened(0.06))
	b.extrude(PackedVector2Array([Vector2(-9.6, 2.05), Vector2(-11.0, 2.15), Vector2(-11.4, 4.05), Vector2(-10.75, 4.15),
		Vector2(-10.0, 2.6)]), "zy", 0.16, Vector3.ZERO, base)
	b.box(Vector3(2.7, 0.07, 0.62), Vector3(0, 2.2, -8.8), base)
	for sx in [-1.0, 1.0]:
		b.box(Vector3(0.06, 0.45, 0.5), Vector3(sx * 1.35, 2.3, -8.85), base)
	b.cyl(0.035, 0.9, Vector3(0, 1.7, -11.0), 1, steel, 6)
	b.box(Vector3(0.1, 0.06, 0.6), Vector3(0, 1.28, -11.0), steel)
	# team band on the boom + fin stripe
	b.cyl(0.4, 0.35, Vector3(0, 2.1, -5.6), 2, Defs.TEAM_MAIN[team].darkened(0.2), 12)
	b.box(Vector3(0.17, 0.3, 0.9), Vector3(0, 3.5, -10.9), Defs.TEAM_MAIN[team].darkened(0.2), Vector3(-14, 0, 0))
	# stub wings, pylons
	for sx in [-1.0, 1.0]:
		b.box(Vector3(1.55, 0.12, 0.95), Vector3(sx * 1.9, 1.55, 0.25), base, Vector3(0, 0, sx * -6.0))
		b.box(Vector3(0.16, 0.32, 0.5), Vector3(sx * 2.25, 1.32, 0.25), dark)
		b.box(Vector3(0.12, 0.06, 0.06), Vector3(sx * 2.68, 1.5, 0.6), Color(0.9, 0.1, 0.08) if sx > 0.0 else Color(0.1, 0.9, 0.25))
	# chin fairing, nose sensors, pitot, step, mirrors, antennas
	b.box(Vector3(0.7, 0.3, 0.7), Vector3(0, 0.62, 3.65), belly)
	b.cyl(0.03, 0.9, Vector3(0.55, 1.2, 4.6), 2, steel, 6)
	b.cyl(0.18, 0.3, Vector3(-0.5, 1.05, 4.15), 2, dark, 10)
	b.box(Vector3(0.12, 0.12, 0.04), Vector3(1.25, 2.0, 3.4), steel)
	b.box(Vector3(0.12, 0.12, 0.04), Vector3(-1.25, 2.0, 3.4), steel)
	b.cyl(0.02, 0.8, Vector3(0.4, 3.0, -2.6), 1, dark, 4)
	b.box(Vector3(0.04, 0.5, 0.25), Vector3(0, 0.38, -2.0), dark, Vector3(25, 0, 0))
	# skids
	for sx in [-1.0, 1.0]:
		b.cyl(0.07, 4.7, Vector3(sx * 1.3, 0.07, 0.5), 2, steel, 8)
		b.cyl(0.07, 0.6, Vector3(sx * 1.3, 0.24, 3.0), 2, steel, 8, -1.0, true)
		b.box(Vector3(0.1, 0.1, 0.6), Vector3(sx * 1.3, 0.22, 3.0), steel, Vector3(-38, 0, 0))
		for z in [1.6, -0.9]:
			b.box(Vector3(0.09, 0.85, 0.12), Vector3(sx * 1.2, 0.45, z), steel, Vector3(0, 0, sx * 18.0))
	# panel lines and per-panel colour variation
	for i in 6:
		var z := 2.0 - i * 0.95
		b.box(Vector3(2.32, 0.03, 0.03), Vector3(0, 0.63, z), base.darkened(0.3))
	for sx in [-1.0, 1.0]:
		b.box(Vector3(0.02, 0.55, 1.0), Vector3(sx * 1.16, 1.0, 2.2), VehicleUtil.vary(base, 0.06))
		b.box(Vector3(0.02, 0.9, 1.1), Vector3(sx * 1.16, 1.65, -2.7), VehicleUtil.vary(base, 0.06))
	b.commit(body, VehicleUtil.paint_mat(0.66, 0.28), "Fuselage")

	# glass (dark tinted panels)
	var gb := VehicleUtil.Builder.new()
	gb.box(Vector3(2.2, 0.04, 1.66), Vector3(0, 2.17, 3.44), Color.WHITE, Vector3(28.9, 0, 0))
	gb.box(Vector3(1.9, 0.04, 0.9), Vector3(0, 1.17, 4.0), Color.WHITE, Vector3(-33.7, 0, 0))
	for sx in [-1.0, 1.0]:
		gb.box(Vector3(0.03, 0.75, 1.3), Vector3(sx * 1.165, 1.85, 3.2), Color.WHITE)
		gb.box(Vector3(0.03, 0.5, 0.5), Vector3(sx * 1.165, 1.9, -2.6), Color.WHITE)
	var gmi := gb.commit(body, VehicleUtil.glass_mat(), "Glass")
	gmi.set_meta("glass", true)
	gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# pilots behind the glass
	var pb := VehicleUtil.Builder.new()
	for sx in [-1.0, 1.0]:
		pb.box(Vector3(0.45, 0.5, 0.35), Vector3(sx * 0.5, 1.45, 3.0), Defs.TEAM_UNIFORM[team])
		pb.box(Vector3(0.28, 0.3, 0.3), Vector3(sx * 0.5, 1.88, 3.02), Defs.TEAM_UNIFORM_DARK[team])
	pb.commit(body, VehicleUtil.paint_mat(0.9, 0.0), "Pilots")

	# rocket pods
	for sx in [-1.0, 1.0]:
		var pod := U.pivot(body, Vector3(sx * 2.25, 1.02, 0.3), "Pod")
		var rb := VehicleUtil.Builder.new()
		rb.cyl(0.3, 1.7, Vector3.ZERO, 2, Color(0.22, 0.24, 0.2), 12)
		rb.cyl(0.27, 0.05, Vector3(0, 0, 0.86), 2, Color(0.04, 0.04, 0.04), 12)
		for i in 7:
			var a := TAU * i / 7.0
			var off := Vector3(cos(a) * 0.17, sin(a) * 0.17, 0.88) if i > 0 else Vector3(0, 0, 0.88)
			rb.cyl(0.05, 0.04, off, 2, Color(0.12, 0.1, 0.08), 6)
		rb.commit(pod, VehicleUtil.paint_mat(0.6, 0.3))
		pods.append(U.pivot(pod, Vector3(0, 0, 0.95), "PodMuzzle"))

	# chin turret
	chin_turret = U.pivot(body, CHIN, "ChinTurret")
	var cb := VehicleUtil.Builder.new()
	cb.cyl(0.3, 0.3, Vector3(0, -0.05, 0), 1, dark, 12)
	cb.commit(chin_turret, VehicleUtil.paint_mat(0.5, 0.5))
	chin_gun = U.pivot(chin_turret, Vector3(0, -0.22, 0), "ChinGun")
	var cg := VehicleUtil.Builder.new()
	cg.box(Vector3(0.3, 0.26, 0.55), Vector3(0, 0, 0.1), Color(0.16, 0.16, 0.15))
	cg.cyl(0.06, 1.3, Vector3(0, 0, 0.95), 2, Color(0.12, 0.12, 0.12), 8)
	cg.cyl(0.09, 0.2, Vector3(0, 0, 1.55), 2, Color(0.1, 0.1, 0.1), 8)
	cg.commit(chin_gun, VehicleUtil.paint_mat(0.45, 0.6))
	chin_muzzle = U.pivot(chin_gun, Vector3(0, 0, 1.7), "ChinMuzzle")
	gun_view = U.pivot(chin_gun, Vector3(0, 0.35, 0.3), "GunView")
	gun_view.rotation.y = PI

	# door gunners (pintle MGs that track their own targets)
	for i in 2:
		var sx := 1.0 if i == 0 else -1.0
		var dg := U.pivot(body, Vector3(sx * 1.18, 1.75, 1.0), "DoorGun")
		dg.rotation.y = deg_to_rad(90.0 * sx)
		var db := VehicleUtil.Builder.new()
		db.box(Vector3(0.12, 0.16, 0.7), Vector3(0, 0, 0.2), Color(0.12, 0.12, 0.12))
		db.cyl(0.03, 0.7, Vector3(0, 0.02, 0.85), 2, Color(0.1, 0.1, 0.1), 6)
		db.box(Vector3(0.06, 0.4, 0.06), Vector3(0, -0.25, 0), steel)
		db.box(Vector3(0.4, 0.55, 0.3), Vector3(0, -0.15, -0.45), Defs.TEAM_UNIFORM[team])
		db.box(Vector3(0.26, 0.28, 0.28), Vector3(0, 0.25, -0.42), Defs.TEAM_UNIFORM_DARK[team])
		db.commit(dg, VehicleUtil.paint_mat(0.7, 0.2))
		door_guns.append(dg)

	# main rotor
	rotor = U.pivot(body, MAST, "Rotor")
	blades = U.pivot(rotor, Vector3.ZERO, "Blades")
	var hb := VehicleUtil.Builder.new()
	hb.cyl(0.36, 0.26, Vector3.ZERO, 1, dark, 12)
	hb.cyl(0.12, 0.3, Vector3(0, 0.25, 0), 1, steel, 8)
	for i in 4:
		var a := 90.0 * i
		var d := U.dir_yaw(a)
		hb.box(Vector3(0.5, 0.06, 6.8), d * 3.7 + Vector3(0, 0.03, 0), Color(0.13, 0.13, 0.12), Vector3(0, a, 0))
		hb.box(Vector3(0.52, 0.065, 0.3), d * 6.95 + Vector3(0, 0.03, 0), Color(0.75, 0.7, 0.2), Vector3(0, a, 0))
		hb.box(Vector3(0.2, 0.12, 0.7), d * 0.5, steel, Vector3(0, a, 0))
	hb.commit(blades, VehicleUtil.paint_mat(0.55, 0.35))
	rotor_disc = MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = ROTOR_R; dm.bottom_radius = ROTOR_R; dm.height = 0.02; dm.radial_segments = 32; dm.rings = 1
	rotor_disc.mesh = dm
	_disc_mat = VehicleUtil.blur_mat(Color(0.1, 0.1, 0.1, 0.18)).duplicate() as StandardMaterial3D
	rotor_disc.material_override = _disc_mat
	rotor_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rotor_disc.set_meta("blur", true)
	rotor_disc.position = Vector3(0, 0.03, 0)
	rotor.add_child(rotor_disc)
	# tail rotor
	tail_rotor = U.pivot(body, TAIL_ROTOR, "TailRotor")
	var tb := VehicleUtil.Builder.new()
	tb.cyl(0.12, 0.2, Vector3.ZERO, 0, dark, 8)
	for i in 4:
		tb.box(Vector3(0.04, 1.3, 0.2), Vector3(0, 0.65, 0), Color(0.13, 0.13, 0.12), Vector3(90.0 * i, 0, 0))
	var tbn := U.pivot(tail_rotor, Vector3.ZERO, "TailBlades")
	tb.commit(tbn, VehicleUtil.paint_mat(0.55, 0.35))
	tail_disc = MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 1.32; tm.bottom_radius = 1.32; tm.height = 0.02; tm.radial_segments = 20; tm.rings = 1
	tail_disc.mesh = tm
	tail_disc.rotation.z = PI * 0.5
	_tdisc_mat = VehicleUtil.blur_mat(Color(0.1, 0.1, 0.1, 0.18)).duplicate() as StandardMaterial3D
	tail_disc.material_override = _tdisc_mat
	tail_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tail_disc.set_meta("blur", true)
	tail_rotor.add_child(tail_disc)
	# beacon + tail light
	beacon = MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.09; bm.height = 0.18
	beacon.mesh = bm
	beacon.material_override = U.glow(Color(1.0, 0.1, 0.05), 4.0)
	beacon.position = Vector3(0, 3.2, -2.7)
	body.add_child(beacon)
	var tl := MeshInstance3D.new()
	tl.mesh = bm
	tl.material_override = U.glow(Color(1, 1, 0.95), 2.0)
	tl.position = Vector3(0, 2.0, -11.45)
	body.add_child(tl)
	# hull number on the rear cabin sides
	var num := "%d%d" % [team + 1, randi_range(50, 89)]
	for sx in [-1.0, 1.0]:
		var lb := Label3D.new()
		lb.text = num
		lb.font_size = 72
		lb.pixel_size = 0.005
		lb.modulate = Color(0.88, 0.86, 0.78, 0.85)
		lb.position = Vector3(sx * 1.17, 1.5, -2.7)
		lb.rotation.y = sx * PI * 0.5
		body.add_child(lb)

	# camera anchors
	cockpit = U.pivot(body, Vector3(0.5, 2.0, 3.05), "Cockpit")
	cockpit.rotation.y = PI
	chase = U.pivot(self, Vector3(0, 6.5, -20.0), "Chase")
	chase.rotation = Vector3(deg_to_rad(-12.0), PI, 0)

	# collision (upright, not tilted)
	_shapes.append(VehicleUtil.add_box_shape(self, Vector3(2.4, 2.0, 7.7), Vector3(0, 1.62, 0.5)))
	_shapes.append(VehicleUtil.add_box_shape(self, Vector3(0.75, 0.8, 7.4), Vector3(0, 2.15, -7.0)))
	_shapes.append(VehicleUtil.add_box_shape(self, Vector3(0.3, 2.0, 1.3), Vector3(0, 3.1, -10.7)))

	# downwash dust + water spray (positioned on the surface below every frame)
	wash = VehicleUtil.dust(self, Vector3.ZERO, Color(0.55, 0.48, 0.38), 48, 1.6, 2.2)
	spray = VehicleUtil.dust(self, Vector3.ZERO, Color(0.85, 0.9, 0.95), 40, 1.2, 1.6)
	for p in [wash, spray]:
		var cp: CPUParticles3D = p
		cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		cp.emission_ring_axis = Vector3.UP
		cp.emission_ring_radius = 5.0
		cp.emission_ring_inner_radius = 2.0
		cp.emission_ring_height = 0.2
		cp.radial_accel_min = 6.0
		cp.radial_accel_max = 12.0
		cp.direction = Vector3.UP
		cp.spread = 25.0
		cp.initial_velocity_min = 0.5
		cp.initial_velocity_max = 1.6
		cp.top_level = true

# =====================================================================================  API
func is_active() -> bool: return alive and vehicle == null
func radius() -> float: return 3.6
func aim_point() -> Vector3:
	if body == null: return global_position + Vector3(0, 1.6, 0)
	return body.global_transform * Vector3(0, 1.6, 0.4)
func spot_range() -> float: return 240.0
func is_landed() -> bool: return landed
func seats_free() -> int: return SEATS - passengers.size()

func fly_input(move: Vector3, yaw_rate_in: float, _dt: float = 0.0) -> void:
	_mv = Vector3(clampf(move.x, -1, 1), clampf(move.y, -1, 1), clampf(move.z, -1, 1))
	_yaw_in = clampf(yaw_rate_in, -100.0, 100.0)
	_input_t = 0.0

func fire_gun(held: bool, dir: Vector3 = Vector3.ZERO) -> void:
	_gun_held = held
	if dir.length_squared() > 0.01: _gun_dir = dir.normalized()

func fire_rockets(dir: Vector3 = Vector3.ZERO) -> bool:
	if not alive or _rocket_cd > 0.0 or _rocket_reload > 0.0: return false
	if rockets <= 0:
		if rocket_spare > 0: _rocket_reload = Defs.HELI_ROCKETS.reload * reload_mult
		return false
	var w := Defs.HELI_ROCKETS
	var pod: Node3D = pods[_pod]
	_pod = 1 - _pod
	var nose := body.global_basis.z.normalized()
	var d := nose if dir.length_squared() < 0.01 else dir.normalized()
	var ang := nose.angle_to(d)
	var lim := deg_to_rad(10.0)
	if ang > lim: d = nose.lerp(d, lim / ang).normalized()
	d = U.spread(d, w.spread_ads if possessed else w.ai_spread)
	rockets -= 1
	_rocket_cd = 60.0 / w.rpm
	var p := pod.global_position
	if Ballistics.I != null: Ballistics.I.fire(p, d, w, self, true)
	if FX.I != null:
		FX.I.smoke(p - d * 2.0, 1.5, 1.5)
	return true

func camera_anchor() -> Node3D: return cockpit
func third_person_anchor() -> Node3D: return chase
func gun_anchor() -> Node3D: return gun_view

func gun_dir() -> Vector3:
	return chin_gun.global_basis.z.normalized() if chin_gun != null else U.dir_yaw(yaw_deg)

## Seat i world transform: sitting on the cabin floor edge facing out of the open door, legs hanging outside
## (Soldier's sitting pose has the hips 0.45 m above its origin and the feet at origin level).
func seat_transform(i: int) -> Transform3D:
	var side := 1.0 if i < 3 else -1.0
	var z: float = SEAT_Z[i % 3]
	var local := Transform3D(Basis(Vector3.UP, deg_to_rad(90.0 * side)), Vector3(side * 0.98, 0.43, z))
	return (body.global_transform if body != null else global_transform) * local

func board(s) -> bool:
	if not alive or s == null or not is_instance_valid(s): return false
	if passengers.has(s): return true
	if passengers.size() >= SEATS: return false
	if not (s is Unit) or not (s as Unit).alive or (s as Unit).team != team: return false
	if (s as Unit).vehicle != null: return false
	if not landed and agl > 4.0: return false
	if s.has_method("is_downed") and bool(s.call("is_downed")): return false
	passengers.append(s)
	if s.has_method("enter_vehicle"): s.call("enter_vehicle", self)
	else:
		(s as Unit).vehicle = self
		(s as Node3D).visible = false
	_place_passengers()
	return true

## Drop every passenger next to the heli on whatever surface it sits on (roofs included).
func unload() -> void:
	if passengers.is_empty(): return
	var i := 0
	var list := passengers.duplicate()
	passengers.clear()
	for s in list:
		if not is_instance_valid(s): continue
		var pos := _exit_spot(i)
		i += 1
		_exit(s, pos)

func _exit(s, pos: Vector3) -> void:
	if s.has_method("exit_vehicle"): s.call("exit_vehicle", pos)
	else:
		(s as Unit).vehicle = null
		(s as Node3D).visible = true
		(s as Node3D).global_position = pos
	if s is Unit and (s as Unit).vehicle == self: (s as Unit).vehicle = null

func _exit_spot(i: int) -> Vector3:
	var side := 1.0 if i % 2 == 0 else -1.0
	var row := (i / 2) % 3
	var fwd := U.dir_yaw(yaw_deg)
	var left := Vector3(fwd.z, 0, -fwd.x)
	var p0 := global_position
	for rad in [3.4, 2.6, 4.5]:
		var r: float = rad
		var p := p0 + left * side * r + fwd * (float(SEAT_Z[row]) - 0.3 * float(i / 6))
		var sb := VehicleUtil.surface_below(Vector3(p.x, p0.y + 2.5, p.z), 7.0, _excl)
		if sb.hit and absf(float(sb.y) - p0.y) < 1.3:
			return Vector3(p.x, float(sb.y) + 0.05, p.z)
	# narrow roof: put them right at the door
	return p0 + left * side * 1.9 + Vector3.UP * 0.1

func _place_passengers() -> void:
	for i in passengers.size():
		var s = passengers[i]
		if not is_instance_valid(s): continue
		var n := s as Node3D
		if n.get_parent() == body or n.get_parent() == self: continue
		n.global_transform = seat_transform(i)

# ---------- orders
func order_move(p: Vector3) -> void:
	move_goal = p
	has_goal = true
	target = null
	_forced = false
	_dest = p
	_set_mode(Mode.MOVE)

func order_stop() -> void:
	has_goal = false
	target = null
	_forced = false
	_hover = global_position
	_set_mode(Mode.HOVER)

func order_land(p: Vector3) -> void:
	_dest = p
	_insert_after = false
	_set_mode(Mode.LAND)

func order_insert(p: Vector3) -> void:
	_dest = p
	_insert_after = true
	_set_mode(Mode.INSERT)

## Fly to the soldiers, land near them, have them run aboard, then (optionally) insert them at dest.
func order_pickup(soldiers: Array, dest = null) -> void:
	_pickup = soldiers.filter(func(s): return is_instance_valid(s) and s is Unit and s.alive and s.team == team)
	_pickup_dest = dest
	if _pickup.is_empty(): return
	var c := Vector3.ZERO
	for s in _pickup: c += (s as Node3D).global_position
	_dest = c / float(_pickup.size())
	_set_mode(Mode.PICKUP)

func order_attack(u) -> void:
	target = u
	_forced = u != null
	if u != null: _set_mode(Mode.ATTACK)

func _set_mode(m: int) -> void:
	if m == Mode.ATTACK and mode != Mode.ATTACK: _prev_mode = mode if mode != Mode.MOVE else Mode.HOVER
	mode = m
	_phase = 0
	_phase_t = 0.0
	_spot_ok = false
	_strike_abort = false
	if m != Mode.LAND and m != Mode.INSERT and m != Mode.PICKUP and m != Mode.RTB: _bad_spots.clear()
	_ai_t = 0.0
	if m == Mode.HOVER and landed: _hover = global_position

func on_possess() -> void:
	possessed = true
	_mv = Vector3.ZERO
	_yaw_in = 0.0
	if ring != null: ring.visible = false

func on_release() -> void:
	possessed = false
	_gun_held = false
	_hover = global_position
	mode = Mode.HOVER if not landed else Mode.IDLE
	if ring != null: ring.visible = selected

# =====================================================================================  PHYSICS
func _physics_process(dt: float) -> void:
	if alive and CoreWeather.wind.length() > 0.7: velocity += Vector3(CoreWeather.wind.x, randf_range(-0.5, 0.5), CoreWeather.wind.y) * dt * 1.6      # the gale shoves it around
	if body == null: return
	if not alive:
		_dead_process(dt)
		return
	_hit_t += dt
	_input_t += dt
	var mv := Vector3.ZERO
	var yin := 0.0
	if possessed:
		if _input_t < 0.3:
			mv = _mv
			yin = _yaw_in
	else:
		_ai(dt)
		mv = _mv
		yin = _yaw_in
	if not pilot_alive:
		mv = Vector3(0.25, -0.5, 0.6)
		yin = 25.0
	_fly(dt, mv, yin)
	if not alive: return
	if not stunned():
		_weapons(dt)
		_door_gunners(dt)
	_damage_step(dt)
	_place_passengers()
	_effects(dt)
	if get_tree().physics_interpolation: _anim_nodes(dt)

func _lift() -> float:
	return clampf((rotor_rpm - 0.55) / 0.4, 0.0, 1.0) * clampf(float(modules.main_rotor) / 40.0, 0.3, 1.0)

func _fly(dt: float, mv: Vector3, yaw_in: float) -> void:
	var power := 1.0 if float(modules.engine) > 0.0 else 0.0
	var spool := possessed or mode != Mode.IDLE or not landed
	if power > 0.0:
		rotor_rpm = move_toward(rotor_rpm, 1.0 if spool else 0.0, (0.22 if spool else 0.08) * dt)
	elif landed:
		rotor_rpm = move_toward(rotor_rpm, 0.0, 0.08 * dt)
	else:
		rotor_rpm = move_toward(rotor_rpm, 0.62 + 0.38 * autorot, 0.5 * dt)
	var lift := _lift()
	var fwd := U.dir_yaw(yaw_deg)
	var right := Vector3(-fwd.z, 0, fwd.x)
	var vh := U.flat(velocity)
	var vf := vh.dot(fwd)
	var vr := vh.dot(right)
	var wf := mv.z * MAX_TILT
	var wr := mv.x * MAX_TILT * 0.75
	if hover_assist and possessed:
		if absf(mv.z) < 0.05: wf = clampf(-vf * 2.4, -MAX_TILT * 0.75, MAX_TILT * 0.75)
		if absf(mv.x) < 0.05: wr = clampf(-vr * 2.4, -MAX_TILT * 0.6, MAX_TILT * 0.6)
	if landed:
		wf = 0.0
		wr = 0.0
	tilt_f = move_toward(tilt_f, wf, 42.0 * dt)
	tilt_s = move_toward(tilt_s, wr, 42.0 * dt)
	var acc := fwd * 9.81 * tan(deg_to_rad(tilt_f)) * lift + right * 9.81 * tan(deg_to_rad(tilt_s)) * lift
	var spd := vh.length()
	acc -= vh * (0.0024 * spd + 0.045)
	vh += acc * dt
	# vertical
	var vy := velocity.y
	var tvy := mv.y * (9.0 if mv.y > 0.0 else 7.5)
	if power <= 0.0:
		var flare := maxf(mv.y, 0.0)
		tvy = -10.5 + flare * 9.5 * autorot
		autorot = clampf(autorot - flare * 0.45 * dt + (0.06 * dt if vy < -7.0 else 0.0), 0.0, 1.0)
	elif agl < 7.0 and tvy < 0.0:
		tvy = maxf(tvy, -1.1 - agl * 0.7)          # ground cushion
	vy = move_toward(vy, tvy, (7.5 * lift + 1.5) * dt)
	if lift < 1.0: vy -= 9.81 * (1.0 - lift) * dt
	# yaw
	var tyr := yaw_in
	if float(modules.tail_rotor) <= 0.0 and not landed:
		var want_spin := 220.0 * power * clampf(0.5 + mv.y * 0.5, 0.2, 1.0)
		_spin = move_toward(_spin, want_spin, 75.0 * dt)
		tyr = _spin + tyr * 0.15
	elif spd > 12.0 and absf(yaw_in) < 5.0 and vf > 8.0:
		tyr += U.angle_diff(yaw_deg, U.yaw_of(vh)) * 0.25 * minf(spd / 40.0, 1.0)
	yaw_rate = move_toward(yaw_rate, tyr, 140.0 * dt)
	if landed: yaw_rate = 0.0
	yaw_deg = wrapf(yaw_deg + yaw_rate * dt, -180.0, 180.0)
	rotation.y = deg_to_rad(yaw_deg)
	# surface under the skids (terrain, roof, bridge) and water
	_pf += 1
	if landed or agl < 60.0 or _pf % 4 == 0:
		var reach := maxf(agl + 12.0, 16.0) if agl < 500.0 else 600.0
		var sb := VehicleUtil.surface_below(global_position + Vector3.UP * 1.0, reach, _excl)
		ground_y = sb.y
	var wl := VehicleUtil.water_level()
	var water := VehicleUtil.water_depth(global_position.x, global_position.z, ground_y) > 0.0
	var surf := maxf(ground_y, wl) if water else ground_y
	agl = global_position.y - surf
	if landed:
		if global_position.y - surf > _land_gap + 0.5:
			landed = false        # roof blown away under us
		elif mv.y > 0.15 and lift > 0.85 and pilot_alive:
			landed = false
			vy = 2.0
		else:
			velocity = Vector3.ZERO
			global_position.y = surf + _land_gap
			return
	velocity = vh + Vector3.UP * vy
	var touch := false
	var impact_v := 0.0
	if velocity.y < 0.0 and -velocity.y * dt >= agl:
		touch = true
		impact_v = -velocity.y
		velocity.y = -maxf(agl, 0.0) / dt
	var before := velocity
	move_and_slide()
	# hard contacts with walls/terrain
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var col = c.get_collider()
		if col == null or col == self: continue
		if col is TreeProp or VehicleUtil.find_with(col, "knock") != null:
			# pushes through tree tops (rotor chops them)
			VehicleUtil.crush(col, c.get_collider_shape_index(), c.get_position(), global_position, 4000.0, 0.0)
			_damage_module("main_rotor", 2.0)
			continue
		var hit_v := absf(before.dot(c.get_normal()))
		if hit_v > 6.0:
			_hurt(hit_v * hit_v * 0.9, null)
			if FX.I != null:
				FX.I.impact(c.get_position(), c.get_normal(), "metal")
				FX.I.sound(Defs.Snd.DEBRIS, c.get_position(), 1.0, 0.7)
			velocity = velocity.bounce(c.get_normal()) * 0.3
		if not alive: return
	if touch:
		_land_gap = 0.0
		_touchdown(impact_v, U.flat(before).length(), water and wl - ground_y > 1.5)
	elif before.y < -0.3 and agl < 1.3 and get_real_velocity().y > -0.05 and U.flat(before).length() < 4.0:
		# resting on uneven ground / rubble with the hull before the skid ray reached the surface
		_land_gap = maxf(agl, 0.0)
		_touchdown(-before.y, U.flat(before).length(), false)

func _touchdown(vy: float, vh: float, deep_water: bool) -> void:
	if deep_water:
		_hurt(HP_MAX * 2.0, null)
		return
	if vy > 13.0 or vh > 20.0:
		_destroy()
		_crash(maxf(vy, vh))
		return
	if vy > 5.5 or vh > 9.0:
		_hurt(vy * vy * 3.0 + vh * vh * 1.5, null)
		if FX.I != null: FX.I.sound(Defs.Snd.DEBRIS, global_position, 1.0, 0.6)
		if not alive: return
	landed = true
	velocity = Vector3.ZERO
	tilt_f = 0.0
	tilt_s = 0.0
	_spin = 0.0
	if FX.I != null: FX.I.sound(Defs.Snd.CLICK, global_position, 0.8, 0.5)
	touched_down.emit(global_position)

func _weapons(dt: float) -> void:
	_gun_cd -= dt
	_rocket_cd -= dt
	if _rocket_reload > 0.0:
		_rocket_reload -= dt
		if _rocket_reload <= 0.0 and rocket_spare > 0:
			rocket_spare -= 1
			rockets = Defs.HELI_ROCKETS.mag
	if _gun_reload > 0.0:
		_gun_reload -= dt
		if _gun_reload <= 0.0 and gun_spare > 0:
			gun_spare -= 1
			gun_mag = Defs.HELI_GUN.mag
	# chin turret slews toward the wanted direction (limited arc)
	var loc := body.global_basis.inverse() * _gun_dir
	var wy := clampf(rad_to_deg(atan2(loc.x, loc.z)), -105.0, 105.0)
	var wp := clampf(rad_to_deg(asin(clampf(loc.y, -1.0, 1.0))), -60.0, 12.0)
	gun_yaw = U.move_angle(gun_yaw, wy, 130.0 * dt)
	gun_pitch = move_toward(gun_pitch, wp, 90.0 * dt)
	chin_turret.rotation.y = deg_to_rad(gun_yaw)
	chin_gun.rotation.x = -deg_to_rad(gun_pitch)
	if _gun_held and _gun_cd <= 0.0 and _gun_reload <= 0.0 and pilot_alive:
		if gun_mag > 0:
			var w := Defs.HELI_GUN
			_gun_cd = 60.0 / w.rpm
			gun_mag -= 1
			_gun_shots += 1
			var d := U.spread(gun_dir(), w.spread_ads if possessed else w.ai_spread)
			var p := chin_muzzle.global_position
			if Ballistics.I != null: Ballistics.I.fire(p, d, w, self, _gun_shots % maxi(w.tracer_every, 1) == 0)
			if FX.I != null and possessed: FX.I.add_shake(0.08)
		elif gun_spare > 0:
			_gun_reload = Defs.HELI_GUN.reload * reload_mult

## Two crew door gunners hunt infantry on their own side, also while the player flies.
func _door_gunners(dt: float) -> void:
	if landed and rotor_rpm < 0.5: return
	var fwd := U.dir_yaw(yaw_deg)
	var left := Vector3(fwd.z, 0, -fwd.x)
	for i in 2:
		if not gunners[i]: continue
		var gn: Node3D = door_guns[i]
		var side := 1.0 if i == 0 else -1.0
		_dg_t[i] = float(_dg_t[i]) - dt
		_dg_cd[i] = float(_dg_cd[i]) - dt
		if float(_dg_t[i]) <= 0.0:
			_dg_t[i] = 0.6 + randf() * 0.3
			_dg_target[i] = _door_pick(gn.global_position, left * side)
		var tg = _dg_target[i]
		if tg == null or not is_instance_valid(tg) or not (tg as Unit).alive:
			if _pf % 4 == 0:
				gn.basis = gn.basis.slerp(Basis(Vector3.UP, deg_to_rad(90.0 * side)), clampf(dt * 8.0, 0.0, 1.0))
			continue
		var tp: Vector3 = (tg as Unit).aim_point()
		var d := (tp - gn.global_position).normalized()
		var ld := body.global_basis.inverse() * d
		gn.basis = gn.basis.slerp(Basis.looking_at(-ld, Vector3.UP), clampf(dt * 6.0, 0.0, 1.0))
		_dg_burst[i] = float(_dg_burst[i]) + dt
		var firing := fmod(float(_dg_burst[i]), 2.4) < 1.1
		if firing and float(_dg_cd[i]) <= 0.0:
			var w := Defs.MACHINE_GUN
			_dg_cd[i] = 60.0 / w.rpm
			var mp := gn.global_position + gn.global_basis.z * 1.2
			var sd := U.spread(gn.global_basis.z.normalized(), w.ai_spread * 1.4)
			if Ballistics.I != null: Ballistics.I.fire(mp, sd, w, self, randi() % 3 == 0)

func _door_pick(from: Vector3, side_dir: Vector3):
	if Game.I == null: return null
	var best = null
	var bd := 260.0
	for e in Game.I.enemies_of(team):
		if not is_instance_valid(e) or not (e is Unit) or not e.is_active(): continue
		var u := e as Unit
		var to := u.aim_point() - from
		var dd := to.length()
		if dd > bd or dd < 3.0: continue
		var dn := to / dd
		if dn.dot(side_dir) < 0.25: continue
		if not U.ray(from, u.aim_point(), U.L_WORLD, _excl).is_empty(): continue
		bd = dd
		best = u
	return best

func _damage_step(dt: float) -> void:
	if _engine_fire > 0.0:
		_engine_fire -= dt
		_hurt(9.0 * dt, null)
		_burn_t -= dt
		if _burn_t <= 0.0:
			_burn_t = 0.6
			if FX.I != null:
				var p := body.global_transform * Vector3(0, 3.0, -1.5)
				FX.I.fire_at(p, 1.0, 1.0)
				FX.I.smoke(p + Vector3.UP, 1.5, 4.0)
	# rotor strike: blades hitting walls, terrain, trees
	_strike_t -= dt
	if _strike_t <= 0.0 and rotor_rpm > 0.3 and not landed:
		_strike_t = 0.15
		var c := body.global_transform * MAST
		for k in 6:
			var d := U.dir_yaw(yaw_deg + k * 60.0 + randf() * 30.0)
			var r := U.ray(c, c + d * (ROTOR_R - 0.2), U.L_WORLD, _excl)
			if r.is_empty(): continue
			var col = r.collider
			if col is TreeProp or (col is Node and (col as Node).get_parent() is TreeProp):
				VehicleUtil.crush(col, int(r.shape), r.position, c, 3000.0, 0.0)
				_damage_module("main_rotor", 6.0)
				_hurt(6.0, null)
			else:
				VehicleUtil.crush(col, int(r.shape), r.position, c, 2000.0, 80.0)
				_damage_module("main_rotor", 30.0)
				_hurt(30.0, null)
				velocity += -d * 3.0
				if not possessed: _strike_abort = true
			if FX.I != null:
				FX.I.impact(r.position, r.normal, "metal")
				FX.I.sound(Defs.Snd.DEBRIS, r.position, 1.0, 1.4)
			if float(modules.main_rotor) <= 0.0:
				_destroy()
				return
			break
	# base: repair + rearm when landed at home
	if landed and _pf % 10 == 0 and U.flat(global_position - VehicleUtil.helipad(team)).length() < 60.0:
		hp = minf(max_hp, hp + 120.0 * dt)
		for m in modules: modules[m] = minf(100.0, float(modules[m]) + 60.0 * dt)
		if randf() < dt * 6.0:
			if rockets < Defs.HELI_ROCKETS.mag: rockets += 1
			elif rocket_spare < 1: rocket_spare += 1
		if randf() < dt * 20.0:
			if gun_mag < Defs.HELI_GUN.mag: gun_mag = mini(Defs.HELI_GUN.mag, gun_mag + 20)
			elif gun_spare < 2: gun_spare += 1

func _effects(dt: float) -> void:
	if _rotor_snd != null and is_instance_valid(_rotor_snd):
		_rotor_snd.pitch_scale = 0.45 + rotor_rpm * 0.55 + absf(_mv.y) * 0.08
		_rotor_snd.volume_db = linear_to_db(clampf(rotor_rpm, 0.02, 1.0)) + 2.0
	_beacon_t += dt
	beacon.visible = fmod(_beacon_t, 1.2) < 0.12
	if _pf % 2 == 1: return
	var low := rotor_rpm > 0.55 and agl < 18.0
	var gp := Vector3(global_position.x, ground_y + 0.25, global_position.z)
	var wl := VehicleUtil.water_level()
	var on_water := VehicleUtil.water_depth(gp.x, gp.z, ground_y) > 0.0
	if on_water: gp.y = wl + 0.1
	wash.global_position = gp
	spray.global_position = gp
	wash.emitting = low and not on_water
	spray.emitting = low and on_water
	var f := clampf(1.0 - agl / 18.0, 0.2, 1.0)
	wash.speed_scale = 0.6 + f
	spray.speed_scale = 0.6 + f

func _process(dt: float) -> void:
	if body == null: return
	if not get_tree().physics_interpolation: _anim_nodes(dt)

## Body tilt and rotor spin. Per physics tick when physics interpolation is on, else per frame.
func _anim_nodes(dt: float) -> void:
	var spd := U.flat(velocity).length()
	var bank := tilt_s - clampf(yaw_rate * spd * 0.012, -18.0, 18.0)
	if alive:
		body.rotation = Vector3(deg_to_rad(tilt_f), 0, deg_to_rad(bank))
	var rr := rotor_rpm if not _crashed else move_toward(rotor_rpm, 0.0, dt)
	_rotor_ang += rr * 28.0 * dt
	_tail_ang += rr * 95.0 * dt * (1.0 if float(modules.tail_rotor) > 0.0 else 0.0)
	rotor.rotation.y = fmod(_rotor_ang, TAU)
	tail_rotor.rotation.x = fmod(_tail_ang, TAU)
	var blur := clampf((rr - 0.3) / 0.6, 0.0, 1.0)
	_disc_mat.albedo_color.a = 0.22 * blur
	_tdisc_mat.albedo_color.a = 0.25 * blur * (1.0 if float(modules.tail_rotor) > 0.0 else 0.0)
	blades.visible = true

# =====================================================================================  DAMAGE
func take_hit(h: HitInfo) -> void:
	if body == null: return
	if not alive: return
	if h.source != null and is_instance_valid(h.source) and h.source is Unit and h.source != self: last_attacker = h.source
	_hit_t = 0.0
	var lp := body.global_transform.affine_inverse() * h.point
	var dmg := h.damage
	if h.vehicle_pen <= 0.0: dmg *= 0.14 if h.pen >= 35.0 else 0.10
	elif h.vehicle_pen < 20.0: dmg *= 0.35
	if h.explosive: dmg *= 1.3
	dmg /= armor_mult
	var heavy := h.vehicle_pen >= 20.0 or h.explosive
	if lp.z < -9.6 and lp.y > 2.4:
		_damage_module("tail_rotor", dmg * 1.3)
	elif lp.z < -3.3:
		_damage_module("tail_rotor", dmg * 0.35)
	elif lp.y > 2.4 and lp.z < 1.3:
		_damage_module("engine", dmg * 0.9)
		if heavy and randf() < 0.25: _engine_fire = randf_range(8.0, 15.0)
	elif lp.z > 2.5:
		if pilot_alive and randf() < (0.4 if heavy else 0.035):
			pilot_alive = false
			if FX.I != null: FX.I.blood(h.point, h.dir, 1.0)
			if Game.I != null and (possessed or selected): Game.I.msg("Pilot hit!")
	else:
		if passengers.size() > 0 and randf() < (0.6 if heavy else 0.3):
			var s = passengers[randi() % passengers.size()]
			_hurt_passenger(s, h, 0.7)
		if absf(lp.x) > 0.9 and randf() < 0.15:
			var gi := 0 if lp.x > 0.0 else 1
			gunners[gi] = false
	_hurt(dmg, h.source)

func apply_blast(pos: Vector3, rad: float, damage: float, src) -> void:
	if not alive or body == null: return
	var d := maxf(0.0, pos.distance_to(aim_point()) - 2.5)
	var f := clampf(1.0 - d / maxf(rad, 0.1), 0.0, 1.0)
	if f <= 0.0: return
	if src != null and is_instance_valid(src) and src is Unit and src != self: last_attacker = src
	_hit_t = 0.0
	var lp := body.global_transform.affine_inverse() * pos
	if lp.z < -3.3: _damage_module("tail_rotor", damage * f * 0.6)
	else: _damage_module("engine", damage * f * 0.4)
	if f > 0.45:
		for s in passengers.duplicate():
			if randf() < f * 0.7:
				var h := HitInfo.make(pos, (aim_point() - pos).normalized(), damage * f * 0.35, src)
				h.explosive = true
				_hurt_passenger(s, h, 1.0)
	_hurt(damage * f * 0.9 / armor_mult, src)

## Campaign / difficulty upgrades from Game: {armor: 0..3, reload: 0..3}
func apply_upgrades(d: Dictionary) -> void:
	var a := int(d.get("armor", 0))
	armor_mult = 1.0 + 0.1 * a
	max_hp = HP_MAX * (1.0 + 0.1 * a)
	hp = max_hp
	reload_mult = 1.0 - 0.07 * int(d.get("reload", 0))

func _hurt_passenger(s, h: HitInfo, k: float) -> void:
	if not is_instance_valid(s) or not (s is Unit): return
	var u := s as Unit
	var h2 := HitInfo.make(u.global_position + Vector3.UP * 1.0, h.dir, h.damage * k, h.source)
	h2.pen = h.pen
	h2.explosive = h.explosive
	h2.weapon = h.weapon
	h2.part = [HitInfo.Part.THORAX, HitInfo.Part.STOMACH, HitInfo.Part.LARM, HitInfo.Part.RARM, HitInfo.Part.LLEG, HitInfo.Part.RLEG, HitInfo.Part.HEAD][randi() % 7]
	u.take_hit(h2)
	if not u.alive and passengers.has(u):
		pass          # bodies ride along until unload or crash

func _damage_module(m: String, amount: float) -> void:
	var v: float = modules[m]
	modules[m] = maxf(0.0, v - amount)
	if v > 0.0 and float(modules[m]) <= 0.0:
		if Game.I != null and (possessed or selected):
			match m:
				"engine": Game.I.msg("Engine failure! Autorotate!")
				"tail_rotor": Game.I.msg("Tail rotor lost!")
				_: Game.I.msg("Rotor damaged!")
		if FX.I != null: FX.I.sound(Defs.Snd.DEBRIS, global_position, 1.0, 0.7)

func _hurt(amount: float, src) -> void:
	if not alive: return
	if src != null and is_instance_valid(src) and src is Unit and src != self: last_attacker = src
	hp -= amount
	if hp <= 0.0:
		_destroy()
		if landed or agl < 1.5: _crash(3.0)

## Shot down: becomes a spinning physics wreck that explodes on impact.
func _destroy() -> void:
	if not alive: return
	hp = 0.0
	_gun_held = false
	if wash != null: wash.emitting = false
	if spray != null: spray.emitting = false
	if FX.I != null:
		FX.I.explosion(aim_point(), 3.0)
		FX.I.sound(Defs.Snd.EXPLOSION, aim_point(), 1.2, 0.9)
		_fire_snd = FX.I.loop("fire", self)
	die()
	var wr := VehicleWreck.new()
	VehicleUtil.spawn_parent(self).add_child(wr)
	wr.global_transform = global_transform
	var bx := body.transform
	remove_child(body)
	wr.add_child(body)
	body.transform = bx
	wr.reset_physics_interpolation()
	wr.setup(Vector3(2.4, 2.0, 7.7), Vector3(0, 1.62, 0.5), 2500.0, 70.0, [self], 2.4)
	VehicleUtil.add_box_shape(wr, Vector3(0.75, 0.8, 7.4), Vector3(0, 2.15, -7.0))
	wr.linear_velocity = velocity
	var spin := deg_to_rad(yaw_rate) + randf_range(-2.0, 2.0)
	if float(modules.tail_rotor) <= 0.0: spin = deg_to_rad(_spin)
	wr.angular_velocity = Vector3(randf_range(-0.6, 0.6), spin, randf_range(-0.8, 0.8))
	wr.impacted.connect(_on_wreck_impact)
	_wreck = wr
	for s in _shapes: (s as CollisionShape3D).disabled = true
	collision_layer = 0
	collision_mask = 0
	_burn_t = 0.0
	_smoke_t = 160.0
	if landed or agl < 1.0: _crash(3.0)

func _on_wreck_impact(s: float) -> void:
	if _crashed:
		return
	if s > 4.0: _crash(s)

func _crash(speed_v: float) -> void:
	if _crashed: return
	_crashed = true
	var p := aim_point() if body != null else global_position
	if _wreck != null and is_instance_valid(_wreck): p = _wreck.global_position + Vector3.UP * 1.2
	if FX.I != null:
		FX.I.explosion(p, 8.0)
		FX.I.sound(Defs.Snd.BIG_EXPLOSION, p, 1.5, 0.85)
		FX.I.fire_at(p, 40.0, 3.5)
		FX.I.smoke(p + Vector3.UP * 3.0, 7.0, 40.0)
		FX.I.add_shake(0.35)
	Explode.blast(p, 9.0, 260.0, last_attacker if is_instance_valid(last_attacker) else null, true)
	# snap the blades off
	_throw_blades()
	if body != null: VehicleUtil.char_model(body)
	# passengers: killed in a hard crash, thrown out hurt otherwise
	var lethal := speed_v > 15.0
	var i := 0
	for s in passengers.duplicate():
		if not is_instance_valid(s): continue
		var a := TAU * i / maxf(passengers.size(), 1.0) + randf()
		i += 1
		var ep := p + Vector3(cos(a), 0, sin(a)) * randf_range(3.0, 5.0)
		ep.y = VehicleUtil.surface_below(ep + Vector3.UP * 4.0, 20.0, []).y + 0.1
		_exit(s, ep)
		var u := s as Unit
		if not u.alive: continue
		if lethal or randf() < clampf(speed_v / 20.0, 0.1, 0.8):
			var h := HitInfo.make(u.global_position + Vector3.UP, Vector3.UP, 600.0, last_attacker if is_instance_valid(last_attacker) else null)
			h.explosive = true
			h.part = HitInfo.Part.THORAX
			h.pen = 60.0
			u.take_hit(h)
		else:
			for k in 2:
				var h2 := HitInfo.make(u.global_position + Vector3.UP * 0.4, Vector3.DOWN, randf_range(25.0, 60.0), null)
				h2.part = [HitInfo.Part.LLEG, HitInfo.Part.RLEG, HitInfo.Part.LARM, HitInfo.Part.STOMACH][randi() % 4]
				u.take_hit(h2)
	passengers.clear()

func _throw_blades() -> void:
	if blades == null or not blades.visible: return
	blades.visible = false
	if rotor_disc != null: rotor_disc.visible = false
	var c := rotor.global_position
	for k in 2:
		var wr := VehicleWreck.new()
		VehicleUtil.spawn_parent(self).add_child(wr)
		var d := U.dir_yaw(randf() * 360.0)
		wr.global_position = c + d * 3.0
		wr.rotation.y = U.yaw_of(d) * PI / 180.0
		wr.reset_physics_interpolation()
		var mb := VehicleUtil.Builder.new()
		mb.box(Vector3(0.5, 0.06, 6.0), Vector3.ZERO, Color(0.1, 0.1, 0.1))
		mb.commit(wr, VehicleUtil.charred_mat())
		wr.setup(Vector3(0.5, 0.1, 6.0), Vector3.ZERO, 60.0, 0.0, [], 0.5)
		wr.linear_velocity = d * randf_range(12.0, 22.0) + Vector3.UP * randf_range(4.0, 9.0)
		wr.angular_velocity = Vector3(randf_range(-3, 3), randf_range(-12, 12), randf_range(-3, 3))

func die() -> void:
	if not alive: return
	pilot_alive = false
	super.die()

func _dead_process(dt: float) -> void:
	if get_tree().physics_interpolation: _anim_nodes(dt)
	if _wreck != null and is_instance_valid(_wreck):
		global_transform = _wreck.global_transform
		_place_passengers()
		# a wreck that settles without a hard hit still blows up
		if not _crashed and _wreck.linear_velocity.length() < 0.5 and _wreck.get_contact_count() > 0:
			_crash(2.0)
	if _smoke_t > 0.0:
		_smoke_t -= dt
		_burn_t -= dt
		if _burn_t <= 0.0 and _crashed:
			_burn_t = 4.0
			if FX.I != null:
				FX.I.smoke(global_position + Vector3.UP * 3.0, 4.5, 9.0)
				if _smoke_t > 50.0: FX.I.fire_at(global_position + Vector3.UP * 1.2, 4.5, 2.2)
		if _smoke_t <= 0.0 and _fire_snd != null and is_instance_valid(_fire_snd): _fire_snd.queue_free()
	if _rotor_snd != null and is_instance_valid(_rotor_snd):
		rotor_rpm = move_toward(rotor_rpm, 0.0, dt * 0.35)
		_rotor_snd.pitch_scale = 0.3 + rotor_rpm * 0.6
		_rotor_snd.volume_db = linear_to_db(clampf(rotor_rpm, 0.001, 1.0))
		if rotor_rpm <= 0.0: _rotor_snd.queue_free()

# =====================================================================================  AI
func _ai(dt: float) -> void:
	_ai_t -= dt
	_phase_t += dt
	if _ai_t <= 0.0:
		_ai_t = 0.4
		_ai_think()
	_mv = Vector3.ZERO
	_yaw_in = 0.0
	_gun_held = false
	# emergencies first
	if float(modules.engine) <= 0.0 and not landed:
		_autorotate()
		return
	if float(modules.tail_rotor) <= 0.0 and not landed:
		_autopilot(global_position + U.flat(velocity) * 0.5, ground_y - 5.0, 8.0)
		_mv.y = -0.6 if agl > 6.0 else -0.25
		return
	match mode:
		Mode.IDLE:
			if not landed: _set_mode(Mode.HOVER)
		Mode.HOVER:
			_autopilot(_hover, maxf(_hover.y, _clear_y + 18.0), 20.0)
			_ai_engage(false)
		Mode.MOVE:
			_autopilot(_dest, _clear_y + CRUISE_AGL, MAX_SPEED)
			_ai_engage(false)
			if U.flat(_dest - global_position).length() < 12.0:
				_hover = Vector3(_dest.x, global_position.y, _dest.z)
				has_goal = false
				_set_mode(Mode.HOVER)
		Mode.LAND, Mode.INSERT, Mode.RTB:
			_ai_land_seq(dt)
		Mode.PICKUP:
			_ai_pickup(dt)
		Mode.ATTACK:
			_ai_attack(dt)

func _autorotate() -> void:
	_mv.z = 0.35 if agl > 25.0 else -0.6
	_mv.y = 0.0 if agl > 11.0 else 1.0
	_yaw_in = 0.0
	var vh := U.flat(velocity)
	if vh.length() > 2.0:
		var d := U.angle_diff(yaw_deg, U.yaw_of(vh))
		_yaw_in = clampf(d, -40.0, 40.0)

## Velocity-target autopilot: produces cyclic/collective/yaw inputs.
func _autopilot(dest: Vector3, want_y: float, max_spd: float, face_yaw: float = NAN) -> void:
	var p := global_position
	var to := U.flat(dest - p)
	var dist := to.length()
	var vh := U.flat(velocity)
	var want_v := Vector3.ZERO
	if dist > 0.3:
		var spd := minf(max_spd, sqrt(2.0 * 3.2 * dist))
		want_v = to / dist * spd
	var err := want_v - vh
	var fwd := U.dir_yaw(yaw_deg)
	var right := Vector3(-fwd.z, 0, fwd.x)
	var amax := 9.81 * tan(deg_to_rad(MAX_TILT))
	_mv.z = clampf(err.dot(fwd) * 1.1 / amax, -1.0, 1.0)
	_mv.x = clampf(err.dot(right) * 1.1 / amax, -1.0, 1.0)
	_mv.y = clampf((want_y - p.y) * 0.22 - velocity.y * 0.12, -1.0, 1.0)
	# don't tilt hard while still climbing out of a hole / roof
	if agl < 4.0 and want_y > p.y + 3.0:
		_mv.x *= 0.2
		_mv.z *= 0.2
	var wy := face_yaw
	if is_nan(wy): wy = U.yaw_of(to) if dist > 25.0 else yaw_deg
	_yaw_in = clampf(U.angle_diff(yaw_deg, wy) * 1.6, -70.0, 70.0)

func _top_y(x: float, z: float) -> float:
	var r := U.ray(Vector3(x, 500.0, z), Vector3(x, -100.0, z), U.L_WORLD, _excl)
	if r.is_empty(): return VehicleUtil.terrain_y(x, z)
	return r.position.y

func _ai_think() -> void:
	var p := global_position
	var vh := U.flat(velocity)
	var cy := _top_y(p.x, p.z)
	cy = maxf(cy, _top_y(p.x + vh.x * 2.0, p.z + vh.z * 2.0))
	cy = maxf(cy, _top_y(p.x + vh.x * 4.5, p.z + vh.z * 4.5))
	var to := U.flat(_dest - p)
	if to.length() > 1.0:
		var ah := p + to.normalized() * minf(70.0, to.length())
		cy = maxf(cy, _top_y(ah.x, ah.z))
	cy = maxf(cy, VehicleUtil.water_level())
	_clear_y = cy
	# validate target
	if target != null and (not is_instance_valid(target) or not (target as Unit).alive or not (target as Unit).is_active()):
		target = null
		_forced = false
		if mode == Mode.ATTACK: _set_mode(_prev_mode)
	# damaged or dry: go home
	var dry := gun_mag + gun_spare == 0 and rockets + rocket_spare == 0
	if (hp < max_hp * 0.35 or dry) and mode != Mode.RTB and mode != Mode.INSERT and mode != Mode.PICKUP:
		var bp := VehicleUtil.helipad(team)
		if global_position.distance_to(bp) > 70.0:
			_dest = bp
			_set_mode(Mode.RTB)
			return
	# gunship: look for prey when free
	if (mode == Mode.HOVER or mode == Mode.IDLE) and passengers.is_empty() and not landed:
		var e = _find_enemy(210.0)
		if e != null:
			target = e
			_forced = false
			_set_mode(Mode.ATTACK)

func _find_enemy(rng: float):
	if Game.I == null: return null
	var best = null
	var bs := 1.0e9
	var o := chin_muzzle.global_position
	var checks := 0
	for e in Game.I.enemies_of(team):
		if checks > 12: break
		if not is_instance_valid(e) or not (e is Unit) or not e.is_active(): continue
		var u := e as Unit
		var dd := o.distance_to(u.aim_point())
		if dd > rng: continue
		checks += 1
		if not U.ray(o, u.aim_point(), U.L_WORLD, _excl).is_empty(): continue
		u.spotted = true
		u.spotted_t = maxf(u.spotted_t, 4.0)
		var sc := dd
		if u.kind == Kind.TANK: sc -= 150.0
		elif u.kind == Kind.HELI: sc -= 250.0
		elif u.kind == Kind.STRUCTURE: sc += 200.0
		if sc < bs:
			bs = sc
			best = u
	return best

## Fire the chin gun at nearby enemies of opportunity (used while moving / hovering).
func _ai_engage(allow_rockets: bool) -> void:
	if target == null or not is_instance_valid(target) or not (target as Unit).alive: return
	var tu := target as Unit
	var o := chin_muzzle.global_position
	var tp := tu.aim_point()
	var dist := o.distance_to(tp)
	var w := Defs.HELI_GUN
	var t := dist / w.velocity
	var tv := (tu as CharacterBody3D).velocity if tu is CharacterBody3D else Vector3.ZERO
	tp += tv * t + Vector3.UP * 0.5 * w.gravity * t * t
	_gun_dir = (tp - o).normalized()
	var los := U.ray(o, tu.aim_point(), U.L_WORLD, _excl).is_empty()
	if not los: return
	var err := rad_to_deg(gun_dir().angle_to(_gun_dir))
	_burst_t += 0.0167
	if dist < 110.0 and err < 2.5 and fmod(_burst_t, 2.0) < 1.0:
		_gun_held = true
	if allow_rockets and rockets > 0 and dist > 45.0 and dist < 135.0:
		var nose := body.global_basis.z.normalized()
		var ra := rad_to_deg(nose.angle_to((tu.aim_point() - o).normalized()))
		var worth := tu.kind != Kind.SOLDIER or _crowd(tu.global_position) >= 3
		if ra < 7.0 and worth:
			if _rocket_salvo <= 0 and randf() < 0.1: _rocket_salvo = 4
			if _rocket_salvo > 0 and fire_rockets((tu.aim_point() - pods[_pod].global_position).normalized()):
				_rocket_salvo -= 1

func _crowd(p: Vector3) -> int:
	if Game.I == null: return 0
	var n := 0
	for e in Game.I.enemies_of(team):
		if is_instance_valid(e) and e is Unit and (e as Unit).is_active() and (e as Unit).global_position.distance_to(p) < 9.0: n += 1
	return n

func _ai_attack(_dt: float) -> void:
	if target == null or not is_instance_valid(target):
		_set_mode(_prev_mode)
		return
	var tu := target as Unit
	var tp := tu.global_position
	var away := U.flat(global_position - tp)
	if away.length() < 1.0: away = Vector3(1, 0, 0)
	var stand := 130.0 if tu.kind != Kind.SOLDIER else 105.0
	_orbit += 0.0167 * 5.0
	var dirv := away.normalized().rotated(Vector3.UP, deg_to_rad(8.0))
	var hold := tp + dirv * stand
	var hy := maxf(_top_y(hold.x, hold.z), _clear_y) + 42.0
	var face := U.yaw_of(U.flat(tp - global_position))
	_autopilot(hold, hy, 30.0, face)
	_ai_engage(true)
	# break off when the target got far away and we were not ordered
	if not _forced and global_position.distance_to(tp) > 320.0:
		target = null
		_set_mode(_prev_mode)

## Approach, find a clear flat spot (ground or roof), descend, touch down, then mode-specific action.
func _ai_land_seq(_dt: float) -> void:
	match _phase:
		0:
			_spot = _find_spot(_dest)
			_spot_ok = true
			_phase = 1
			_phase_t = 0.0
		1:
			var d := U.flat(_spot - global_position).length()
			var cruise := _clear_y + CRUISE_AGL
			var app := maxf(_spot.y + 15.0, _clear_y + 8.0)
			var want := cruise if d > 160.0 else lerpf(app, cruise, clampf((d - 40.0) / 120.0, 0.0, 1.0))
			_autopilot(_spot, want, MAX_SPEED if d > 120.0 else 22.0)
			if mode == Mode.RTB: _ai_engage(false)
			if d < 4.0 and U.flat(velocity).length() < 3.0:
				_phase = 2
				_phase_t = 0.0
		2:
			_autopilot(_spot, _spot.y, 4.0)
			_mv.y = -0.85 if agl > 9.0 else -0.3
			if landed:
				_phase = 3
				_phase_t = 0.0
			elif _phase_t > 25.0 or _strike_abort:
				_abort_landing()
		3:
			if mode == Mode.INSERT:
				if _phase_t > 0.8 and passengers.size() > 0: unload()
				if _phase_t > 3.0:
					var back := U.flat(VehicleUtil.helipad(team) - global_position)
					if back.length() < 1.0: back = Vector3(0, 0, -1)
					_hover = global_position + back.normalized() * 60.0
					_hover.y = global_position.y + 35.0
					_phase = 4
					_phase_t = 0.0
			elif mode == Mode.RTB:
				if hp >= max_hp * 0.98 and rockets >= Defs.HELI_ROCKETS.mag:
					if passengers.size() > 0: unload()
					_set_mode(Mode.IDLE)
			else:
				if _phase_t > 1.0: _set_mode(Mode.IDLE)
		4:
			_mv.y = 1.0
			if agl > 12.0:
				_set_mode(Mode.HOVER)

func _ai_pickup(_dt: float) -> void:
	_pickup = _pickup.filter(func(s): return is_instance_valid(s) and s.alive and not passengers.has(s) and s.vehicle == null)
	match _phase:
		0:
			if _pickup.is_empty():
				_finish_pickup()
				return
			_spot = _find_spot(_dest)
			_phase = 1
		1, 2:
			var d := U.flat(_spot - global_position).length()
			if _phase == 1:
				var want := lerpf(_spot.y + 20.0, _clear_y + CRUISE_AGL, clampf((d - 40.0) / 120.0, 0.0, 1.0))
				_autopilot(_spot, want, MAX_SPEED if d > 120.0 else 20.0)
				if d < 4.0 and U.flat(velocity).length() < 3.0: _phase = 2
			else:
				_autopilot(_spot, _spot.y, 4.0)
				_mv.y = -0.85 if agl > 9.0 else -0.3
				if landed:
					_phase = 3
					_phase_t = 0.0
				elif _strike_abort:
					_abort_landing()
		3:
			# call them over and load whoever reaches the doors
			if int(_phase_t * 2.5) % 5 == 0:
				var fwd := U.dir_yaw(yaw_deg)
				var left := Vector3(fwd.z, 0, -fwd.x)
				var k := 0
				for s in _pickup:
					var side := 1.0 if k % 2 == 0 else -1.0
					k += 1
					var door := global_position + left * side * 3.0
					if (s as Unit).global_position.distance_to(door) > 2.0 and (s as Unit).has_method("order_move"):
						(s as Unit).order_move(door)
			for s in _pickup.duplicate():
				if (s as Unit).global_position.distance_to(global_position) < 7.5:
					board(s)
			_pickup = _pickup.filter(func(s): return not passengers.has(s))
			if _pickup.is_empty() or _phase_t > 45.0 or passengers.size() >= SEATS:
				_finish_pickup()

## Rotor hit something while descending: remember the spot as bad, climb and pick another one.
func _abort_landing() -> void:
	_strike_abort = false
	_bad_spots.append(_spot)
	_dest = _spot
	_phase = 0
	_phase_t = 0.0
	_mv.y = 1.0

func _finish_pickup() -> void:
	var dst = _pickup_dest
	_pickup.clear()
	_pickup_dest = null
	if dst != null and dst is Vector3 and passengers.size() > 0:
		order_insert(dst)
	else:
		_hover = global_position + Vector3.UP * 30.0
		_set_mode(Mode.HOVER if not landed else Mode.IDLE)
		if landed: _mv.y = 1.0

## Search around p for a spot with flat surface and rotor clearance. Works on roofs (highest surface wins).
func _find_spot(p: Vector3) -> Vector3:
	var best := Vector3(p.x, _top_y(p.x, p.z), p.z)
	var best_s := 1.0e9
	for ring_i in 7:
		var rr := ring_i * 6.0
		var n := 1 if ring_i == 0 else 10
		for k in n:
			var a := TAU * k / n + ring_i * 0.4
			var q := p + Vector3(cos(a), 0, sin(a)) * rr
			var y := _top_y(q.x, q.z)
			var flat := 0.0
			for o in [Vector3(1.6, 0, 2.4), Vector3(-1.6, 0, 2.4), Vector3(1.6, 0, -1.6), Vector3(-1.6, 0, -1.6)]:
				flat = maxf(flat, absf(_top_y(q.x + o.x, q.z + o.z) - y))
			if flat > 0.9: continue
			if VehicleUtil.water_depth(q.x, q.z, y) > 0.3: continue
			var c := Vector3(q.x, y + 3.6, q.z)
			var blocked := 0
			for j in 8:
				var d := U.dir_yaw(j * 45.0)
				if not U.ray(c, c + d * (ROTOR_R + 0.6), U.L_WORLD, _excl).is_empty(): blocked += 1
			var score := rr + flat * 10.0 + blocked * 90.0
			for bs in _bad_spots:
				if (bs as Vector3).distance_to(Vector3(q.x, y, q.z)) < 6.0: score += 400.0
			# prefer staying on the same level the order pointed at (roof vs street)
			score += absf(y - p.y) * 2.0 if p.y > -1.0e8 else 0.0
			if score < best_s:
				best_s = score
				best = Vector3(q.x, y, q.z)
		if best_s < 8.0: break
	return best
