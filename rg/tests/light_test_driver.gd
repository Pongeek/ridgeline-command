extends Node
## Jeep and APC: buying, driving, carrying squads, shooting, taking hits, and the computer player using them.
var main: Node
var step := 0
var wait := 1.0
var jeep
var apc
var sq
var top := {}
var start := {}
var foes: Array = []
var goal: Vector3
var b: Vector3
var f: Vector3
var riders: Array = []
func _ready() -> void:
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
func check(n: String, ok: bool, extra := "") -> void: print("[light] %s = %s %s" % [n, ok, extra])
func rifle(u, n: int, pen := 0.0, dmg := 45.0) -> void:
	for i in n:
		if not u.alive: return
		var h := HitInfo.make(u.global_position + Vector3(0.9, 1.0, 0), Vector3(-1, 0, 0), dmg, null)
		h.pen = 40.0; h.vehicle_pen = pen
		u.take_hit(h)
func _process(dt: float) -> void:
	if Game.I == null or HUD.I == null: return
	for u in [jeep, apc]:
		if is_instance_valid(u): top[u.title] = maxf(top.get(u.title, 0.0), u.speed)
	if top.has("ai") and is_instance_valid(apc): top.ai = maxi(top.ai, apc.passengers.size())
	wait -= dt
	if wait > 0.0: return
	var g := Game.I
	match step:
		0: HUD.I.start_battle_from_menu(-1, 0); g.ai = null; g.supply = [9000, 9000]; wait = 0.3
		1:
			b = g.rally_point(0); f = g.base_forward(0)
			if g.count_of(0, Structure.SType.FACTORY, true) == 0:
				check("needs_factory", not g.buy(0, Defs.Buy.JEEP))
				g.place_structure(0, Structure.SType.FACTORY, g.base_pos(0) + g.slot_offset(0, g.SLOTS[2][0]), g.base_yaw(0))
			var s0: int = g.supply[0]
			check("buy_jeep", g.buy(0, Defs.Buy.JEEP), "cost %d" % (s0 - g.supply[0]))
			check("pop_jeep_apc", g.pop_of(Defs.Buy.JEEP) == 2 and g.pop_of(Defs.Buy.APC) == 4)
			wait = 10.0
		2:
			var made: Array = g.units_of(0, Unit.Kind.TANK).filter(func(u): return u is LightVehicle)
			check("factory_made_jeep", made.size() == 1 and made[0].title == "Jeep")
			jeep = made[0] if not made.is_empty() else g.spawn_tank(0, b, Defs.Buy.JEEP)
			apc = g.spawn_tank(0, b + f * 14.0 + Vector3(18, 0, 0), Defs.Buy.APC)
			sq = g.spawn_squad(0, b + f * 26.0 + Vector3(18, 0, 0), 0)
			for m in sq.members: m.order_stop()
			g.orders.board(sq.members, apc); wait = 12.0
		3:
			check("squad_boards_apc", apc.passengers.size() == 6, "%d aboard" % apc.passengers.size())
			riders = apc.passengers.duplicate()
			start = {j = jeep.global_position, a = apc.global_position}
			goal = Game.ground_at((b + f * 95.0).x, (b + f * 95.0).z)
			apc.order_move(goal); jeep.order_move(goal + Vector3(20, 0, 0)); wait = 20.0
		4:
			check("jeep_drives", jeep.global_position.distance_to(start.j) > 50.0, "%.0f m, top %.1f m/s" % [jeep.global_position.distance_to(start.j), top.Jeep])
			check("apc_drives", apc.global_position.distance_to(start.a) > 45.0, "%.0f m, top %.1f m/s, %.0f m to goal" % [apc.global_position.distance_to(start.a), top.APC, apc.global_position.distance_to(goal)])
			check("apc_drops_squad_at_goal", apc.passengers.is_empty() and riders.all(func(m): return m.vehicle == null and m.visible and m.global_position.distance_to(apc.global_position) < 25.0))
			check("jeep_faster_than_apc", top.Jeep > top.APC)
			# the guns: each against its own unarmed squad, own infantry gone
			for m in riders: m.body.kill("test"); m._kill(null)
			foes = [g.spawn_squad(1, jeep.global_position + f * 60.0, 0).members, g.spawn_squad(1, apc.global_position + f * 60.0 - Vector3(30, 0, 0), 0).members]
			for q in foes:
				for m in q:
					m.order_stop()
					for s in m.inventory.slots:
						if s != null: s.loaded = 0; s.mags = 0
			start = {j = jeep._coax_shots, a = apc._coax_shots}; wait = 14.0
		5:
			var dead := func(q): return q.filter(func(m): return not is_instance_valid(m) or not m.alive or m.is_downed()).size()
			check("jeep_gun_fires", jeep._coax_shots > start.j, "%d shots" % (jeep._coax_shots - start.j))
			check("apc_gun_fires", apc._coax_shots > start.a, "%d shots" % (apc._coax_shots - start.a))
			check("guns_kill", dead.call(foes[0]) + dead.call(foes[1]) >= 4, "%d and %d of 6 down" % [dead.call(foes[0]), dead.call(foes[1])])
			rifle(apc, 60); check("rifles_do_not_stop_apc", apc.alive and apc.hp > apc.max_hp * 0.7, "%d hp of %d" % [apc.hp, apc.max_hp])
			rifle(jeep, 60); check("rifles_stop_jeep", not jeep.alive)
			jeep = g.spawn_tank(0, b + Vector3(-20, 0, 0), Defs.Buy.JEEP)
			apc = g.spawn_tank(0, b + f * 14.0, Defs.Buy.APC)
			sq = g.spawn_squad(0, apc.global_position + Vector3(6, 0, 0), 0)
			for m in sq.members: apc.board(m)
			riders = apc.passengers.duplicate(); wait = 0.6
		6:
			check("full_apc", apc.seats_free() == 0 and riders.size() == 6)
			rifle(apc, 6, 500.0, 260.0)
			check("rocket_kills_apc", not apc.alive); wait = 0.8
		7:
			check("riders_thrown_out", riders.all(func(m): return not is_instance_valid(m) or m.vehicle == null), "%d of 6 alive" % riders.filter(func(m): return is_instance_valid(m) and m.alive).size())
			Player.I.possess(jeep); wait = 0.5
		8:
			check("ride_jeep", Player.I.mode == "tank" and jeep.possessed)
			jeep.fire_coax(true); start = {j = jeep._coax_shots}; wait = 0.0
			for i in 20: jeep.fire_coax(true); jeep._weapons(0.1)
			check("ridden_gun_fires", jeep._coax_shots > start.j)
			# the enemy commander uses APCs
			Player.I.release()
			g.ai = EnemyAI.new(); g.ai.setup(g, 1, 1)
			for u in g.units_of(1, Unit.Kind.SOLDIER): u.body.kill("test"); u._kill(null)
			g.supply[1] = 0
			var ep := g.rally_point(1)
			apc = g.spawn_tank(1, ep, Defs.Buy.APC); sq = g.spawn_squad(1, ep + Vector3(12, 0, 0), 0)
			start = {a = apc.global_position}; top.ai = 0; wait = 30.0
		9:
			check("ai_loads_apc_and_goes", int(top.ai) >= 4 and (not apc.alive or apc.global_position.distance_to(start.a) > 25.0), "%d aboard, moved %.0f m" % [int(top.ai), apc.global_position.distance_to(start.a)])
			print("[light] DONE"); get_tree().quit()
	step += 1
