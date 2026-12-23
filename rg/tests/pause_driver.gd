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
var bad := 0
func want(n: String, p: bool, s: bool, c: bool) -> void:
	await secs(0.3)
	var H := HUD.I
	var good: bool = H.pause_panel.visible == p and H.settings_panel.visible == s and H.controls_panel.visible == c
	if not good: bad += 1
	print("  ok   " if good else "  FAIL ", n)
func press(t: String, root: Node) -> void:
	for b in root.find_children("*", "", true, false):
		if b is BaseButton and b.is_visible_in_tree() and (("text" in b and b.text == t) or b.find_children("*", "Label", true, false).any(func(l): return l.text == t)): b.pressed.emit(); return
	bad += 1; print("  FAIL no button ", t)
func run() -> void:
	CoreIntro.played = true
	while Game.I == null or HUD.I == null: await get_tree().process_frame
	await secs(1.0)
	var H := HUD.I
	H.start_battle_from_menu(-1, 1); await secs(1.0)
	for riding in [false, true]:
		if riding: Player.I.possess(Game.I.units_of(0).filter(func(u): return u is Soldier)[0]); await secs(0.8)
		var w := "riding: " if riding else "above: "
		H.set_paused(true); await want(w + "paused", true, false, false)
		press("Settings", H.pause_panel); await want(w + "settings alone", false, true, false)
		await shot("pause_settings_%s" % ("fps" if riding else "rts"))
		press("Camera", H.settings_panel); press("Steady", H.settings_panel); await want(w + "camera feel keeps settings open", false, true, false)
		press("Close", H.settings_panel); await want(w + "back to pause", true, false, false)
		press("Controls", H.pause_panel); await want(w + "controls alone", false, false, true)
		H._escape(); await want(w + "escape goes back to pause", true, false, false)
		press("Settings", H.pause_panel); await secs(0.2); H._escape(); await want(w + "escape from settings", true, false, false)
		H._escape(); await want(w + "escape resumes", false, false, false)
		if get_tree().paused: bad += 1; print("  FAIL still paused")
	print("pause_test: ", "all ok" if bad == 0 else "%d FAILED" % bad); get_tree().quit()
