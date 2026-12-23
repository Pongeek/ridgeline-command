extends Node
## (driver, loaded by soldier_scenarios.gd) Soldier agent scenario checks: stairs/step-up, fall damage, garrison spots, retreat, heli ride,
## and a 100-soldier performance sample. Run: $G --headless --path . -s res://tests/soldier_scenarios.gd

var main: Node3D
var n := 0
var a: Soldier
var b: Soldier
var c: Soldier
var r: Soldier
var fake_heli: Unit
var res := {}
var perf_t: Array = []
var perf_p: Array = []
var perf_us0 := 0

class FakeBuilding extends Node3D:
	pass

func _ready() -> void:
	main = Node3D.new(); get_tree().root.add_child.call_deferred(main)
	U.init(main)
	main.add_child(Game.new()); main.add_child(Ballistics.new()); main.add_child(FX.new())
	var sb := StaticBody3D.new()
	sb.collision_layer = U.L_WORLD
	var cs := CollisionShape3D.new(); var bx := BoxShape3D.new(); bx.size = Vector3(400, 1, 400); cs.shape = bx; cs.position.y = -0.5; sb.add_child(cs)
	# stairs: 6 steps of 0.3 m up to a 1.8 m platform at x=10
	for i in 6:
		var st := CollisionShape3D.new(); var sbx := BoxShape3D.new()
		sbx.size = Vector3(0.5, 0.3 * (i + 1), 3)
		st.shape = sbx
		st.position = Vector3(10.0 + i * 0.5, 0.15 * (i + 1), 0)
		sb.add_child(st)
	var plat := CollisionShape3D.new(); var pbx := BoxShape3D.new(); pbx.size = Vector3(6, 1.8, 6); plat.shape = pbx
	plat.position = Vector3(16.0, 0.9, 0)
	sb.add_child(plat)
	# high ledge for fall damage at x=-20 (6 m)
	var ledge := CollisionShape3D.new(); var lbx := BoxShape3D.new(); lbx.size = Vector3(4, 6, 4); ledge.shape = lbx
	ledge.position = Vector3(-20, 3, 0)
	sb.add_child(ledge)
	main.add_child(sb)
	# sandbox World stub has a `spots` array; the real World is not built here, so don't add it
	if World.I == null:
		var w := World.new()
		if w.get("spots") != null: main.add_child(w)
		else:
			w.free()
			World.I = null
	a = Soldier.spawn(0, Defs.Role.RIFLEMAN, null, Vector3(7, 0.05, 0), main)
	b = Soldier.spawn(0, Defs.Role.RIFLEMAN, null, Vector3(-20, 6.1, 0), main)
	var sq := Squad.new(0)
	c = Soldier.spawn(0, Defs.Role.LEADER, sq, Vector3(0, 0.05, 20), main)
	r = Soldier.spawn(0, Defs.Role.MEDIC, sq, Vector3(2, 0.05, 20), main)

func _physics_process(_d: float) -> void:
	n += 1
	if main.is_inside_tree(): U.refresh_space()
	if n == 5:
		a.order_move_exact(Vector3(16, 1.8, 0))
		b.on_possess()
		# garrison: fake building with two window spots on the platform
		var bld := FakeBuilding.new()
		main.add_child(bld)
		bld.global_position = Vector3(16, 0, 0)
		if World.I != null and World.I.get("spots") != null:
			World.I.spots = [{pos = Vector3(17.5, 1.8, 2.0), building = bld}, {pos = Vector3(14.5, 1.8, -2.0), building = bld}]
			res["garrison_ok"] = c.order_garrison(bld)
		r.order_retreat()
	if n > 5 and n < 120:
		b.move_input(Vector3(1, 0, 0), true, 0.016)
	if n == 300:
		res["stairs_climbed_y"] = snappedf(a.global_position.y, 0.01)
		res["fall_legs_hp"] = [snappedf(b.body.hp[HitInfo.Part.LLEG], 0.1), snappedf(b.body.hp[HitInfo.Part.RLEG], 0.1)]
		res["fall_fracture"] = b.body.leg_broken()
		res["retreating"] = r.order_kind == Soldier.ORD_RETREAT and r.global_position.z < 19.0
		print("retreat: order ", r.order_kind, " at ", r.global_position, " nav ", r._nav_on, " goal ", r._nav_goal, " doing ", r.doing, " alive ", r.alive)
		b.on_release()
	if n == 900:
		res["garrison_pos"] = c.global_position.snapped(Vector3(0.1, 0.1, 0.1))
		res["garrison_dist"] = snappedf(c.global_position.distance_to(Vector3(17.5, 1.8, 2.0)), 0.01)
		# heli ride with a fake unit
		fake_heli = Unit.new()
		main.add_child(fake_heli)
		fake_heli.global_position = Vector3(0, 30, 0)
		a.enter_vehicle(fake_heli)
	if n == 960:
		res["ride_follow"] = a.global_position.distance_to(fake_heli.global_position) < 0.1 and a.vehicle == fake_heli and not a.is_active()
		a.exit_vehicle(Vector3(0, 0.1, -5))
		res["ride_exit"] = a.visible and a.vehicle == null
		_perf_spawn()
	if n == 1000: perf_us0 = Time.get_ticks_usec()
	if n > 1000 and n < 1400:
		perf_t.append(Performance.get_monitor(Performance.TIME_PROCESS))
		perf_p.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
	if n == 1400:
		var at := 0.0
		var ap := 0.0
		for v in perf_t: at += v
		for v in perf_p: ap += v
		res["perf_soldiers"] = Game.I.units.filter(func(u): return is_instance_valid(u) and u is Soldier and u.alive).size()
		res["perf_wall_ms_per_tick (run with --fixed-fps 60)"] = snappedf((Time.get_ticks_usec() - perf_us0) / 400000.0, 0.01)
		res["perf_process_ms"] = snappedf(at / perf_t.size() * 1000.0, 0.01)
		res["perf_physics_ms"] = snappedf(ap / perf_p.size() * 1000.0, 0.01)
		res["gore"] = Gore.stats()
		for k in res: print(k, " = ", res[k])
		get_tree().quit()
	return

func _perf_spawn() -> void:
	for team in 2:
		for k in 8:
			var sq := Squad.new(team)
			for i in Defs.SQUAD_LAYOUT.size():
				var x := -80.0 + k * 20.0 + i * 2.0
				var z := -90.0 if team == 0 else 90.0
				var s := Soldier.spawn(team, Defs.SQUAD_LAYOUT[i], sq, Vector3(x, 0.05, z), main)
				s.order_move(Vector3(x, 0, z * 0.3))
