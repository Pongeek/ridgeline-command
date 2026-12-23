class_name LightVehicle
extends Tank
## Jeep (fast, open, heavy machine gun, 3 passengers) and APC (30 mm autocannon, carries a whole squad).
## Shares the tank's driving, damage zones, crew, orders and AI; has wheels, one automatic gun and seats.
## Unloads by itself where a move order ends, or when infantry shows up close by.

enum V { JEEP, APC }
var v := V.JEEP
var SEATS := 3
var pop := 2
var auto_w: Defs.Weapon
var passengers: Array = []
var _deliver := false
var _wr := 0.42                  # wheel radius
var _axles: Array = []
var _wx := 0.85
var _seat: Array = []

static func make(variant: int) -> LightVehicle:
	var t := LightVehicle.new()
	t.v = variant
	var j: bool = variant == V.JEEP
	t.SEATS = 3 if j else 6
	t.pop = 2 if j else 4
	t.HP_MAX = Config.num("units", "health", "jeep", 300.0) if j else Config.num("units", "health", "apc", 650.0)
	t.hp = t.HP_MAX; t.max_hp = t.HP_MAX
	t.MAX_FWD = Config.num("units", "speed", "jeep", 23.0) if j else Config.num("units", "speed", "apc", 17.0)
	t.MAX_REV = 8.0 if j else 6.0
	t.ACCEL = 6.5 if j else 3.8
	t.BRAKE = 13.0 if j else 9.0
	t.TURN_RATE = 78.0 if j else 50.0
	t.WHEELED = true
	t.TRAVERSE = 130.0 if j else 62.0
	t.ELEVATE = 70.0 if j else 32.0
	t.PITCH_MIN = -12.0
	t.PITCH_MAX = 45.0 if j else 38.0
	t.auto_w = Defs.HMG if j else Defs.AUTOCANNON
	t.coax_mag = t.auto_w.mag
	t.coax_spare = t.auto_w.spare
	t.loaded = 0
	t.buttoned = true
	return t

func setup(t: int) -> void:
	super.setup(t)
	title = "Jeep" if v == V.JEEP else "APC"

func radius() -> float: return 2.3 if v == V.JEEP else 3.3
func aim_point() -> Vector3: return (tilt.global_transform if tilt != null else global_transform) * Vector3(0, 1.0 if v == V.JEEP else 1.35, 0)
func fire_main() -> bool: return false
func select_ammo(_i: int) -> void: pass
func _set_buttoned(_b: bool) -> void: buttoned = true
func _update_track(_side: int) -> void: pass

# ------------------------------------------------------------------ seats
func seats_free() -> int: return SEATS - passengers.size()
func is_landed() -> bool: return alive and absf(speed) < 1.0
func seat_transform(i: int) -> Transform3D:
	var s: Array = _seat[clampi(i, 0, _seat.size() - 1)]
	return (tilt.global_transform if tilt != null else global_transform) * Transform3D(Basis(Vector3.UP, deg_to_rad(s[1])), s[0])

func board(s) -> bool:
	if not alive or s == null or not is_instance_valid(s) or not s.alive or s.team != team or s.vehicle != null: return false
	if passengers.has(s): return true
	if passengers.size() >= SEATS or absf(speed) > 2.0 or s.body.downed: return false
	passengers.append(s)
	s.enter_vehicle(self)
	_place()
	if FX.I != null: FX.I.sound(Defs.Snd.CLICK, global_position, 0.7, 0.6)
	return true

func unload() -> void:
	_deliver = false
	var list := passengers.duplicate()
	passengers.clear()
	var f := U.dir_yaw(yaw_deg)
	var r := Vector3(f.z, 0, -f.x)
	for i in list.size():
		var s = list[i]
		if not is_instance_valid(s): continue
		var side := 1.0 if i % 2 == 0 else -1.0
		var p: Vector3 = global_position - f * (3.4 + (i / 2) * 1.2) + r * side * 0.9 if v == V.APC else global_position + r * side * 1.9 - f * (i * 0.6)
		var sb := VehicleUtil.surface_below(Vector3(p.x, global_position.y + 2.5, p.z), 7.0, _excl)
		if sb.hit: p.y = float(sb.y) + 0.05
		s.exit_vehicle(p)
		if s.alive: s.order_move(Game.ground_at(p.x + r.x * side * (4.0 + i), p.z + r.z * side * (4.0 + i)))

