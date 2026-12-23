extends Node
## Core smoke test: boots main.tscn, starts a skirmish, lets both commanders fight ~60 s of game time
## (time_scale x4), buys units, orders moves, calls powers, rides a unit, ends the battle and checks the UI.
## Driver node, started by tests/core_test.gd.

var main: Node
var frame := 0
var phase := 0
var _next_report := 10.0
var _save_backup := ""
var _had_save := false
const SIM_SECONDS := 100.0

func _ready() -> void:
	print("[core_test] boot")
	if FileAccess.file_exists(Campaign.PATH):
		_had_save = true
		_save_backup = FileAccess.get_file_as_string(Campaign.PATH)
	var t0 := Time.get_ticks_msec()
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	print("[core_test] main built in %d ms" % (Time.get_ticks_msec() - t0))

func _count(team: int, kind: int) -> int:
	return Game.I.units_of(team, kind).size()

func _report(tag: String) -> void:
	var g := Game.I
	var pts := []
	for cp in g.points: pts.append("%s:%s%.2f%s" % [cp.point_name, ["-", "B", "R"][cp.owner_team + 1], cp.progress, "!" if cp.contested else ""])
	print("[core_test] %s t=%.1f tickets=%s supply=%s points=%s" % [tag, g.time, str(g.tickets), str(g.supply), " ".join(pts)])
	print("[core_test]    blue: soldiers=%d tanks=%d helis=%d structs=%d | red: soldiers=%d tanks=%d helis=%d structs=%d | queue=%d/%d kills=%s losses=%s fps=%d" % [
		_count(0, Unit.Kind.SOLDIER), _count(0, Unit.Kind.TANK), _count(0, Unit.Kind.HELI), _count(0, Unit.Kind.STRUCTURE),
		_count(1, Unit.Kind.SOLDIER), _count(1, Unit.Kind.TANK), _count(1, Unit.Kind.HELI), _count(1, Unit.Kind.STRUCTURE),
		g.queue[0].size(), g.queue[1].size(), str(g.kills), str(g.losses), Engine.get_frames_per_second()])
	if g.ai != null:
		var line := ""
		for sq in g.ai.squad_goal:
			var mem: Array = sq.alive_members()
			if mem.is_empty(): continue
			var cp = g.points[int(g.ai.squad_goal[sq].point)]
			line += "S%d->%s %dm(%d) " % [sq.id, String(cp.point_name).left(4), int(mem[0].global_position.distance_to(cp.global_position)), mem.size()]
			if g.time >= 99.0: print("[core_test]      S%d leader pos=%s goal=%s has_goal=%s order=%s" % [sq.id, str(mem[0].global_position.snapped(Vector3.ONE)), str(mem[0].move_goal.snapped(Vector3.ONE)), mem[0].has_goal, str(mem[0].get("order_kind"))])
		print("[core_test]    ai squads: ", line)
	for t in g.orders.tasks:
		var h = t.heli
		print("[core_test]    task %s state=%s heli_pos=%s landed=%s aboard=%d soldiers=%d" % [t.kind, t.state, str(h.global_position.snapped(Vector3.ONE)), str(CoreOrders.heli_landed(h)), h.passengers.size(), (t.soldiers as Array).size()])

func _process(_dt: float) -> void:
	if _step(): get_tree().quit()

