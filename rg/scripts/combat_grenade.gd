class_name CombatGrenade
extends RigidBody3D
## OWNER: combat agent. Thrown frag / smoke grenade (pooled by Ballistics).

var thrower = null
var team := -1               # kept apart: the thrower can be gone when it bursts
var smoke := false
var fuse := 0.0
var live := false
var _bounce_cd := 0.0
var _after := 0.0            # smoke: time the spent canister stays on the ground
var _body: MeshInstance3D
var _band: MeshInstance3D
var _lever: MeshInstance3D
var _popped := false

func _init() -> void:
	collision_layer = U.L_DEBRIS
	collision_mask = U.L_WORLD | U.L_VEHICLE | U.L_DEBRIS
	mass = 0.45
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 2
	linear_damp = 0.05
	angular_damp = 0.6
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.32
	pm.friction = 0.8
	physics_material_override = pm
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.035
	sh.height = 0.11
	cs.shape = sh
	add_child(cs)
	_body = MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = 0.033; m.bottom_radius = 0.035; m.height = 0.105; m.radial_segments = 10
	_body.mesh = m
	add_child(_body)
	_band = MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.036; bm.bottom_radius = 0.036; bm.height = 0.018; bm.radial_segments = 10
	_band.mesh = bm
	_band.position = Vector3(0, 0.025, 0)
	add_child(_band)
	_lever = MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.012, 0.08, 0.008)
	_lever.mesh = lm
	_lever.position = Vector3(0.036, 0.02, 0)
	_lever.material_override = U.mat(Color(0.45, 0.45, 0.42), 0.5, 0.6)
	add_child(_lever)
	body_entered.connect(_on_body)
	visible = false
	freeze = true
	process_mode = Node.PROCESS_MODE_DISABLED

func launch(pos: Vector3, vel: Vector3, thr, is_smoke: bool) -> void:
	thrower = thr
	team = thr.team if thr != null and is_instance_valid(thr) else -1
	smoke = is_smoke
	process_mode = Node.PROCESS_MODE_INHERIT
	_body.material_override = U.mat(Color(0.55, 0.57, 0.55), 0.6, 0.3) if smoke else U.mat(Color(0.24, 0.27, 0.18), 0.7, 0.2)
	_band.material_override = U.mat(Color(0.85, 0.85, 0.8), 0.6) if smoke else U.mat(Color(0.7, 0.6, 0.15), 0.6)
	_lever.visible = true
	freeze = false
	sleeping = false
	global_transform = Transform3D(Basis.from_euler(Vector3(randf() * TAU, randf() * TAU, 0.0)), pos)
	linear_velocity = vel
	angular_velocity = Vector3(randf_range(-12, 12), randf_range(-6, 6), randf_range(-12, 12))
	visible = true
	fuse = 1.8 if smoke else 3.6
	live = true
	_popped = false
	_after = 0.0
	_bounce_cd = 0.15

func _on_body(_b: Node) -> void:
	if _bounce_cd > 0.0 or not live: return
	var v := linear_velocity.length()
	if v > 1.2 and FX.I != null:
		_bounce_cd = 0.12
		FX.I.sound_key("grenade", global_position, clampf(v / 8.0, 0.2, 1.0), randf_range(0.9, 1.15))
		_lever.visible = false

func _physics_process(dt: float) -> void:
	_bounce_cd -= dt
	if live:
		fuse -= dt
		# fell in water: smoke fizzles, frag still bursts (underwater thump)
		if global_position.y < -80.0:
			_finish()
			return
		if fuse <= 0.0:
			live = false
			if smoke:
				_popped = true
				_after = 25.0
				if FX.I != null:
					FX.I.smoke(global_position, 7.0, 20.0)
					FX.I.sound_key("imp_water", global_position, 0.6, 0.5)
			else:
				var p := global_position
				_finish()
				if Ballistics.I != null: Ballistics.I.frag_burst(p, thrower if thrower != null and is_instance_valid(thrower) else null, team)
				return
	elif _popped:
		_after -= dt
		if _after <= 0.0: _finish()

func _finish() -> void:
	live = false
	_popped = false
	visible = false
	freeze = true
	linear_velocity = Vector3.ZERO
	global_position = Vector3(0, -500, 0)
	set_deferred("process_mode", Node.PROCESS_MODE_DISABLED)
	if Ballistics.I != null: Ballistics.I._grenade_done(self)