func _place() -> void:
	passengers = passengers.filter(func(s): return is_instance_valid(s) and s.vehicle == self)
	for i in passengers.size():
		passengers[i].global_transform = seat_transform(i)
		passengers[i].visible = v == V.JEEP

func order_move(p: Vector3) -> void:
	super.order_move(p)
	_deliver = not passengers.is_empty()

func _physics_process(dt: float) -> void:
	super._physics_process(dt)
	if not passengers.is_empty() and alive: _place()
	if _gunner != null: _gunner.visible = alive and crew.gunner and not (possessed and Player.I != null and Player.I.view_mode == "sight")

# ------------------------------------------------------------------ gun
func _weapons(dt: float) -> void:
	_coax_cd -= dt
	if _coax_reload > 0.0:
		_coax_reload -= dt
		if _coax_reload <= 0.0 and coax_spare > 0:
			coax_spare -= 1
			coax_mag = auto_w.mag
			if FX.I != null: FX.I.sound(Defs.Snd.RELOAD, global_position, 0.7, 0.8)
		return
	if not _coax_held or _coax_cd > 0.0 or not (crew.gunner or crew.commander) or float(modules.gun) <= 0.0: return
	if coax_mag <= 0:
		if coax_spare > 0: _coax_reload = auto_w.reload * reload_mult
		return
	_coax_cd = 60.0 / auto_w.rpm
	coax_mag -= 1
	_coax_shots += 1
	_recoil = minf(_recoil + 0.35, 1.0)
	var dir := U.spread(gun_dir(), (auto_w.spread_ads if possessed else auto_w.ai_spread) + absf(speed) * 0.02)
	if Ballistics.I != null: Ballistics.I.fire(muzzle_pos(), dir, auto_w, self, _coax_shots % maxi(auto_w.tracer_every, 1) == 0)
	if possessed and FX.I != null: FX.I.shake = maxf(FX.I.shake, 0.12 if v == V.JEEP else 0.22)

func _anim_nodes(dt: float) -> void:
	_recoil = move_toward(_recoil, 0.0, dt * 6.0)
	barrel.position.z = -(0.05 if v == V.JEEP else 0.16) * _recoil

func _ai_think() -> void:
	super._ai_think()
	if passengers.is_empty(): return
	var close: bool = target != null and _ai_los and target.kind == Kind.SOLDIER and global_position.distance_to(target.global_position) < 38.0
	if (_deliver and not has_goal) or close:
		has_goal = false
		speed *= 0.3
		if absf(speed) < 3.0: unload()

func _ai_weapons(dt: float) -> void:
	_coax_held = false
	if target == null or not _valid_target(target):
		aim_dir = aim_dir.lerp(U.dir_yaw(yaw_deg), clampf(dt * 1.5, 0.0, 1.0)).normalized()
		return
	var o := _gun_origin()
	var tp: Vector3 = target.aim_point()
	var dist := o.distance_to(tp)
	var tt := dist / auto_w.velocity
	if target is CharacterBody3D: tp += target.velocity * tt
	tp += Vector3.UP * 0.5 * auto_w.gravity * tt * tt
	aim_dir = (tp - o).normalized()
	_ai_burst += dt
	_coax_held = _ai_los and dist < (125.0 if v == V.JEEP else 155.0) and rad_to_deg(gun_dir().angle_to(aim_dir)) < 2.5 and fmod(_ai_burst, 2.4) < 1.3 and _clear_line(tp)

# ------------------------------------------------------------------ damage
func _plate(z: String, lp: Vector3) -> Array:
	var p: Array = super._plate(z, lp)
	var t := 6.0
	if v == V.APC: t = 38.0 if z == "front" or z == "t_front" else 18.0
	return [t, p[1]]

func take_hit(h: HitInfo) -> void:
	if tilt == null or not alive: return
	if h.vehicle_pen <= 0.0:
		if h.source != null and is_instance_valid(h.source) and h.source is Unit and h.source != self: last_attacker = h.source
		_hit_t = 0.0
		hp -= h.damage * (0.4 if v == V.JEEP else 0.02) / armor_mult
		if v == V.JEEP and randf() < 0.07: _kill_crew("gunner" if randf() < 0.6 else "driver")
		if crew_alive() == 0 or hp <= 0.0: _destroy(randf() < 0.25)
		return
	super.take_hit(h)

