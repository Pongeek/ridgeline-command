extends Node
## Screenshot helper for the core UI (needs a display, e.g. xvfb-run). Saves PNGs to user://core_shots/.
var main: Node
var frame := 0
var shots := 0

var _bak := ""
var _had := false

func _ready() -> void:
	_had = FileAccess.file_exists("user://campaign.json")
	if _had: _bak = FileAccess.get_file_as_string("user://campaign.json")
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://core_shots"))

func _shot(nm: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var p := ProjectSettings.globalize_path("user://core_shots/%s.png" % nm)
	img.save_png(p)
	print("[shot] ", p)

func _process(_dt: float) -> void:
	frame += 1
	var g = Game.I
	if g == null: return
	match frame:
		40: _shot("menu")
		45: HUD.I._show_page("upgrades")
		50: _shot("menu_upgrades")
		55:
			HUD.I.start_battle_from_menu(-1, 1)
			g.supply[0] += 2000
			g.buy(0, Defs.Buy.SQUAD)
			g.buy(0, Defs.Buy.TANK)
		90:
			Commander.I.set_selection(g.units_of(0))
			Commander.I.focus_on(g.rally_point(0), true)
			Commander.I._dist_goal = 60.0
		140: _shot("battle")
		150: Commander.I.start_power(Defs.Power.ARTILLERY)
		170: _shot("battle_power")
		175: Commander.I.cancel_mode(); HUD.I.set_paused(true)
		185: _shot("pause")
		190: HUD.I.set_paused(false); HUD.I._open_settings(false)
		200: _shot("settings")
		205:
			HUD.I.settings_panel.visible = false
			var u = Commander.I._ride_candidate()
			if u != null: Player.I.possess(u)
		260: _shot("fps")
		265:
			if Player.I.active(): Player.I.release()
			g.end_battle(0)
		280:
			_shot("end")
			if _had: FileAccess.open("user://campaign.json", FileAccess.WRITE).store_string(_bak)
			else: DirAccess.remove_absolute(ProjectSettings.globalize_path("user://campaign.json"))
			get_tree().quit()
