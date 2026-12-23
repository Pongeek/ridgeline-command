class_name BlockUI
## The interface is made of the same painted blocks as the world: slab style boxes, block lettering,
## block icons, tiles that sink when pressed.

const STEEL := Color("1e2a30")
const STEEL_HI := Color("33454e")
const BONE := Color("d8cdb0")
const OCHRE := Color("f2b33d")
const RUST := Color("b5512e")
const MOSS := Color("7f9656")

## A slab: face, lit top edge, heavy bottom edge. pressed = sunk.
class Slab extends StyleBox:
	var face := STEEL
	var depth := 4.0
	var sunk := false
	var edge := Color(0, 0, 0, 0)

	static func make(c: Color, d := 4.0, margin := 10.0, s := false, e := Color(0, 0, 0, 0)) -> Slab:
		var b := Slab.new()
		b.face = c; b.depth = d; b.sunk = s; b.edge = e
		b.content_margin_left = margin
		b.content_margin_right = margin
		b.content_margin_top = margin * 0.7 + (d if s else 0.0)
		b.content_margin_bottom = margin * 0.7 + (0.0 if s else d)
		return b

	func _draw(ci: RID, r: Rect2) -> void:
		var f := Rect2(r.position + Vector2(0, depth if sunk else 0.0), r.size - Vector2(0, depth))
		if not sunk: RenderingServer.canvas_item_add_rect(ci, Rect2(r.position.x, r.end.y - depth, r.size.x, depth), Color(face.darkened(0.55), face.a))
		RenderingServer.canvas_item_add_rect(ci, f, face)
		RenderingServer.canvas_item_add_rect(ci, Rect2(f.position, Vector2(f.size.x, 2)), Color(face.lightened(0.22), face.a))
		RenderingServer.canvas_item_add_rect(ci, Rect2(f.position, Vector2(2, f.size.y)), Color(face.lightened(0.1), face.a))
		if edge.a > 0.0:
			for q in [Rect2(f.position, Vector2(f.size.x, 3)), Rect2(f.position.x, f.end.y - 3, f.size.x, 3), Rect2(f.position, Vector2(3, f.size.y)), Rect2(f.end.x - 3, f.position.y, 3, f.size.y)]:
				RenderingServer.canvas_item_add_rect(ci, q, edge)

const GLYPH := {"A": [14,17,17,31,17,17,17], "B": [30,17,17,30,17,17,30], "C": [14,17,16,16,16,17,14], "D": [30,17,17,17,17,17,30],
	"E": [31,16,16,30,16,16,31], "F": [31,16,16,30,16,16,16], "G": [14,17,16,23,17,17,14], "H": [17,17,17,31,17,17,17], "I": [14,4,4,4,4,4,14],
	"J": [7,2,2,2,2,18,12], "K": [17,18,20,24,20,18,17], "L": [16,16,16,16,16,16,31], "M": [17,27,21,21,17,17,17], "N": [17,25,21,19,17,17,17],
	"O": [14,17,17,17,17,17,14], "P": [30,17,17,30,16,16,16], "Q": [14,17,17,17,21,18,13], "R": [30,17,17,30,20,18,17], "S": [15,16,16,14,1,1,30],
	"T": [31,4,4,4,4,4,4], "U": [17,17,17,17,17,17,14], "V": [17,17,17,17,17,10,4], "W": [17,17,17,21,21,27,17], "X": [17,17,10,4,10,17,17],
	"Y": [17,17,10,4,4,4,4], "Z": [31,1,2,4,8,16,31], " ": [0,0,0,0,0,0,0]}

## Lettering made of blocks. Each cell keeps its own offset so the intro can drop and blast them.
class Letters extends Control:
	var cells: Array = []        # {g: Vector2 grid, p: Vector2 offset px, v: Vector2, r: rot, w: spin, c: Color, col: letter index, a: alpha}
	var cell := 8.0
	var loose := false           # physics running (blasted)

	func setup(text: String, size_px: float, color: Color) -> Letters:
		cell = size_px
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(text)
		cells.clear()
		for i in text.length():
			var rows: Array = GLYPH.get(text[i], GLYPH[" "])
			for y in 7:
				for x in 5:
					if int(rows[y]) & (1 << (4 - x)):
						var j := rng.randf_range(-0.05, 0.05)
						cells.append({g = Vector2(i * 6 + x, y), p = Vector2.ZERO, v = Vector2.ZERO, r = 0.0, w = 0.0, a = 1.0, col = i,
							c = Color(color.r + j, color.g + j, color.b + j).darkened(y * 0.025)})
		custom_minimum_size = Vector2((text.length() * 6 - 1) * cell, 7 * cell + cell * 0.6)
		size = custom_minimum_size
		queue_redraw()
		return self

	func blast(from: Vector2, power: float) -> void:
		loose = true
		for q in cells:
			var pos: Vector2 = (q.g + Vector2(0.5, 0.5)) * cell
			var d := pos - from
			q.v = d.normalized() * power * randf_range(0.5, 1.4) / (1.0 + d.length() / 420.0) + Vector2(randf_range(-160, 160), randf_range(-420, -60))
			q.w = randf_range(-9.0, 9.0)

	func step(dt: float) -> void:
		for q in cells:
			q.v += Vector2(0, 1500.0) * dt
			q.p += q.v * dt
			q.r += q.w * dt
		queue_redraw()

	func _draw() -> void:
		var d := maxf(cell * 0.28, 2.0)
		var full := Vector2(cell, cell)
		for q in cells:
			if q.a > 0.0: draw_rect(Rect2(q.g * cell + q.p + Vector2(d, d * 1.6), full), Color(0, 0, 0, 0.35 * q.a))
		for q in cells:
			if q.a <= 0.0: continue
			var c: Color = q.c
			c.a = q.a
			var at: Vector2 = q.g * cell + q.p
			if q.r != 0.0: draw_set_transform(at + full * 0.5, q.r, Vector2.ONE)
			else: draw_set_transform(at + full * 0.5, 0.0, Vector2.ONE)
			var h := full * 0.5
			draw_rect(Rect2(-h, full), c)
			draw_rect(Rect2(-h, Vector2(cell, d * 0.7)), Color(c.lightened(0.35), q.a))
			draw_rect(Rect2(Vector2(-h.x, h.y - d), Vector2(cell, d)), Color(c.darkened(0.45), q.a))
			draw_rect(Rect2(Vector2(h.x - 1.0, -h.y), Vector2(1.0, cell)), Color(c.darkened(0.5), q.a))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