func apply_blast(pos: Vector3, rad: float, damage: float, src) -> void:
	super.apply_blast(pos, rad, damage, src)
	if not alive: return
	var f := clampf(1.0 - maxf(aim_point().distance_to(pos) - radius() * 0.6, 0.0) / maxf(rad, 0.1), 0.0, 1.0)
	hp -= damage * f * (0.8 if v == V.JEEP else 0.3) / armor_mult
	if hp <= 0.0: _destroy(randf() < 0.4)

func _destroy(cat: bool) -> bool:
	if not alive: return true
	var list := passengers.duplicate()
	unload()
	for s in list:      # thrown out hurt, some do not make it
		if is_instance_valid(s) and s.alive: s.apply_blast(aim_point(), 9.0, randf_range(60.0, 190.0), last_attacker if is_instance_valid(last_attacker) else null)
	return super._destroy(cat)

func status_text() -> String:
	return "%s  HULL %d%%  %s %d / %d  %d of %d aboard" % [title.to_upper(), int(hp / max_hp * 100.0), auto_w.name, coax_mag, coax_spare * auto_w.mag, passengers.size(), SEATS]

# ------------------------------------------------------------------ model
func _update_wheels() -> void:
	var i := 0
	for side in 2:
		for a in _axles.size():
			var st := deg_to_rad(-steer * 24.0) if a >= _axles.size() - (1 if v == V.JEEP else 2) else 0.0
			wheel_mm.multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.UP, st) * Basis(Vector3(1, 0, 0), _wheel_ang[side]), Vector3(_wx if side == 0 else -_wx, _wr, _axles[a])))
			i += 1

var _gunner: Node3D
func _figure(parent: Node3D, p: Vector3, standing: bool) -> Node3D:
	var n := U.pivot(parent, p, "Crew")
	var c := VehicleUtil.Builder.new()
	var un: Color = Service.uniform(team)
	c.box(Vector3(0.44, 0.5, 0.27), Vector3(0, 0.25, 0), un)
	c.box(Vector3(0.46, 0.32, 0.32), Vector3(0, 0.27, 0), Service.uniform_dark(team))
	c.box(Vector3(0.19, 0.22, 0.2), Vector3(0, 0.63, 0.02), Color(0.78, 0.6, 0.48))
	c.box(Vector3(0.27, 0.14, 0.29), Vector3(0, 0.76, 0), Service.uniform_dark(team))
	c.box(Vector3(0.2, 0.05, 0.03), Vector3(0, 0.68, 0.13), Color(0.1, 0.1, 0.1))
	for x in [-0.26, 0.26]: c.box(Vector3(0.11, 0.11, 0.5), Vector3(x, 0.32, 0.24), un, Vector3(8, -signf(x) * 14.0, 0))
	if standing: c.box(Vector3(0.34, 0.75, 0.24), Vector3(0, -0.36, 0), un)
	else: c.box(Vector3(0.38, 0.16, 0.5), Vector3(0, -0.02, 0.24), un)
	c.commit(n, VehicleUtil.paint_mat(0.9, 0.0))
	return n

