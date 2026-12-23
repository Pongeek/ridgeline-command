class_name CoreCommand
extends Control
## Bottom-right command panel: Units, Build, Research, Support and Perks as block tiles, with one detail plate above.
## Also the resource bar (top left) and the unlock banner.

const TABS := ["Units", "Build", "Research", "Support", "Perks"]
const UNIT_ICON := ["squad", "tank", "heli", "flame", "scope", "wrench", "shell", "jeep", "apc", "star"]
const UNIT_ORDER := [0, 3, 4, 5, 6, 9, 7, 8, 1, 2]
const BUILD_ICON := {0: "hq", 1: "barracks", 2: "factory", 3: "pad", 4: "depot", 5: "armory", 6: "tower"}
const POWER_ICON := ["shell", "jet", "smoke", "eye", "chute", "wrench", "star"]
const TECH_ICON := {"ammo": "bullet", "plates": "plate", "drill": "clock", "fieldmed": "cross", "hull": "tank", "loader": "shell",
	"airframe": "heli", "walls": "walls", "crews": "wrench", "convoys": "truck", "lines": "gear", "towers": "rocket"}
const PERK_ICON := {"bounty": "coins", "paradrop": "chute", "repair": "wrench", "barrage": "shell", "eagle": "eye", "elite": "star"}

var tab := 0
var tab_btns: Array = []
var grids: Array = []
var tiles: Array = []          # {t: Tile, tab, kind, id}
var info: PanelContainer
var info_title: Label
var info_body: Label
var info_why: Label
var _hover = null
var _t := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p := CoreUI.panel(self, BlockUI.Slab.make(Color(BlockUI.STEEL, 0.95), 5.0, 10.0))
	p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	HUD.I._block(p)
	var v := CoreUI.vbox(p, 8)
	var row := CoreUI.hbox(v, 4)
	for i in TABS.size():
		var b := CoreUI.button(row, TABS[i], show_tab.bind(i), Vector2(0, 34), 16)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_btns.append(b)
	for i in TABS.size():
		var g := GridContainer.new()
		g.columns = 3 if i in [1, 4] else 4
		g.add_theme_constant_override("h_separation", 6)
		g.add_theme_constant_override("v_separation", 6)
		g.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(g)
		grids.append(g)
	var keys := ["Z", "X", "C", "", "", "", "", "", "", ""]
	var ud := ["Six soldiers with a leader, machine gun, marksman, rocket and medic.", "Heavy cannon and machine gun. Slow, tough, scares infantry.",
		"Cannon and rockets. Carries a squad and lands it on roofs.",
		"Two armored breachers with shotguns, a flamethrower, a grenade launcher. Best up close.",
		"Sniper, spotter who sees twice as far, marksman, and a radio operator who speeds up support.",
		"Repair vehicles and buildings, and finish construction faster when they stand next to it.",
		"Two mortars that shell anything your side can see, two machine guns and a rocket.",
		"Fast scout with a heavy machine gun. Three passengers. Rifle fire can stop it.",
		"Autocannon and room for six. Drops the squad where its move order ends.", Nations.of(0).sf.desc]
	for k in UNIT_ORDER: _tile(0, "unit", k, UNIT_ICON[k], Nations.buy_name(0, k) if k == Defs.Buy.SPECIAL else Defs.buy_name(k), keys[k], ud[k], Vector2(111, 80))
	for st in Tech.ORDER: _tile(1, "build", st, BUILD_ICON[st], Structure.NAMES[st], "", Tech.BUILD[st].desc, Vector2(150, 84))
	for d in Tech.LIST: _tile(2, "tech", d.id, TECH_ICON[d.id], d.name, "", d.desc, Vector2(111, 76))
	var pd := ["Ten heavy shells land in a circle after a short delay.", Nations.STRIKES[Nations.of(0).strike][1], "Blocks sight for about a minute.",
		"Marks every enemy within 170 m for 25 seconds.", "A full squad parachutes onto the target.", "Heals men, vehicles and buildings within 40 m.", Nations.sign_of(0)[4]]
	for k in [0, 1, 6, 2, 3, 4, 5]: _tile(3, "power", k, POWER_ICON[k], ["Artillery", Nations.power_name(0, 1), "Smoke", "Recon", "Paradrop", "Field repair", Nations.power_name(0, 6)][k], "F%d" % (k + 1), pd[k], Vector2(111, 84))
	for d in Tech.PERKS: _tile(4, "perk", d.id, PERK_ICON[d.id], d.name, "", d.desc, Vector2(150, 84))
	info = CoreUI.panel(self, BlockUI.Slab.make(Color(BlockUI.STEEL, 0.97), 4.0, 12.0))
	info.anchor_right = 1.0
	info.grow_vertical = Control.GROW_DIRECTION_BEGIN
	info.offset_top = -8; info.offset_bottom = -8
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var iv := CoreUI.vbox(info, 2)
	info_title = CoreUI.heading(iv, "", 22)
	info_body = CoreUI.label(iv, "", 15)
	info_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_why = CoreUI.label(iv, "", 15, CoreUI.BAD)
	info.visible = false
	show_tab(0)