func _step() -> bool:
	frame += 1
	var g := Game.I
	if g == null:
		if frame > 30:
			print("[core_test] FAIL: Game.I is null")
			return true
		return false
	match phase:
		0:
			if frame < 5: return false
			print("[core_test] menu visible=%s structures=%d points=%d" % [HUD.I.menu.visible, g.units.size(), g.points.size()])
			HUD.I.start_battle_from_menu(-1, 2)
			Engine.time_scale = 4.0
			phase = 1
			_report("start")
		1:
			# player actions
			g.supply[0] += 6000
			print("[core_test] tank before factory=%s (expect false)" % g.buy(0, Defs.Buy.TANK))
			for st in [Structure.SType.FACTORY, Structure.SType.HELIPAD, Structure.SType.DEPOT, Structure.SType.ARMORY, Structure.SType.TOWER]:
				var bp := Game.ground_at((g.base_pos(0) + g.slot_offset(0, g.SLOTS[st][0])).x, (g.base_pos(0) + g.slot_offset(0, g.SLOTS[st][0])).z)
				var why := g.build_block(0, st) + "/" + g.place_block(0, st, bp)
				var ok := g.build_structure(0, st, bp, g.base_yaw(0))
				print("[core_test] build %s=%s %s" % [Structure.NAMES[st], ok, why])
				for x in g.structures[0]:
					if x.progress < 1.0: x._construct(100.0)
			for id in ["ammo", "hull", "airframe", "walls"]: print("[core_test] research %s=%s" % [id, g.start_research(0, id)])
			g.add_xp(0, 260)
			print("[core_test] stars=%d paradrop=%s repair=%s" % [g.stars[0], g.take_perk(0, "paradrop"), g.take_perk(0, "repair")])
			print("[core_test] use paradrop=%s repair=%s pop=%d/%d" % [g.use_power(0, Defs.Power.PARADROP, g.points[0].global_position), g.use_power(0, Defs.Power.REPAIR, g.base_pos(0)), g.pop_used(0), g.pop_cap(0)])
			print("[core_test] buy squad=%s tank=%s heli=%s" % [g.buy(0, Defs.Buy.SQUAD), g.buy(0, Defs.Buy.TANK), g.buy(0, Defs.Buy.GUNSHIP)])
			var mine := g.units_of(0)
			Commander.I.set_selection(mine)
			print("[core_test] selected %d units, cards will show %d groups" % [Commander.I.selection.size(), CoreOrders.groups_of(mine).size()])
			var i := 0
			for sq in g.squads_of(0):
				var cp: CapturePoint = g.points[i % g.points.size()]
				CoreOrders.move_group(sq.alive_members(), cp.global_position)
				i += 1
			for t in g.units_of(0, Unit.Kind.TANK): t.order_move(g.points[1].global_position)
			var ep := g.rally_point(1)
			print("[core_test] artillery=%s recon=%s smoke=%s airstrike=%s" % [
				g.use_power(0, Defs.Power.ARTILLERY, ep), g.use_power(0, Defs.Power.RECON, g.points[1].global_position),
				g.use_power(0, Defs.Power.SMOKE, g.points[0].global_position, Vector3.FORWARD),
				g.use_power(0, Defs.Power.AIRSTRIKE, g.points[2].global_position, Vector3.FORWARD)])
			g.set_rally(0, g.rally_point(0) + g.base_forward(0) * 20.0)
			print("[core_test] rally set=%s" % str(g.rally_override[0] != null))
			Commander.I.start_power(Defs.Power.ARTILLERY)
			print("[core_test] commander placing=%d (expect -1: on cooldown)" % Commander.I.placing_power)
			phase = 2
		2:
			if g.time >= _next_report:
				_next_report += 10.0
				_report("sim")
				# heli insert test once a heli exists
				var helis := g.units_of(0, Unit.Kind.HELI)
				var sqs := g.squads_of(0)
				if g.time > 35.0 and g.time < 46.0 and helis.size() > 0 and g.orders.tasks.is_empty() and sqs.size() > 0:
					var roof := CoreOrders.roof_near(g.points[1].global_position, 60.0)
					g.orders.insert(sqs[sqs.size() - 1].alive_members(), helis[0], roof)
					print("[core_test] heli insert ordered to %s, tasks=%d" % [str(roof), g.orders.tasks.size()])
				if g.time > 25.0 and g.time < 36.0 and Player.I != null:
					var u = Commander.I._ride_candidate()
					if u != null:
						Player.I.possess(u)
						print("[core_test] possess %s -> active=%s fps_hud=%s" % [u.title, Player.I.active(), HUD.I.fps_hud.visible])
				if g.time > 45.0 and g.time < 56.0 and Player.I != null and Player.I.active():
					Player.I.release()
					print("[core_test] released -> active=%s battle_hud=%s" % [Player.I.active(), HUD.I.battle.visible])
			if g.time > 70.0 and not has_meta("reinf"):
				set_meta("reinf", true)
				for sq in g.squads_of(0):
					if not g.squad_missing(sq).is_empty():
						print("[core_test] reinforce squad %d missing=%d can=%s added=%d" % [sq.id, g.squad_missing(sq).size(), g.can_reinforce(sq), g.reinforce(sq)])
			if g.time >= SIM_SECONDS:
				phase = 3
		3:
			_report("final")
			print("[core_test] mouse_over_ui=%s cards=%d msgs=%d events=%d ai_squads=%d" % [HUD.I.mouse_over_ui(), HUD.I.cards_box.get_child_count(), g.messages.size(), g.events.size(), g.squads_of(1).size()])
			g.end_battle(0)
			print("[core_test] end: over=%s winner=%d end_panel=%s credits_earned=%d" % [g.over, g.winner, HUD.I.end_panel.visible, int(g.end_info.get("total", 0))])
			Engine.time_scale = 1.0
			phase = 4
		4:
			if _had_save:
				var f := FileAccess.open(Campaign.PATH, FileAccess.WRITE)
				f.store_string(_save_backup)
			else:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(Campaign.PATH))
			print("[core_test] DONE")
			return true
	return false
