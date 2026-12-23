class_name Ballistics
extends Node
## OWNER: combat agent. Simulated bullets, shells, rockets and grenades.
## fire() plays the shot sound + muzzle flash itself (callers must not add their own).
## Every projectile flies with gravity + quadratic drag, ray-casts its path each physics tick,
## damages soldier hitboxes / vehicles, penetrates thin blocks, ricochets, cracks past the player
## and suppresses enemy soldiers it passes near. Pooled.

static var I: Ballistics

class Shot:
	var active := false
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var w = null                      # Defs.Weapon
	var shooter = null                # Unit or null
	var team := -1
	var v0 := 1.0
	var energy := 1.0
	var life := 0.0
	var dist := 0.0
	var drag := 0.0
	var explosive := false
	var rocket := false
	var frag := false
	var tracer: MeshInstance3D = null
	var trail: CPUParticles3D = null
	var excl: Array[RID] = []
	var heard := false
	var supp := {}
	var ricochets := 0
	var player_shot := false

var shots: Array = []          # active Shot
var _free: Array = []          # recycled Shot
var _grenades: Array = []      # active CombatGrenade
var _gren_free: Array = []
var _capsule := CapsuleShape3D.new()
var _q := PhysicsShapeQueryParameters3D.new()
var _wy := -1000.0
var _cam_pos := Vector3.ZERO
var stats := {fired = 0, hits_unit = 0, hits_vehicle = 0, hits_world = 0, ricochets = 0, penetrations = 0, cracks = 0, blasts = 0, suppressed = 0, muzzle_blocked = 0}

## Fragments from frag grenades: invisible, short-ranged, fast-slowing.
static var FRAG := Defs.Weapon.make({name = "Fragment", cls = Defs.WClass.PISTOL, damage = 32.0, pen = 14.0, velocity = 520.0,
	range_m = 30.0, tracer_every = 0, sound = -1, gravity = 9.81})

func _init() -> void:
	I = self

func _ready() -> void:
	process_priority = 10
	# Ballistics.fire plays the shot sound + muzzle flash; turn off the soldier's own copy if it has the switch.
	if ResourceLoader.exists("res://scripts/soldier.gd"):
		var sc = load("res://scripts/soldier.gd")
		if sc != null and sc.get("FX_ON_FIRE") != null: sc.set("FX_ON_FIRE", false)
	_q.shape = _capsule
	_q.collision_mask = U.L_UNIT
	_q.collide_with_areas = false
	_q.collide_with_bodies = true

# ------------------------------------------------------------------ public API
## Contract: fire one round. dir is the (already spread) direction. tracer = draw a glowing streak.
func fire(origin: Vector3, dir: Vector3, w: Defs.Weapon, shooter: Unit, tracer := false, quiet := false) -> void:
	if w == null: return
	var d := dir.normalized() if dir.length_squared() > 1e-8 else Vector3.FORWARD
	var s := _spawn(origin, d, w, shooter)
	if s == null: return
	stats.fired += 1
	# rockets: smoke trail + motor glow; bullets: optional tracer
	if s.rocket:
		s.trail = FX.I.trail_acquire() if FX.I != null else null
		s.tracer = FX.I.tracer_acquire(Color(1.0, 0.7, 0.35), 14.0) if FX.I != null else null
	elif tracer and FX.I != null:
		s.tracer = FX.I.tracer_acquire(w.tracer_color, 9.0 if w.cls == Defs.WClass.TANK_GUN else 6.0)
	if not quiet: _shot_fx(origin, d, w, shooter)

## Contract: throw a grenade (frag or smoke) as a rigid body.
func grenade(pos: Vector3, vel: Vector3, thrower: Unit, smoke := false) -> void:
	var g: CombatGrenade
	if _gren_free.is_empty():
		g = CombatGrenade.new()
		add_child(g)
	else:
		g = _gren_free.pop_back()
	g.launch(pos, vel, thrower, smoke)
	_grenades.append(g)
	if FX.I != null: FX.I.sound_key("pin", pos, 0.8)

