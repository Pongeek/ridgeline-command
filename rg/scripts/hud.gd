class_name HUD
extends CanvasLayer
## OWNER: core agent. All UI except the loot screen: main menu (campaign, skirmish, HQ upgrades, settings),
## battle HUD (tickets, points, supply, buy + power buttons, unit cards, orders, messages, minimap),
## first-person HUD (CoreFpsHud), command overlay (CoreOverlay), pause menu, end screen.
## Real Control nodes with a dark military theme (CoreUI.theme()).

static var I: HUD
var paused := false
var loot_open := false          # combat's loot screen sets this while open
var blockers: Array = []        # Controls that swallow world clicks while visible

var root: Control               # scaled UI (panels, menus)
var raw: Control                # unscaled screen-space layer (overlay, first-person HUD)
var ui_scale := 1.0
var overlay: CoreOverlay
var fps_hud: CoreFpsHud
# menu
var menu: Control
var menu_page: PanelContainer
var pages := {}
var menu_stats: Label
var _sel_mission := 0
var _sel_diff := 1
var _mission_btns: Array = []
var _quote: Quote
var _mission_info: Label
var _mission_title: Label
var _mission_start: Button
var _diff_btns: Array = []
var _diff_info: Label
var _upg_box: VBoxContainer
var _upg_credits: Label
# battle
var battle: Control
var top_bar: TopBar
var speed_btns: Array = []
var fps_lbl: Label
var msg_box: VBoxContainer
var minimap: CoreMinimap
var cards_box: HFlowContainer
var sel_hint: Label
var order_row: HBoxContainer
var mini_top: TopBar            # compact score line in first person
var command: CoreCommand
var res_bar: CoreCommand.ResBar
var banner: CoreCommand.Banner
var menu_left: Control
var _forces: VBoxContainer
var end_letters: BlockUI.Letters
var _end_t := -1.0
var _end_rows: Array = []
# popups
var settings_panel: PanelContainer
var controls_panel: PanelContainer
var pause_panel: PanelContainer
var end_panel: PanelContainer
var end_title: Label
var end_stats: Label
var end_next: Button
var _cards_t := 0.0
var _msg_seen := 0
var _settings_from_pause := false

func _init() -> void:
	I = self

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	# unscaled layer for things drawn in screen pixels (3D-projected overlay, first-person HUD)
	raw = Control.new()
	raw.name = "RawRoot"
	raw.theme = CoreUI.theme()
	raw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(raw)
	raw.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay = CoreOverlay.new()
	raw.add_child(overlay)
	fps_hud = CoreFpsHud.new()
	raw.add_child(fps_hud)
	# panels and menus: laid out for 1080p and scaled to the window height
	root = Control.new()
	root.name = "UIRoot"
	root.theme = CoreUI.theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_on_resize()
	get_viewport().size_changed.connect(_on_resize)
	_build_battle()
	_build_menu()
	_build_settings()
	_build_controls()
	_build_pause()
	_build_end()
	menu.visible = false
	battle.visible = false
	if Game.I != null:
		Game.I.message.connect(_on_message)
		Game.I.unlocked.connect(func(a, b): banner.push(a, b))
	if DisplayServer.get_name() != "headless": get_tree().auto_accept_quit = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and DisplayServer.get_name() != "headless": CoreIntro.say_goodbye(self)

## Scale the 1080p layout to the window (0.6x .. 2x).
func _on_resize() -> void:
	var vs := get_viewport().get_visible_rect().size
	ui_scale = clampf(vs.y / 1080.0, 0.6, 2.0)
	if vs.x / ui_scale < 1500.0: ui_scale = clampf(vs.x / 1500.0, 0.5, 2.0)   # narrow windows
	root.scale = Vector2(ui_scale, ui_scale)
	root.position = Vector2.ZERO
	root.size = vs / ui_scale
	fps_hud.set_anchors_preset(Control.PRESET_TOP_LEFT)
	fps_hud.scale = root.scale
	fps_hud.position = Vector2.ZERO
	fps_hud.size = root.size

# ================================================================== public
func mouse_over_ui() -> bool:
	if paused or loot_open: return true
	if menu != null and menu.visible: return true
	if end_panel != null and end_panel.visible: return true
	for n in get_tree().get_nodes_in_group("modal_ui"):
		if n is CanvasItem and n.is_visible_in_tree(): return true
	var m := root.get_global_mouse_position()
	for c in blockers:
		if is_instance_valid(c) and c.is_visible_in_tree() and c.get_global_rect().has_point(m): return true
	return false

func show_menu() -> void:
	menu.visible = true
	battle.visible = false
	_show_page("campaign")
	_refresh_stats()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func on_battle_started() -> void:
	menu.visible = false
	battle.visible = true
	end_panel.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func show_end(info: Dictionary) -> void:
	pause_panel.visible = false
	paused = false
	end_panel.visible = true
	var won: bool = info.get("won", false)
	end_letters.setup("VICTORY" if won else "DEFEAT", 12.0, BlockUI.OCHRE if won else BlockUI.RUST)
	var t := int(info.get("time", 0.0))
	var tk: Array = info.get("tickets", [0, 0])
	end_title.text = "%d:%02d in battle, tickets %d to %d" % [t / 60, t % 60, tk[0], tk[1]]
	if Story.I != null: end_title.text += "\n" + Story.I.epilogue(won)
	var vals := [["Enemy losses", info.get("kills", [0, 0])[0], ""], ["Our losses", info.get("losses", [0, 0])[0], ""],
		["Earned fighting", int(info.get("earned", 0)), "+"], ["Victory bonus", int(info.get("reward", 0)), "+"], ["Total credits", int(info.get("total", 0)), "+"]]
	for i in vals.size():
		_end_rows[i].name.text = vals[i][0]
		_end_rows[i].to = int(vals[i][1])
		_end_rows[i].pre = vals[i][2]
		_end_rows[i].last = 0
		_end_rows[i].num.text = ""
	_end_t = 0.0
	_end_sp = info.get("service", [Service.points, Service.points])
	_end_rank_n = Service.rank_for(_end_sp[0])
	_show_rank(_end_sp[0])
	end_stats.text = "You now have %d credits to spend in Headquarters.%s" % [Campaign.credits, "" if won else " A defeat keeps half of what you earned."]
	var m := int(info.get("mission", -1))
	end_next.visible = won and m >= 0 and m + 1 < Campaign.MISSIONS.size()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func set_paused(b: bool) -> void:
	paused = b
	get_tree().paused = b
	pause_panel.visible = b
	if not b:
		settings_panel.visible = false
		controls_panel.visible = false
		if Player.I != null and Player.I.active(): Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# ================================================================== frame
