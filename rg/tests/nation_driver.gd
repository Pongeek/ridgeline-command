extends Node
var bad := 0
func ok(b: bool, s: String, x := "") -> void:
	print(("  ok   " if b else "  FAIL ") + s + "  " + x)
	if not b: bad += 1
func _ready() -> void:
	Campaign.pending = {mission = -1, diff = 1}
	get_tree().root.add_child(load("res://main.tscn").instantiate())
	await get_tree().create_timer(0.5).timeout
	var g := Game.I
	g.ai = null
	for i in 40:
		await get_tree().process_frame
		if g.started: break
	g.ai = null
	ok(Nations.team[1] == "russia", "skirmish enemy", str(Nations.team))
	for u in g.units.duplicate():
		if u.kind != Unit.Kind.STRUCTURE: u.queue_free(); u.alive = false
	await get_tree().physics_frame
	var part := int(OS.get_environment("PART"))
	for ni in range(part, Nations.LIST.size(), 5):
		var n: Dictionary = Nations.LIST[ni]
		Nations.apply(n.id, "meridian" if n.id != "meridian" else "usa", randi() % 5, randi() % 5)
		g.over = false; g.supply = [9000, 9000]; g.tickets = [900, 900]; g.shields.clear()
		for k in 7: g.power_cd[0][k] = 0.0; g.power_cd[1][k] = 0.0
		var sq := g.spawn_squad(0, Vector3(-40, 0, 30), Defs.Buy.SPECIAL)
		var tk = g.spawn_tank(0, Vector3(-60, 0, 40))
		var hl = g.spawn_heli(0, Vector3(-80, 0, 60))
		ok(sq.members.size() == n.sf.roles.size() and sq.members[0].rank >= 2, "%s: %s, %s, %s" % [n.name, sq.label(), tk.title, hl.title], "hp %d arm %.2f rel %.2f fwd %.1f / heli %d  rifle %s" % [tk.max_hp, tk.armor_mult, tk.reload_mult, tk.MAX_FWD, hl.max_hp, sq.members[0].inventory.slots[0].w.name])
		# airstrike on a squad standing still
		for k in [Defs.Power.AIRSTRIKE, Defs.Power.SIGNATURE]:
			var c := g.ground_at(120, 40 if k == 1 else -60)
			var foe := g.spawn_squad(1, c)
			var ft = g.spawn_tank(1, c + Vector3(9, 0, 0))
			if k == Defs.Power.SIGNATURE and n.sign in ["rally", "charge", "vanish", "shield"]: c = sq.members[0].global_position
			for m in foe.members + [ft]: m.spotted_t = 60.0; m.spotted = true; m.set_physics_process(k == 1 and n.strike == "fire")
			ft.hp = ft.max_hp
			var burnt := [0]
			if k == 1 and n.strike == "fire":
				for m in foe.members: m.order_stop(); m.set_meta("b", true)
				_watch(foe.members, burnt)
			var before := g.units_of(0).size()
			ok(g.use_power(0, k, c, Vector3(0, 0, 1)), "  calls %s" % Nations.power_name(0, k))
			if k == Defs.Power.SIGNATURE and n.sign == "shield":
				await get_tree().create_timer(1.0).timeout
				ok(g.intercept(1, c), "  shield stops an enemy shell"); ok(not g.intercept(0, c), "  shield lets ours through")
			await get_tree().create_timer(13.0 if k == 6 and n.sign in ["drones", "gunship", "creep", "rockets"] else 9.0).timeout
			var dead := foe.members.filter(func(m): return not is_instance_valid(m) or not m.alive or m.is_downed()).size()
			if k == 1 or n.sign in ["rockets", "drones", "gunship", "precise", "creep"]: ok(dead > 0 or burnt[0] > 0 or not ft.alive or ft.hp < ft.max_hp, "  hurts them", "%d of 6 down, %d burning, tank %d%%" % [dead, burnt[0], int(100 * ft.hp / ft.max_hp)])
			elif n.sign == "blackout": ok(ft.stun_until > 0, "  tank stunned")
			elif n.sign in ["commando", "mobilise"]: ok(g.units_of(0).size() > before + 3, "  reinforcements")
			elif n.sign == "vanish": ok(sq.members[0].hide_until > 0 or not sq.members[0].alive, "  hidden")
			elif n.sign == "rally": ok(sq.members[0].boost_until > 0, "  boosted")
			elif n.sign == "charge": ok(tk.boost_until > 0 or tk.global_position.distance_to(c) > 50, "  tank boosted")
			for u in g.units.duplicate():
				if is_instance_valid(u) and u.team == 1 and u.kind != Unit.Kind.STRUCTURE and u.alive: u.alive = false; u.queue_free()
		for u in g.units.duplicate():
			if is_instance_valid(u) and u.kind != Unit.Kind.STRUCTURE and u.alive: u.alive = false; u.queue_free()
		await get_tree().create_timer(0.3).timeout
	print("nation_test: ", "all ok" if bad == 0 else "%d FAILED" % bad)
	get_tree().quit()

func _watch(l: Array, out: Array) -> void:
	for i in 80:
		await get_tree().create_timer(0.1).timeout
		for m in l:
			if is_instance_valid(m) and m.burn_t > 0.0 and m.has_meta("b"): m.remove_meta("b"); out[0] += 1
