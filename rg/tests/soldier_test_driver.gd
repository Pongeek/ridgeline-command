extends Node
## (driver, loaded by soldier_test.gd) Soldier agent test: two squads fight on flat ground, then blasts, hits, bleeding, downed, drag, revive,
## dismemberment, gibs, looting and a 60-soldier perf run. Run:
##   $G --headless --path . -s res://tests/soldier_test.gd

var main: Node3D
var t := 0.0
var step := 0
var squads: Array = []
var log_lines: Array = []
var frame_us: Array = []
var stress := false
var checks := {}

func _ready() -> void:
	main = Node3D.new()
	main.name = "Main"
	get_tree().root.add_child.call_deferred(main)
	U.init(main)
	var fx := FX.new(); fx.name = "FX"; main.add_child(fx)
	var bal := Ballistics.new(); bal.name = "Ballistics"; main.add_child(bal)
	var game := Game.new(); game.name = "Game"; main.add_child(game)
	_floor()
	Engine.time_scale = 3.0
	for team in 2:
		var sq := Squad.new(team)
		squads.append(sq)
		var z := -35.0 if team == 0 else 35.0
		for i in Defs.SQUAD_LAYOUT.size():
			var s := Soldier.spawn(team, Defs.SQUAD_LAYOUT[i], sq, Vector3(-6.0 + i * 2.4, 0.05, z + randf_range(-1, 1)), main)
			s.yaw_deg = 0.0 if team == 0 else 180.0
	print("spawned ", Game.I.units.size(), " soldiers")

func _floor() -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = U.L_WORLD
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(400, 1, 400)
	cs.shape = b
	cs.position = Vector3(0, -0.5, 0)
	sb.add_child(cs)
	# a few walls for cover and a step for stairs
	for p in [Vector3(-8, 0.6, -12), Vector3(6, 0.6, 12), Vector3(0, 0.6, 0)]:
		var w := CollisionShape3D.new()
		var wb := BoxShape3D.new()
		wb.size = Vector3(4, 1.2, 0.4)
		w.shape = wb
		w.position = p
		sb.add_child(w)
	main.add_child(sb)

func alive_of(team: int) -> Array:
	return Game.I.units.filter(func(u): return is_instance_valid(u) and u is Soldier and u.alive and u.team == team)

var last_us := 0

func _physics_process(_d: float) -> void:
	if main.is_inside_tree(): U.refresh_space()
	return

func _process(delta: float) -> void:
	var now := Time.get_ticks_usec()
	if stress and last_us > 0: frame_us.append(now - last_us)
	last_us = now
	t += delta
	if step == 0 and t > 0.5:
		step = 1
		squads[0].members[0].order_move(Vector3(0, 0, -8))
		for s in squads[0].members: s.order_move(Vector3(0, 0, -8))
		for s in squads[1].members: s.order_move(Vector3(0, 0, 8))
		print("t=%.1f ordered squads to advance" % t)
	if step == 1 and t > 6.0:
		step = 2
		var a = alive_of(1)
		if a.size() > 0:
			var p: Vector3 = a[0].global_position + Vector3(1.5, 0.2, 0)
			for u in Game.I.units: if is_instance_valid(u): u.apply_blast(p, 6.0, 160.0, null)
			Gore.blast(p, 6.0, 160.0)
			print("t=%.1f blast near red soldier" % t)
	if step == 2 and t > 9.0:
		step = 3
		_hit_tests()
	if step == 3 and t > 12.0:
		step = 4
		_drag_revive_tests()
	if step == 4 and t > 16.0:
		step = 5
		_loot_tests()
		_gib_test()
	if step == 5 and t > 22.0:
		step = 6
		_summary("after 22 s fight")
		_joint_check()
		_stress_start()
	if step == 6 and t > 30.0:
		step = 7
		_stress_report()
		Engine.time_scale = 1.0
		get_tree().quit()
	return

