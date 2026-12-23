class_name CoreUI
## OWNER: core agent. Dark military UI theme + small Control helpers shared by the HUD files.

const BG := Color(0.118, 0.165, 0.188, 0.95)
const BG_SOFT := Color(0.118, 0.165, 0.188, 0.78)
const EDGE := Color(0.26, 0.34, 0.38, 0.95)
const TEXT := Color(0.93, 0.89, 0.79)
const DIM := Color(0.64, 0.68, 0.66)
const ACCENT := Color(0.949, 0.702, 0.239)
const GOOD := Color(0.55, 0.9, 0.5)
const BAD := Color(1.0, 0.38, 0.3)

static var _theme: Theme
static var _fb: Font
static var _fr: Font

static func _face(weight: int, width: int) -> Font:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Bahnschrift", "DIN Alternate", "Arial Narrow", "Arial"])
	sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	var fv := FontVariation.new()
	fv.base_font = sf
	var ts := TextServerManager.get_primary_interface()
	fv.variation_opentype = {ts.name_to_tag("wght"): weight, ts.name_to_tag("wdth"): width}
	return fv

## Condensed bold: titles, numbers, tiles.
static func font_bold() -> Font:
	if _fb == null: _fb = _face(700, 78)
	return _fb

static func font_body() -> Font:
	if _fr == null: _fr = _face(420, 96)
	return _fr

static func heading(parent: Node, text: String, size := 28, color := ACCENT) -> Label:
	var l := label(parent, text, size, color)
	l.add_theme_font_override("font", font_bold())
	return l

## Large bone-painted block button (menus).
static func block_button(parent: Node, text: String, cb: Callable, min_size := Vector2(300, 58), size := 25, face := BlockUI.BONE) -> Button:
	var b := button(parent, text, cb, min_size, size)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_override("font", font_bold())
	b.add_theme_stylebox_override("normal", BlockUI.Slab.make(face, 7.0, 18.0))
	b.add_theme_stylebox_override("hover", BlockUI.Slab.make(BlockUI.OCHRE, 7.0, 18.0))
	b.add_theme_stylebox_override("pressed", BlockUI.Slab.make(BlockUI.OCHRE.darkened(0.1), 7.0, 18.0, true))
	b.add_theme_stylebox_override("disabled", BlockUI.Slab.make(Color(face.darkened(0.45), 0.7), 7.0, 18.0))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]: b.add_theme_color_override(c, BlockUI.STEEL)
	b.add_theme_color_override("font_disabled_color", Color(BlockUI.STEEL, 0.6))
	return b

static func sb(bg: Color, edge: Color, border := 1, radius := 2, margin := 8.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = edge
	s.set_border_width_all(border)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	s.anti_aliasing = true
	return s

static func theme() -> Theme:
	if _theme != null: return _theme
	var t := Theme.new()
	t.default_font_size = 15
	t.default_font = font_body()
	var panel := BlockUI.Slab.make(BG, 6.0, 16.0)
	t.set_stylebox("panel", "Panel", panel)
	t.set_stylebox("panel", "PanelContainer", panel)
	var bn := BlockUI.Slab.make(BlockUI.STEEL_HI, 4.0, 10.0)
	var bh := BlockUI.Slab.make(BlockUI.STEEL_HI.lightened(0.14), 4.0, 10.0)
	var bp := BlockUI.Slab.make(ACCENT.darkened(0.45), 4.0, 10.0, true)
	var bd := BlockUI.Slab.make(Color(BlockUI.STEEL.lightened(0.03), 0.9), 4.0, 10.0)
	for cls in ["Button", "OptionButton", "CheckBox", "MenuButton"]:
		t.set_stylebox("normal", cls, bn)
		t.set_stylebox("hover", cls, bh)
		t.set_stylebox("pressed", cls, bp)
		t.set_stylebox("hover_pressed", cls, bp)
		t.set_stylebox("disabled", cls, bd)
		t.set_stylebox("focus", cls, StyleBoxEmpty.new())
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_hover_color", cls, Color(1.0, 0.87, 0.55))
		t.set_color("font_pressed_color", cls, Color(1.0, 0.9, 0.6))
		t.set_color("font_hover_pressed_color", cls, Color(1.0, 0.9, 0.6))
		t.set_color("font_focus_color", cls, TEXT)
		t.set_color("font_disabled_color", cls, Color(0.45, 0.46, 0.42))
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.6))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 1)
	t.set_stylebox("background", "ProgressBar", sb(Color(0, 0, 0, 0.45), Color(0, 0, 0, 0), 0, 0, 0.0))
	t.set_stylebox("fill", "ProgressBar", sb(ACCENT.darkened(0.1), Color(0, 0, 0, 0), 0, 1, 0.0))
	t.set_color("font_color", "ProgressBar", TEXT)
	t.set_stylebox("slider", "HSlider", sb(Color(0, 0, 0, 0.45), Color(0, 0, 0, 0), 0, 0, 4.0))
	t.set_stylebox("grabber_area", "HSlider", sb(ACCENT.darkened(0.2), Color(0, 0, 0, 0), 0, 0, 4.0))
	t.set_stylebox("grabber_area_highlight", "HSlider", sb(ACCENT, Color(0, 0, 0, 0), 0, 2, 3.0))
	t.set_stylebox("panel", "PopupMenu", sb(BG, EDGE, 1, 2, 6.0))
	t.set_stylebox("hover", "PopupMenu", sb(Color(0.25, 0.21, 0.12), ACCENT, 0, 1, 4.0))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color(1.0, 0.88, 0.55))
	t.set_stylebox("panel", "TooltipPanel", sb(BG, ACCENT.darkened(0.3), 1, 2, 6.0))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	_theme = t
	return t

