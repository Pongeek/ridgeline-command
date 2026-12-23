class_name CombatLootUI
extends CanvasLayer
## OWNER: combat agent. Loot screen: two columns (yours | body). Click an item to take it, "Take all",
## TAB / Esc closes. The game keeps running while it is open (danger!). Without a body: your own inventory.
## Uses the Inventory contract: items() -> [{id, name, kind, count, data}], take(id, to), take_all(to).

var soldier = null
var mine = null            # Inventory
var other = null           # Inventory of the body / pickup (or null)
var other_name := ""
var target = null          # the body / pickup node
var _root: Control
var _left: VBoxContainer
var _right: VBoxContainer
var _right_title: Label
var _left_title: Label
var _take_all: Button
var _status: Label
var _refresh_t := 0.0
var _sig := ""
var _open := false

func _ready() -> void:
	layer = 60
	_build()
	visible = false

func is_open() -> bool: return _open

func open(s, my_inv, other_inv, title: String, tgt) -> void:
	soldier = s
	mine = my_inv
	other = other_inv
	other_name = title
	target = tgt
	_open = true
	visible = true
	_sig = ""
	_rebuild()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if HUD.I != null: HUD.I.set("loot_open", true)
	if FX.I != null: FX.I.sound2d_key("bandage", 0.25, 1.4)

func close() -> void:
	_open = false
	visible = false
	if HUD.I != null: HUD.I.set("loot_open", false)
	if Player.I != null and Player.I.active():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.065, 0.06, 0.92)
	sb.border_color = Color(0.45, 0.42, 0.3, 0.9)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(14)
	sb.set_corner_radius_all(3)
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(860, 520)
	panel.position = Vector2(-430, -260)
	_root.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var head := Label.new()
	head.text = "Search: click an item to take it. Tab or Esc closes. You can still be shot."
	head.add_theme_color_override("font_color", Color(0.85, 0.8, 0.6))
	head.add_theme_font_size_override("font_size", 15)
	v.add_child(head)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(cols)
	var lc := _column(cols)
	_left_title = lc[0]
	_left = lc[1]
	var rc := _column(cols)
	_right_title = rc[0]
	_right = rc[1]
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	v.add_child(bottom)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.add_theme_color_override("font_color", Color(0.7, 0.75, 0.7))
	bottom.add_child(_status)
	_take_all = Button.new()
	_take_all.text = "  Take all  "
	_take_all.pressed.connect(_on_take_all)
	bottom.add_child(_take_all)
	var cb := Button.new()
	cb.text = "  Close  "
	cb.pressed.connect(close)
	bottom.add_child(cb)

func _column(parent: Control) -> Array:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	var t := Label.new()
	t.add_theme_font_size_override("font_size", 18)
	t.add_theme_color_override("font_color", Color(0.95, 0.92, 0.8))
	box.add_child(t)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.custom_minimum_size = Vector2(400, 400)
	box.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 3)
	sc.add_child(list)
	return [t, list]

func _items(inv) -> Array:
	if inv == null or not inv.has_method("items"): return []
	var r = inv.items()
	return r if r is Array else []

func _label(it: Dictionary) -> String:
	var n := str(it.get("name", "?"))
	var c := int(it.get("count", 1))
	var kind := str(it.get("kind", ""))
	var extra := ""
	var d = it.get("data")
	if d is Dictionary:
		if d.has("dur") and d.has("max") and float(d["max"]) > 0.0: extra += "   %d%%" % int(100.0 * float(d["dur"]) / float(d["max"]))
		if d.has("loaded"): extra += "   [%s in mag, %s spare]" % [str(d["loaded"]), str(d.get("mags", 0))]
	var pre: String = {"weapon": "▣ ", "ammo": "≡ ", "grenade": "● ", "med": "+ ", "armor": "◆ ", "helmet": "◆ ", "intel": "★ "}.get(kind, "· ")
	return "%s%s%s%s" % [pre, n, ("  x%d" % c) if c > 1 else "", extra]

func _rebuild() -> void:
	var mi := _items(mine)
	var oi := _items(other)
	_sig = str(mi.size()) + "|" + str(oi.size()) + "|" + str(mi.hash()) + "|" + str(oi.hash())
	for c in _left.get_children(): c.queue_free()
	for c in _right.get_children(): c.queue_free()
	_left_title.text = "YOU"
	_right_title.text = other_name.to_upper() if other != null else "—"
	for it in mi:
		var b := _item_button(it)
		b.pressed.connect(_on_use_mine.bind(it))
		_left.add_child(b)
	if mi.is_empty(): _left.add_child(_empty("(nothing)"))
	if other != null:
		for it in oi:
			var b2 := _item_button(it)
			b2.pressed.connect(_on_take.bind(it))
			_right.add_child(b2)
		if oi.is_empty(): _right.add_child(_empty("(empty)"))
	else:
		_right.add_child(_empty("Look at a body or a dropped weapon\nwithin reach and press TAB to search it."))
	_take_all.disabled = other == null or oi.is_empty()

func _item_button(it: Dictionary) -> Button:
	var b := Button.new()
	b.text = _label(it)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(380, 30)
	b.focus_mode = Control.FOCUS_NONE
	return b

func _empty(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", Color(0.6, 0.6, 0.58))
	return l

func _on_take(it: Dictionary) -> void:
	if other == null or mine == null: return
	var ok = other.take(it.get("id", -1), mine)
	_status.text = ("Took %s" % str(it.get("name", ""))) if ok else ("Can't take %s" % str(it.get("name", "")))
	if FX.I != null: FX.I.sound2d_key("mag_in" if ok else "click", 0.5)
	_rebuild()

func _on_take_all() -> void:
	if other == null or mine == null: return
	other.take_all(mine)
	_status.text = "Took everything you could carry"
	if FX.I != null: FX.I.sound2d_key("mag_out", 0.5)
	_rebuild()

func _on_use_mine(it: Dictionary) -> void:
	# clicking one of your own meds uses it on yourself
	if str(it.get("kind", "")) == "med" and soldier != null and is_instance_valid(soldier) and soldier.has_method("use_med"):
		var kind := str(CU.prop(it.get("data"), ["med", "kind"], it.get("name", ""))).to_lower()
		soldier.use_med(kind, soldier)
		_status.text = "Using %s" % str(it.get("name", ""))
		if FX.I != null: FX.I.sound2d_key("bandage", 0.5)
		_rebuild()

func _process(dt: float) -> void:
	if not _open: return
	# close when the body is gone / too far, or we died
	if soldier == null or not is_instance_valid(soldier) or not soldier.alive:
		close(); return
	if target != null:
		if not is_instance_valid(target) or (target as Node3D).global_position.distance_to(soldier.global_position) > 3.2:
			close(); return
	_refresh_t -= dt
	if _refresh_t <= 0.0:
		_refresh_t = 0.3
		var mi := _items(mine)
		var oi := _items(other)
		var sig := str(mi.size()) + "|" + str(oi.size()) + "|" + str(mi.hash()) + "|" + str(oi.hash())
		if sig != _sig: _rebuild()