func _process(dt: float) -> void:
	if Inp.pressed(KEY_ESCAPE): _escape()
	# the pause menu steps aside while settings or controls are open, and returns when they close
	pause_panel.visible = paused and not settings_panel.visible and not controls_panel.visible
	var g := Game.I
	if g == null: return
	var riding := Player.I != null and Player.I.active()
	var in_battle := g.started and not menu.visible
	battle.visible = in_battle and not riding and not end_panel.visible
	fps_hud.visible = in_battle and riding and not end_panel.visible
	overlay.visible = in_battle and not riding
	mini_top.visible = in_battle and riding
	if fps_lbl != null:
		fps_lbl.visible = CoreSettings.show_fps
		fps_lbl.text = "%d FPS" % Engine.get_frames_per_second()
	if not in_battle: return
	_update_top(g)
	if riding: mini_top.queue_redraw()
	_update_messages(g)
	_cards_t -= dt
	if _cards_t <= 0.0:
		_cards_t = 0.25
		_rebuild_cards()

func _escape() -> void:
	if loot_open: return
	if settings_panel.visible:
		settings_panel.visible = false
		return
	if controls_panel.visible:
		controls_panel.visible = false
		return
	if menu.visible:
		_show_page("campaign")
		return
	if end_panel.visible: return
	if Game.I == null or not Game.I.started: return
	if not paused and Commander.I != null and Commander.I.active() and Commander.I.cancel_mode(): return
	set_paused(not paused)

# ================================================================== battle HUD build
func _block(c: Control) -> Control:
	blockers.append(c)
	return c

func _build_battle() -> void:
	battle = Control.new()
	battle.name = "Battle"
	battle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(battle)
	battle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# --- top centre: tickets + points
	var tp := CoreUI.panel(battle, BlockUI.Slab.make(CoreUI.BG, 5.0, 8.0))
	_place(tp, Vector2(0.5, 0), Vector2(-360, 0), Vector2(720, 86))
	_block(tp)
	top_bar = TopBar.new()
	top_bar.custom_minimum_size = Vector2(700, 66)
	tp.add_child(top_bar)
	mini_top = TopBar.new()
	root.add_child(mini_top)
	_place(mini_top, Vector2(0.5, 0), Vector2(-350, 6), Vector2(700, 66))
	mini_top.visible = false
	# --- top left: supply, unit limit, command rank
	var sp := CoreUI.panel(battle, BlockUI.Slab.make(CoreUI.BG, 5.0, 10.0))
	sp.position = Vector2(0, 0)
	_block(sp)
	res_bar = CoreCommand.ResBar.new()
	res_bar.custom_minimum_size = Vector2(560, 62)
	sp.add_child(res_bar)
	banner = CoreCommand.Banner.new()
	root.add_child(banner)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(banner, Vector2(0.5, 0), Vector2(-500, 112), Vector2(1000, 100))
	# --- top right: fps + menu
	var tr := CoreUI.hbox(battle, 8)
	_place(tr, Vector2(1, 0), Vector2(-500, 12), Vector2(490, 34))
	tr.alignment = BoxContainer.ALIGNMENT_END
	fps_lbl = CoreUI.outline(CoreUI.label(tr, "", 14, CoreUI.DIM))
	for s in Game.SPEEDS:
		var sbt := CoreUI.button(tr, "x" + str(s).trim_suffix(".0"), func(): Game.I.set_speed(s), Vector2(46, 32), 14)
		sbt.toggle_mode = true
		sbt.set_meta("s", s)
		speed_btns.append(_block(sbt))
	_block(CoreUI.button(tr, "Menu", func(): set_paused(true), Vector2(80, 32)))
	# --- messages
	msg_box = CoreUI.vbox(battle, 2)
	msg_box.position = Vector2(14, 120)
	msg_box.size = Vector2(560, 220)
	# --- minimap (bottom left)
	var mp := CoreUI.panel(battle, CoreUI.sb(CoreUI.BG, CoreUI.EDGE, 1, 3, 6.0))
	_place(mp, Vector2(0, 1), Vector2(12, -298), Vector2(286, 286))
	_block(mp)
	minimap = CoreMinimap.new()
	minimap.custom_minimum_size = Vector2(272, 272)
	mp.add_child(minimap)
	# --- selection (bottom centre)
	var sel := CoreUI.panel(battle)
	_place(sel, Vector2(0.5, 1), Vector2(-540, -178), Vector2(840, 166))
	_block(sel)
	var selv := CoreUI.vbox(sel, 6)
	order_row = CoreUI.hbox(selv, 6)
	CoreUI.block_button(order_row, "Attack [G]", func(): Commander.I.start_attack(), Vector2(110, 28), 13, BlockUI.RUST)
	CoreUI.button(order_row, "Stop [H]", func(): CoreOrders.stop(Commander.I.selection), Vector2(0, 28), 13)
	CoreUI.button(order_row, "Retreat [R]", func(): CoreOrders.retreat(Commander.I.selection), Vector2(0, 28), 13)
	CoreUI.button(order_row, "Sandbags [B]", func(): Commander.I.build_sandbags(), Vector2(0, 28), 13)
	CoreUI.button(order_row, "Reinforce [T]", func(): Commander.I.reinforce_selected(), Vector2(0, 28), 13)
	CoreUI.button(order_row, "Ride [F]", _ride_selected, Vector2(0, 28), 13)
	CoreUI.button(order_row, "Focus [Space]", func(): Commander.I.focus_on(CoreOrders.centroid(Commander.I.selection)), Vector2(0, 28), 13)
	sel_hint = CoreUI.label(order_row, "", 12, CoreUI.DIM)
	sel_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sel_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(780, 96)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	selv.add_child(sc)
	cards_box = HFlowContainer.new()
	cards_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards_box.add_theme_constant_override("h_separation", 6)
	cards_box.add_theme_constant_override("v_separation", 6)
	sc.add_child(cards_box)
	# --- command (bottom right)
	command = CoreCommand.new()
	battle.add_child(command)
	_place(command, Vector2(1, 1), Vector2(-496, -318), Vector2(484, 306))

func _ride_selected() -> void:
	if Commander.I == null or Player.I == null: return
	for u in Commander.I.selection:
		if is_instance_valid(u) and u.alive and u.kind != Unit.Kind.STRUCTURE:
			var t = u
			if t.get("vehicle") != null and is_instance_valid(t.vehicle): t = t.vehicle
			Player.I.possess(t)
			Player.I.switch_frame = Engine.get_process_frames()
			return

# ================================================================== battle HUD update
func _update_top(g: Game) -> void:
	top_bar.queue_redraw()
	for b in speed_btns: b.set_pressed_no_signal(b.get_meta("s") == g.speed)
	if _end_t >= 0.0: _tick_end()

func _on_message(text: String, color: Color) -> void:
	if msg_box == null: return
	var l := CoreUI.outline(CoreUI.label(msg_box, text, 15, color), 4)
	l.set_meta("born", Time.get_ticks_msec())
	while msg_box.get_child_count() > 8:
		var c := msg_box.get_child(0)
		msg_box.remove_child(c)
		c.queue_free()

