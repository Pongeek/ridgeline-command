class_name MenuUI
## Menu widgets: flags to pick a country, option chips, key caps, the two armies facing each other, crosshair preview.

## A country's flag on a slab. Lifts under the mouse, stands up when chosen.
class Flag extends Button:
	var id := ""
	var on := false
	var _y := 0.0
	func setup(i: String, sz := Vector2(92, 74)) -> Flag:
		id = i
		custom_minimum_size = sz
		focus_mode = Control.FOCUS_NONE
		tooltip_text = Nations.find(i).skill
		for s in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]: add_theme_stylebox_override(s, StyleBoxEmpty.new())
		mouse_entered.connect(func(): CoreAudio.ui("hover", -18.0))
		return self
	func _process(dt: float) -> void:
		var want := 1.0 if on else (0.6 if is_hovered() else 0.0)
		if absf(want - _y) < 0.002: return
		_y = lerpf(_y, want, 1.0 - exp(-dt * 16.0))
		queue_redraw()
	func _draw() -> void:
		var h := size.y - 22.0
		var up := Ease.out_back(_y) * 7.0
		var r := Rect2(4, 9.0 - up, size.x - 8, h - 9.0)
		draw_rect(Rect2(r.position + Vector2(0, r.size.y), Vector2(r.size.x, 4 + up * 0.6)), BlockUI.OCHRE.darkened(0.45) if on else Color(0, 0, 0, 0.45))
		IconAtlas.flag(self, id, r, Color.WHITE if on or is_hovered() else Color(0.72, 0.74, 0.76))
		if on: draw_rect(r.grow(1), BlockUI.OCHRE, false, 3.0)
		draw_string(CoreUI.font_bold(), Vector2(0, size.y - 3), Nations.find(id).name, HORIZONTAL_ALIGNMENT_CENTER, size.x, 14, BlockUI.OCHRE if on else CoreUI.DIM)

static func flags(parent: Node, sel: String, skip: String, cb: Callable) -> Array:
	var g := HFlowContainer.new()
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 4)
	parent.add_child(g)
	var all: Array = []
	for n in Nations.LIST:
		if n.id == skip: continue
		var f := Flag.new().setup(n.id)
		f.on = n.id == sel
		g.add_child(f)
		all.append(f)
	for f in all:
		f.pressed.connect(func():
			for o in all: o.on = o == f
			CoreAudio.ui("click", -8.0)
			cb.call(f.id))
	return all

## A row of choices where one is on. Everything is visible, no drop-down to open.
static func chips(parent: Node, title: String, items: Array, sel: int, cb: Callable, w := 0.0, label_w := 150.0) -> Array:
	var h := CoreUI.hbox(parent, 5)
	if title != "":
		var l := CoreUI.label(h, title, 17, CoreUI.TEXT)
		l.custom_minimum_size = Vector2(label_w, 0)
	var all: Array = []
	for i in items.size():
		var ii := i
		var b := CoreUI.button(h, str(items[i]), func(): pass, Vector2(w, 36), 16)
		b.toggle_mode = true
		b.add_theme_stylebox_override("pressed", BlockUI.Slab.make(BlockUI.OCHRE, 3.0, 11.0, true))
		b.add_theme_stylebox_override("hover_pressed", BlockUI.Slab.make(BlockUI.OCHRE.lightened(0.1), 3.0, 11.0, true))
		b.add_theme_color_override("font_pressed_color", BlockUI.STEEL)
		b.add_theme_color_override("font_hover_pressed_color", BlockUI.STEEL)
		b.set_pressed_no_signal(i == sel)
		all.append(b)
		b.pressed.connect(func():
			for k in all.size(): all[k].set_pressed_no_signal(k == ii)
			cb.call(ii))
	return all

