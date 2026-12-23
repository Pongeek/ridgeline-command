extends Node
const OUT := "D:/GAME/Ridgeline Command/RidgelineGodot/shots/"
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child.call_deferred(load("res://main.tscn").instantiate())
	run()
func secs(t: float) -> void: await get_tree().create_timer(t, true, false, true).timeout
func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
func run() -> void:
	CoreIntro.played = true
	while Game.I == null or HUD.I == null: await get_tree().process_frame
	await secs(1.0)
	var H := HUD.I
	print("atlas %s, built in %d us" % [IconAtlas.img.get_size(), IconAtlas.build_us])
	IconAtlas.img.save_png(OUT + "v0_atlas.png")
	for pg in ["campaign", "skirmish", "army", "upgrades"]:
		H._show_page(pg); await secs(1.3); await shot("v_" + pg)
		print("%s page %s, needs %s" % [pg, H.menu_page.size, H.menu_page.get_combined_minimum_size()])
	H._open_settings(false); await secs(0.4); await shot("v_set_aim")
	H.settings_panel.queue_free(); H._build_settings(3); H.settings_panel.visible = true; await secs(0.4); await shot("v_set_cam"); CoreSettings.set_feel("Steady"); print("steady: explosion shake ", CoreSettings.blast_shake, " bob ", CoreSettings.bob); CoreSettings.set_feel("Normal")
	H.settings_panel.visible = false
	H.controls_panel.visible = true; await secs(0.3); await shot("v_controls"); H.controls_panel.visible = false
	H.start_battle_from_menu(-1, 1)
	var g := Game.I
	g.supply[0] = 3000
	await secs(1.0)
	var men: Array = g.units_of(0).filter(func(u): return u is Soldier)
	Commander.I.set_selection(men.slice(0, 1)[0].squad.alive_members())
	Commander.I.focus_on(men[0].global_position, true); Commander.I._dist_goal = 80.0
	CoreOrders.move_group(Commander.I.selection, men[0].global_position + Vector3(12, 0, -45), false, true)
	await secs(2.0); await shot("v_orders")
	Commander.I.start_attack(); await secs(0.3); await shot("v_attack")
	Commander.I.attack_mode = false
	Player.I.possess(men[0]); await secs(1.2)
	Player.I.order_mark = Game.ground_at(men[0].global_position.x + 5, men[0].global_position.z - 30); Player.I.order_t = 4.0; Player.I.order_kind = "attack"
	Player.I.popups.append({text = "Headshot", pts = 10, col = Color(1, 0.85, 0.35), t = 2.3, big = true})
	await secs(0.5); await shot("v_fps")
	print("ui2 done"); get_tree().quit()
