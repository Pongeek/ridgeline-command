extends Node
## Radio, families and shouts in a real campaign battle; windowed it also takes pictures.
const OUT := "D:/GAME/Ridgeline Command/RidgelineGodot/shots/"
var bad := 0
var pics := DisplayServer.get_name() != "headless"
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child.call_deferred(load("res://main.tscn").instantiate())
	run()
func ok(n: String, b: bool, d = "") -> void:
	if not b: bad += 1
	print("  %s %s  %s" % ["ok  " if b else "FAIL", n, d])
func secs(t: float) -> void: await get_tree().create_timer(t, true, true).timeout
func shot(n: String) -> void:
	if not pics: return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
func run() -> void:
	CoreIntro.played = true
	while Game.I == null or HUD.I == null or Story.I == null: await get_tree().process_frame
	var g := Game.I
	var clips := 0; var want := 0
	for id in Voice.TAKES:
		for k in Voice.TAKES[id]:
			for v in 2: want += 1; clips += int(Voice.clip("%s_%d_%d" % [id, k, v]) != null)
	var rad: Dictionary = Story.data("radio")
	for ev in rad:
		for k in rad[ev].size(): want += 1; clips += int(Voice.clip("radio_%s_%d" % [ev, k]) != null)
	ok("all recordings are in the game", clips == want, "%d of %d" % [clips, want])
	await secs(0.6)
	HUD.I._show_page("campaign"); await secs(1.0); await shot("s1_brief")
	HUD.I.start_battle_from_menu(0, -1)
	await secs(3.6)
	ok("the miller calls when it starts", Story.I.cards.who == "tomas", Story.I.cards.text)
	await secs(1.6); await shot("s2_radio")
	g.ai = null
	var o := Game.ground_at(World.POINTS[1].x - 20.0, World.POINTS[1].y + 24.0)
	var a := g.spawn_squad(0, o, 0); g.spawn_squad(1, o + Vector3(0, 0, -34), 0)
	Commander.I.focus_on(o, true)
	CoreOrders.move_group(a.members, o + Vector3(0, 0, -20))
	g.points[1].set_owner_now(0)
	for i in 5: await secs(1.5)
	var wait_n := 0
	while Voice.I.said.size() < 3 and wait_n < 14: wait_n += 1; await secs(1.0)
	print("  shouts after %.1f s of fighting" % (7.5 + wait_n))
	await shot("s3_fight")
	ok("soldiers shout", Voice.I.said.size() >= 3, Voice.I.said)
	Story.I._held[1] = 20.0; g.points[1].set_owner_now(0)
	await secs(6.0)
	ok("families walk out of a held village", Story.I.safe > 0, "%d of %d" % [Story.I.safe, Story.I.total])
	ok("the capture was called on the radio", Story.I._said.has("captured"))
	g.end_battle(0); await secs(4.5)
	ok("saved people are kept", int(Campaign.people.get("0", 0)) >= 50, Campaign.people)
	await shot("s4_end")
	print("story_test: ", "all ok" if bad == 0 else "%d FAILED" % bad)
	get_tree().quit()