func _grenade_done(g: CombatGrenade) -> void:
	_grenades.erase(g)
	_gren_free.append(g)

## Frag grenade burst: blast + a ring of real fragments.
func frag_burst(pos: Vector3, thrower, team := -1) -> void:
	Explode.blast(pos, 7.5, 190.0, thrower, true, team)
	stats.blasts += 1
	for i in 18:
		var d := Vector3(randf_range(-1, 1), randf_range(-0.15, 0.7), randf_range(-1, 1)).normalized()
		var s := _spawn(pos + Vector3.UP * 0.15, d, FRAG, thrower)
		if s != null:
			s.frag = true
			s.team = team

# ------------------------------------------------------------------ spawning
func _spawn(origin: Vector3, d: Vector3, w: Defs.Weapon, shooter) -> Shot:
	var s: Shot = _free.pop_back() if not _free.is_empty() else Shot.new()
	s.active = true
	s.pos = origin
	s.w = w
	s.shooter = shooter if shooter != null and is_instance_valid(shooter) else null
	s.team = s.shooter.team if s.shooter != null else -1
	s.v0 = maxf(w.velocity, 1.0)
	s.vel = d * s.v0
	if s.shooter != null and s.shooter is CharacterBody3D and w.cls != Defs.WClass.TANK_GUN:
		s.vel += (s.shooter as CharacterBody3D).velocity * 0.5
	s.energy = 1.0
	s.life = 0.0
	s.dist = 0.0
	s.explosive = w.ex_radius > 0.0
	s.rocket = w.ammo == Defs.Ammo.ROCKET
	s.frag = false
	s.heard = false
	s.supp.clear()
	s.ricochets = 0
	s.excl.clear()
	s.player_shot = Player.I != null and s.shooter != null and Player.I.unit == s.shooter
	if s.shooter != null:
		s.excl.append(s.shooter.get_rid())
		# vehicle passenger shooting out of a heli
		var veh = s.shooter.get("vehicle")
		if veh != null and is_instance_valid(veh) and veh is CollisionObject3D: s.excl.append(veh.get_rid())
	# drag per class (1/m): dv/dt = -k v^2
	match w.cls:
		Defs.WClass.PISTOL, Defs.WClass.SMG: s.drag = 0.0016
		Defs.WClass.TANK_GUN: s.drag = 0.00004 if w.ammo == Defs.Ammo.AP else 0.00012
		Defs.WClass.LAUNCHER, Defs.WClass.HELI_ROCKETS, Defs.WClass.GL: s.drag = 0.0
		Defs.WClass.SHOTGUN: s.drag = 0.004
		Defs.WClass.HELI_GUN: s.drag = 0.0005
		_: s.drag = 0.0009
	if w == FRAG: s.drag = 0.012
	s.tracer = null
	s.trail = null
	shots.append(s)
	return s

func _shot_fx(origin: Vector3, d: Vector3, w: Defs.Weapon, shooter) -> void:
	if FX.I == null or w.sound < 0: return
	var big: bool = w.cls == Defs.WClass.TANK_GUN or w.cls == Defs.WClass.LAUNCHER or w.cls == Defs.WClass.HELI_GUN
	var own: bool = Player.I != null and shooter != null and Player.I.unit == shooter
	if own and shooter.kind == Unit.Kind.SOLDIER:
		# player's own rifle: dry, close, non-positional; flash is drawn by the viewmodel, light only here
		FX.I.sound2d(w.sound, 1.0, randf_range(0.97, 1.03))
		FX.I.flash_light(origin + d * 0.9, Color(1.0, 0.62, 0.28), 2.6, 5.0, 0.05)
		if w.cls == Defs.WClass.LAUNCHER: FX.I.muzzle(origin - d * 0.6, -d, true)
	else:
		FX.I.muzzle(origin, d, big)
		if own: FX.I.sound2d(w.sound, 0.9)
		else: FX.I.sound(w.sound, origin, 1.0, randf_range(0.96, 1.04))
	if Player.I != null and own: Player.I.on_shot(w)

