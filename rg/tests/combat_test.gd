extends Node3D
## Combat agent self-test (run as a scene so the Inp autoload exists):
##   $G --headless --path . res://tests/combat_test.tscn            (stub units)
##   $G --headless --path . res://tests/combat_test.tscn -- real    (also tries a real Soldier)
## Builds a tiny range: floor (dirt), walls of stone / wood / metal, a stub soldier with hitboxes, a stub vehicle.

var rt: Node3D
var frame := 0
var phase := 0
var t0 := 0
var target_soldier
var target_vehicle
var stub_player
var hits_soldier := 0
var hits_vehicle := 0
var max_phys_ms := 0.0
var sum_phys_ms := 0.0
var n_phys := 0
var spam_ms := 0.0
var real := false
var log_lines: Array = []
var errors := 0

const STUB_SOLDIER := """
extends Unit
var hits := 0
var last_part := -1
var suppression := 0.0
var stance := 0
var stamina := 100.0
var yaw_deg := 0.0
var pitch_deg := 0.0
var ads := false
var lean_v := 0.0
var moved := Vector3.ZERO
var fired := 0
var w = Defs.CARBINE
var loaded := 30
var reloading := false
var cool := 0.0
var inventory = null
var dragging = null
func _init() -> void:
	kind = Kind.SOLDIER
	collision_layer = 2
	collision_mask = 1 | 16
	var cs := CollisionShape3D.new()
	var c := CapsuleShape3D.new()
	c.radius = 0.3; c.height = 1.8
	cs.shape = c
	cs.position = Vector3(0, 0.9, 0)
	add_child(cs)
	var parts := [[HitInfo.Part.HEAD, Vector3(0, 1.65, 0), Vector3(0.25, 0.25, 0.25)], [HitInfo.Part.THORAX, Vector3(0, 1.25, 0), Vector3(0.45, 0.45, 0.3)],
		[HitInfo.Part.STOMACH, Vector3(0, 0.95, 0), Vector3(0.4, 0.25, 0.28)], [HitInfo.Part.LLEG, Vector3(-0.12, 0.45, 0), Vector3(0.16, 0.8, 0.18)],
		[HitInfo.Part.RLEG, Vector3(0.12, 0.45, 0), Vector3(0.16, 0.8, 0.18)]]
	for p in parts:
		var a := Area3D.new()
		a.collision_layer = 4
		a.collision_mask = 0
		a.monitoring = false
		a.set_meta("unit", self)
		a.set_meta("part", p[0])
		var s := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = p[2]
		s.shape = b
		a.position = p[1]
		a.add_child(s)
		add_child(a)
func take_hit(h: HitInfo) -> void:
	hits += 1
	last_part = h.part
func eye_position() -> Vector3: return global_position + Vector3(0, 1.62, 0)
func current_weapon(): return self
func move_input(d: Vector3, _s: bool, dt: float) -> void:
	moved += d * dt
	velocity = d * 3.0
	move_and_slide()
func lean(v: float) -> void: lean_v = v
func fire_trigger(held: bool, aim: Vector3) -> void:
	cool -= 1.0 / 60.0
	if held and cool <= 0.0 and loaded > 0:
		cool = 60.0 / w.rpm
		loaded -= 1
		fired += 1
		Ballistics.I.fire(eye_position(), aim, w, self, true)
func start_reload() -> void: reloading = true; loaded = 30
func is_downed() -> bool: return false
"""

const STUB_VEHICLE := """
extends Unit
var hits := 0
var pen := 0.0
func _init() -> void:
	kind = Kind.TANK
	collision_layer = 16
	collision_mask = 1 | 16
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(3.4, 2.2, 6.5)
	cs.shape = b
	cs.position = Vector3(0, 1.1, 0)
	add_child(cs)
func take_hit(h: HitInfo) -> void:
	hits += 1
	pen = max(pen, h.vehicle_pen)
"""

var total_frames := 0

func _ready() -> void:
	real = "real" in OS.get_cmdline_user_args()
	rt = self
	U.init(rt)
	var cam := Camera3D.new()
	rt.add_child(cam)
	cam.position = Vector3(0, 1.7, 6)
	cam.current = true
	var fx := FX.new(); fx.name = "FX"; rt.add_child(fx)
	var bal := Ballistics.new(); bal.name = "Ballistics"; rt.add_child(bal)
	var pl := Player.new(); pl.name = "Player"; pl.cam = cam; rt.add_child(pl)
	_build_range()
	var t := Time.get_ticks_msec()
	fx.wait_sfx()
	print("[combat] sfx thread joined after %d ms (ready=%s)" % [Time.get_ticks_msec() - t, fx.sfx_ready])
	t0 = Time.get_ticks_msec()

func _box(size: Vector3, pos: Vector3, surface: String) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = U.L_WORLD
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)
	b.set_meta("surface", surface)
	rt.add_child(b)
	b.position = pos
	return b