func _update_messages(_g: Game) -> void:
	var now := Time.get_ticks_msec()
	for c in msg_box.get_children():
		var age := (now - int(c.get_meta("born", now))) / 1000.0
		var a := clampf(1.0 - (age - 9.0) / 2.0, 0.0, 1.0)
		c.modulate.a = a
		if a <= 0.0:
			msg_box.remove_child(c)
			c.queue_free()
	# in first person the message feed sits under the compact score line
	var riding := Player.I != null and Player.I.active()
	if riding and msg_box.get_parent() != root:
		msg_box.reparent(root)
		msg_box.position = Vector2(14, 60)
	elif not riding and msg_box.get_parent() != battle:
		msg_box.reparent(battle)
		msg_box.position = Vector2(14, 120)

func _rebuild_cards() -> void:
	for c in cards_box.get_children():
		cards_box.remove_child(c)
		c.queue_free()
	var cmd := Commander.I
	if cmd == null: return
	var groups := CoreOrders.groups_of(cmd.selection)
	for u in cmd.selection:
		if is_instance_valid(u) and u.alive and u.kind == Unit.Kind.STRUCTURE: groups.append([u])
	var n := 0
	for gr in groups:
		if n >= 14: break
		var card := Card.new()
		card.setup(gr)
		cards_box.add_child(card)
		n += 1
	if groups.is_empty():
		sel_hint.text = "Nothing selected"
	else:
		var cnt := 0
		for gr in groups: cnt += (gr as Array).size()
		sel_hint.text = "%d selected" % cnt

# ================================================================== menu
func _build_menu() -> void:
	menu = Control.new()
	menu.name = "Menu"
	menu.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# the battlefield stays visible; only the left side darkens enough to read
	var gr := Gradient.new()
	gr.colors = PackedColorArray([Color(BlockUI.STEEL.darkened(0.3), 0.92), Color(BlockUI.STEEL.darkened(0.3), 0.0)])
	var gt := GradientTexture2D.new()
	gt.gradient = gr
	var shade := TextureRect.new()
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_left = Control.new()
	menu_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(menu_left)
	var logo := BlockUI.Letters.new().setup("RIDGELINE", 9.0, BlockUI.OCHRE)
	logo.position = Vector2(64, 72)
	menu_left.add_child(logo)
	var l2 := BlockUI.Letters.new().setup("COMMAND", 5.0, BlockUI.BONE)
	l2.position = Vector2(64, 154)
	menu_left.add_child(l2)
	var tag := CoreUI.label(menu_left, "Command from above. Fight from inside.", 18)
	tag.position = Vector2(64, 206)
	var lv := CoreUI.vbox(menu_left, 10)
	lv.position = Vector2(64, 268)
	_nav["campaign"] = CoreUI.block_button(lv, "Campaign", func(): _show_page("campaign"))
	_nav["skirmish"] = CoreUI.block_button(lv, "Skirmish", func(): _show_page("skirmish"))
	_nav["army"] = CoreUI.block_button(lv, "Your army", func(): _show_page("army"))
	_nav["upgrades"] = CoreUI.block_button(lv, "Headquarters", func(): _show_page("upgrades"))
	CoreUI.block_button(lv, "Settings", func(): _open_settings(false))
	CoreUI.block_button(lv, "Controls", func(): controls_panel.visible = true)
	CoreUI.block_button(lv, "Quit", func(): CoreIntro.say_goodbye(self))
	menu_stats = CoreUI.label(menu_left, "", 16, CoreUI.TEXT)
	menu_stats.position = Vector2(64, 772)
	menu_page = CoreUI.panel(menu, BlockUI.Slab.make(CoreUI.BG, 9.0, 28.0))
	menu_page.position = Vector2(610, 72)
	menu_page.size = Vector2(960, 860)
	menu_page.custom_minimum_size = Vector2(960, 860)
	_build_campaign_page()
	_build_skirmish_page()
	_build_army_page()
	_build_upgrades_page()

## After the intro blast: the menu slides in from the side.
func menu_enter() -> void:
	menu_left.position.x = -520.0
	menu_page.position.y = 1200.0
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(menu_left, "position:x", 0.0, 0.5)
	tw.tween_property(menu_page, "position:y", 72.0, 0.55).set_delay(0.12)
	tw.chain().tween_callback(func(): menu_enter_done = true)

func _refresh_stats() -> void:
	menu_stats.text = "%d credits\n%d battles, %d won\n%d kills" % [Campaign.credits, Campaign.battles, Campaign.wins, Campaign.total_kills] + ("\n%d people brought to safety" % Story.saved_total() if Story.saved_total() > 0 else "")

var _page_now := ""
var _nav := {}
var menu_enter_done := false
func _show_page(nm: String) -> void:
	for k in pages: pages[k].visible = k == nm
	for k in _nav: _nav[k].add_theme_stylebox_override("normal", BlockUI.Slab.make(BlockUI.OCHRE if k == nm else BlockUI.BONE, 7.0, 18.0))
	if nm == "campaign": _select_mission(clampi(_sel_mission, 0, Campaign.unlocked - 1))
	if nm == "upgrades": _rebuild_upgrades()
	if nm == "skirmish":
		_select_diff(_sel_diff)
		_show_foe()
	if nm == "army": _show_army()
	if menu_enter_done and nm != _page_now:
		# the board drops into place like a slab of concrete
		menu_page.pivot_offset = Vector2(0, 60)
		menu_page.rotation = 0.012
		menu_page.position.y = 40.0
		var tw := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(menu_page, "position:y", 72.0, 0.28)
		tw.tween_property(menu_page, "rotation", 0.0, 0.32)
	_page_now = nm
	_refresh_stats()

func _build_campaign_page() -> void:
	var p := CoreUI.vbox(menu_page, 10)
	pages["campaign"] = p
	CoreUI.heading(p, "Campaign", 40)
	var h := CoreUI.hbox(p, 18)
	var lst := CoreUI.vbox(h, 6)
	lst.custom_minimum_size = Vector2(270, 0)
	for i in Campaign.MISSIONS.size():
		var ii := i
		var b := CoreUI.button(lst, "", func(): _select_mission(ii), Vector2(270, 60), 19)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_mission_btns.append(b)
	var det := CoreUI.vbox(h, 10)
	det.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mission_title = CoreUI.heading(det, "", 30, CoreUI.TEXT)
	_quote = Quote.new()
	det.add_child(_quote)
	_mission_info = CoreUI.label(det, "", 15, CoreUI.TEXT)
	_mission_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mission_info.custom_minimum_size = Vector2(490, 110)
	_mission_info.add_theme_font_size_override("font_size", 18)
	_forces = CoreUI.vbox(det, 8)
	_forces.custom_minimum_size = Vector2(490, 330)
	_mission_start = CoreUI.block_button(det, "Start mission", func(): start_battle_from_menu(_sel_mission, -1), Vector2(280, 60), 26, BlockUI.OCHRE)