# ------------------------------------------------------------------ icons: '#' main, '+' accent
const ICONS := {
	"squad": ["..##....##..", "..##....##..", "...........", ".####..####.", ".####..####.", ".#+##..##+#.", "..##....##..", "..##....##.."],
	"tank": ["............", "...#####....", "...#########", "...#####....", ".##########.", "############", "#+#+#+#+#+##", ".##########."],
	"heli": ["############", ".....#......", "...#####....", "#.#######+..", "##########++", "#..########.", "....#..#....", "..########.."],
	"jeep": ["............", "....#++#....", "...#...#....", "..#....#....", "###########.", "############", ".##....##.#.", ".##....##..."],
	"apc": ["......##....", ".....####+++", "..#########.", ".###########", "############", "############", ".##.##.##.#.", ".##.##.##..."],
	"hq": [".....+++....", ".....#......", ".##########.", ".#..#..#..#.", ".##########.", ".#..#..#..#.", ".####..####.", ".####..####."],
	"barracks": ["............", "....####....", "..########..", "############", "##.##..##.##", "############", "#####..#####", "#####..#####"],
	"factory": [".##.........", ".##..#..#..#", ".##.##.##.##", "############", "############", "###......###", "###.++++.###", "###.++++.###"],
	"pad": ["++........++", "+..........+", "...##..##...", "...######...", "...######...", "...##..##...", "+..........+", "++........++"],
	"depot": ["............", "...#####....", "...##+##....", "...#####....", "###########.", "##+##.##+##.", "###########.", "###########."],
	"armory": ["....#.......", "...###..#...", "...###.###..", "...###.###..", "...###.###..", "...+++.+++..", "...+++.+++..", "...+++.+++.."],
	"tower": ["..#######+++", "..#######...", "############", "############", "...######...", "....####....", "....####....", "...######..."],
	"shell": ["..#...#...#.", "..#...#...#.", ".###.###.###", ".###.###.###", ".+++.+++.+++", "............", "############", "..##....##.."],
	"jet": [".....##.....", ".....##.....", "....####....", "..########..", "############", ".....##.....", "....####....", "...+.++.+..."],
	"smoke": ["....###.....", "..#######...", ".#########..", "############", ".##########.", "...#####....", ".....+......", ".....+......"],
	"eye": ["............", "...######...", ".##......##.", "##...++...##", "##...++...##", ".##......##.", "...######...", "............"],
	"chute": ["...######...", ".##########.", "############", "#..#....#..#", ".#..#..#..#.", "..#.#..#.#..", "....#++#....", ".....++....."],
	"wrench": [".##...##....", "###...###...", "###...###...", ".#######....", "...####.....", "...####.....", "...++++.....", "...++++....."],
	"bullet": [".....##.....", "....####....", "....####....", "....####....", "....++++....", "....++++....", "....++++....", "...++++++..."],
	"plate": [".##......##.", ".####..####.", ".##########.", ".####++####.", ".####++####.", ".##########.", "..########..", "....####...."],
	"clock": ["...######...", "..#......#..", ".#...#....#.", ".#...#....#.", ".#...####.#.", ".#........#.", "..#......#..", "...######..."],
	"cross": ["....####....", "....####....", "############", "############", "############", "############", "....####....", "....####...."],
	"walls": ["#####.######", "#####.######", "............", "##.######.##", "##.######.##", "............", "#####.######", "#####.######"],
	"truck": ["............", "#######.....", "#######.###.", "#######.#.#.", "#######.####", "############", ".##....##.#.", ".##....##..."],
	"gear": ["....#..#....", "..########..", ".####..####.", "####....####", "####....####", ".####..####.", "..########..", "....#..#...."],
	"rocket": [".........###", "........####", "......####..", ".....####...", "...####.....", "..####......", "+###........", "++.........."],
	"star": [".....##.....", ".....##.....", "############", ".##########.", "...######...", "..########..", ".###....###.", ".#........#."],
	"coins": ["...######...", "..##++++##..", "..##+######.", "..##++++##..", "..######+##.", "..##++++##..", "..########..", "....####...."],
	"flame": [".....#......", "....##......", "...####.#...", "..######.#..", ".###+#####..", ".##+++####..", "..#+++##....", "...####....."],
	"scope": [".....##.....", "...######...", "..#..##..#..", ".#...++...#.", ".#...++...#.", "..#..##..#..", "...######...", ".....##....."],
	"lock": ["....####....", "...#....#...", "...#....#...", "..########..", "..###++###..", "..###++###..", "..########..", "............"],
}

