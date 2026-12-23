extends Node
## Every specialist does its job: weapons fire, mortars hit without sight, engineers repair and speed up building.
var main: Node
var step := 0
var wait := 1.0
var squads := {}
var foes: Array = []
var tank
var dep
var hp0 := 0.0
var spent := {}
var duel: Array = []
func duel_shots() -> int: return duel[0].shots_fired if is_instance_valid(duel[0]) else 0
func _one(t: int, r: int, p: Vector3):
	var s = Soldier.spawn(t, r, Squad.new(t), World.ground(p.x, p.z) + Vector3(0, 0.3, 0), Game.I.units_root)
	Game.I.add_unit(s)
	return s
func _ready() -> void:
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
func check(n: String, ok: bool, extra := "") -> void: print("[roles] %s = %s %s" % [n, ok, extra])
func _process(dt: float) -> void:
	if Game.I == null or HUD.I == null: return
	wait -= dt
	if wait > 0.0: return
	var g := Game.I
	match step:
		0: HUD.I.start_battle_from_menu(-1, 0); g.ai = null; g.supply = [9000, 0]; wait = 0.3
		1:
			check("assault_locked_without_armory", not g.buy(0, Defs.Buy.ASSAULT))
			g.place_structure(0, Structure.SType.ARMORY, g.base_pos(0) + g.slot_offset(0, g.SLOTS[5][0]), g.base_yaw(0))
			for k in [3, 4, 5, 6]: check("buy_%s" % Defs.buy_name(k), g.buy(0, k)) if g.pop_used(0) + g.pop_of(k) <= g.pop_cap(0) else check("cap_blocks_%s" % Defs.buy_name(k), true)
			g.queue[0].clear()
			var b := g.rally_point(0)
			var f := g.base_forward(0)
			squads[3] = g.spawn_squad(0, b + f * 20.0, 3)
			squads[4] = g.spawn_squad(0, b + f * 6.0 + Vector3(30, 0, 0), 4)
			squads[6] = g.spawn_squad(0, b - f * 6.0 - Vector3(30, 0, 0), 6)
			var e := g.spawn_squad(1, b + f * 48.0, 0)
			foes = e.members.duplicate()
			foes.append_array(g.spawn_squad(1, b + f * 125.0, 0).members)
			for m in foes: m.order_stop()
			tank = g.units_of(0, Unit.Kind.TANK)[0]
			tank.hp = tank.max_hp * 0.5; hp0 = tank.hp
			squads[5] = g.spawn_squad(0, tank.global_position + Vector3(9, 0, 0), 5)
			for q in [3, 4, 5, 6]:
				for m in squads[q].members: spent[m] = [m.role, m.shots_fired]
			# a duel away from the battle: one flamethrower soldier, one enemy with an empty gun 26 m away
			var dp := b - f * 25.0 + Vector3(75, 0, 0)
			duel = [_one(0, Defs.Role.FLAMER, dp), _one(1, Defs.Role.RIFLEMAN, dp + f * 26.0)]
			for s in duel[1].inventory.slots:
				if s != null: s.loaded = 0; s.mags = 0
			duel[1].inventory.frags = 0
			wait = 24.0
		2:
			check("flamer_closes_in_and_burns", duel_shots() > 0 and (not is_instance_valid(duel[1]) or not duel[1].alive), "shots %d" % duel_shots())
			var fired := {}
			for m in spent:
				if spent[m][0] == Defs.Role.FLAMER: print("[roles] flamer: ", "gone" if not is_instance_valid(m) else "alive=%s downed=%s cause=%s hp=%d moved to %.0f m from the nearest enemy, task=%s" % [m.alive, m.body.downed, m.body.cause, m.body.total(), foes.map(func(x): return x.global_position.distance_to(m.global_position) if is_instance_valid(x) else 999.0).min(), m._task])
			for m in spent:
				if is_instance_valid(m): fired[spent[m][0]] = int(fired.get(spent[m][0], 0)) + m.shots_fired
			for r in [Defs.Role.BREACHER, Defs.Role.GRENADIER, Defs.Role.SNIPER, Defs.Role.MORTAR]: check("%s_fired" % Defs.role_name(r), int(fired.get(r, 0)) > 0, "shots %d" % int(fired.get(r, 0)))
			check("mortar_shells", squads[6].members.filter(func(m): return is_instance_valid(m) and m.role == Defs.Role.MORTAR and m.inventory.slots[Inventory.SLOT_LAUNCHER].total() < 25).size() > 0)
			check("engineers_repaired_tank", tank.alive and tank.hp > hp0 + 20.0, "%d to %d" % [hp0, tank.hp])
			check("enemies_killed", foes.filter(func(x): return not is_instance_valid(x) or not x.alive).size() > 0, "%d of %d" % [foes.filter(func(x): return not is_instance_valid(x) or not x.alive).size(), foes.size()])
			for m in foes:
				if is_instance_valid(m) and m.alive: m.body.kill("test"); m._kill(null)
			var p := g.base_pos(0) + g.slot_offset(0, g.SLOTS[4][0])
			dep = g.place_structure(0, 4, p, g.base_yaw(0)); dep.start_construction(40.0)
			for m in squads[5].alive_members():
				m.order_stop()
				m.global_position = Game.ground_at(p.x + 7.5, p.z + randf_range(-2, 2)) + Vector3(0, 0.3, 0)
			wait = 8.0
		3:
			check("engineers_speed_building", dep.progress > 0.3, "%.2f after 8 s of 40" % dep.progress)
			print("[roles] DONE"); get_tree().quit()
	step += 1