func _tile(tb: int, kind: String, id, icon: String, nm: String, key: String, desc: String, sz: Vector2) -> void:
	var t := BlockUI.Tile.new().setup(icon, nm, key, desc, sz)
	grids[tb].add_child(t)
	t.pressed.connect(_press.bind(kind, id, t))
	t.mouse_entered.connect(func(): _hover = t; CoreAudio.ui("hover", -22.0))
	t.mouse_exited.connect(func(): if _hover == t: _hover = null)
	tiles.append({t = t, tab = tb, kind = kind, id = id})

func show_tab(i: int) -> void:
	tab = i
	_hover = null
	for k in grids.size():
		grids[k].visible = k == i
		tab_btns[k].add_theme_color_override("font_color", BlockUI.OCHRE if k == i else CoreUI.TEXT)
		tab_btns[k].add_theme_stylebox_override("normal", BlockUI.Slab.make(BlockUI.STEEL_HI.lightened(0.05) if k == i else BlockUI.STEEL_HI.darkened(0.2), 4.0, 6.0, k == i))
	_t = 0.0

## Clicking one of our buildings opens what it does.
func on_structure(st: int) -> void:
	show_tab(0 if st in [Structure.SType.BARRACKS] else (1 if st in [Structure.SType.DEPOT, Structure.SType.TOWER] else 2))

func _press(kind: String, id, t: BlockUI.Tile) -> void:
	var g := Game.I
	var pt := g.player_team
	CoreAudio.ui("click", -9.0)
	var ok := t.why == ""
	match kind:
		"unit": ok = g.buy(pt, id)
		"build": Commander.I.start_build(id)
		"tech": ok = g.start_research(pt, id)
		"power": Commander.I.start_power(id)
		"perk":
			ok = g.take_perk(pt, id)
			if not ok: g.msg("Earn a commander star first: kills and captures give command XP", Color(1, 0.75, 0.45))
	if ok: t.flash = 1.0
	_t = 0.0

func _process(dt: float) -> void:
	for e in tiles:
		if e.t.flash > 0.0:
			e.t.flash = maxf(0.0, e.t.flash - dt * 3.0)
			e.t.queue_redraw()
	if not is_visible_in_tree(): return
	_t -= dt
	if _t > 0.0: return
	_t = 0.1
	refresh()