static func draw_icon(ci: CanvasItem, id: String, at: Vector2, px: float, main: Color, accent := OCHRE) -> void:
	IconAtlas.icon(ci, id, at, px, main, accent)

class Icon extends Control:
	var id := "star"
	var px := 3.0
	var col := BONE
	var accent := OCHRE
	func setup(i: String, p: float, c := BONE, a := OCHRE) -> Icon:
		id = i; px = p; col = c; accent = a
		custom_minimum_size = Vector2(12, 8) * p
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		return self
	func _draw() -> void: BlockUI.draw_icon(self, id, Vector2.ZERO, px, col, accent)

## Level markers as little blocks.
class Pips extends Control:
	var n := 0
	var mx := 3
	func setup(a: int, b: int) -> Pips:
		n = a; mx = b
		custom_minimum_size = Vector2(b * 20, 14)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		return self
	func _draw() -> void:
		for i in mx:
			var c := OCHRE if i < n else Color(0, 0, 0, 0.35)
			draw_rect(Rect2(i * 20, 0, 16, 10), c)
			draw_rect(Rect2(i * 20, 10, 16, 3), c.darkened(0.5))

## Command tile: icon, name, cost, hotkey, level pips, progress and queue count. Sinks when pressed.
class Tile extends Button:
	var icon_id := "star"
	var label_text := ""
	var key := ""
	var cost := ""
	var why := ""           # non-empty = blocked, shown in the detail plate
	var desc := ""
	var prog := -1.0
	var count := 0
	var lvl := -1
	var mx := 0
	var armed := false      # being placed right now
	var locked := false     # needs a building or perk first
	var flash := 0.0

	func setup(ic: String, nm: String, k: String, d: String, sz: Vector2) -> Tile:
		icon_id = ic; label_text = nm; key = k; desc = d
		custom_minimum_size = sz
		focus_mode = Control.FOCUS_NONE
		for s in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]: add_theme_stylebox_override(s, StyleBoxEmpty.new())
		return self

	func _draw() -> void:
		var down := button_pressed or get_draw_mode() == DRAW_PRESSED or get_draw_mode() == DRAW_HOVER_PRESSED
		var hov := is_hovered()
		var ok := why == ""
		var face := STEEL_HI if ok else STEEL.lightened(0.04)
		if hov: face = face.lightened(0.1)
		if armed: face = OCHRE.darkened(0.35)
		if flash > 0.0: face = face.lerp(OCHRE, flash)
		var off := Vector2(0, 4 if down else 0)
		var r := Rect2(off, size - Vector2(0, 4))
		if not down: draw_rect(Rect2(0, size.y - 4, size.x, 4), face.darkened(0.55))
		draw_rect(r, face)
		draw_rect(Rect2(r.position, Vector2(r.size.x, 2)), face.lightened(0.2))
		if prog >= 0.0:
			var h := r.size.y * clampf(prog, 0.0, 1.0)
			draw_rect(Rect2(r.position + Vector2(0, r.size.y - h), Vector2(r.size.x, h)), Color(OCHRE, 0.28))
		var ink := BONE if ok or prog >= 0.0 else Color(BONE, 0.38)
		var acc := OCHRE if ok or prog >= 0.0 else Color(OCHRE, 0.35)
		var px := floorf(clampf((size.y - 34.0) / 8.0, 2.0, 5.0))
		BlockUI.draw_icon(self, "lock" if locked else icon_id, off + Vector2(8, 7), px, ink, acc)
		var f := CoreUI.font_bold()
		if key != "": draw_string(f, off + Vector2(0, 19), key, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 7, 14, Color(BONE, 0.65))
		if count > 0:
			draw_rect(Rect2(off + Vector2(size.x - 26, 24), Vector2(20, 17)), OCHRE)
			draw_string(f, off + Vector2(size.x - 26, 38), str(count), HORIZONTAL_ALIGNMENT_CENTER, 20, 15, STEEL)
		draw_string(f, off + Vector2(8, size.y - 11), label_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 14, 14, ink)
		if cost != "": draw_string(f, off + Vector2(0, size.y - 28), cost, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 7, 15, acc)
		for i in mx: draw_rect(Rect2(off + Vector2(size.x - 9 - (mx - i) * 11, 8), Vector2(8, 8)), OCHRE if i < lvl else Color(0, 0, 0, 0.4))
