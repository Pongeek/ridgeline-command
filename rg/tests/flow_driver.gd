extends Node
## The real start: menu -> another country and enemy -> the scene rebuilds itself and the battle runs with them.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	run()
func run() -> void:
	CoreIntro.played = true
	var old := [CoreSettings.nation, CoreSettings.foe, CoreSettings.gear, CoreSettings.weather, CoreSettings.battle_len]
	get_tree().change_scene_to_file.call_deferred("res://main.tscn")
	while Game.I == null or HUD.I == null: await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	CoreSettings.nation = "japan"; CoreSettings.foe = "poland"; CoreSettings.gear = 1; CoreSettings.weather = 3
	var a := Game.I
	HUD.I.start_battle_from_menu(-1, 2)
	var t := 0
	while (Game.I == null or Game.I == a or not Game.I.started) and t < 900: t += 1; await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	var good: bool = Game.I != a and Game.I.started and Nations.team == ["japan", "poland"] and Nations.gear[0] == 1 and CoreSettings.sky() == 3 and Defs.TEAM_NAMES[1] == "Poland"
	print("flow_test: ", "all ok" if good else "FAILED %s %s %s" % [Nations.team, Nations.gear, Game.I.started])
	CoreSettings.nation = old[0]; CoreSettings.foe = old[1]; CoreSettings.gear = old[2]; CoreSettings.weather = old[3]
	CoreSettings.save_cfg()
	get_tree().quit()