func _build_range() -> void:
	_box(Vector3(400, 1, 400), Vector3(0, -0.5, 0), "dirt")
	_box(Vector3(4, 4, 0.4), Vector3(-6, 2, -30), "stone")
	_box(Vector3(4, 4, 0.05), Vector3(0, 2, -30), "wood")      # thin: may be penetrated
	_box(Vector3(4, 4, 0.4), Vector3(6, 2, -30), "metal")
	var s := GDScript.new()
	s.source_code = STUB_SOLDIER
	s.reload()
	target_soldier = s.new()
	target_soldier.team = 1
	rt.add_child(target_soldier)
	target_soldier.position = Vector3(0, 0, -15)
	var v := GDScript.new()
	v.source_code = STUB_VEHICLE
	v.reload()
	target_vehicle = v.new()
	target_vehicle.team = 1
	rt.add_child(target_vehicle)
	target_vehicle.position = Vector3(14, 0, -20)
	stub_player = s.new()
	stub_player.team = 0
	rt.add_child(stub_player)
	stub_player.position = Vector3(0, 0, 4)

func _physics_process(dt: float) -> void:
	U.refresh_space()
	frame += 1
	total_frames += 1
	if total_frames > 3000:
		print("[combat] TIMEOUT in phase %d" % phase)
		get_tree().quit(1)
		return
	var tp := Time.get_ticks_usec()
	_run(dt)
	var ms := (Time.get_ticks_usec() - tp) / 1000.0
	var phys: float = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	if frame > 3:
		max_phys_ms = maxf(max_phys_ms, phys)
		sum_phys_ms += phys
		n_phys += 1
	if phase >= 99: get_tree().quit(0)

func _all_weapons() -> Array:
	return [Defs.CARBINE, Defs.BATTLE_RIFLE, Defs.MARKSMAN, Defs.MACHINE_GUN, Defs.SMG, Defs.PISTOL, Defs.LAUNCHER,
		Defs.TANK_AP, Defs.TANK_HE, Defs.TANK_MG, Defs.HELI_GUN, Defs.HELI_ROCKETS]