func refresh() -> void:
	var g := Game.I
	if g == null or not g.started: return
	var pt := g.player_team
	for e in tiles:
		if e.tab != tab: continue
		var t: BlockUI.Tile = e.t
		t.prog = -1.0; t.count = 0; t.locked = false; t.armed = false
		match e.kind:
			"unit":
				var k: int = e.id
				t.cost = str(g.buy_cost(pt, k))
				t.locked = g.producer(pt, k) == null
				if t.locked: t.why = "Build a %s first" % g.maker_name(k)
				elif g.pop_used(pt) + g.pop_of(k) > g.pop_cap(pt): t.why = "Unit limit reached. Build a supply depot"
				elif g.supply[pt] < g.buy_cost(pt, k): t.why = "Need %d supply" % g.buy_cost(pt, k)
				else: t.why = ""
				for q in g.queue[pt]:
					if int(q.kind) == k: t.count += 1
				if not g.queue[pt].is_empty() and int(g.queue[pt][0].kind) == k:
					t.prog = 1.0 - float(g.queue[pt][0].left) / maxf(float(g.queue[pt][0].total), 0.01)
			"build":
				t.cost = str(Tech.BUILD[e.id].cost)
				t.why = g.build_block(pt, e.id)
				t.locked = t.why.begins_with("Needs")
				t.count = g.count_of(pt, e.id)
				t.armed = Commander.I != null and Commander.I.placing_build == e.id
				for s in g.structures[pt]:
					if is_instance_valid(s) and s.alive and s.stype == e.id and s.progress < 1.0: t.prog = s.progress
			"tech":
				var d := Tech.find(e.id)
				t.lvl = g.tech_level(pt, e.id); t.mx = int(d.max)
				t.cost = str(Tech.cost(e.id, t.lvl)) if t.lvl < t.mx else ""
				t.why = g.research_block(pt, e.id)
				t.locked = t.why.begins_with("Needs")
				for r in g.research[pt]:
					if r.id == e.id: t.prog = 1.0 - float(r.left) / float(r.total)
			"power":
				var cd: float = g.power_cd[pt][e.id]
				t.cost = str(g.power_cost(pt, e.id))
				t.locked = not g.power_unlocked(pt, e.id)
				t.armed = Commander.I != null and Commander.I.placing_power == e.id
				if t.locked: t.why = "Unlock it with a commander star (Perks)"
				elif cd > 0.0:
					t.why = "Ready in %d s" % int(ceil(cd))
					t.cost = "%d s" % int(ceil(cd))
					t.prog = 1.0 - cd / g.power_cooldown(pt, e.id)
				elif g.supply[pt] < g.power_cost(pt, e.id): t.why = "Need %d supply" % g.power_cost(pt, e.id)
				else: t.why = ""
			"perk":
				var has := g.has_perk(pt, e.id)
				t.lvl = 1 if has else 0; t.mx = 1
				t.why = "" if has or g.stars[pt] > 0 else "Needs a commander star"
		t.queue_redraw()
	tab_btns[4].text = "Perks" if g.stars[pt] == 0 else "Perks  %d" % g.stars[pt]
	if tab != 4: tab_btns[4].add_theme_color_override("font_color", BlockUI.OCHRE if g.stars[pt] > 0 and int(Time.get_ticks_msec() / 400) % 2 == 0 else CoreUI.TEXT)
	_info()

func _info() -> void:
	var cmd := Commander.I
	if cmd != null and cmd.placing_build >= 0:
		info.visible = true
		info_title.text = "Place the %s" % Structure.NAMES[cmd.placing_build].to_lower()
		info_body.text = "Left click to build, R to rotate, right click to cancel. Hold Shift to place another."
		info_why.text = cmd.place_why
	elif _hover != null and is_instance_valid(_hover) and _hover.is_visible_in_tree():
		info.visible = true
		info_title.text = _hover.label_text
		info_body.text = _hover.desc
		info_why.text = _hover.why
	else:
		info.visible = false
		return
	info_why.visible = info_why.text != ""
	info.reset_size()
	info.size.x = size.x
	info.position = Vector2(0, -info.size.y - 8)

