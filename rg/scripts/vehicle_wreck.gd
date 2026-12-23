class_name VehicleWreck
extends RigidBody3D
## OWNER: vehicle agent. A burning physics wreck: a thrown tank turret or a crashing helicopter.
## Emits `impacted(speed)` on hard contacts (used by Heli to explode on ground impact).

signal impacted(speed: float)

var burn := 0.0
var fire_size := 1.5
var _t := 0.0
var _life := 0.0
var _last_v := Vector3.ZERO
var _cd := 0.0
var _excepted: Array = []

## size/offset: box collider; burn_time seconds of fire; exclude: nodes or RIDs to ignore for the first second.
func setup(size: Vector3, offset: Vector3, mass_kg: float, burn_time: float, exclude: Array = [], fsize := 1.5) -> void:
	collision_layer = U.L_DEBRIS
	collision_mask = U.L_WORLD | U.L_DEBRIS | U.L_VEHICLE
	mass = mass_kg
	VehicleUtil.add_box_shape(self, size, offset)
	contact_monitor = true
	max_contacts_reported = 4
	continuous_cd = true
	burn = burn_time
	fire_size = fsize
	if not body_entered.is_connected(_on_body): body_entered.connect(_on_body)
	for e in exclude:
		if e is PhysicsBody3D:
			add_collision_exception_with(e)
			_excepted.append(e)
		elif e is RID:
			PhysicsServer3D.body_add_collision_exception(get_rid(), e)

func _physics_process(dt: float) -> void:
	_life += dt
	_cd -= dt
	if _life > 1.0 and _excepted.size() > 0:
		for e in _excepted:
			if is_instance_valid(e): remove_collision_exception_with(e)
		_excepted.clear()
	_last_v = linear_velocity
	if burn > 0.0:
		burn -= dt
		_t -= dt
		if _t <= 0.0:
			_t = 0.9
			if FX.I != null:
				FX.I.fire_at(global_position + Vector3.UP * 0.4, 1.3, fire_size)
				if randf() < 0.3: FX.I.smoke(global_position + Vector3.UP * 2.0, 3.0, 7.0)
	if _life > 25.0 and sleeping and not freeze:
		freeze = true

func _on_body(_b: Node) -> void:
	var s := _last_v.length()
	if s > 3.0 and _cd <= 0.0:
		_cd = 0.25
		if FX.I != null:
			FX.I.impact(global_position, Vector3.UP, "metal")
			FX.I.sound(Defs.Snd.DEBRIS, global_position, clampf(s / 12.0, 0.3, 1.2), randf_range(0.6, 0.9))
		impacted.emit(s)