## Both armies face each other across the river. The one memorable thing on the skirmish page.
class Faceoff extends Control:
	var _t := 0.0
	func _ready() -> void:
		custom_minimum_size = Vector2(0, 176)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func start() -> void: _t = 0.0
	func _process(dt: float) -> void:
		if is_visible_in_tree() and _t < 1.2:
			_t += dt
			queue_redraw()
	func _draw() -> void:
		var wx := CoreSettings.weather
		var night := CoreSettings.time_of_day == 4
		var sky: Color = [Color(0.45, 0.62, 0.80), Color(0.86, 0.62, 0.42), Color(0.45, 0.32, 0.42), Color(0.55, 0.58, 0.60), Color(0.07, 0.10, 0.20)][CoreSettings.time_of_day]
		if wx in [1, 2, 4]: sky = sky.lerp(Color(0.33, 0.38, 0.42), 0.7)
		if wx >= 5: sky = sky.lerp(Color(0.85, 0.60, 0.34), 0.65)
		var land := Color(0.40, 0.47, 0.25)
		if wx == 3: land = Color(0.85, 0.89, 0.93)
		if wx >= 5: land = Color(0.76, 0.54, 0.30)
		if night: land = land.darkened(0.6)
		var W := size.x
		var H := size.y - 4.0
		draw_rect(Rect2(0, 0, W, H), sky)
		if not wx in [1, 2, 3, 4, 6]: draw_rect(Rect2(W * 0.5 - 15, 22 if not night else 14, 30, 30), Color(1, 0.93, 0.72) if not night else Color(0.85, 0.9, 1.0))
		# stepped hills and the river between the two armies
		var c := 18.0
		for i in ceili(W / c):
			var u := (i + 0.5) * c / W - 0.5
			var far := roundf((2.2 + sin(i * 0.35) * 1.3 + sin(i * 0.13 + 2.0) * 1.2)) * 9.0
			draw_rect(Rect2(i * c, H - 58 - far, c, 58 + far), land.lerp(sky, 0.55))
			var near := roundf(absf(u) * 9.0) * 9.0
			draw_rect(Rect2(i * c, H - 26 - near, c, 26 + near), land.darkened(0.05 * (i % 3)))
			draw_rect(Rect2(i * c, H - 26 - near, c, 3), land.lightened(0.25))
		draw_rect(Rect2(W * 0.5 - 60, H - 24, 120, 24), Color(0.20, 0.42, 0.55).darkened(0.5 if night else 0.0))
		for side in 2:
			var id := CoreSettings.nation if side == 0 else CoreSettings.foe
			var n := Nations.find(id)
			var s := 1.0 if side == 0 else -1.0
			var k := Ease.out_back(clampf(_t / 0.45, 0.0, 1.0), 1.1)
			var x := W * 0.5 - s * lerpf(W * 0.62, W * 0.36, k)
			var col: Color = n.main
			if id != "" :
				draw_rect(Rect2(x - 62, 14, 4, H - 40), Color(0.15, 0.15, 0.15))
				IconAtlas.flag(self, id, Rect2(x - 58, 14, 116, 77))
			var veh: Color = (n.veh as Color).lightened(0.12)
			for j in 3:
				var kk := Ease.out_back(clampf((_t - 0.18 - j * 0.09) / 0.4, 0.0, 1.0))
				var ic: String = ["tank", "squad", "heli"][j]
				var px := 4.0 if j != 1 else 3.6
				var ix: float = x + s * (118.0 + [66.0, 0.0, 34.0][j]) - 24.0
				var iy: float = [H - 58.0, H - 60.0, 24.0][j] + (1.0 - kk) * 60.0
				draw_set_transform(Vector2(ix + 24, iy), 0.0, Vector2(-s if j != 1 else 1.0, 1))
				if side == 0 and j != 1: draw_set_transform(Vector2(ix + 24, iy), 0.0, Vector2(1, 1))
				BlockUI.draw_icon(self, ic, Vector2(-24, 0), px, Color(veh if j != 1 else (n.uni as Color).lightened(0.3), kk), Color(col, kk))
				draw_set_transform(Vector2.ZERO)
		if wx in [1, 2, 4]:
			for i in 60: draw_line(Vector2(fmod(i * 137.0, W), fmod(i * 71.0, H - 20)), Vector2(fmod(i * 137.0, W) - (4 if wx != 4 else 14), fmod(i * 71.0, H - 20) + 14), Color(0.8, 0.88, 1.0, 0.4), 1.5)
		if wx == 3:
			for i in 70: draw_rect(Rect2(fmod(i * 131.0, W), fmod(i * 73.0, H), 4, 4), Color(1, 1, 1, 0.85))
		if wx == 6: draw_rect(Rect2(0, 0, W, H), Color(0.80, 0.52, 0.26, 0.45))
		draw_rect(Rect2(0, H, W, 4), Color(0, 0, 0, 0.5))