func _select_mission(i: int) -> void:
	_sel_mission = i
	for k in _mission_btns.size():
		var b: Button = _mission_btns[k]
		var md: Dictionary = Campaign.MISSIONS[k]
		var lock := k >= Campaign.unlocked
		var done: bool = Campaign.completed.has(k)
		b.text = "%d.  %s%s" % [k + 1, md.name, "   (locked)" if lock else ("   - won" if done else "")]
		b.disabled = lock
		if k == i: b.add_theme_color_override("font_color", CoreUI.ACCENT)
		else: b.remove_theme_color_override("font_color")
	var m: Dictionary = Campaign.MISSIONS[i]
	_mission_title.text = "Mission %d - %s" % [i + 1, m.name]
	for ch in _forces.get_children():
		_forces.remove_child(ch)
		ch.queue_free()
	_force_row("Your force", m.blue, Defs.TEAM_MAIN[0])
	_force_row("Enemy force", m.red, Defs.TEAM_MAIN[1])
	CoreUI.spacer(_forces, 4)
	var held := (m.red_points as Array).size()
	CoreUI.label(_forces, "%s difficulty%s" % [Campaign.DIFF_NAMES[int(m.diff)], (", enemy already holds %d of 3 flags" % held) if held > 0 else ""], 17)
	CoreUI.label(_forces, "Start with %d supply. Tickets %d against %d." % [m.supply[0], m.tickets[0], m.tickets[1]], 17)
	CoreUI.label(_forces, "Win %d credits, plus what you earn fighting." % m.reward, 17, CoreUI.ACCENT)
	var st := Story.mission(i)
	_mission_info.text = "%s\n\n%s" % [m.brief, st.get("stakes", "")]
	_quote.setup(st.get("who", "quill"), st.get("quote", ""))
	_mission_start.disabled = i >= Campaign.unlocked

func _force_row(title: String, counts: Array, col: Color) -> void:
	CoreUI.label(_forces, title, 16, CoreUI.DIM)
	var h := CoreUI.hbox(_forces, 14)
	for k in 3:
		for i in int(counts[k]): h.add_child(BlockUI.Icon.new().setup(["squad", "tank", "heli"][k], 4.0, col.lightened(0.15), CoreUI.TEXT))

var _army_box: VBoxContainer
var _army_title: Label
var _gear_info: Label
var _foe_box: VBoxContainer
var _foe_title: Label
var _face: MenuUI.Faceoff

func _build_army_page() -> void:
	var p := CoreUI.vbox(menu_page, 10)
	pages["army"] = p
	CoreUI.heading(p, "Your army", 40)
	MenuUI.flags(p, CoreSettings.nation, "meridian", func(id):
		CoreSettings.nation = id
		CoreSettings.save_cfg()
		_show_army())
	_army_title = CoreUI.heading(p, "", 28, CoreUI.TEXT)
	_army_box = CoreUI.vbox(p, 9)
	CoreUI.spacer(p, 4)
	MenuUI.chips(p, "Gear", Nations.SETS.map(func(s): return s.name), clampi(CoreSettings.gear, 0, Nations.SETS.size() - 1), func(i):
		CoreSettings.gear = i
		CoreSettings.save_cfg()
		_show_army(), 0.0, 70.0)
	_gear_info = CoreUI.label(p, "", 16, CoreUI.DIM)

func _show_army() -> void:
	_army_title.text = Nations.find(CoreSettings.nation).name
	MenuUI.dossier(_army_box, CoreSettings.nation)
	_gear_info.text = Nations.SETS[clampi(CoreSettings.gear, 0, Nations.SETS.size() - 1)].desc

func _build_skirmish_page() -> void:
	var p := CoreUI.vbox(menu_page, 9)
	pages["skirmish"] = p
	CoreUI.heading(p, "Skirmish", 40)
	_face = MenuUI.Faceoff.new()
	p.add_child(_face)
	var h := CoreUI.hbox(p, 10)
	_foe_title = CoreUI.heading(h, "", 24, CoreUI.TEXT)
	_foe_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CoreUI.button(h, "Change your army", func(): _show_page("army"), Vector2(170, 34), 16)
	MenuUI.flags(p, CoreSettings.foe, "", func(id):
		CoreSettings.foe = id
		CoreSettings.save_cfg()
		_show_foe())
	_foe_box = CoreUI.vbox(p, 6)
	_diff_btns = MenuUI.chips(p, "Difficulty", Campaign.DIFF_NAMES, _sel_diff, func(i): _select_diff(i), 0.0, 90.0)
	_diff_info = CoreUI.label(p, "", 15, CoreUI.DIM)
	var live := func():
		CoreSettings.mission_tod = -1
		CoreSettings.mission_weather = -1
		CoreSettings.save_cfg()
		if Main.I != null: Main.I.apply_time_of_day()
		_face.queue_redraw()
	MenuUI.chips(p, "Weather", CoreSettings.WEATHER_NAMES, CoreSettings.weather, func(i): CoreSettings.weather = i; live.call(), 0.0, 90.0)
	MenuUI.chips(p, "Time", CoreSettings.TIME_NAMES, CoreSettings.time_of_day, func(i): CoreSettings.time_of_day = i; live.call(), 0.0, 90.0)
	MenuUI.chips(p, "Length", CoreSettings.LEN_NAMES, CoreSettings.battle_len, func(i): CoreSettings.battle_len = i; CoreSettings.save_cfg(), 0.0, 90.0)
	CoreUI.spacer(p, 2)
	CoreUI.block_button(p, "Start skirmish", func(): start_battle_from_menu(-1, _sel_diff), Vector2(280, 58), 26, BlockUI.OCHRE)

func _show_foe() -> void:
	_foe_title.text = "%s against %s" % [Nations.find(CoreSettings.nation).name, Nations.find(CoreSettings.foe).name]
	MenuUI.dossier(_foe_box, CoreSettings.foe, false)
	_face.start()

func _select_diff(d: int) -> void:
	_sel_diff = d
	for k in _diff_btns.size(): _diff_btns[k].set_pressed_no_signal(k == d)
	_diff_info.text = [
		"The enemy earns 30% less, thinks slowly and rarely calls support.",
		"A fair fight. The enemy buys tanks and gunships and shells groups.",
		"The enemy earns 30% more, wears better armor and lands on roofs.",
		"The enemy earns 70% more, with veterans, fast decisions and exact artillery.",
	][d] + "  Win %d credits." % (150 * (d + 1))