# ------------------------------------------------------------------ resources, top left
class ResBar extends Control:
	var shown := 0.0
	var bump := 0.0
	var _last := 0
	func _process(dt: float) -> void:
		var g := Game.I
		if g == null or not is_visible_in_tree(): return
		var s: int = g.supply[g.player_team]
		if s > _last + 15: bump = 1.0
		_last = s
		shown = lerpf(shown, s, minf(1.0, dt * 8.0))
		bump = maxf(0.0, bump - dt * 2.0)
		queue_redraw()
	func _draw() -> void:
		var g := Game.I
		if g == null: return
		var pt := g.player_team
		var f := CoreUI.font_bold()
		BlockUI.draw_icon(self, "depot", Vector2(2, 6), 4.0, BlockUI.BONE)
		draw_string(f, Vector2(58, 37), str(int(round(shown))), HORIZONTAL_ALIGNMENT_LEFT, -1, 36, BlockUI.OCHRE.lerp(Color.WHITE, bump))
		draw_string(f, Vector2(58, 56), "+%d every 5 s" % g.income[pt], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, CoreUI.DIM)
		var used := g.pop_used(pt)
		var cap := g.pop_cap(pt)
		BlockUI.draw_icon(self, "squad", Vector2(176, 8), 3.0, BlockUI.BONE)
		draw_string(f, Vector2(220, 31), "%d / %d" % [used, cap], HORIZONTAL_ALIGNMENT_LEFT, -1, 24, CoreUI.BAD if used + 6 > cap else CoreUI.TEXT)
		draw_string(f, Vector2(176, 56), "Unit limit", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, CoreUI.DIM)
		# command rank as filling blocks
		var lv := g.command_level(pt)
		var lo: int = 0 if lv == 0 else Tech.XP_LEVELS[lv - 1]
		var hi: int = Tech.XP_LEVELS[mini(lv, Tech.XP_LEVELS.size() - 1)]
		var fr := 1.0 if lv >= Tech.XP_LEVELS.size() else clampf(float(g.xp[pt] - lo) / maxf(hi - lo, 1), 0.0, 1.0)
		draw_string(f, Vector2(306, 31), Tech.RANKS[lv], HORIZONTAL_ALIGNMENT_LEFT, -1, 22, CoreUI.TEXT)
		for i in 10:
			var on := i < int(round(fr * 10.0))
			draw_rect(Rect2(306 + i * 13, 43, 11, 9), BlockUI.OCHRE if on else Color(0, 0, 0, 0.4))
			draw_rect(Rect2(306 + i * 13, 52, 11, 3), (BlockUI.OCHRE if on else Color(0, 0, 0, 0.4)).darkened(0.5))
		if Story.I != null and Story.I.total > 0:
			draw_string(f, Vector2(456, 31), "%d / %d" % [Story.I.safe, Story.I.total], HORIZONTAL_ALIGNMENT_LEFT, -1, 24, BlockUI.MOSS.lightened(0.35))
			draw_string(f, Vector2(456, 56), "People safe", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, CoreUI.DIM)

# ------------------------------------------------------------------ unlock banner
class Banner extends Control:
	var list: Array = []
	var t := 0.0
	func push(title: String, sub: String) -> void:
		list.append([title, sub])
		if list.size() == 1: t = 0.0
	func _process(dt: float) -> void:
		visible = not list.is_empty()
		if list.is_empty(): return
		t += dt
		if t > 3.0:
			list.pop_front()
			t = 0.0
		queue_redraw()
	func _draw() -> void:
		if list.is_empty(): return
		var f := CoreUI.font_bold()
		var ti: String = list[0][0]
		var su: String = list[0][1]
		var w := maxf(f.get_string_size(ti, HORIZONTAL_ALIGNMENT_LEFT, -1, 38).x, f.get_string_size(su, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x) + 130.0
		var k := clampf(t / 0.16, 0.0, 1.0)
		var out := clampf((t - 2.75) / 0.25, 0.0, 1.0)
		var y := lerpf(-120.0, 0.0, k * k) - out * 130.0
		if t > 0.16 and t < 0.34: y += sin((t - 0.16) / 0.18 * PI) * -9.0
		var x := (size.x - w) * 0.5
		draw_rect(Rect2(x + 6, y + 8, w, 86), Color(0, 0, 0, 0.35))
		draw_rect(Rect2(x, y + 80, w, 7), BlockUI.OCHRE.darkened(0.5))
		draw_rect(Rect2(x, y, w, 80), BlockUI.OCHRE)
		draw_rect(Rect2(x, y, w, 3), BlockUI.OCHRE.lightened(0.4))
		BlockUI.draw_icon(self, "star", Vector2(x + 20, y + 18), 5.0, BlockUI.STEEL, BlockUI.STEEL)
		draw_string(f, Vector2(x + 100, y + 43), ti, HORIZONTAL_ALIGNMENT_LEFT, -1, 38, BlockUI.STEEL)
		draw_string(f, Vector2(x + 100, y + 66), su, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, BlockUI.STEEL)