# ------------------------------------------------------------------ simulation
func _physics_process(dt: float) -> void:
	if shots.is_empty(): return
	var cam_pos := Vector3.ZERO
	var cam := get_viewport().get_camera_3d()
	var have_cam := cam != null
	if have_cam: cam_pos = cam.global_position
	_cam_pos = cam_pos
	_wy = CU.water_y()
	var i := 0
	while i < shots.size():
		var s: Shot = shots[i]
		if not _step(s, dt, cam_pos, have_cam):
			_retire(s)
			shots[i] = shots[shots.size() - 1]
			shots.pop_back()
		else:
			i += 1

## Advance one shot. Returns false when it is finished.
func _step(s: Shot, dt: float, cam_pos: Vector3, have_cam: bool) -> bool:
	s.life += dt
	var w = s.w
	var sp := s.vel.length()
	s.vel += Vector3(0, -w.gravity, 0) * dt - s.vel * (s.drag * sp) * dt
	var nxt := s.pos + s.vel * dt
	var seg_from := s.pos
	# near misses (crack + suppression) along this tick's path
	if not s.frag:
		_near_miss(s, s.pos, nxt, sp, cam_pos, have_cam)
	var alive := _trace(s, nxt)
	if Life.I != null and not s.frag: Life.I.shot(seg_from, s.pos)
	s.dist += seg_from.distance_to(s.pos)
	if alive:
		if s.life > (18.0 if w.cls == Defs.WClass.GL else 7.0) or s.dist > w.range_m * 3.0 + 200.0 or s.pos.y < -60.0 or s.vel.length() < 60.0 and not s.rocket and w.cls != Defs.WClass.GL:
			if s.rocket or (s.explosive and w.cls != Defs.WClass.HELI_GUN):
				_detonate(s, s.pos, Vector3.UP)
			return false
		_update_visual(s)
	return alive

func _update_visual(s: Shot) -> void:
	var v := s.vel.normalized()
	if s.tracer != null:
		var L := minf(s.vel.length() * (0.03 if not s.rocket else 0.004), s.dist + 0.1)
		if s.rocket: L = 0.6
		FX.I.tracer_set(s.tracer, s.pos, s.pos - v * L, _cam_pos)
	if s.trail != null:
		FX.I.trail_move(s.trail, s.pos - v * 0.6, -v)

func _retire(s: Shot) -> void:
	s.active = false
	if s.tracer != null and FX.I != null: FX.I.tracer_release(s.tracer)
	if s.trail != null and FX.I != null: FX.I.trail_release(s.trail)
	s.tracer = null
	s.trail = null
	s.shooter = null
	_free.append(s)

## Ray-cast from s.pos to `to`, resolving hits. Moves s.pos. Returns false if the round stops.
func _trace(s: Shot, to: Vector3) -> bool:
	var from := s.pos
	for iter in 8:
		var hit := U.ray(from, to, U.SHOT_MASK, s.excl, true)
		var end: Vector3 = to if hit.is_empty() else hit.position
		# water surface before the hit?
		var wy := _wy
		if from.y > wy and end.y <= wy:
			var t := (from.y - wy) / maxf(from.y - end.y, 1e-6)
			var wp := from.lerp(end, t)
			if CU.is_water(wp.x, wp.z):
				return _hit_water(s, wp)
		if hit.is_empty():
			s.pos = to
			return true
		var col = hit.collider
		var p: Vector3 = hit.position
		var n: Vector3 = hit.normal
		var dirn := s.vel.normalized()
		if col == null or not is_instance_valid(col):
			s.pos = to
			return true
		if col is Area3D:
			if col.has_meta("unit"):
				var u = col.get_meta("unit")
				if u == null or not is_instance_valid(u) or (s.team >= 0 and u.team == s.team) or u == s.shooter:
					s.excl.append(col.get_rid())
					from = p
					continue
				var go_on := _hit_soldier(s, u, col, p, n, dirn)
				if not go_on:
					s.pos = p
					return false
				s.excl.append(col.get_rid())
				from = p + dirn * 0.02
				continue
			s.excl.append(col.get_rid())
			from = p
			continue
		if col is Unit:
			s.pos = p
			return _hit_vehicle(s, col, p, n, dirn)
		# world (terrain, building blocks, props, debris, bridges)
		var res := _hit_world(s, hit, col, p, n, dirn)
		if res == 0:
			s.pos = p
			return false
		if res == 1:       # ricochet: continue next tick from the bounce point
			s.pos = p + n * 0.03
			return true
		# penetrated: find the exit and keep going this tick
		var ex := U.ray(p + dirn * 1.4, p + dirn * 0.005, U.L_WORLD)
		var exit_p: Vector3 = p + dirn * 0.06
		if not ex.is_empty() and ex.collider == col: exit_p = ex.position + dirn * 0.01
		from = exit_p
		if from.distance_squared_to(s.pos) > to.distance_squared_to(s.pos):
			s.pos = from
			return true
	s.pos = to
	return true

