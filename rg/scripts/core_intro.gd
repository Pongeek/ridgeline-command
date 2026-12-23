class_name CoreIntro
extends CanvasLayer
## Launch intro (once per run): the title drops in block by block, a shell whistles in and blows it apart,
## and the live battlefield is behind it. Any key or click skips. Also the goodbye screen on quit.

static var played := false
static var leaving := false
signal finished
var back: ColorRect
var holder: Control
var title: BlockUI.Letters
var sub: BlockUI.Letters
var white: ColorRect
var t := 0.0
var _landed := {}
var _whistle := false
var _boom := false
var _done := false
var bye := false

func _init() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS

func _ready() -> void:
	add_to_group("intro")
	back = ColorRect.new()
	back.color = BlockUI.STEEL.darkened(0.35)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	holder = Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	white = ColorRect.new()
	white.color = Color(1, 0.93, 0.78, 0.0)
	white.set_anchors_preset(Control.PRESET_FULL_RECT)
	white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(white)
	if bye: _start_bye()
	else:
		played = true
		_start_intro()

func _centered(l: Control, y: float) -> void:
	var vs := get_viewport().get_visible_rect().size
	l.position = Vector2((vs.x - l.custom_minimum_size.x) * 0.5, vs.y * y)
	holder.add_child(l)

func _start_intro() -> void:
	var vs := get_viewport().get_visible_rect().size
	var px := floorf(vs.x / 80.0)
	title = BlockUI.Letters.new().setup("RIDGELINE", px, BlockUI.OCHRE)
	_centered(title, 0.33)
	sub = BlockUI.Letters.new().setup("COMMAND", floorf(px * 0.5), BlockUI.BONE)
	_centered(sub, 0.33 + px * 8.6 / vs.y)
	for q in title.cells:
		q["at"] = 0.35 + q.col * 0.17 + (6.0 - q.g.y) * 0.035 + randf() * 0.03
		q.p.y = -vs.y
	for q in sub.cells: q.a = 0.0
	holder.pivot_offset = vs * 0.5

func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	t += dt
	if bye:
		_tick_bye(dt)
		return
	if not _done and t > 0.3 and (Input.is_anything_pressed()):
		_finish()
		return
	if not _boom:
		for q in title.cells:
			var k := (t - float(q.at)) / 0.26
			if k <= 0.0: continue
			q.p.y = -get_viewport().get_visible_rect().size.y * (1.0 - minf(k * k, 1.0))
			if k >= 1.0 and q.g.y == 0 and not _landed.has(q.col):
				_landed[q.col] = true
				CoreAudio.ui("thud", -5.0, 0.9 + q.col * 0.035)
				holder.position.y = 7.0
		title.queue_redraw()
		holder.position.y = lerpf(holder.position.y, 0.0, minf(1.0, dt * 14.0))
		if t > 2.25 and not _landed.has("sub"):
			_landed["sub"] = true
			for q in sub.cells: q.a = 1.0
			sub.queue_redraw()
			holder.position.y = 16.0
			CoreAudio.ui("thud", 0.0, 0.62)
		if t > 2.9 and not _whistle:
			_whistle = true
			CoreAudio.ui("whistle", -7.0, 1.25)
		if t > 4.15:
			_boom = true
			var c := title.custom_minimum_size * Vector2(0.56, 0.7)
			title.blast(c, 2300.0)
			sub.blast(c - Vector2(sub.position - title.position), 1900.0)
			white.color.a = 1.0
			back.color.a = 0.0
			CoreAudio.ui("blast", 0.0)
	else:
		title.step(dt)
		sub.step(dt)
		white.color.a = maxf(0.0, white.color.a - dt * 1.7)
		if t > 5.0: _finish()
		if t > 6.4: queue_free()

func _finish() -> void:
	if _done: return
	_done = true
	finished.emit()
	if not _boom: queue_free()

# ------------------------------------------------------------------ goodbye
static func say_goodbye(from: Node) -> void:
	if leaving: return
	leaving = true
	if DisplayServer.get_name() == "headless":
		from.get_tree().quit()
		return
	var c := CoreIntro.new()
	c.bye = true
	from.get_tree().root.add_child(c)

func _start_bye() -> void:
	back.color = Color(BlockUI.STEEL.darkened(0.35), 0.0)
	var vs := get_viewport().get_visible_rect().size
	title = BlockUI.Letters.new().setup("BYE BYE", floorf(vs.x / 110.0), BlockUI.OCHRE)
	_centered(title, 0.36)
	sub = BlockUI.Letters.new().setup("MY HERO", floorf(vs.x / 150.0), BlockUI.BONE)
	_centered(sub, 0.53)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	CoreAudio.ui("bye_chime", -9.0)
	if ResourceLoader.exists("res://audio/bye_bye_my_hero.wav"):
		var p := AudioStreamPlayer.new()
		p.stream = load("res://audio/bye_bye_my_hero.wav")
		p.volume_db = 2.0
		add_child(p)
		p.play()

func _tick_bye(_dt: float) -> void:
	back.color.a = minf(1.0, t * 3.0)
	# letters hop one after another, like waving
	for l in [title, sub]:
		for q in l.cells: q.p.y = -absf(sin(clampf(t * 5.0 - q.col * 0.45 - (3.0 if l == sub else 0.0), 0.0, PI))) * l.cell * 2.2
		l.queue_redraw()
	if t > 2.7: get_tree().quit()