func _build_upgrades_page() -> void:
	var p := CoreUI.vbox(menu_page, 10)
	pages["upgrades"] = p
	CoreUI.heading(p, "Headquarters", 40)
	_upg_credits = CoreUI.label(p, "", 17, Color(1, 0.85, 0.4))
	_career_box = CoreUI.vbox(p, 8)
	CoreUI.label(p, "These upgrades stay between battles. Earn credits with kills, looted intel and victories.", 15, CoreUI.DIM)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(780, 470)
	p.add_child(sc)
	_upg_box = CoreUI.vbox(sc, 6)
	_upg_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL

const UPG_ICON := {"logistics": "truck", "reserves": "depot", "armor": "plate", "reload": "clock", "veterans": "star", "factory": "factory", "production": "gear", "doctrine": "shell", "kits": "cross", "mags": "bullet", "builders": "wrench", "salvage": "coins"}

var _career_box: VBoxContainer

## Rank, progress to the next unlock, and the uniforms.
func _rebuild_career() -> void:
	for c in _career_box.get_children():
		_career_box.remove_child(c)
		c.queue_free()
	var r := Service.rank()
	var pan := CoreUI.panel(_career_box, BlockUI.Slab.make(BlockUI.STEEL_HI, 4.0, 14.0))
	var v := CoreUI.vbox(pan, 6)
	var h := CoreUI.hbox(v, 12)
	h.add_child(BlockUI.Icon.new().setup("star", 4.0, BlockUI.OCHRE))
	var nm := CoreUI.heading(h, Service.RANKS[r].name, 28, CoreUI.TEXT)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CoreUI.label(h, "%d service points" % Service.points, 15, CoreUI.DIM)
	var b := CoreUI.bar(v, Vector2(700, 12), BlockUI.OCHRE)
	b.max_value = 1.0; b.step = 0.001; b.value = Service.progress(Service.points)
	if r < Service.RANKS.size() - 1:
		var nx: Dictionary = Service.RANKS[r + 1]
		CoreUI.label(v, "%s at %d points unlocks: %s. %s" % [nx.name, nx.at, nx.unlock, nx.desc], 14, CoreUI.DIM)
	else: CoreUI.label(v, "Highest rank. Everything is unlocked.", 14, CoreUI.GOOD)
	var ch := CoreUI.hbox(v, 8)
	for i in Service.CAMOS.size():
		var c: Array = Service.CAMOS[i]
		var open: bool = r >= int(c[1])
		var ii := i
		var bt := CoreUI.button(ch, c[0] if open else "%s at %s" % [c[0], Service.RANKS[int(c[1])].name], func(): Service.pick_camo(ii); CoreAudio.ui("click", -8.0); _rebuild_career(), Vector2(168, 40), 14)
		bt.disabled = not open
		bt.tooltip_text = "Uniform for your soldiers from the next battle on."
		var sw := ColorRect.new()
		sw.color = c[2] if open else Color(c[2], 0.35)
		sw.position = Vector2(8, 10); sw.size = Vector2(14, 14); sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bt.add_child(sw)
		if Service.camo == i: bt.add_theme_color_override("font_color", BlockUI.OCHRE)

func _rebuild_upgrades() -> void:
	_rebuild_career()
	for c in _upg_box.get_children():
		_upg_box.remove_child(c)
		c.queue_free()
	_upg_credits.text = "Credits: %d" % Campaign.credits
	for d in Campaign.UPGRADES:
		var id: String = d.id
		var lvl := Campaign.level(id)
		var row := CoreUI.panel(_upg_box, BlockUI.Slab.make(BlockUI.STEEL_HI, 4.0, 12.0))
		var h := CoreUI.hbox(row, 12)
		h.add_child(BlockUI.Icon.new().setup(UPG_ICON.get(id, "star"), 4.0))
		var v := CoreUI.vbox(h, 2)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		CoreUI.heading(v, d.name, 22, CoreUI.TEXT)
		CoreUI.label(v, d.desc, 13, CoreUI.DIM)
		h.add_child(BlockUI.Pips.new().setup(lvl, int(d.max)))
		if lvl >= int(d.max):
			CoreUI.label(h, "Complete", 15, CoreUI.GOOD)
		else:
			var cost := Campaign.next_cost(id)
			var b := CoreUI.button(h, "Buy  %d" % cost, _buy_upgrade.bind(id), Vector2(130, 40), 15)
			b.disabled = not Campaign.can_buy(id)

## Start from the menu. In a fresh scene start right here; otherwise reload the scene with a pending battle.
func start_battle_from_menu(mission: int, diff: int) -> void:
	if Game.I == null: return
	var foe := CoreSettings.foe if mission < 0 else "meridian"
	# another country was picked in the menu: the uniforms and flags have to be rebuilt
	var stale: bool = Main.I == get_tree().current_scene and (Nations.team != [CoreSettings.nation, foe] or Nations.gear[0] != CoreSettings.gear)
	if Game.I.started or stale:
		CoreIntro.played = true
		Campaign.pending = {mission = mission, diff = diff}
		_reload()
		return
	for n in get_tree().get_nodes_in_group("intro"): n.queue_free()
	menu.visible = false
	Game.I.start_battle(mission, diff)

func _reload() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()

func back_to_menu() -> void:
	Campaign.pending = {}
	_reload()

func restart_battle() -> void:
	if Game.I == null: return
	Campaign.pending = {mission = Game.I.mission, diff = Game.I.difficulty}
	_reload()

func _buy_upgrade(id: String) -> void:
	if Campaign.buy(id):
		CoreAudio.ui("buy", -6.0)
		_rebuild_upgrades()
		_refresh_stats()

func _next_mission() -> void:
	if Game.I == null: return
	Campaign.pending = {mission = Game.I.mission + 1, diff = 1}
	_reload()

## Anchor a control at a point of its parent (0..1) with a pixel rect relative to that point.
func _place(c: Control, anchor: Vector2, pos: Vector2, sz: Vector2) -> void:
	c.anchor_left = anchor.x
	c.anchor_right = anchor.x
	c.anchor_top = anchor.y
	c.anchor_bottom = anchor.y
	c.offset_left = pos.x
	c.offset_top = pos.y
	c.offset_right = pos.x + sz.x
	c.offset_bottom = pos.y + sz.y

# ================================================================== popups
func _center_panel(w: float, h: float) -> PanelContainer:
	var p := CoreUI.panel(root, BlockUI.Slab.make(Color(CoreUI.BG, 1.0), 9.0, 22.0))
	p.custom_minimum_size = Vector2(w, h)
	_place(p, Vector2(0.5, 0.5), Vector2(-w * 0.5, -h * 0.5), Vector2(w, h))
	p.visible = false
	return p