func _damage_now(s: Shot) -> float:
	var vf := clampf(s.vel.length() / s.v0, 0.25, 1.0)
	return s.w.damage * s.energy * lerpf(0.5, 1.0, vf * vf)

func _make_hit(s: Shot, p: Vector3, n: Vector3, dirn: Vector3) -> HitInfo:
	var h := HitInfo.new()
	var vf := clampf(s.vel.length() / s.v0, 0.25, 1.0)
	h.point = p
	h.dir = dirn
	h.normal = n
	h.damage = _damage_now(s)
	var tm: float = Game.I.damage_mult(s.team, s.w) if Game.I != null else 1.0
	h.damage *= tm
	h.pen = s.w.pen * s.energy * lerpf(0.6, 1.0, vf) * tm
	h.vehicle_pen = s.w.vehicle_pen * s.energy * (1.0 if s.w.ammo != Defs.Ammo.AP else lerpf(0.75, 1.0, vf))
	h.explosive = s.explosive
	h.weapon = s.w
	h.source = s.shooter if s.shooter != null and is_instance_valid(s.shooter) else null
	h.team = s.team
	return h

func _hit_soldier(s: Shot, u, area: Area3D, p: Vector3, n: Vector3, dirn: Vector3) -> bool:
	stats.hits_unit += 1
	var h := _make_hit(s, p, n, dirn)
	h.part = area.get_meta("part", HitInfo.Part.NONE)
	var was_alive: bool = u.alive
	var dmg := h.damage
	u.take_hit(h)     # the soldier's take_hit / Gore.bullet_hit draws blood, wounds and the flesh sound
	if s.explosive:
		_detonate(s, p, -dirn)
		return false
	if Player.I != null:
		if s.player_shot: Player.I.on_hit_confirmed(u, was_alive and not u.alive, h.part == HitInfo.Part.HEAD)
		if u == Player.I.unit: Player.I.on_damaged(dirn, dmg, s.shooter)
	# big rounds over-penetrate limbs / bodies
	var big: bool = s.w.damage * s.energy >= 70.0
	if big and h.part != HitInfo.Part.HEAD and randf() < 0.75:
		s.energy *= 0.35
		return true
	if h.part == HitInfo.Part.LARM or h.part == HitInfo.Part.RARM:
		if randf() < 0.5:
			s.energy *= 0.45
			return true
	return false

