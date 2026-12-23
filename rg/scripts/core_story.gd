class_name Story
extends CanvasLayer
## The reason for the war: people in the villages, radio voices, and families that walk out when a village is held.
## Text lives in config/story.json. The radio card shows who talks (block portrait), with subtitles and a radio voice.

static var I: Story
const EVAC_WAIT := 14.0          # seconds a village must stay ours before the first family leaves
const EVAC_STEP := 1.1
var total := 0
var safe := 0
var cards: Card
var _queue: Array = []
var _gap := 0.0
var _said := {}
var _voice: AudioStreamPlayer
var _held := [0.0, 0.0, 0.0]
var _out := [0, 0, 0]
var _share := 0
var _evac_t := 0.0
var _t := 0.0
var _own := [-1, -1, -1]
var _tick := 0.0
var _k0 := 0
var _tanks := {}
var _done := false

static func data(sec: String, def = {}): return Config.file("story").get(sec, def)
static func person(id: String) -> Dictionary: return data("people").get(id, {})
static func mission(i: int) -> Dictionary:
	var a: Array = data("missions", [])
	return a[i] if i >= 0 and i < a.size() else {}
## Everyone saved in won missions, for the menu.
static func saved_total() -> int:
	var n := 0
	for k in Campaign.people: n += int(Campaign.people[k])
	return n

func _init() -> void:
	I = self
	layer = 12

func _ready() -> void:
	_voice = AudioStreamPlayer.new()
	_voice.bus = "Voice"
	_voice.volume_db = -3.0
	add_child(_voice)
	cards = Card.new()
	add_child(cards)
	Game.I.battle_started.connect(_start)
	Game.I.battle_ended.connect(_end)

func _start() -> void:
	total = int(mission(Game.I.mission).get("people", 60))
	_share = ceili(total / 3.0)
	_t = 0.0
	for i in mini(3, Game.I.points.size()): _own[i] = Game.I.points[i].owner_team
	get_tree().create_timer(2.5).timeout.connect(say.bind("start"))

func campaign() -> bool: return Game.I != null and Game.I.mission >= 0

## Play a radio line for this event. Each event has a rest time so nobody repeats himself.
func say(ev: String, rest := 45.0, first := false) -> void:
	if _said.has(ev) and _t - float(_said[ev]) < rest: return
	var all: Array = data("radio").get(ev, [])
	var fit: Array = []
	for i in all.size():
		var l: Dictionary = all[i]
		if l.has("m") and int(l.m) != (Game.I.mission if campaign() else -1): continue
		if l.who == "voss" and not campaign(): continue
		if l.who == "ilse" and Game.I.mission == 3: continue      # she is a prisoner
		fit.append(i)
	if fit.is_empty(): return
	_said[ev] = _t
	var k: int = fit[randi() % fit.size()]
	if fit.size() > 1 and k == int(_said.get(ev + "#", -1)): k = fit[(fit.find(k) + 1) % fit.size()]
	_said[ev + "#"] = k
	var item := {ev = ev, i = k, who = all[k].who, text = all[k].text}
	if first: _queue.push_front(item)
	elif _queue.size() < 3: _queue.append(item)

func _next() -> void:
	var q: Dictionary = _queue.pop_front()
	var st := Voice.clip("radio_%s_%d" % [q.ev, q.i])
	var dur: float = 1.8 + String(q.text).length() * 0.055
	if st != null:
		_voice.stream = st
		_voice.play()
		dur = maxf(st.get_length() + 0.8, 2.5)
	cards.open(q.who, q.text, dur)
	_gap = dur + 1.5

func _process(dt: float) -> void:
	var g := Game.I
	if g == null: return
	var real := dt / maxf(Engine.time_scale, 0.05)
	_gap -= real
	if _gap <= 0.0 and not _queue.is_empty(): _next()
	if not g.started or g.over: return
	_t += real
	_evac(dt)
	_tick -= dt
	if _tick > 0.0: return
	_tick = 0.4
	_watch(g)