func _build() -> void:
	_model_built = true
	var j: bool = v == V.JEEP
	var base: Color = Defs.TEAM_VEHICLE[team]
	var dark := Color(0.12, 0.12, 0.11)
	var steel := Color(0.3, 0.3, 0.28)
	var mud := Color(0.27, 0.22, 0.16)
	var stripe: Color = Defs.TEAM_MAIN[team].darkened(0.15)
	tilt = U.pivot(self, Vector3.ZERO, "Tilt")
	hull = U.pivot(tilt, Vector3.ZERO, "Hull")
	var b := VehicleUtil.Builder.new()
	if j:
		_wr = 0.42; _wx = 0.86; _axles = [-1.3, 1.35]
		_seat = [[Vector3(-0.42, 0.42, 0.1), 0.0], [Vector3(0.62, 0.42, -1.35), 90.0], [Vector3(-0.62, 0.42, -1.35), -90.0]]
		ring_p = Vector3(0, 1.62, -0.62)
		b.box(Vector3(1.5, 0.22, 3.9), Vector3(0, 0.6, 0), base.darkened(0.25))                       # frame
		b.box(Vector3(1.62, 0.36, 1.25), Vector3(0, 0.9, 1.45), base)                                   # hood
		b.box(Vector3(1.2, 0.06, 1.0), Vector3(0, 1.1, 1.42), base.darkened(0.1))
		b.box(Vector3(1.4, 0.34, 0.08), Vector3(0, 0.88, 2.1), dark)                                    # grille
		for i in 7: b.box(Vector3(0.06, 0.32, 0.05), Vector3(-0.54 + i * 0.18, 0.88, 2.15), base)
		b.box(Vector3(1.8, 0.16, 0.16), Vector3(0, 0.62, 2.22), steel)                                  # bumper
		b.cyl(0.09, 1.0, Vector3(0, 0.62, 2.32), 0, steel, 8)                                           # winch
		for sx in [-1.0, 1.0]:
			b.box(Vector3(0.34, 0.07, 1.05), Vector3(sx * 0.86, 0.98, 1.35), base.darkened(0.08))       # fenders
			b.box(Vector3(0.34, 0.07, 1.05), Vector3(sx * 0.86, 0.98, -1.3), base.darkened(0.08))
			b.box(Vector3(0.09, 0.42, 2.7), Vector3(sx * 0.78, 0.86, -0.75), VehicleUtil.vary(base, 0.05))
			b.box(Vector3(0.095, 0.1, 2.7), Vector3(sx * 0.785, 0.68, -0.75), base.lerp(mud, 0.6))
			b.box(Vector3(0.03, 0.12, 0.7), Vector3(sx * 0.835, 0.93, -0.1), stripe)
			b.box(Vector3(0.18, 0.18, 0.06), Vector3(sx * 0.62, 0.94, 2.13), Color(0.85, 0.82, 0.65))    # headlights
			b.box(Vector3(0.12, 0.1, 0.04), Vector3(sx * 0.7, 0.86, -2.02), Color(0.55, 0.08, 0.06))
			b.box(Vector3(0.07, 1.0, 0.07), Vector3(sx * 0.72, 1.4, -0.28), dark)                        # roll bar
			b.box(Vector3(0.05, 0.5, 0.05), Vector3(sx * 0.72, 1.33, 0.78), dark, Vector3(-14, 0, 0))    # windshield frame
			b.box(Vector3(0.42, 0.12, 0.42), Vector3(sx * 0.42, 0.82, 0.12), Color(0.24, 0.2, 0.15))     # front seats
			b.box(Vector3(0.42, 0.5, 0.1), Vector3(sx * 0.42, 1.08, -0.12), Color(0.24, 0.2, 0.15))
			b.box(Vector3(0.3, 0.12, 1.1), Vector3(sx * 0.6, 0.82, -1.3), Color(0.24, 0.2, 0.15))        # rear benches
		b.box(Vector3(1.5, 0.07, 0.07), Vector3(0, 1.9, -0.28), dark)
		b.box(Vector3(1.48, 0.05, 0.05), Vector3(0, 1.57, 0.72), dark)
		b.box(Vector3(1.4, 0.1, 0.3), Vector3(0, 1.08, 0.72), dark)                                     # dashboard
		b.cyl(0.17, 0.03, Vector3(0.42, 1.18, 0.5), 2, dark, 12)                                        # wheel
		b.cyl(0.42, 0.22, Vector3(0, 0.98, -2.12), 2, Color(0.1, 0.1, 0.1), 14)                         # spare tire
		b.box(Vector3(0.24, 0.38, 0.16), Vector3(0.52, 0.95, -2.1), Color(0.25, 0.3, 0.2))              # jerry can
		b.cyl(0.05, 0.75, Vector3(0, 1.2, -0.62), 1, steel, 8)                                          # gun post
	else:
		_wr = 0.52; _wx = 1.18; _axles = [-2.2, -0.75, 0.75, 2.2]
		for i in 6: _seat.append([Vector3(0.5 if i % 2 == 0 else -0.5, 0.75, -0.4 - (i / 2) * 0.75), 0.0])
		ring_p = Vector3(0, 2.02, 0.45)
		b.extrude(PackedVector2Array([Vector2(-3.0, 0.62), Vector2(2.5, 0.62), Vector2(3.35, 1.18), Vector2(-3.25, 1.18)]), "zy", 1.75, Vector3.ZERO, base.lerp(mud, 0.45))
		b.extrude(PackedVector2Array([Vector2(-3.25, 1.12), Vector2(3.35, 1.12), Vector2(3.4, 1.22), Vector2(1.75, 1.98), Vector2(-3.1, 2.0), Vector2(-3.3, 1.6)]), "zy", 2.65, Vector3.ZERO, base)
		b.box(Vector3(2.3, 0.05, 0.9), Vector3(0, 1.66, 2.52), base.darkened(0.12), Vector3(25, 0, 0))    # trim vane
		for i in 3: b.box(Vector3(0.24, 0.12, 0.08), Vector3(-0.3 + i * 0.3, 1.98, 1.78), Color(0.1, 0.15, 0.2))
		for sx in [-1.0, 1.0]:
			for i in 5: b.box(Vector3(0.06, 0.55, 1.12), Vector3(sx * 1.35, 1.58, -2.55 + i * 1.17), VehicleUtil.vary(base, 0.06))
			b.box(Vector3(0.07, 0.1, 5.9), Vector3(sx * 1.345, 1.27, -0.1), base.lerp(mud, 0.55))
			b.box(Vector3(0.025, 0.14, 1.5), Vector3(sx * 1.39, 1.72, -1.2), stripe)
			for i in 3: b.box(Vector3(0.03, 0.09, 0.16), Vector3(sx * 1.39, 1.62, -2.4 + i * 0.85), dark)  # firing ports
			b.box(Vector3(0.2, 0.15, 0.1), Vector3(sx * 0.95, 1.42, 3.12), Color(0.85, 0.82, 0.65))
			b.box(Vector3(0.12, 0.1, 0.04), Vector3(sx * 1.1, 1.75, -3.28), Color(0.55, 0.08, 0.06))
			b.box(Vector3(0.45, 0.3, 0.9), Vector3(sx * 0.98, 2.14, -2.4), Color(0.3, 0.32, 0.24))       # packs on the roof
		b.box(Vector3(1.5, 1.0, 0.09), Vector3(0, 1.4, -3.3), base.darkened(0.1))                        # rear ramp
		b.box(Vector3(1.3, 0.07, 0.05), Vector3(0, 1.75, -3.36), dark)
		b.box(Vector3(0.6, 0.05, 0.6), Vector3(-0.6, 2.02, -0.9), base.darkened(0.12))
		b.box(Vector3(0.6, 0.05, 0.6), Vector3(0.6, 2.02, -0.9), base.darkened(0.12))
		b.cyl(0.8, 0.1, ring_p, 1, base.darkened(0.25), 18)
	b.commit(hull, VehicleUtil.paint_mat(0.74, 0.2), "HullPaint")
	# wheels
	var w := VehicleUtil.Builder.new()
	var wd := 0.28 if j else 0.36
	w.cyl(_wr, wd, Vector3.ZERO, 0, Color(0.09, 0.09, 0.09), 16)
	for i in 14:
		var a := TAU * i / 14.0
		w.box(Vector3(wd * 1.03, 0.05, 0.08), Vector3(0, cos(a) * _wr, sin(a) * _wr), Color(0.13, 0.125, 0.12), Vector3(rad_to_deg(a), 0, 0))
	w.cyl(_wr * 0.55, wd * 1.06, Vector3.ZERO, 0, base.darkened(0.15), 10)
	w.cyl(_wr * 0.2, wd * 1.2, Vector3.ZERO, 0, steel, 6)
	var wm := MultiMesh.new()
	wm.transform_format = MultiMesh.TRANSFORM_3D
	wm.mesh = w.mesh()
	wm.instance_count = _axles.size() * 2
	wheel_mm = MultiMeshInstance3D.new()
	wheel_mm.multimesh = wm
	wheel_mm.material_override = VehicleUtil.paint_mat(0.85, 0.05)
	hull.add_child(wheel_mm)
	_update_wheels()
	# gun mount
	turret = U.pivot(tilt, ring_p, "Turret")
	gun = U.pivot(turret, Vector3(0, 0.12, 0.15) if j else Vector3(0, 0.34, 0.5), "Gun")
	barrel = U.pivot(gun, Vector3.ZERO, "Barrel")
	var g := VehicleUtil.Builder.new()
	if j:
		g.box(Vector3(0.12, 0.16, 0.7), Vector3(0, 0, 0.05), steel)
		g.cyl(0.035, 0.6, Vector3(0, 0.02, 0.65), 2, dark, 10)
		g.cyl(0.022, 1.0, Vector3(0, 0.02, 1.1), 2, dark, 8)
		g.cyl(0.045, 0.14, Vector3(0, 0.02, 1.6), 2, steel, 8)
		g.box(Vector3(0.24, 0.24, 0.32), Vector3(-0.22, -0.04, 0.05), Color(0.25, 0.28, 0.2))
		g.box(Vector3(0.3, 0.05, 0.05), Vector3(0, 0, -0.32), dark)
		var sh := VehicleUtil.Builder.new()
		for sx in [-1.0, 1.0]: sh.box(Vector3(0.4, 0.55, 0.04), Vector3(sx * 0.3, 0.05, 0.42), base.darkened(0.08), Vector3(-8, sx * 16.0, 0))
		sh.commit(gun, VehicleUtil.paint_mat(0.7, 0.25), "Shield")
		_gunner = _figure(turret, Vector3(0, -0.12, -0.42), true)
		_figure(tilt, Vector3(0.42, 0.9, 0.12), false)
	else:
		var t := VehicleUtil.Builder.new()
		t.extrude(PackedVector2Array([Vector2(-0.45, 0.95), Vector2(0.45, 0.95), Vector2(0.85, 0.35), Vector2(0.8, -0.8), Vector2(-0.8, -0.8), Vector2(-0.85, 0.35)]), "xz", 0.58, Vector3.ZERO, base, 0.88)
		t.box(Vector3(0.5, 0.06, 0.5), Vector3(0.3, 0.6, -0.3), base.darkened(0.12))
		t.box(Vector3(0.26, 0.24, 0.3), Vector3(-0.4, 0.68, 0.3), dark)
		t.box(Vector3(0.2, 0.14, 0.02), Vector3(-0.4, 0.7, 0.46), Color(0.12, 0.2, 0.3))
		for sx in [-1.0, 1.0]:
			for i in 3: t.cyl(0.05, 0.26, Vector3(sx * 0.88, 0.34 + (i % 2) * 0.1, 0.1 - i * 0.12), 2, dark, 6)
		t.commit(turret, VehicleUtil.paint_mat(0.74, 0.22), "TurretPaint")
		g.box(Vector3(0.42, 0.34, 0.35), Vector3(0, 0, 0.35), base.darkened(0.06))
		g.cyl(0.07, 0.7, Vector3(0, 0, 0.85), 2, base.darkened(0.2), 10)
		g.cyl(0.042, 1.7, Vector3(0, 0, 1.75), 2, dark, 10)
		g.cyl(0.07, 0.25, Vector3(0, 0, 2.6), 2, steel, 8)
	g.commit(barrel, VehicleUtil.paint_mat(0.5, 0.5), "BarrelMesh")
	muzzle = U.pivot(barrel, Vector3(0, 0.02, 1.7) if j else Vector3(0, 0, 2.75), "Muzzle")
	coax_muzzle = muzzle
	sight = U.pivot(gun, Vector3(0, 0.56, -0.5) if j else Vector3(-0.4, 0.4, 0.05), "GunnerSight")
	sight.rotation.y = PI
	tp_anchor = U.pivot(turret, Vector3(0, 1.6 if j else 1.9, -1.0), "ThirdPerson")
	_hull_c = Vector3(0, 0.95, 0) if j else Vector3(0, 1.35, 0)
	_tur_c = Vector3(0, 0.1, -0.2) if j else Vector3(0, 0.3, 0)
	col_hull = VehicleUtil.add_box_shape(self, Vector3(1.75, 0.8, 4.1) if j else Vector3(2.65, 1.3, 6.4), _hull_c)
	col_turret = VehicleUtil.add_box_shape(self, Vector3(0.7, 0.8, 0.8) if j else Vector3(1.6, 0.6, 1.7), ring_p + _tur_c)
	var bz := -2.0 if j else -3.2
	dust_l = VehicleUtil.dust(self, Vector3(_wx, 0.25, bz), Color(0.48, 0.41, 0.31), 24, 1.6, 1.3)
	dust_r = VehicleUtil.dust(self, Vector3(-_wx, 0.25, bz), Color(0.48, 0.41, 0.31), 24, 1.6, 1.3)
	exhaust = VehicleUtil.dust(tilt, Vector3(0.6, 0.5, bz), Color(0.2, 0.2, 0.2), 10, 0.8, 0.3)
	exhaust.direction = Vector3(0, 0.3, -1)