func _hit_vehicle(s: Shot, u, p: Vector3, n: Vector3, dirn: Vector3) -> bool:
	stats.hits_vehicle += 1
	var cos_in := -dirn.dot(n)
	var friendly: bool = s.team >= 0 and u.team == s.team
	if s.explosive:
		if not friendly:
			var h := _make_hit(s, p, n, dirn)
			u.take_hit(h)
			_confirm(s, u, h)
		_detonate(s, p, n)
		return false
	# small arms / AP: ricochet at shallow angles
	var rico_cos := 0.22 if s.w.ammo == Defs.Ammo.AP else 0.45
	if cos_in < rico_cos and randf() < 0.75 and s.ricochets < 2:
		_ricochet(s, p, n, dirn)
		if not friendly and s.w.ammo == Defs.Ammo.AP:
			var hr := _make_hit(s, p, n, dirn)
			hr.vehicle_pen *= 0.25
			u.take_hit(hr)
		return true
	if not friendly:
		var h2 := _make_hit(s, p, n, dirn)
		u.take_hit(h2)
		_confirm(s, u, h2)
	if FX.I != null:
		FX.I.impact(p, n, "metal")
		if s.w.ammo == Defs.Ammo.AP:
			FX.I.emit("spark_big", p, n, Color(1, 1, 1, 1), 1.0, 1.0)
			FX.I.flash_light(p + n * 0.3, Color(1.0, 0.75, 0.4), 10.0, 12.0, 0.12)
			FX.I.sound_key("imp_metal", p, 1.0, 0.6)
			FX.I.add_shake_at(p, 0.6, 30.0)
		FX.I.decal(p, n, "bullet_hole", u, 0.1 if s.w.ammo != Defs.Ammo.AP else 0.4)
	return false

func _confirm(s: Shot, u, h: HitInfo) -> void:
	if Player.I == null: return
	if s.player_shot: Player.I.on_hit_confirmed(u, not u.alive, false)
	if u == Player.I.unit: Player.I.on_damaged(h.dir, h.damage, s.shooter)

## 0 = stopped, 1 = ricocheted, 2 = penetrated (continue)
func _hit_world(s: Shot, hit: Dictionary, col, p: Vector3, n: Vector3, dirn: Vector3) -> int:
	stats.hits_world += 1
	if s.dist + s.pos.distance_to(p) < 2.0 and not s.frag: stats.muzzle_blocked += 1
	var surf := CU.surface_of(hit)
	if s.explosive:
		_detonate(s, p + n * 0.15, n)
		return 0
	var cos_in := -dirn.dot(n)
	var rico_chance := 0.0
	if cos_in < 0.26:
		match surf:
			"metal": rico_chance = 0.75
			"stone": rico_chance = 0.55
			"wood": rico_chance = 0.2
			_: rico_chance = 0.25 if cos_in < 0.12 else 0.05
	if s.frag: rico_chance *= 0.3
	if randf() < rico_chance and s.ricochets < 2:
		if FX.I != null: FX.I.decal(p, n, "bullet_hole", col if col is RigidBody3D else null, 0.08)
		_ricochet(s, p, n, dirn)
		return 1
	var dmg := _damage_now(s)
	var stops := true
	if s.w == FRAG:
		stops = true
		Explode.hit_world(hit, dmg * 0.5, dirn)
	else:
		stops = Explode.hit_world(hit, dmg, dirn)
	if FX.I != null and not s.frag:
		FX.I.impact(p, n, surf)
		if surf != "water": FX.I.decal(p, n, "bullet_hole", col if col is RigidBody3D else null)
	elif FX.I != null and randf() < 0.3:
		FX.I.decal(p, n, "bullet_hole", null, 0.06)
	# soft surfaces eat bullets; thin wood/plaster may let it through (decided by hit_world)
	if stops or s.energy < 0.3 or surf == "dirt":
		return 0
	stats.penetrations += 1
	s.energy *= 0.5 if surf == "wood" else 0.35
	s.vel = U.spread(s.vel.normalized(), 3.0) * s.vel.length() * 0.85
	return 2

func _ricochet(s: Shot, p: Vector3, n: Vector3, dirn: Vector3) -> void:
	stats.ricochets += 1
	s.ricochets += 1
	var out := dirn.bounce(n).normalized()
	out = U.spread(out, 9.0)
	if out.dot(n) < 0.02: out = (out + n * 0.1).normalized()
	s.vel = out * s.vel.length() * randf_range(0.45, 0.7)
	s.energy *= 0.5
	s.excl.clear()
	if FX.I != null and not s.frag:
		FX.I.ricochet(p, n)

