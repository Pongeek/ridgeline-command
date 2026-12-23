extends Node
## Headless check: falls hurt from 5 m and break legs from 7 m; own weapons and vehicles never hurt own units; support strikes still do.
var fails := 0
var base := Vector3.ZERO
func ok(n: String, v: bool, extra := "") -> void:
	print(("  ok   " if v else "  FAIL ") + n + "  " + extra)
	if not v: fails += 1
func frames(n: int) -> void:
	for i in n: await get_tree().physics_frame
func put(team: int, p: Vector3):
	var s = Soldier.spawn(team, Defs.Role.RIFLEMAN, Squad.new(team), base + p, Game.I.units_root)
	Game.I.add_unit(s)
	return s
func hp(s) -> float:
	var t := 0.0
	for v in s.body.hp: t += v
	return t
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child.call_deferred(load("res://main.tscn").instantiate())
	await frames(30)
	Game.I.start_battle(-1, 1)
	await frames(5)
	for u in Game.I.units:
		if u.kind != Unit.Kind.STRUCTURE: u.global_position.y += 400; u.set_physics_process(false); u.set_process(false)
	Game.I.set_process(false)
	# a flat floor high above the map
	base = World.ground2(World.POINTS[1]) + Vector3(0, 60, 0)
	var floor_b := StaticBody3D.new(); floor_b.collision_layer = U.L_WORLD; add_child(floor_b)
	var c := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = Vector3(200, 1, 200); c.shape = sh
	floor_b.add_child(c); c.global_position = base + Vector3(0, -0.5, 0)
	await frames(3)
	# --- falls (near soldiers run every tick)
	for h in [1.8, 3.0, 4.8, 6.0, 6.8, 9.0]:
		var hurt := 0; var broken := 0; var most := 0.0
		var men := []
		for i in 12: men.append(put(0, Vector3(i * 2 - 12, h, 0)))
		var full := hp(men[0])
		await frames(100)
		for s in men:
			var lost := full - hp(s)
			most = maxf(most, lost)
			if lost > 0.1: hurt += 1
			if s.body.leg_broken(): broken += 1
		var info := "hurt %d/12, broken legs %d/12, most lost %.0f of %.0f" % [hurt, broken, most, full]
		if h < 5.0: ok("fall %.1f m: nothing" % h, hurt == 0 and broken == 0, info)
		elif h < 7.0: ok("fall %.1f m: light" % h, hurt == 12 and broken == 0 and most < 50.0, info)
		else: ok("fall %.1f m: broken legs" % h, broken >= 6, info)
		for s in men: s.queue_free()
		await frames(3)
	# --- weapons
	var me = put(0, Vector3(0, 0.05, -12))
	var pal = put(0, Vector3(0, 0.05, 0))
	var foe = put(1, Vector3(1.5, 0.05, 0))
	for s in [me, pal, foe]: s.set_physics_process(false)
	await frames(3)
	var hp0 := hp(pal)
	Ballistics.I.frag_burst(base + Vector3(0.7, 0.3, 1.0), me, 0)
	await frames(20)
	ok("own grenade spares a friend", is_equal_approx(hp(pal), hp0) and pal.alive)
	ok("own grenade hurts the enemy", not foe.alive or hp(foe) < hp0)
	Ballistics.I.fire(base + Vector3(0, 1.2, -10), Vector3(0, -0.12, 1).normalized(), Defs.TANK_HE, me, false)
	await frames(30)
	ok("own shell next to a friend spares him", is_equal_approx(hp(pal), hp0) and pal.alive)
	CombatFlame.of(me).spray(base + Vector3(0, 1.2, -4), Vector3(0, 0, 1), base + Vector3(0, 1.2, -4))
	ok("own flamethrower spares a friend", is_equal_approx(hp(pal), hp0) and pal.burn_t <= 0.0)
	var me0 := hp(me)
	Ballistics.I.frag_burst(me.global_position + Vector3(1.0, 0.3, 0), me, 0)
	await frames(10)
	ok("your own grenade still hurts you", hp(me) < me0 or not me.alive)
	Explode.blast(base + Vector3(0.7, 0.3, 1.0), 7.5, 320.0, Game.I.hq(0), false)
	await frames(5)
	ok("own artillery still hurts a friend", hp(pal) < hp0 or not pal.alive)
	for s in [me, pal, foe]: s.queue_free()
	# --- vehicles at full speed through a line of men
	for kind in ["tank", "jeep"]:
		var t = Tank.new() if kind == "tank" else LightVehicle.make(LightVehicle.V.JEEP)
		Game.I.units_root.add_child(t)
		t.setup(0); t.global_position = base + Vector3(0, 0.1, -45); t.yaw_deg = 0.0
		Game.I.add_unit(t)
		t.possessed = true
		var pals := []; var foes := []
		for i in 5: pals.append(put(0, Vector3(-1.2 + i * 0.6, 0.05, 5 + i * 3)))
		for i in 2: foes.append(put(1, Vector3(i * 0.8 - 0.4, 0.05, 30 + i * 3)))
		for f in foes: f.set_physics_process(false)
		var top := 0.0; var touched := 0
		for i in 60 * 9:
			t.drive_input(1.0, 0.0, 1.0 / 60)
			await get_tree().physics_frame
			top = maxf(top, absf(t.speed))
			for p in pals:
				var d: Vector3 = p.global_position - t.global_position
				if absf(d.x) < 0.8 and absf(d.z) < 2.0: touched += 1
			if t.global_position.z > base.z + 42.0: break
		var well := 0
		for p in pals:
			if p.alive and is_equal_approx(hp(p), hp0): well += 1
		ok("%s drives through friends" % kind, well == 5, "%d of 5 unhurt, top speed %.1f m/s, ended at z %.0f, ticks on top of a man %d" % [well, top, t.global_position.z - base.z, touched])
		ok("%s still runs over enemies" % kind, foes.filter(func(f): return not f.alive or hp(f) < hp0).size() > 0)
		for u in pals + foes + [t]: u.queue_free()
		await frames(5)
	print("friendly_test: ", "all ok" if fails == 0 else "%d FAILED" % fails)
	get_tree().quit(fails)