## What a country brings: one row per thing, icon first.
static func dossier(box: VBoxContainer, id: String, big := true) -> void:
	for c in box.get_children(): box.remove_child(c); c.queue_free()
	var n := Nations.find(id)
	var rows := [["star", "", n.skill], ["squad", n.sf.name, n.sf.desc], ["tank", "%s tank" % n.tank.name, "%s armor, reloads in %d%% of the usual time, %s." % ["Thick" if n.tank.armor > 1.1 else "Normal", int(n.tank.reload * 100), "quick" if n.tank.speed > 1.05 else ("slow" if n.tank.speed < 0.95 else "steady")]],
		["heli", "%s gunship" % n.heli.name, "Rockets ready again in %d%% of the usual time." % int(n.heli.reload * 100)], ["jet", Nations.STRIKES[n.strike][0], Nations.STRIKES[n.strike][1]], ["rocket", Nations.SIGNS[n.sign][0], Nations.SIGNS[n.sign][4]]]
	if not big: rows = [rows[0], rows[5]]
	for r in rows:
		var h := CoreUI.hbox(box, 14)
		h.add_child(BlockUI.Icon.new().setup(r[0], 3.5, BlockUI.BONE, (n.main as Color).lightened(0.15)))
		var v := CoreUI.vbox(h, 0)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if r[1] != "": CoreUI.heading(v, r[1], 19, CoreUI.TEXT)
		var l := CoreUI.label(v, r[2], 16, CoreUI.DIM if r[1] != "" else CoreUI.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(200, 0)

## Key on the keyboard, drawn like the real thing. Returns its width.
static func cap(ci: CanvasItem, p: Vector2, t: String, h := 24.0, a := 1.0) -> float:
	var f := CoreUI.font_bold()
	var fs := int(h * 0.62)
	var w := maxf(f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + h * 0.6, h)
	ci.draw_rect(Rect2(p + Vector2(0, h - 4), Vector2(w, 5)), Color(BlockUI.BONE.darkened(0.6), a))
	ci.draw_rect(Rect2(p, Vector2(w, h - 3)), Color(BlockUI.BONE, a))
	ci.draw_rect(Rect2(p, Vector2(w, 2)), Color(BlockUI.BONE.lightened(0.5), a))
	ci.draw_string(f, p + Vector2(0, h * 0.70), t, HORIZONTAL_ALIGNMENT_CENTER, w, fs, Color(BlockUI.STEEL, a))
	return w

## Hints in one line: [[keys, what it does], ...], centred on x.
static func hints(ci: CanvasItem, x: float, y: float, list: Array, h := 24.0, a := 1.0, center := true) -> void:
	var f := CoreUI.font_body()
	var fs := int(h * 0.66)
	var tot := 0.0
	var parts: Array = []
	for q in list:
		var kw := maxf(CoreUI.font_bold().get_string_size(q[0], HORIZONTAL_ALIGNMENT_LEFT, -1, int(h * 0.62)).x + h * 0.6, h)
		var tw := f.get_string_size(q[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		parts.append([kw, tw])
		tot += kw + tw + 7.0 + 20.0
	var cx := x - (tot - 20.0) * 0.5 if center else x
	for i in list.size():
		cap(ci, Vector2(cx, y), list[i][0], h, a)
		cx += parts[i][0] + 7.0
		ci.draw_string_outline(f, Vector2(cx, y + h * 0.70), list[i][1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.65 * a))
		ci.draw_string(f, Vector2(cx, y + h * 0.70), list[i][1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(CoreUI.TEXT, a))
		cx += parts[i][1] + 20.0

class KeyRow extends Control:
	var keys: Array = []
	var what := ""
	func setup(k: Array, w: String) -> KeyRow:
		keys = k; what = w
		custom_minimum_size = Vector2(500, 33)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		return self
	func _draw() -> void:
		var x := 0.0
		for k in keys: x += MenuUI.cap(self, Vector2(x, 3), k, 25.0) + 4.0
		draw_string(CoreUI.font_body(), Vector2(maxf(x + 8, 172), 21), what, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, CoreUI.TEXT)

const KEYS := {
	"Command": [[["Left click"], "Select a squad. Drag for a box"], [["Shift", "Click"], "Add to the selection"], [["Double click"], "Every unit of that type on screen"],
		[["Right click"], "Move there, attack an enemy, or enter a house"], [["G"], "Attack: then click an enemy or a place"], [["H"], "Stop"], [["R"], "Retreat to base"],
		[["B"], "Build sandbags (40 supply)"], [["T"], "Refill a squad near the barracks"], [["F"], "Ride the unit. F again comes back"],
		[["Z", "X", "C"], "Buy a squad, a tank, a gunship"], [["V", "N"], "Buildings, research"], [["F1", "F7"], "Artillery, air strike and other support"],
		[["Ctrl", "1-9"], "Save a group. The number brings it back"], [["Ctrl", "Right click"], "Where new units gather"], [["W", "A", "S", "D"], "Move the camera"], [["Q", "E"], "Turn it"],
		[["Wheel"], "Zoom. Middle mouse turns and tilts"], [["Space", "Home"], "Go to the selection, to the base"], [["-", "="], "Slower, faster (0.5 to 3)"]],
	"On foot": [[["Left mouse"], "Fire"], [["Right mouse"], "Aim"], [["R"], "Reload"], [["V"], "Change the sight on this gun"], [["1", "2", "3"], "Weapons"], [["G"], "Throw a grenade"],
		[["Shift"], "Sprint, or hold your breath in a scope"], [["Space"], "Jump. Climbs walls and windows"], [["C", "Z"], "Crouch, lie down"], [["Q", "E"], "Lean"], [["Tab"], "Search a body"], [["I"], "Look at your gun"],
		[["Middle mouse"], "Squad: attack or go where you look"], [["H"], "Squad, on me"], [["J"], "Squad, hold here"], [["U"], "Everyone near: attack or go there"],
		[["F"], "Back to command"], [["Esc"], "Pause"]],
	"Vehicles": [[["W", "A", "S", "D"], "Drive"], [["Mouse"], "Turn the turret"], [["Left mouse"], "Main gun"], [["Right mouse"], "Zoom"], [["1", "2"], "Type of shell"], [["Space"], "Brake in a tank, climb in a gunship"], [["Ctrl"], "Gunship: go down"], [["F"], "Back to command"]],
}

## A piece of battlefield behind the player's own crosshair.
class CrossPreview extends Control:
	var _t := 0.0
	func _ready() -> void:
		custom_minimum_size = Vector2(250, 170)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(dt: float) -> void:
		if is_visible_in_tree(): _t += dt; queue_redraw()
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.62, 0.66, 0.70))
		draw_rect(Rect2(0, size.y * 0.55, size.x, size.y * 0.45), Color(0.38, 0.44, 0.26))
		draw_rect(Rect2(20, 34, 80, size.y * 0.55 - 34), Color(0.62, 0.36, 0.28))
		for i in 3: draw_rect(Rect2(30 + i * 24, 48, 12, 16), Color(0.15, 0.17, 0.2))
		BlockUI.draw_icon(self, "squad", Vector2(size.x * 0.5 + 34, size.y * 0.5 - 14), 4.0, Color(0.34, 0.30, 0.22))
		var shot := fmod(_t, 1.6)
		CoreFpsHud.cross(self, size * 0.5, 9.0 + (Ease.pulse(clampf(shot / 0.5, 0.0, 1.0)) * 14.0 if CoreSettings.cross_dyn else 0.0))
