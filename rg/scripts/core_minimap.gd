class_name CoreMinimap
extends Control
## OWNER: core agent. Minimap: terrain picture, capture points, bases, own units, spotted enemies,
## camera view. Left click/drag moves the camera; right click orders the selection to move there.
## Orientation: up = +Z (toward the red base for the blue player), right = -X (matches the default camera).

var tex: ImageTexture
var _t := 0.0
var _drag := false
const RES := 192

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_build_texture()

func _build_texture() -> void:
	if World.I == null: return
	var img := Image.create(RES, RES, false, Image.FORMAT_RGB8)
	var cols = World.I.get("col")
	var n = World.I.get("N")
	var has_col: bool = cols != null and cols is PackedColorArray and n != null and (cols as PackedColorArray).size() > 0
	var water_fn := World.I.has_method("is_water")
	for py in RES:
		for px in RES:
			var w := m2w(Vector2(px + 0.5, py + 0.5), Vector2(RES, RES))
			var h := World.height(w.x, w.z)
			var c := Color(0.35, 0.4, 0.25)
			if has_col:
				var s: int = int(n) + 1
				var ix := clampi(int(w.x + World.HALF), 0, int(n))
				var iz := clampi(int(w.z + World.HALF), 0, int(n))
				c = cols[iz * s + ix]
			else:
				c = Color(0.3, 0.38, 0.22).lerp(Color(0.6, 0.56, 0.42), clampf(h / 50.0, 0.0, 1.0))
			# hill shading from the north-west
			var dh := World.height(w.x + 2.0, w.z + 2.0) - h
			c = c.lightened(clampf(-dh * 0.08, 0.0, 0.25)).darkened(clampf(dh * 0.08, 0.0, 0.3))
			if water_fn and World.I.call("is_water", w.x, w.z): c = Color(0.17, 0.29, 0.36).lerp(c, 0.15)
			img.set_pixel(px, py, c)
	# buildings as dark blocks
	var bl = World.I.get("buildings")
	if bl is Array:
		for b in bl:
			if not is_instance_valid(b): continue
			var mp := w2m(b.global_position, Vector2(RES, RES))
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					var x := int(mp.x) + dx; var y := int(mp.y) + dy
					if x >= 0 and y >= 0 and x < RES and y < RES: img.set_pixel(x, y, Color(0.22, 0.2, 0.18))
	tex = ImageTexture.create_from_image(img)

## World -> minimap pixel (size = control size).
static func w2m(p: Vector3, sz: Vector2) -> Vector2:
	var hw := World.HALF
	return Vector2((hw - p.x) / (2.0 * hw) * sz.x, (hw - p.z) / (2.0 * hw) * sz.y)

static func m2w(m: Vector2, sz: Vector2) -> Vector3:
	var hw := World.HALF
	return Vector3(hw - m.x / sz.x * 2.0 * hw, 0.0, hw - m.y / sz.y * 2.0 * hw)

func _process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 0.1
		queue_redraw()
	if _drag and not Inp.down(MOUSE_BUTTON_LEFT): _drag = false
	if _drag and Commander.I != null:
		var lm := get_local_mouse_position()
		var w := m2w(lm.clamp(Vector2.ZERO, size), size)
		Commander.I.focus_on(Vector3(w.x, World.height(w.x, w.z), w.z), true)

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		var w := m2w(e.position, size)
		var p := Vector3(w.x, World.height(w.x, w.z), w.z)
		if e.button_index == MOUSE_BUTTON_LEFT and Commander.I != null:
			Commander.I.focus_on(p, true)
			_drag = true
			accept_event()
		elif e.button_index == MOUSE_BUTTON_RIGHT and Commander.I != null:
			Commander.I.order_move_to(p)
			accept_event()

func _draw() -> void:
	var sz := size
	if tex != null: draw_texture_rect(tex, Rect2(Vector2.ZERO, sz), false)
	else: draw_rect(Rect2(Vector2.ZERO, sz), Color(0.2, 0.25, 0.18))
	if Game.I == null: return
	var g := Game.I
	# capture points
	for pi in g.points.size():
		var cp = g.points[pi]
		var mp := w2m(cp.global_position, sz)
		var c: Color = cp.team_color()
		draw_circle(mp, 8.0, Color(0, 0, 0, 0.55))
		draw_arc(mp, 8.0, 0, TAU, 24, c, 2.0, true)
		if absf(cp.progress) > 0.01 and cp.owner_team < 0:
			var lc: Color = Defs.TEAM_MAIN[0] if cp.progress < 0 else Defs.TEAM_MAIN[1]
			draw_arc(mp, 5.0, -PI * 0.5, -PI * 0.5 + TAU * absf(cp.progress), 20, lc, 3.0)
		elif cp.owner_team >= 0:
			draw_circle(mp, 4.0, c)
		if cp.contested and int(Time.get_ticks_msec() / 250) % 2 == 0:
			draw_arc(mp, 11.0, 0, TAU, 24, Color(1, 1, 1, 0.8), 1.5)
		draw_string(get_theme_default_font(), mp + Vector2(-4, -11), String.chr(65 + pi), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.9))
	# units
	var pt := g.player_team
	for u in g.units:
		if not is_instance_valid(u) or not u.alive: continue
		if u.kind == Unit.Kind.SOLDIER and u.vehicle != null: continue
		var own: bool = u.team == pt
		if not own and not g.is_spotted(u): continue
		var mp := w2m(u.global_position, sz)
		var c: Color = Defs.TEAM_MAIN[u.team].lightened(0.15)
		if own and u.selected: c = Color(1, 1, 0.6)
		match u.kind:
			Unit.Kind.STRUCTURE:
				draw_rect(Rect2(mp - Vector2(4, 4), Vector2(8, 8)), Color(0, 0, 0, 0.7))
				draw_rect(Rect2(mp - Vector2(3, 3), Vector2(6, 6)), c)
			Unit.Kind.TANK:
				draw_rect(Rect2(mp - Vector2(3.5, 3.5), Vector2(7, 7)), Color(0, 0, 0, 0.7))
				draw_rect(Rect2(mp - Vector2(2.5, 2.5), Vector2(5, 5)), c)
			Unit.Kind.HELI:
				draw_colored_polygon(PackedVector2Array([mp + Vector2(0, -5), mp + Vector2(4.5, 4), mp + Vector2(-4.5, 4)]), c)
			_:
				draw_circle(mp, 2.2, Color(0, 0, 0, 0.6))
				draw_circle(mp, 1.6, c)
	# camera view (ground footprint of the screen corners)
	var cam := get_viewport().get_camera_3d()
	if cam != null and Commander.I != null and Commander.I.active():
		var vs := get_viewport().get_visible_rect().size
		var gy := Commander.I.focus.y
		var pts := PackedVector2Array()
		for corner in [Vector2(0, 0), Vector2(vs.x, 0), vs, Vector2(0, vs.y)]:
			var o := cam.project_ray_origin(corner)
			var d := cam.project_ray_normal(corner)
			var t := 350.0
			if d.y < -0.02: t = minf((gy - o.y) / d.y, 350.0)
			pts.append(w2m(o + d * t, sz))
		pts.append(pts[0])
		draw_polyline(pts, Color(1, 1, 1, 0.75), 1.2, true)
	if Player.I != null and Player.I.active() and is_instance_valid(Player.I.unit):
		var mp := w2m(Player.I.unit.global_position, sz)
		draw_arc(mp, 6.0, 0, TAU, 16, Color(1, 1, 1), 1.5)
	draw_rect(Rect2(Vector2.ZERO, sz), CoreUI.EDGE, false, 1.0)
