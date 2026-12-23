extends Node
## Screenshots of the interface: intro, menu pages, battle tabs, end screen, goodbye.
var main: Node
var step := 0
var wait := 1.5
const OUT := "D:/GAME/Ridgeline Command/RidgelineGodot/shots/"
func _ready() -> void:
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
func shot(n: String) -> void: get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
func _process(dt: float) -> void:
	if Game.I == null or HUD.I == null: return
	wait -= dt
	if wait > 0.0: return
	var g := Game.I
	match step:
		0: shot("u1_intro"); wait = 2.75
		1: shot("u2_blast"); wait = 1.6
		2: shot("u3_menu"); HUD.I._show_page("upgrades"); wait = 0.3
		3: shot("u4_hq"); HUD.I.start_battle_from_menu(-1, 1); g.supply[0] = 3000; wait = 0.5
		4:
			for st in [2, 5, 4]:
				var p := Game.ground_at((g.base_pos(0) + g.slot_offset(0, g.SLOTS[st][0])).x, (g.base_pos(0) + g.slot_offset(0, g.SLOTS[st][0])).z)
				g.build_structure(0, st, p, g.base_yaw(0))
			g.buy(0, 0); g.buy(0, 0)
			Commander.I.focus_on(g.base_pos(0), true); Commander.I._dist_goal = 95.0
			Commander.I.set_selection(g.units_of(0)); wait = 6.0
		5: shot("u5_units"); HUD.I.command.show_tab(1); HUD.I.command._hover = HUD.I.command.tiles[4].t; wait = 0.4
		6: shot("u6_build"); HUD.I.command.show_tab(2); g.add_xp(0, 140); wait = 0.7
		7: shot("u7_research"); HUD.I.command.show_tab(4); wait = 0.5
		8: shot("u8_perks"); g.end_battle(0); wait = 3.2
		9: shot("u9_end"); CoreIntro.say_goodbye(self); wait = 1.1
		10: shot("u10_bye"); wait = 9.0
		11: print("[ui] goodbye did not quit"); get_tree().quit()
	step += 1