func _run(_dt: float) -> void:
	var B := Ballistics.I
	var F := FX.I
	match phase:
		0:
			if frame < 3: return
			print("[combat] FX pools: tracers=%d emitters=%d sfx keys=%d" % [F._tracers.size(), F._em.size(), F.clips.size()])
			# every weapon at the soldier, each wall and the ground
			var origin := Vector3(0, 1.6, 0)
			for w in _all_weapons():
				B.fire(origin, (target_soldier.global_position + Vector3(0, 1.25, 0) - origin).normalized(), w, stub_player, true)
				B.fire(origin, (Vector3(-6, 2, -30) - origin).normalized(), w, stub_player, true)
				B.fire(origin, (Vector3(0, 2, -30) - origin).normalized(), w, stub_player, true)
				B.fire(origin, (Vector3(6, 2, -30) - origin).normalized(), w, stub_player, true)
				B.fire(origin, (Vector3(3, 0, -12) - origin).normalized(), w, stub_player, false)
				B.fire(origin, (target_vehicle.global_position + Vector3(0, 1.0, 0) - origin).normalized(), w, stub_player, true)
			# grazing shot -> ricochet candidates
			for i in 10:
				B.fire(Vector3(-6.0 + i * 0.1, 1.0, -10), Vector3(0.05, 0.0, -1).normalized(), Defs.CARBINE, stub_player, true)
				B.fire(Vector3(0, 0.15, 0), Vector3(0.02 * i, -0.05, -1).normalized(), Defs.CARBINE, stub_player, true)
			# enemy shots past the camera -> crack + suppression on our stub
			for i in 6:
				B.fire(Vector3(3.0, 1.7, -60), Vector3(-0.004, 0, 1).normalized(), Defs.MACHINE_GUN, target_soldier, true)
			print("[combat] fired %d rounds, in flight %d" % [B.stats.fired, B.shots.size()])
			phase = 1
			frame = 0
		1:
			if frame == 20:
				B.grenade(Vector3(0, 1.5, -2), Vector3(0, 3, -9), stub_player, false)
				B.grenade(Vector3(2, 1.5, -2), Vector3(1, 3, -8), stub_player, true)
			if frame > 150 or (frame > 30 and B.shots.is_empty() and frame > 260):
				print("[combat] after flight: stats=%s" % [B.stats])
				print("[combat] soldier hits=%d (last part %d) vehicle hits=%d (max pen %.0f) suppression on stub player=%.1f" % [
					target_soldier.hits, target_soldier.last_part, target_vehicle.hits, target_vehicle.pen, stub_player.suppression])
				phase = 2
				frame = 0
		2:
			# grenades: frag fuse 3.6 s, smoke 1.8 s
			if frame > 240:
				print("[combat] grenades: active=%d free=%d, blasts=%d" % [B._grenades.size(), B._gren_free.size(), B.stats.blasts])
				phase = 3
				frame = 0
		3:
			var t := Time.get_ticks_usec()
			for s in ["dirt", "stone", "wood", "metal", "water", "flesh"]:
				F.impact(Vector3(randf_range(-3, 3), 0.0, -8), Vector3.UP, s)
			F.blood(Vector3(0, 1.2, -6), Vector3(0, 0, -1), 2.0)
			for r in [1.5, 4.5, 9.0, 14.0]:
				F.explosion(Vector3(r * 3.0 - 20.0, 0.3, -40), r)
			F.smoke(Vector3(-10, 0, -20), 8.0, 5.0)
			F.fire_at(Vector3(10, 0, -20), 3.0, 1.5)
			for k in ["bullet_hole", "blood", "scorch"]:
				for i in 5: F.decal(Vector3(i, 0.0, -5), Vector3.UP, k)
			F.tracer(Vector3(0, 1, 0), Vector3(0, 1, -40), Color(1, 0.8, 0.4))
			F.muzzle(Vector3(0, 1.5, 0), Vector3(0, 0, -1), false)
			F.muzzle(Vector3(4, 2.5, 0), Vector3(0, 0, -1), true)
			var lp := F.loop("engine_tank", rt)
			var lp2 := F.loop("rotor", rt)
			var lp3 := F.loop("wind", rt)
			var lp4 := F.loop("fire", rt)
			var lp5 := F.loop("tracks", rt)
			print("[combat] FX burst in %.2f ms; loops streams: %s %s %s %s %s" % [(Time.get_ticks_usec() - t) / 1000.0,
				lp.stream != null, lp2.stream != null, lp3.stream != null, lp4.stream != null, lp5.stream != null])
			# every sound once
			var n := 0
			for id in Defs.Snd.values():
				F.sound(id, Vector3(0, 1, -3)); n += 1
				F.sound(id, Vector3(0, 1, -300)); n += 1     # delayed by distance
				F.sound2d(id, 0.5); n += 1
			for key in F.clips.keys():
				F.sound_key(key, Vector3(1, 1, -2), 0.5); n += 1
			var missing := []
			for id in Defs.Snd.values():
				if F._clip(SfxGen.key_of(id)) == null: missing.append(id)
			print("[combat] played %d sounds, %d delayed queued, missing ids: %s, decals: holes=%d blood=%d scorch=%d" % [
				n, F._delayed.size(), missing, F._decals.bullet_hole.size(), F._decals.blood.size(), F._decals.scorch.size()])
			phase = 4
			frame = 0
		4:
			if frame == 1:
				var t2 := Time.get_ticks_usec()
				for i in 300:
					B.fire(Vector3(randf_range(-5, 5), 1.6, 0), U.spread(Vector3(0, -0.02, -1).normalized(), 3.0), Defs.MACHINE_GUN, target_soldier, i % 3 == 0)
				spam_ms = (Time.get_ticks_usec() - t2) / 1000.0
			if frame == 2:
				var t3 := Time.get_ticks_usec()
				B._physics_process(1.0 / 60.0)
				print("[combat] 300-round MG spam: spawn %.2f ms, one sim step with %d in flight %.2f ms" % [spam_ms, B.shots.size(), (Time.get_ticks_usec() - t3) / 1000.0])
			if frame > 120:
				phase = 5
				frame = 0
		5:
			var P := Player.I
			if frame == 1:
				P.possess(stub_player)
				print("[combat] possess stub soldier: active=%s mode=%s mouse=%d vm=%s" % [P.active(), P.mode, Input.mouse_mode, P._vm != null])
			if frame > 1 and frame < 90:
				if frame % 2 == 0: P._click_pending = true
				if frame == 40: P.on_shot(Defs.CARBINE)
				if frame == 50 and P._vm != null: P._vm.start_reload(2.0)
			if frame == 90:
				print("[combat] player: fired=%d ammo_text='%s' weapon=%s fov=%.1f prompt='%s' reload_frac=%.2f kick=%s" % [
					stub_player.fired, P.ammo_text, P.weapon_name, P.fov, P.prompt, P.reload_frac, P._kick])
				P.release()
				print("[combat] released: active=%s mouse=%d" % [P.active(), Input.mouse_mode])
				phase = 6 if real else 98
				frame = 0
		6:
			_real_units()
			phase = 7
			frame = 0
		7:
			if frame > 120:
				var P2 := Player.I
				if P2.active(): P2.release()
				phase = 98
				frame = 0
		98:
			print("[combat] physics frame: avg %.2f ms, max %.2f ms over %d frames; total %d ms" % [
				sum_phys_ms / maxf(n_phys, 1), max_phys_ms, n_phys, Time.get_ticks_msec() - t0])
			print("[combat] DONE")
			phase = 99

func _real_units() -> void:
	# Real Soldier / Tank / Heli if those scripts work standalone (guarded).
	var P := Player.I
	var sq = Squad.new(0)
	var s = Soldier.new()
	if s.has_method("setup"): s.setup(0, Defs.Role.RIFLEMAN, sq)
	rt.add_child(s)
	s.global_position = Vector3(3, 0.1, 2)
	print("[combat] real Soldier: has fire_trigger=%s move_input=%s eye_position=%s" % [s.has_method("fire_trigger"), s.has_method("move_input"), s.has_method("eye_position")])
	P.possess(s)
	print("[combat] possessed real soldier: mode=%s weapon=%s" % [P.mode, P.weapon_name])