func _build_pause() -> void:
	pause_panel = _center_panel(360, 420)
	var v := CoreUI.vbox(pause_panel, 10)
	var pt := CoreUI.heading(v, "Paused", 36)
	pt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	CoreUI.spacer(v, 6)
	CoreUI.button(v, "Resume", func(): set_paused(false), Vector2(0, 44), 18)
	CoreUI.button(v, "Settings", func(): _open_settings(true), Vector2(0, 44), 18)
	CoreUI.button(v, "Controls", func(): controls_panel.visible = true, Vector2(0, 44), 18)
	CoreUI.button(v, "Restart battle", restart_battle, Vector2(0, 44), 18)
	CoreUI.button(v, "Main menu", back_to_menu, Vector2(0, 44), 18)
	CoreUI.button(v, "Quit to desktop", func(): CoreIntro.say_goodbye(self), Vector2(0, 44), 18)

func _build_end() -> void:
	end_panel = _center_panel(680, 600)
	var v := CoreUI.vbox(end_panel, 10)
	var hold := CenterContainer.new()
	hold.custom_minimum_size = Vector2(0, 110)
	v.add_child(hold)
	end_letters = BlockUI.Letters.new()
	hold.add_child(end_letters)
	end_title = CoreUI.label(v, "", 17, CoreUI.DIM)
	end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var box := CoreUI.vbox(v, 6)
	for k in 5:
		var h := CoreUI.hbox(box, 12)
		var a := CoreUI.label(h, "", 20)
		a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var b := CoreUI.heading(h, "", 28)
		_end_rows.append({name = a, num = b, to = 0, pre = "", last = 0})
	end_rank = CoreUI.heading(v, "", 22, CoreUI.TEXT)
	end_bar = CoreUI.bar(v, Vector2(620, 14), BlockUI.OCHRE)
	end_bar.max_value = 1.0; end_bar.step = 0.001
	end_stats = CoreUI.label(v, "", 17, CoreUI.DIM)
	CoreUI.spacer(v, 8)
	var h := CoreUI.hbox(v, 10)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	end_next = CoreUI.block_button(h, "Next mission", _next_mission, Vector2(180, 52), 21, BlockUI.OCHRE)
	CoreUI.button(h, "Restart", restart_battle, Vector2(110, 50), 18)
	CoreUI.button(h, "Main menu", back_to_menu, Vector2(130, 50), 18)

## Results count up one after another.
func _tick_end() -> void:
	_end_t += get_process_delta_time()
	for i in _end_rows.size():
		var e: Dictionary = _end_rows[i]
		var k := clampf((_end_t - 0.5 - i * 0.4) / 0.45, 0.0, 1.0)
		var n := int(round(float(e.to) * k))
		if n != e.last:
			e.last = n
			CoreAudio.ui("hover", -16.0, 0.8 + k * 0.7)
		e.num.text = "%s%d" % [e.pre, n] if k > 0.0 else ""
	# service points run up after the numbers; every new rank is a promotion
	var q := clampf((_end_t - 2.8) / 2.0, 0.0, 1.0)
	var sp := int(lerpf(_end_sp[0], _end_sp[1], 1.0 - pow(1.0 - q, 2.0)))
	if q > 0.0: _show_rank(sp)
	if q >= 1.0: _end_t = -1.0

var end_rank: Label
var end_bar: ProgressBar
var _end_sp: Array = [0, 0]
var _end_rank_n := 0
var _promo := ""