func _hit_tests() -> void:
	var a = alive_of(0)
	if a.size() < 3: a = alive_of(1)
	if a.size() < 3:
		print("not enough soldiers for hit tests")
		return
	# leg hits -> bleed
	var s1: Soldier = a[0]
	for i in 3:
		var h := HitInfo.make(s1.global_position + Vector3(0.1, 0.5, 0), Vector3(0, 0, 1), 40.0, null)
		h.part = HitInfo.Part.LLEG; h.pen = 30.0
		s1.take_hit(h)
	print("leg hits: ", s1.status_text(), " | ", s1.body.part_text(HitInfo.Part.LLEG), " downed=", s1.is_downed())
	checks["bleed"] = s1.body.bleeding() or s1.body.hp[HitInfo.Part.LLEG] <= 0.0
	# thorax hits until downed (no armor)
	var s2: Soldier = a[1]
	s2.body.set_armor(0)
	var n := 0
	while s2.alive and not s2.is_downed() and n < 20:
		var h2 := HitInfo.make(s2.global_position + Vector3(0, 1.3, 0), Vector3(0, 0, 1), 30.0, null)
		h2.part = HitInfo.Part.THORAX if n % 2 == 0 else HitInfo.Part.STOMACH
		s2.take_hit(h2)
		n += 1
	print("thorax hits: n=%d alive=%s downed=%s status=%s" % [n, s2.alive, s2.is_downed(), s2.status_text()])
	checks["downed_or_dead"] = s2.is_downed() or not s2.alive
	# armor block test
	var b := BodyHealth.new()
	b.set_armor(5)
	var blocked := 0
	for i in 50:
		var h3 := HitInfo.make(Vector3.ZERO, Vector3.FORWARD, 40.0)
		h3.part = HitInfo.Part.THORAX; h3.pen = 20.0
		if b.apply(h3) == "blocked": blocked += 1
		b.hp[HitInfo.Part.THORAX] = 85.0
		b.dead = false; b.downed = false
	print("class 5 armor vs pen 20: blocked %d/50, durability left %.1f/%.1f" % [blocked, b.armor_dur, b.armor_max])
	checks["armor_blocks"] = blocked > 5
	# big-caliber headshot -> decapitation
	var s3: Soldier = a[2]
	var h4 := HitInfo.make(s3.global_position + Vector3(0, 1.65, 0), Vector3(1, 0, 0), 300.0, null)
	h4.part = HitInfo.Part.HEAD; h4.pen = 60.0
	s3.take_hit(h4)
	if s3.alive:
		var h5 := HitInfo.make(s3.global_position + Vector3(0, 1.65, 0), Vector3(1, 0, 0), 300.0, null)
		h5.part = HitInfo.Part.HEAD; h5.pen = 80.0
		s3.take_hit(h5)
	print("headshot 300 dmg: alive=%s severed_head=%s cause=%s ragdolled=%s" % [s3.alive, s3.seg_severed[Soldier.SEG_HEAD], s3.body.cause, s3.ragdolled])
	checks["death_ragdoll"] = (not s3.alive) and s3.ragdolled
	# arm sever on a living soldier
	var s4: Soldier = null
	for u in alive_of(1):
		if not u.is_downed(): s4 = u
	if s4 != null:
		var tries := 0
		while s4.alive and not s4.seg_severed[Soldier.SEG_UARM_L] and not s4.seg_severed[Soldier.SEG_FARM_L] and tries < 10:
			var h6 := HitInfo.make(s4.sh_l.global_position, Vector3(-1, 0, 0), 250.0, null)
			h6.part = HitInfo.Part.LARM; h6.pen = 60.0
			s4.take_hit(h6)
			tries += 1
		print("arm sever: tries=%d severed=%s alive=%s downed=%s" % [tries, s4.seg_severed[Soldier.SEG_UARM_L] or s4.seg_severed[Soldier.SEG_FARM_L], s4.alive, s4.is_downed()])
		checks["sever_alive"] = s4.seg_severed[Soldier.SEG_UARM_L] or s4.seg_severed[Soldier.SEG_FARM_L]

