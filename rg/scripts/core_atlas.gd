class_name IconAtlas
## One sprite sheet with every icon and every flag, built once at start. All UI pictures are drawn from this single
## texture, so the GPU can draw them in one go instead of cell by cell.
## (Soldiers are not sprites: they are 3D block models moved bone by bone, so they have no picture frames to pack.)

const CELL := 8                 # texels per icon block
const PAD := 4
static var tex: ImageTexture
static var img: Image
static var main_r := {}         # icon id -> Rect2 (main colour mask)
static var acc_r := {}          # icon id -> Rect2 (accent mask)
static var flag_r := {}         # nation id -> Rect2
static var build_us := 0

static func ready_() -> void:
	if tex != null: return
	var t0 := Time.get_ticks_usec()
	var ids: Array = BlockUI.ICONS.keys()
	var w := 12 * CELL + PAD * 2
	var h := 8 * CELL + PAD * 2
	var cols := 10
	var rows := ceili(ids.size() * 2.0 / cols)
	var fcols := cols * w / (60 + PAD * 2)
	img = Image.create(cols * w, rows * h + ceili(float(Nations.LIST.size()) / fcols) * (40 + PAD * 2), false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	for n in ids.size() * 2:
		var id: String = ids[n / 2]
		var want := "#" if n % 2 == 0 else "+"
		var o := Vector2i((n % cols) * w + PAD, (n / cols) * h + PAD)
		var art: Array = BlockUI.ICONS[id]
		for y in art.size():
			for x in (art[y] as String).length():
				if art[y][x] != want: continue
				img.fill_rect(Rect2i(o + Vector2i(x, y) * CELL, Vector2i(CELL, CELL)), Color.WHITE)
				img.fill_rect(Rect2i(o + Vector2i(x * CELL, y * CELL + CELL - 2), Vector2i(CELL, 2)), Color(0.70, 0.70, 0.70))
		(main_r if n % 2 == 0 else acc_r)[id] = Rect2(o, Vector2(12, 8) * CELL)
	for i in Nations.LIST.size():
		var id2: String = Nations.LIST[i].id
		var o2 := Vector2i((i % fcols) * (60 + PAD * 2) + PAD, rows * h + (i / fcols) * (40 + PAD * 2) + PAD)
		var fl := Nations.flag(id2).get_image()
		fl.convert(Image.FORMAT_RGBA8)
		img.blit_rect(fl, Rect2i(0, 0, 60, 40), o2)
		flag_r[id2] = Rect2(o2, Vector2(60, 40))
	img.generate_mipmaps()
	tex = ImageTexture.create_from_image(img)
	build_us = Time.get_ticks_usec() - t0

static func icon(ci: CanvasItem, id: String, at: Vector2, px: float, main: Color, accent: Color) -> void:
	ready_()
	if not main_r.has(id): id = "star"
	var r := Rect2(at, Vector2(12, 8) * px)
	ci.draw_texture_rect_region(tex, r, main_r[id], main)
	ci.draw_texture_rect_region(tex, r, acc_r[id], accent)

static func flag(ci: CanvasItem, id: String, r: Rect2, tint := Color.WHITE) -> void:
	ready_()
	ci.draw_texture_rect_region(tex, r, flag_r.get(id, Rect2()), tint)