func _show_rank(sp: int) -> void:
	var r := Service.rank_for(sp)
	end_bar.value = Service.progress(sp)
	if r > _end_rank_n:
		_end_rank_n = r
		_promo = "Promoted! You unlocked: %s" % Service.RANKS[r].unlock
		CoreAudio.ui("capture", -2.0)
		end_rank.add_theme_color_override("font_color", BlockUI.OCHRE)
		end_rank.pivot_offset = Vector2(0, end_rank.size.y * 0.5)
		end_rank.scale = Vector2(1.35, 1.35)
		create_tween().tween_property(end_rank, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	elif _end_t <= 0.0: _promo = ""
	end_rank.text = "%s   +%d service points" % [Service.RANKS[r].name, sp - int(_end_sp[0])] if _promo == "" else "%s   %s" % [Service.RANKS[r].name, _promo]

func _build_controls() -> void:
	controls_panel = _center_panel(1160, 760)
	var v := CoreUI.vbox(controls_panel, 12)
	var top := CoreUI.hbox(v, 20)
	CoreUI.heading(top, "Controls", 38).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hold := {}
	MenuUI.chips(top, "", MenuUI.KEYS.keys(), 0, func(i):
		for k in hold: hold[k].visible = k == MenuUI.KEYS.keys()[i], 120.0)
	for k in MenuUI.KEYS:
		var g := GridContainer.new()
		g.columns = 2
		g.add_theme_constant_override("h_separation", 28)
		g.add_theme_constant_override("v_separation", 14)
		g.custom_minimum_size = Vector2(1100, 580)
		v.add_child(g)
		hold[k] = g
		g.visible = k == "Command"
		var a: Array = MenuUI.KEYS[k]
		var half := ceili(a.size() * 0.5)
		for i in half:
			g.add_child(MenuUI.KeyRow.new().setup(a[i][0], a[i][1]))
			if i + half < a.size(): g.add_child(MenuUI.KeyRow.new().setup(a[i + half][0], a[i + half][1]))
			else: g.add_child(Control.new())
	CoreUI.button(v, "Close", func(): controls_panel.visible = false, Vector2(140, 42), 18)

func _open_settings(from_pause: bool) -> void:
	_settings_from_pause = from_pause
	settings_panel.visible = true

func _setting_row(parent: Node, title: String) -> HBoxContainer:
	var h := CoreUI.hbox(parent, 12)
	var l := CoreUI.label(h, title, 15)
	l.custom_minimum_size = Vector2(240, 0)
	return h

func _slider(parent: Node, title: String, lo: float, hi: float, step: float, val: float, fmt: String, cb: Callable) -> void:
	var h := _setting_row(parent, title)
	var s := HSlider.new()
	s.min_value = lo; s.max_value = hi; s.step = step; s.value = val
	s.custom_minimum_size = Vector2(240, 24)
	s.focus_mode = Control.FOCUS_NONE
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(s)
	var vl := CoreUI.label(h, fmt % val, 15, CoreUI.ACCENT)
	vl.custom_minimum_size = Vector2(70, 0)
	s.value_changed.connect(func(v):
		vl.text = fmt % v
		cb.call(v)
		CoreSettings.save_cfg())

func _option(parent: Node, title: String, items: Array, sel: int, cb: Callable) -> void:
	var h := _setting_row(parent, title)
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	for it in items: o.add_item(str(it))
	o.selected = sel
	o.custom_minimum_size = Vector2(240, 34)
	h.add_child(o)
	o.item_selected.connect(func(i):
		cb.call(i)
		CoreSettings.save_cfg())

func _check(parent: Node, title: String, val: bool, cb: Callable) -> void:
	var h := _setting_row(parent, title)
	var c := CheckBox.new()
	c.focus_mode = Control.FOCUS_NONE
	c.button_pressed = val
	h.add_child(c)
	c.toggled.connect(func(b):
		cb.call(b)
		CoreSettings.save_cfg())

func _refit() -> void:
	if Player.I != null and Player.I.active() and Player.I._cur_w != null and Player.I._vm != null: Player.I._vm.build(Player.I._cur_w, Player.I.unit.team, Sights.of(Player.I._cur_w))

func _gfx() -> void:
	if Main.I != null: Main.I.apply_graphics()

func _build_settings(tab := 0) -> void:
	settings_panel = _center_panel(980, 700)
	var v := CoreUI.vbox(settings_panel, 14)
	var top := CoreUI.hbox(v, 20)
	CoreUI.heading(top, "Settings", 38).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tabs := ["Aiming", "Graphics", "Sound", "Camera"]
	var pg: Array = []
	MenuUI.chips(top, "", tabs, tab, func(i):
		for k in pg.size(): pg[k].visible = k == i, 110.0)
	for i in tabs.size():
		var b := CoreUI.vbox(v, 11)
		b.custom_minimum_size = Vector2(920, 540)
		b.visible = i == tab
		pg.append(b)
	var S := CoreSettings
	# aiming
	var a: VBoxContainer = pg[0]
	_slider(a, "Mouse sensitivity", 0.1, 3.0, 0.05, S.sensitivity, "%.2f", func(x): S.sensitivity = x)
	var h := CoreUI.hbox(a, 24)
	var l := CoreUI.vbox(h, 8)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MenuUI.chips(l, "Crosshair", S.CROSS_NAMES, S.cross, func(i): S.cross = i; S.save_cfg(), 0.0, 110.0)
	MenuUI.chips(l, "Colour", S.CROSS_COL_NAMES, S.cross_col, func(i): S.cross_col = i; S.save_cfg(), 0.0, 110.0)
	_slider(l, "Size", 0.5, 2.5, 0.1, S.cross_size, "%.1f", func(x): S.cross_size = x)
	_check(l, "Opens when you move or fire", S.cross_dyn, func(b): S.cross_dyn = b)
	h.add_child(MenuUI.CrossPreview.new())
	CoreUI.heading(a, "Sights", 24, CoreUI.TEXT)
	for g in Sights.GUNS:
		var ids: Array = Sights.GUNS[g]
		var names: Array = ids.map(func(id): return Sights.get_def(id).name)
		MenuUI.chips(a, Sights.GUN_NAMES[g], names, ids.find(Sights.chosen(g)), func(i):
			S.sights[g] = ids[i]
			S.save_cfg()
			_refit(), 128.0, 180.0)
	CoreUI.label(a, "In a fight, press V to change the sight on the gun in your hands.", 15, CoreUI.DIM)
	# graphics
	var q: VBoxContainer = pg[1]
	MenuUI.chips(q, "Quality", S.QUALITY_NAMES, S.quality, func(i): S.quality = i; S.save_cfg(); _gfx(), 120.0, 200.0)
	MenuUI.chips(q, "Bounced light", S.GI_NAMES, S.gi, func(i): S.gi = i; S.save_cfg(); _gfx(), 150.0, 200.0)
	CoreUI.label(q, "Voxel GI is sharper around the villages and takes a second to prepare. Low quality turns bounced light off.", 15, CoreUI.DIM)
	_check(q, "Reflections on wet ground, water and glass", S.reflections, func(b): S.reflections = b; _gfx())
	_slider(q, "Field of view", 60.0, 110.0, 1.0, S.fov, "%d", func(x): S.fov = x)
	_check(q, "Freeze for a blink when you hit", S.hit_stop, func(b): S.hit_stop = b)
	_check(q, "Show frames per second", S.show_fps, func(b): S.show_fps = b)
	# sound
	var d: VBoxContainer = pg[2]
	_slider(d, "Everything", 0.0, 1.0, 0.01, S.volume, "%.2f", func(x): S.volume = x; S.apply_volume())
	_slider(d, "Voices and radio", 0.0, 1.0, 0.01, S.voices, "%.2f", func(x): S.voices = x; Voice.apply_volume())
	# camera
	var c: VBoxContainer = pg[3]
	var now := -1
	for i in 3:
		var same := true
		for k in S.COMFORT.size(): same = same and is_equal_approx(float((S as GDScript).get(S.COMFORT[k])), S.FEELS.values()[i][k])
		if same: now = i
	MenuUI.chips(c, "Camera feel", S.FEELS.keys(), now, func(i):
		S.set_feel(S.FEELS.keys()[i])
		settings_panel.queue_free()
		_build_settings(3)
		settings_panel.visible = true, 120.0, 200.0)
	CoreUI.label(c, "Pick Steady if explosions throw your aim off, or set each one yourself.", 15, CoreUI.DIM)
	for r in [["Explosion shake", "blast_shake"], ["Shake left while aiming", "aim_shake"], ["Other shake (hits, vehicles)", "shake"], ["Explosion flash and blur", "blast_flash"], ["Head movement", "bob"], ["Gun kick on the view", "gun_kick"], ["Aim drift", "sway"], ["Blur at the edges when aiming", "lens"]]:
		var key: String = r[1]
		_slider(c, r[0], 0.0, 1.5 if key != "aim_shake" else 1.0, 0.05, float((S as GDScript).get(key)), "%.2f", func(x): (S as GDScript).set(key, x))
	_check(c, "Move the map with the mouse at the edge", S.edge_pan, func(b): S.edge_pan = b)
	_check(c, "Turn the tilt around", S.invert_tilt, func(b): S.invert_tilt = b)
	CoreUI.button(v, "Close", func(): settings_panel.visible = false, Vector2(140, 42), 18)

# ================================================================== inner widgets
class TopBar extends Control:
	var _shake := [0.0, 0.0]
	var _seen := [0, 0]

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(dt: float) -> void:
		var g := Game.I
		if g == null or not is_visible_in_tree(): return
		for t in 2:
			if g.tickets[t] < _seen[t]: _shake[t] = 1.0
			_seen[t] = g.tickets[t]
			_shake[t] = maxf(0.0, _shake[t] - dt * 3.0)

	func _draw() -> void:
		var g := Game.I
		if g == null: return
		var f := CoreUI.font_bold()
		var w := size.x
		# tickets: a wall of blocks per team, blocks go as tickets go
		for t in 2:
			var frac := clampf(float(g.tickets[t]) / maxf(float(g.max_tickets[t]), 1.0), 0.0, 1.0)
			var col: Color = Defs.TEAM_MAIN[t]
			var n := int(ceil(frac * 24.0))
			for i in 24:
				var cx := i % 12
				var cy := i / 12
				var x := 6.0 + cx * 15.0 if t == 0 else w - 6.0 - 13.0 - cx * 15.0
				var y := 34.0 + cy * 14.0
				var on := (11 - cx) * 2 + cy >= 24 - n
				var c := col if on else Color(0, 0, 0, 0.35)
				draw_rect(Rect2(x, y, 13, 9), c)
				draw_rect(Rect2(x, y + 9, 13, 3), Color(c.darkened(0.5), c.a))
			var al := HORIZONTAL_ALIGNMENT_LEFT if t == 0 else HORIZONTAL_ALIGNMENT_RIGHT
			var nx := 6.0 if t == 0 else w - 186.0
			draw_string_outline(f, Vector2(nx, 27), "%s  %d" % [Defs.TEAM_NAMES[t], g.tickets[t]], al, 180, 26, 4, Color(0, 0, 0, 0.5))
			draw_string(f, Vector2(nx, 27), "%s  %d" % [Defs.TEAM_NAMES[t], g.tickets[t]], al, 180, 26, col.lightened(0.3).lerp(Color.WHITE, _shake[t]))
		# flags: solid blocks that fill with the capturing colour
		var np := g.points.size()
		var gap := 96.0
		var start := w * 0.5 - (np - 1) * gap * 0.5
		for i in np:
			var cp = g.points[i]
			var r := Rect2(start + i * gap - 20, 2, 40, 34)
			var c: Color = cp.team_color() if cp.owner_team >= 0 else BlockUI.STEEL_HI.lightened(0.12)
			draw_rect(Rect2(r.position.x, r.end.y, r.size.x, 5), c.darkened(0.55))
			draw_rect(r, c)
			if cp.owner_team < 0 and absf(cp.progress) > 0.01:
				var h: float = r.size.y * absf(cp.progress)
				draw_rect(Rect2(r.position.x, r.end.y - h, r.size.x, h), Defs.TEAM_MAIN[0] if cp.progress < 0 else Defs.TEAM_MAIN[1])
			draw_rect(Rect2(r.position, Vector2(r.size.x, 2)), c.lightened(0.35))
			if cp.contested and int(Time.get_ticks_msec() / 250) % 2 == 0: draw_rect(r.grow(2), Color.WHITE, false, 2.0)
			draw_string(f, r.position + Vector2(0, 27), String.chr(65 + i), HORIZONTAL_ALIGNMENT_CENTER, 40, 27, Color.WHITE)
			draw_string_outline(f, Vector2(r.position.x - 28, 59), String(cp.point_name), HORIZONTAL_ALIGNMENT_CENTER, 96, 14, 3, Color(0, 0, 0, 0.5))
			draw_string(f, Vector2(r.position.x - 28, 59), String(cp.point_name), HORIZONTAL_ALIGNMENT_CENTER, 96, 14, CoreUI.TEXT)

## A villager or officer says why this mission matters.
class Quote extends Control:
	var who := ""
	var text := ""
	var _a := 0.0
	func setup(w: String, t: String) -> void:
		who = w; text = t; _a = 0.0
		custom_minimum_size = Vector2(490, 150)
		queue_redraw()
	func _process(dt: float) -> void:
		if _a < 1.0 and is_visible_in_tree(): _a = minf(1.0, _a + dt * 2.5); queue_redraw()
	func _draw() -> void:
		if who == "": return
		var e := Ease.out_cubic(_a)
		Story.draw_face(self, who, Vector2(-30.0 * (1.0 - e), 4), 9.0)
		var p := Story.person(who)
		var x := 126.0
		draw_string(CoreUI.font_bold(), Vector2(x, 22), "%s, %s" % [p.get("name", ""), String(p.get("job", "")).to_lower().replace("millbrook", "Millbrook").replace("black meridian", "Black Meridian")], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(BlockUI.OCHRE, e))
		draw_multiline_string(CoreUI.font_body(), Vector2(x, 48), text, HORIZONTAL_ALIGNMENT_LEFT, size.x - x, 17, -1, Color(CoreUI.TEXT, e))

class Card extends Button:
	var group: Array = []
	var frac := 1.0
	var rank := 0
	var col := Color.WHITE

	func setup(gr: Array) -> void:
		group = gr
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(118, 80)
		add_theme_font_size_override("font_size", 12)
		alignment = HORIZONTAL_ALIGNMENT_LEFT
		vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		var u = gr[0]
		var tf := 0.0
		for m in gr:
			tf += CoreUI.hp_frac(m)
			rank = maxi(rank, m.rank)
		frac = tf / maxf(gr.size(), 1)
		var t := ""
		match u.kind:
			Unit.Kind.SOLDIER:
				t = "%s\n%d / %d men" % [u.squad.label() if u.squad != null else "Soldier", gr.size(), u.squad.layout.size() if u.squad != null else 1]
				var down := 0
				for m in gr:
					if m.has_method("is_downed") and m.is_downed(): down += 1
				if down > 0: t += "\n%d down" % down
			Unit.Kind.TANK:
				t = "%s\nkills %d" % [u.title if u is LightVehicle else "Tank", u.kills]
				if u is LightVehicle and not u.passengers.is_empty(): t = "%s\n%d/%d aboard" % [u.title, u.passengers.size(), u.SEATS]
			Unit.Kind.HELI:
				t = "Gunship\n%d/%d aboard" % [u.passengers.size(), Heli.SEATS]
			_:
				t = "%s\n%d%%" % [u.title, int(frac * 100.0)]
		text = t
		tooltip_text = "Click: select only this.  Double-click: focus camera."
		pressed.connect(_on_press)

	func _on_press() -> void:
		if Commander.I == null: return
		var alive := group.filter(func(m): return is_instance_valid(m) and m.alive)
		if alive.is_empty(): return
		if Commander.I.selection.size() == alive.size():
			Commander.I.focus_on(CoreOrders.centroid(alive))
		Commander.I.set_selection(alive)

	func _draw() -> void:
		if is_instance_valid(group[0]):
			var ic := {Unit.Kind.SOLDIER: "squad", Unit.Kind.TANK: "tank", Unit.Kind.HELI: "heli"}
			var id: String = ic.get(group[0].kind, "hq")
			if group[0] is LightVehicle: id = "jeep" if group[0].v == 0 else "apc"
			if group[0].kind == Unit.Kind.STRUCTURE: id = CoreCommand.BUILD_ICON[group[0].stype]
			BlockUI.draw_icon(self, id, Vector2(size.x - 44, size.y - 38), 3.0, Color(BlockUI.BONE, 0.8))
		var r := Rect2(6, size.y - 12, size.x - 12, 5)
		draw_rect(r, Color(0, 0, 0, 0.6))
		draw_rect(Rect2(r.position, Vector2(r.size.x * frac, r.size.y)), CoreUI.hp_color(frac))
		if rank > 0: CoreUI.draw_chevrons(self, Vector2(size.x - 14, 20), rank, 5.0)