func _drag_revive_tests() -> void:
	# make a fresh downed soldier next to a medic
	var sq := Squad.new(0)
	var hurt := Soldier.spawn(0, Defs.Role.RIFLEMAN, sq, Vector3(40, 0.05, -40), main)
	var medic := Soldier.spawn(0, Defs.Role.MEDIC, sq, Vector3(41.2, 0.05, -40), main)
	var buddy := Soldier.spawn(0, Defs.Role.RIFLEMAN, sq, Vector3(39, 0.05, -40.5), main)
	hurt.body.set_armor(0)
	hurt.body.hp[HitInfo.Part.THORAX] = 45.0
	var h := HitInfo.make(hurt.global_position + Vector3(0, 1.2, 0), Vector3.FORWARD, 30.0)
	h.part = HitInfo.Part.THORAX
	h.pen = 50.0
	hurt.take_hit(h)
	if hurt.alive and not hurt.is_downed():
		hurt.body._set_downed()
		hurt._enter_downed()
	print("hurt downed=%s alive=%s bleedout=%.0f s" % [hurt.is_downed(), hurt.alive, hurt.body.downed_t])
	if not hurt.is_downed():
		print("could not down test soldier (died), skipping drag/revive")
		return
	buddy.on_possess()
	var ok := buddy.start_drag(hurt)
	var p0 := hurt.global_position
	buddy.move_input(Vector3(-1, 0, 0), false, 0.016)
	print("drag started=%s dragging=%s" % [ok, buddy.dragging == hurt])
	checks["drag_start"] = ok
	await get_tree().create_timer(1.2).timeout
	for i in 30:
		buddy.move_input(Vector3(-1, 0, 0), false, 0.016)
		await get_tree().process_frame
	print("dragged body moved %.2f m (buddy moved too)" % hurt.global_position.distance_to(p0))
	checks["drag_moves"] = hurt.global_position.distance_to(p0) > 0.3
	buddy.stop_drag()
	buddy.on_release()
	medic.global_position = hurt.global_position + Vector3(1.0, 0, 0)
	var started := medic.use_med("medkit", hurt)
	print("medic revive started=%s act=%s" % [started, medic.action()])
	await get_tree().create_timer(8.0).timeout
	print("after revive: hurt downed=%s alive=%s thorax=%.0f status=%s" % [hurt.is_downed(), hurt.alive, hurt.body.hp[HitInfo.Part.THORAX], hurt.status_text()])
	checks["revive"] = hurt.alive and not hurt.is_downed()

func _loot_tests() -> void:
	var dead: Soldier = null
	for u in Game.I.units:
		if is_instance_valid(u) and u is Soldier and not u.alive and u.is_lootable(): dead = u
	var live = alive_of(0)
	if live.is_empty(): live = alive_of(1)
	if dead == null or live.is_empty():
		print("loot test skipped (dead=%s live=%d)" % [dead, live.size()])
		return
	var looter: Soldier = live[0]
	var before := looter.inventory.items().size()
	print("body items: ", dead.inventory.items().map(func(i): return "%s x%d" % [i.name, i.count]))
	var near := Soldier.lootable_near(dead.global_position, 2.5)
	print("lootable_near finds body: ", near == dead)
	var took_w := dead.inventory.take(Inventory.ID_PRIMARY, looter.inventory)
	var n := dead.inventory.take_all(looter.inventory)
	var pickups := get_tree().get_nodes_in_group("lootable").filter(func(x): return x is WeaponPickup)
	print("loot: took weapon=%s take_all stacks=%d looter items %d -> %d, pickups on ground=%d, weapons=%s" % [took_w, n, before, looter.inventory.items().size(), pickups.size(), looter.weapons.map(func(w): return w.w.name)])
	checks["loot"] = took_w or n > 0
	if pickups.size() > 0:
		var p: WeaponPickup = pickups[0]
		var other = alive_of(1)
		if other.size() > 0:
			var ok := p.inventory.take(p.inventory.items()[0].id, other[0].inventory)
			print("pickup taken by red soldier: ", ok)