static func label(parent: Node, text: String, size := 15, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent != null: parent.add_child(l)
	return l

static func outline(l: Label, px := 5) -> Label:
	l.add_theme_constant_override("outline_size", px)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	return l

static func button(parent: Node, text: String, cb: Callable, min_size := Vector2(0, 34), size := 15) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = min_size
	b.add_theme_font_size_override("font_size", size)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	if cb.is_valid(): b.pressed.connect(cb)
	b.pressed.connect(func(): CoreAudio.ui("click", -12.0))
	b.mouse_entered.connect(func():
		if not b.disabled: CoreAudio.ui("hover", -24.0))
	if parent != null: parent.add_child(b)
	return b

static func panel(parent: Node, style: StyleBox = null) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	if style != null: p.add_theme_stylebox_override("panel", style)
	if parent != null: parent.add_child(p)
	return p

static func vbox(parent: Node, sep := 6) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent != null: parent.add_child(v)
	return v

static func hbox(parent: Node, sep := 6) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent != null: parent.add_child(h)
	return h

static func bar(parent: Node, min_size := Vector2(120, 8), fill := ACCENT) -> ProgressBar:
	var p := ProgressBar.new()
	p.custom_minimum_size = min_size
	p.show_percentage = false
	p.max_value = 1.0
	p.step = 0.0
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("fill", sb(fill, Color(0, 0, 0, 0), 0, 1, 0.0))
	if parent != null: parent.add_child(p)
	return p

static func spacer(parent: Node, h := 8.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c

## Health fraction of any unit (soldier body, vehicle hp, structure hp).
static func hp_frac(u) -> float:
	if not is_instance_valid(u): return 0.0
	if not u.alive: return 0.0
	var body = u.get("body")
	if body != null and body is Object and body.has_method("total"):
		var mt := 440.0
		if body.has_method("max_total"): mt = body.max_total()
		return clampf(body.total() / maxf(mt, 1.0), 0.0, 1.0)
	var hp = u.get("hp")
	if hp == null: return 1.0
	var mx = u.get("max_hp")
	if mx == null: mx = u.get("hp_max")
	if mx == null:
		var sc = u.get_script()
		if sc != null:
			var cm: Dictionary = sc.get_script_constant_map()
			mx = cm.get("HP_MAX", cm.get("MAX_HP", 1000.0))
		else: mx = 1000.0
	return clampf(float(hp) / maxf(float(mx), 1.0), 0.0, 1.0)

static func hp_color(f: float) -> Color:
	if f > 0.6: return Color(0.45, 0.85, 0.4).lerp(Color(0.85, 0.85, 0.35), (1.0 - f) / 0.4)
	if f > 0.3: return Color(0.9, 0.8, 0.3).lerp(Color(0.95, 0.5, 0.2), (0.6 - f) / 0.3)
	return Color(0.95, 0.4, 0.2).lerp(Color(0.85, 0.12, 0.1), (0.3 - f) / 0.3)

static func unit_name(u) -> String:
	if not is_instance_valid(u): return "?"
	match u.kind:
		Unit.Kind.SOLDIER:
			var r = u.get("role")
			return Defs.role_name(int(r)) if r != null else "Soldier"
		Unit.Kind.TANK: return u.title
		Unit.Kind.HELI: return "Gunship"
	return u.title

static func draw_chevrons(ci: CanvasItem, pos: Vector2, rank: int, s := 5.0, c := Color(1.0, 0.82, 0.35)) -> void:
	for i in rank:
		var y := pos.y - i * (s * 0.75)
		ci.draw_polyline(PackedVector2Array([Vector2(pos.x - s, y), Vector2(pos.x, y - s * 0.7), Vector2(pos.x + s, y)]), c, 2.0, true)