func _evac(dt: float) -> void:
	for i in mini(3, Game.I.points.size()):
		var cp = Game.I.points[i]
		if cp.owner_team == Game.I.player_team and not cp.contested: _held[i] += dt
		elif cp.owner_team != Game.I.player_team: _held[i] = 0.0
	_evac_t -= dt
	if _evac_t > 0.0: return
	_evac_t = EVAC_STEP
	for i in 3:
		if _held[i] < EVAC_WAIT or _out[i] >= _share or safe >= total: continue
		_out[i] += 1
		safe += 1
		Game.I.earned += 1
		if Life.I != null: Life.I.leave(i)
		if _out[i] >= _share or safe >= total: say("safe", 30.0)

func _watch(g: Game) -> void:
	var me := g.player_team
	for i in mini(3, g.points.size()):
		var o: int = g.points[i].owner_team
		if o == _own[i]: continue
		if o == me:
			say("captured", 25.0)
			if randf() < 0.6: say("voss_mad", 120.0)
		elif _own[i] == me or o == 1 - me:
			if _own[i] == me: say("lost", 30.0)
			if randf() < 0.5: say("voss_glad", 120.0)
		_own[i] = o
	if g.kills[me] + g.losses[me] > 0: say("contact", 1e9)
	var f := [float(g.tickets[0]) / maxf(g.max_tickets[0], 1.0), float(g.tickets[1]) / maxf(g.max_tickets[1], 1.0)]
	if f[1 - me] < 0.3 and f[me] > f[1 - me]: say("winning", 1e9)
	if f[me] < 0.3 and f[me] < f[1 - me]: say("losing", 1e9)
	# vehicles that appear and burn
	for u in g.units:
		if not is_instance_valid(u) or not (u.kind in [Unit.Kind.TANK, Unit.Kind.HELI]): continue
		var id: int = u.get_instance_id()
		if u.alive and not _tanks.has(id):
			_tanks[id] = true
			if u.kind == Unit.Kind.HELI and u.team == me and _t > 5.0: say("heli", 120.0)
		elif not u.alive and _tanks.get(id, false):
			_tanks[id] = false
			if u.team == me: say("heli_lost" if u.kind == Unit.Kind.HELI else "tank_lost", 60.0)
			else: say("tank_kill", 60.0)
	var h := g.hq(me)
	if h != null and h.alive:
		for e in UnitGrid.near(h.global_position, 45.0):
			if is_instance_valid(e) and e.team == 1 - me and e.alive: say("base", 90.0, true); break
	if Player.I != null and Player.I.battle_kills >= _k0 + 6:
		_k0 = Player.I.battle_kills
		say("you_kill", 150.0)

func _end(w: int) -> void:
	_queue.clear()
	_gap = 0.0
	say("won" if w == Game.I.player_team else "defeat", 0.0, true)
	if w == Game.I.player_team and campaign():
		# winning the mission opens the road for most of those still inside
		safe = maxi(safe, int(total * 0.6))
		Campaign.people[str(Game.I.mission)] = maxi(int(Campaign.people.get(str(Game.I.mission), 0)), safe)
		Campaign.save()

## One line for the results screen.
func epilogue(won: bool) -> String:
	if not campaign(): return "%d of %d people reached the shelter." % [safe, total]
	if not won: return "%d of %d people got out. The rest are still waiting for you." % [safe, total]
	return "%s\n%d of %d people got out." % [data("endings", [""])[Game.I.mission], safe, total]

# ---------------------------------------------------------------- radio card
## 12x12 portraits. s skin, d shade, h hair, c cap, e eye, u uniform, w white, r red, g grey, b beard
const FACES := {
	quill = ["............", "...cccccc...", "..cccrrccc..", "..cccccccc..", "..hssssssh..", "..hsesseshh.", "..hssssssh..", "..hssdssh...", "...ssrrs....", "....sss.....", "..uuwuwuuu..", ".uuuuwuuuuu."],
	tomas = ["............", "...gggggg...", "..gwwwwwwg..", "..ssssssss..", "..sesssses..", "..ssssssss..", "..ssddddss..", "..gggggggg..", "..ggrrrrgg..", "...gggggg...", "..wwwggwww..", ".wwwwwwwwww."],
	ilse = ["............", "....hhhhh...", "...hhhhhhh..", "..hhssssshh.", "..hssssssh..", "..hsessesh..", "..hssssssh..", "..hssdsshh..", "..hhsrrshh..", "...hssshhh..", "..rrrrrrrh..", ".uurrrrruu.."],
	wren = ["............", "...cccccc...", "..cccccccc..", ".ccgggggggc.", ".cgeeggeegc.", ".ccgggggggc.", "..csssssc...", "..cssddsc...", "..cssrrsc...", "...cssscc...", "..uuuuuuuu..", ".uuuwuuwuuu."],
	voss = ["...kkkkkk...", "..kkkwwkkk..", ".kkkkkkkkkk.", "..gssssssg..", "..sssssrss..", "..sesssrss..", "..ssssssrs..", "..ssddddss..", "..ssskksss..", "...ssssss...", "..kkkrrkkk..", ".kkkkrrkkkk."]}