func _hit_water(s: Shot, wp: Vector3) -> bool:
	if FX.I != null and not s.frag:
		FX.I.impact(wp, Vector3.UP, "water")
	if s.explosive:
		_detonate(s, wp, Vector3.UP)
	s.pos = wp
	return false

func _detonate(s: Shot, p: Vector3, _n: Vector3) -> void:
	stats.blasts += 1
	var r: float = s.w.ex_radius if s.w.ex_radius > 0.0 else 3.0
	var dmg: float = s.w.ex_damage if s.w.ex_damage > 0.0 else s.w.damage
	Explode.blast(p, r, dmg, s.shooter if s.shooter != null and is_instance_valid(s.shooter) else null, r >= 4.0, s.team)

# ------------------------------------------------------------------ near misses
func _near_miss(s: Shot, a: Vector3, b: Vector3, sp: float, cam_pos: Vector3, have_cam: bool) -> void:
	# supersonic crack / whizz for the player
	if have_cam and not s.heard and not s.player_shot:
		var c := CU.closest_on_segment(a, b, cam_pos)
		var d := c.distance_to(cam_pos)
		var from_shooter: bool = s.shooter != null and is_instance_valid(s.shooter) and s.shooter.global_position.distance_to(cam_pos) < 4.0
		if d < 7.0 and s.dist > 8.0 and not from_shooter:
			s.heard = true
			stats.cracks += 1
			if FX.I != null:
				if s.rocket: FX.I.sound_key("whiz", c, 1.2, 0.6, false)
				elif sp > 380.0: FX.I.sound_key("crack", c, clampf(1.4 - d * 0.15, 0.4, 1.4), randf_range(0.9, 1.15) * (0.8 if s.w.damage > 60.0 else 1.0), false)
				else: FX.I.sound_key("whiz", c, clampf(1.2 - d * 0.15, 0.3, 1.2), randf_range(0.9, 1.2), false)
			if Player.I != null and Player.I.active(): Player.I.on_near_miss(c, d, s.w)
	# suppression on enemy soldiers within ~3 m of the path
	if s.team < 0 or U.space == null: return
	var seg := b - a
	var L := seg.length()
	if L < 0.01: return
	var r := 3.0 if s.w.damage < 70.0 else 4.0
	_capsule.radius = r
	_capsule.height = L + r * 2.0
	var y := seg / L
	var ref := Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.FORWARD
	var x := y.cross(ref).normalized()
	_q.transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)
	var res := U.space.intersect_shape(_q, 12)
	for rr in res:
		var u = rr.get("collider")
		if u == null or not is_instance_valid(u) or not (u is Unit): continue
		if u.team == s.team or u == s.shooter or not u.alive: continue
		var id: int = u.get_instance_id()
		if s.supp.has(id): continue
		s.supp[id] = true
		var near := CU.closest_on_segment(a, b, u.global_position + Vector3.UP).distance_to(u.global_position + Vector3.UP)
		var k := clampf(1.2 - near / r, 0.15, 1.0)
		if u.has_method("suppress"):
			# Soldier API (0..1.6 scale). Soldier shooters already suppress along their line when they fire.
			if s.shooter == null or not s.shooter.has_method("suppress"):
				var amt2: float = 0.07 * clampf(s.w.damage / 45.0, 0.6, 2.2) * (3.0 if s.explosive else 1.0) * k
				u.call("suppress", amt2, a)
				stats.suppressed += 1
		else:
			var cur = u.get("suppression")
			if cur != null:
				u.set("suppression", minf(100.0, float(cur) + (s.w.damage / 50.0) * 14.0 * k))
				stats.suppressed += 1
		if u.has_method("on_near_miss"): u.call("on_near_miss", a, s.shooter)