func _gib_test() -> void:
	var a = alive_of(1)
	if a.is_empty(): a = alive_of(0)
	if a.is_empty(): return
	var s: Soldier = a[a.size() - 1]
	var p := s.global_position + Vector3(0.3, 0.2, 0)
	s.apply_blast(p, 8.0, 600.0, null)
	print("gib test: alive=%s gibbed=%s severed=%s" % [s.alive, s.gibbed, s.seg_severed.count(true)])
	checks["gib"] = s.gibbed or not s.alive
	# AT rocket-like hit on a corpse
	for u in Game.I.units:
		if is_instance_valid(u) and u is Soldier and not u.alive and not u.gibbed and u.ragdolled:
			var h := HitInfo.make(u.global_position + Vector3(0, 0.3, 0), Vector3(1, 0, 0), 160.0)
			h.part = HitInfo.Part.LLEG
			u.take_hit(h)
			print("corpse hit ok, severed segs: ", u.seg_severed.count(true))
			break

func _summary(label: String) -> void:
	var dead := 0
	var downed := 0
	var alive := [0, 0]
	var shots := 0
	var severed := 0
	for u in Game.I.units:
		if not is_instance_valid(u) or not (u is Soldier): continue
		shots += u.shots_fired
		severed += u.seg_severed.count(true)
		if not u.alive: dead += 1
		elif u.is_downed(): downed += 1
		else: alive[u.team] += 1
	print("=== %s ===" % label)
	print("alive blue=%d red=%d downed=%d dead=%d shots=%d ballistic_hits=%d grenades=%d severed_segments=%d" % [alive[0], alive[1], downed, dead, shots, _bal("hits"), _bal("nades"), severed])
	print("gore stats: ", Gore.stats())
	if FX.I.get("counts") != null: print("fx calls: ", FX.I.counts)
	print("checks: ", checks)

func _bal(k: String) -> int:
	var v = Ballistics.I.get(k)
	if v == null and Ballistics.I.get("stats") != null:
		v = Ballistics.I.stats.get("hits_unit" if k == "hits" else k, 0)
	return int(v) if v != null else -1

func _joint_check() -> void:
	for u in Game.I.units:
		if not is_instance_valid(u) or not (u is Soldier) or not u.ragdolled or u.gibbed: continue
		var th = u.rag_bodies[Soldier.SEG_THIGH_L]
		var sh = u.rag_bodies[Soldier.SEG_SHIN_L]
		if th == null or sh == null or not is_instance_valid(th) or not is_instance_valid(sh) or u.seg_severed[Soldier.SEG_SHIN_L]: continue
		var rel: Basis = th.global_basis.inverse() * sh.global_basis
		var e := rel.get_euler()
		var dist: float = th.global_position.distance_to(sh.global_position)
		print("ragdoll knee rel euler (deg) x=%.0f y=%.0f z=%.0f  thigh-shin dist=%.2f (rest 0.44)  chest y=%.2f" % [rad_to_deg(e.x), rad_to_deg(e.y), rad_to_deg(e.z), dist, u.rag_bodies[2].global_position.y if is_instance_valid(u.rag_bodies[2]) else -1.0])
		return

func _stress_start() -> void:
	stress = true
	for team in 2:
		for k in 5:
			var sq := Squad.new(team)
			for i in Defs.SQUAD_LAYOUT.size():
				var x := -60.0 + k * 25.0 + i * 2.0
				var z := -70.0 if team == 0 else 70.0
				var s := Soldier.spawn(team, Defs.SQUAD_LAYOUT[i], sq, Vector3(x, 0.05, z), main)
				s.order_move(Vector3(x, 0, z * 0.2))
	frame_us.clear()
	var n := Game.I.units.filter(func(u): return is_instance_valid(u) and u is Soldier and u.alive).size()
	print("stress: %d live soldiers" % n)

func _stress_report() -> void:
	var tot := 0
	for f in frame_us: tot += f
	var avg := float(tot) / maxf(frame_us.size(), 1.0)
	_summary("after stress run")
	print("stress frames=%d avg real frame time %.0f us (physics x3 time scale + scripts, headless)" % [frame_us.size(), avg])
	print("fps estimate (headless, physics + scripts): %.0f" % Engine.get_frames_per_second())