const FACE_COL := {s = Color(0.86, 0.66, 0.52), d = Color(0.70, 0.50, 0.38), h = Color(0.44, 0.24, 0.13), c = Color(0.27, 0.33, 0.24), e = Color(0.10, 0.10, 0.12),
	u = Color(0.33, 0.39, 0.27), w = Color(0.90, 0.87, 0.78), r = Color(0.72, 0.24, 0.17), g = Color(0.55, 0.56, 0.55), k = Color(0.10, 0.11, 0.13)}

static func draw_face(ci: CanvasItem, id: String, at: Vector2, px: float, talk := false) -> void:
	var back := Color(0.30, 0.12, 0.10) if id == "voss" else Color(0.20, 0.29, 0.33)
	ci.draw_rect(Rect2(at, Vector2(12, 12) * px), back)
	var rows: Array = FACES.get(id, [])
	for y in rows.size():
		for x in 12:
			var ch: String = rows[y][x]
			if ch == ".": continue
			ci.draw_rect(Rect2(at + Vector2(x, y) * px, Vector2(px, px)), FACE_COL[ch])
	if talk: ci.draw_rect(Rect2(at + Vector2(4, 9) * px, Vector2(4, 0.8) * px), Color(0.25, 0.06, 0.05))

class Card extends Control:
	const W := 430.0
	var who := ""
	var text := ""
	var age := 99.0
	var dur := 0.0
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)
		process_mode = Node.PROCESS_MODE_ALWAYS
	func open(w: String, t: String, d: float) -> void:
		who = w; text = t; dur = d; age = 0.0
		visible = true
	func _process(dt: float) -> void:
		if not visible: return
		age += dt / maxf(Engine.time_scale, 0.05)
		if age > dur + 0.4: visible = false
		queue_redraw()
	func _draw() -> void:
		if who == "": return
		var k := Ease.out_back(clampf(age / 0.35, 0.0, 1.0), 1.1) if age < dur else 1.0 - Ease.in_cubic(clampf((age - dur) / 0.35, 0.0, 1.0))
		var f := CoreUI.font_body()
		var fb := CoreUI.font_bold()
		var tw := W - 112.0
		var th := f.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, tw, 17).y
		var h := maxf(92.0, th + 46.0)
		var o := Vector2(get_viewport_rect().size.x - 14.0 - W * k, 62.0)
		draw_rect(Rect2(o + Vector2(0, h), Vector2(W, 5)), CoreUI.BG.darkened(0.55))
		draw_rect(Rect2(o, Vector2(W, h)), Color(CoreUI.BG, 0.94))
		var tick := int(age * 9.0)
		Story.draw_face(self, who, o + Vector2(10, 10), 6.0, age < dur - 0.9 and hash(tick) % 3 != 0)
		var p: Dictionary = Story.person(who)
		var foe := who == "voss"
		draw_string(fb, o + Vector2(96, 28), String(p.get("name", who)), HORIZONTAL_ALIGNMENT_LEFT, tw - 40, 20, BlockUI.RUST.lightened(0.25) if foe else BlockUI.OCHRE)
		for b in 6:       # signal strength dances while they speak
			var bh := 3.0 + (hash(tick * 7 + b) % 11 if age < dur - 0.8 else 0)
			draw_rect(Rect2(o + Vector2(W - 46 + b * 6, 27 - bh), Vector2(4, bh)), CoreUI.DIM)
		var n := int(clampf(age * 38.0, 0.0, text.length()))
		draw_multiline_string(f, o + Vector2(96, 51), text.substr(0, n), HORIZONTAL_ALIGNMENT_LEFT, tw, 17, -1, CoreUI.TEXT)
