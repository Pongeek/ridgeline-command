extends Node
## Career: points, ranks, saving, camo, rank unlocks and the new permanent upgrades in a real battle.
var main: Node
var step := 0
var wait := 0.5
func check(n: String, ok: bool, extra := "") -> void: print("[service] %s = %s %s" % [n, ok, extra])
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
func _process(dt: float) -> void:
	if Game.I == null or HUD.I == null: return
	wait -= dt
	if wait > 0.0: return
	var g := Game.I
	match step:
		0:
			Campaign.reset()
			check("ranks_ordered", range(1, Service.RANKS.size()).all(func(i): return Service.RANKS[i].at > Service.RANKS[i - 1].at))
			check("locked_at_start", Service.rank() == 0 and not Service.has_unlock("Scout jeep"))
			Service.pick_camo(1); check("camo_locked", Service.camo == 0)
			Service.points = 10000; Service.pick_camo(1); check("camo_opens", Service.camo == 1 and SoldierMesh.uniform(0) == Service.CAMOS[1][2] and SoldierMesh.uniform(1) == Defs.TEAM_UNIFORM[1])
			Campaign.credits = 5000
			for id in ["kits", "mags", "builders", "salvage"]: check("buy_" + id, Campaign.buy(id))
			Campaign.save(); Service.points = 0; Service.camo = 0; Campaign._loaded = false; Campaign.load_save()
			check("saved_and_loaded", Service.points == 10000 and Service.camo == 1 and Campaign.level("mags") == 1)
			HUD.I._show_page("upgrades")
			HUD.I.start_battle_from_menu(-1, 0); wait = 0.5
		1:
			var lv: Array = g.units_of(0, Unit.Kind.TANK).filter(func(u): return u is LightVehicle).map(func(u): return u.title)
			check("start_vehicles", lv.has("Jeep") and lv.has("APC"), str(lv))
			var mine: Array = g.units_of(0, Unit.Kind.SOLDIER)
			check("start_engineers", mine.any(func(u): return u.role == Defs.Role.ENGINEER))
			var a = mine.filter(func(u): return u.role == Defs.Role.RIFLEMAN)[0]
			var e = g.units_of(1, Unit.Kind.SOLDIER).filter(func(u): return u.role == Defs.Role.RIFLEMAN)[0]
			check("kit_better_than_enemy", a.inventory.slots[0].mags == e.inventory.slots[0].mags + 1 and a.inventory.frags == e.inventory.frags + 1 and a.inventory.meds.bandage == e.inventory.meds.bandage + 1)
			Service.points = 290; Campaign.credits = 0; Player.I.battle_kills = 3; g.earned = 100; g.end_battle(0)
			check("points_after_win", Service.points == 290 + Service.gain(g.kills[0], true, 0, 3), "%d" % Service.points)
			check("salvage_bonus", Campaign.credits == int((100 + 150) * 1.15), "%d" % Campaign.credits)
			wait = 6.0
		2:
			check("promotion_shown", HUD.I.end_rank.text.contains("Woodland camo"), HUD.I.end_rank.text)
			Campaign.reset(); print("[service] DONE"); get_tree().quit()
	step += 1
