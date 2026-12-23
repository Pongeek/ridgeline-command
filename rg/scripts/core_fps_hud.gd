class_name CoreFpsHud
extends Control
## OWNER: core agent. First-person HUD, all drawn here from Player.I.unit state:
## crosshair, hit markers, damage direction, ammo/fire mode/stance, stamina, 7-part body diagram with
## bleed/fracture/tourniquet icons, armor, downed timer, interaction prompt, tank and heli readouts.

var _last_total := -1.0
var _last_unit = null
var _dmg_t := 0.0
var _dmg_from := Vector3.ZERO
var _dmg_has_dir := false
var _flash := 0.0
var _font: Font

## The soldier's panels (body, ammo, squad, key hints) live in a second copy of this control that redraws 15 times a
## second; crosshair, markers and pop-ups redraw every frame.
var slow: CoreFpsHud
var is_slow := false
var _slow_t := 0.0
var _men: Array = []

func _ready() -> void:
	if not is_slow:
		slow = CoreFpsHud.new()
		slow.is_slow = true
		add_child(slow)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font = CoreUI.font_bold()

func _process(dt: float) -> void:
	_dmg_t = maxf(_dmg_t - dt, 0.0)
	_flash = maxf(_flash - dt * 1.5, 0.0)
	var u = Player.I.unit if Player.I != null else null
	var dt_p = Player.I.get("damage_t") if Player.I != null else null
	if dt_p != null:
		# combat's Player tracks damage itself: direction FROM the player TOWARD the attacker
		var ld = Player.I.get("last_damage_dir")
		if float(dt_p) < 1.6 and ld is Vector3 and (ld as Vector3).length() > 0.1:
			_dmg_t = 1.6 - float(dt_p)
			_dmg_has_dir = true
			var cam := get_viewport().get_camera_3d()
			if cam != null: _dmg_from = cam.global_position + (ld as Vector3) * 20.0
		var hu = Player.I.get("hurt")
		if hu != null: _flash = maxf(_flash, float(hu))
	elif is_instance_valid(u):
		if u != _last_unit:
			_last_unit = u
			_last_total = -1.0
		var tot := _health_total(u)
		if _last_total >= 0.0 and tot < _last_total - 0.5:
			_dmg_t = 1.6
			_flash = clampf((_last_total - tot) / 40.0, 0.25, 1.0)
			var a = Game.attacker_of(u)
			_dmg_has_dir = a != null and is_instance_valid(a)
			if _dmg_has_dir: _dmg_from = a.global_position
		_last_total = tot
	if is_slow:
		_slow_t -= dt
		if _slow_t > 0.0: return
		_slow_t = 0.066
		_men = Player.I.troops() if Player.I != null and Player.I.active() and u is Soldier else []
	queue_redraw()

func _health_total(u) -> float:
	var body = u.get("body")
	if body != null and body is Object and body.has_method("total"): return body.total()
	var hp = u.get("hp")
	return float(hp) if hp != null else 0.0

# ------------------------------------------------------------------ drawing helpers
func _txt(p: Vector2, t: String, sz := 16, c := CoreUI.TEXT, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	draw_string_outline(_font, p, t, align, w, sz, 4, Color(0, 0, 0, 0.8 * c.a))
	draw_string(_font, p, t, align, w, sz, c)

func _box(r: Rect2, c := Color(0.118, 0.165, 0.188, 0.8)) -> void:
	draw_rect(r, c)
	draw_rect(Rect2(r.position, Vector2(r.size.x, 2)), Color(c.lightened(0.25), c.a))
	draw_rect(Rect2(r.position.x, r.end.y - 4, r.size.x, 4), Color(c.darkened(0.55), c.a))

func _meter(r: Rect2, f: float, c: Color) -> void:
	draw_rect(r, Color(0, 0, 0, 0.6))
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(f, 0.0, 1.0), r.size.y)), c)

func _draw() -> void:
	if Player.I == null or not Player.I.active(): return
	var u = Player.I.unit
	if not is_instance_valid(u): return
	var vs := size
	var c := vs * 0.5
	if is_slow:
		if u is Soldier and Player.I.get("dead_cam") != true: _draw_soldier(u, vs, c)
		return
	# red damage vignette
	if _flash > 0.01:
		var a := _flash * 0.45
		_vignette(vs, Color(0.6, 0, 0, a))
	var sup = Player.I.get("suppress_fx")
	if sup != null and float(sup) > 0.02: _vignette(vs, Color(0, 0, 0, clampf(float(sup), 0.0, 1.0) * 0.55))
	var bl = Player.I.get("blast_fx")
	if bl != null and float(bl) > 0.02: draw_rect(Rect2(Vector2.ZERO, vs), Color(1, 0.97, 0.9, clampf(float(bl), 0.0, 1.0) * 0.35))
	if Player.I.get("dead_cam") == true:
		var dt := float(Player.I.get("death_t")) if Player.I.get("death_t") != null else 0.0
		_txt(Vector2(c.x - 400, c.y - 40), "Killed in action", 40, Color(0.9, 0.2, 0.15), HORIZONTAL_ALIGNMENT_CENTER, 800.0)
		_txt(Vector2(c.x - 400, c.y + 6), "Back to command in %.0f" % maxf(dt, 0.0), 18, CoreUI.DIM, HORIZONTAL_ALIGNMENT_CENTER, 800.0)
		return
	if Player.I.get("scoped") == true: _draw_scope(vs, c)
	var pmode = Player.I.get("mode")
	if pmode == "passenger":
		_txt(Vector2(c.x - 160, vs.y - 60), "You are a passenger. Wait for the drop, or press F for command", 16, CoreUI.ACCENT)
	match u.kind:
		Unit.Kind.TANK: _draw_tank(u, vs, c)
		Unit.Kind.HELI: _draw_heli(u, vs, c)
		_: _draw_soldier(u, vs, c)
	_draw_hitmarker(c)
	_draw_damage_dir(u, c)
	_draw_prompt(u, vs)
	# exit hint
	if not u is Soldier: MenuUI.hints(self, c.x, vs.y - 34, [["Middle mouse", "nearest squad: attack or go there"], ["F", "command"]], 22.0, 0.9)
	_draw_order(vs)

func _vignette(vs: Vector2, col: Color) -> void:
	draw_texture_rect(_vignette_tex(), Rect2(Vector2.ZERO, vs), false, col)

## Smooth radial falloff: clear in the middle, solid in the corners.
static var _vig: GradientTexture2D
static func _vignette_tex() -> GradientTexture2D:
	if _vig == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.5, 0.75, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0), Color(1, 1, 1, 0.35), Color(1, 1, 1, 1)])
		_vig = GradientTexture2D.new()
		_vig.gradient = g
		_vig.fill = GradientTexture2D.FILL_RADIAL
		_vig.fill_from = Vector2(0.5, 0.5)
		_vig.fill_to = Vector2(1.0, 1.0)
		_vig.width = 512
		_vig.height = 512
	return _vig

## Reticle only: the glass, housing and eye shadow are drawn by CombatLens.
func _draw_scope(vs: Vector2, c: Vector2) -> void:
	var r := vs.y * 0.44
	var k := vs.y / 1080.0
	var lc := Color(0.02, 0.02, 0.02, 0.92)
	for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]:
		draw_line(c + d * 20.0 * k, c + d * r * 0.5, lc, 1.5)
		draw_line(c + d * r * 0.5, c + d * r * 0.97, lc, 5.0 * k)
	draw_line(c + Vector2.UP * 20.0 * k, c + Vector2.UP * r * 0.97, lc, 1.5)
	for i in range(1, 7):
		var w := (9.0 if i % 2 == 0 else 5.0) * k
		draw_line(Vector2(c.x - w, c.y + i * 26 * k), Vector2(c.x + w, c.y + i * 26 * k), lc, 1.5)
		draw_line(Vector2(c.x + i * 26 * k, c.y - w), Vector2(c.x + i * 26 * k, c.y + w), lc, 1.5)
		draw_line(Vector2(c.x - i * 26 * k, c.y - w), Vector2(c.x - i * 26 * k, c.y + w), lc, 1.5)
	# lit centre chevron
	var red := Color(1.0, 0.16, 0.1, 0.95)
	draw_polyline(PackedVector2Array([c + Vector2(-7, 9) * k, c, c + Vector2(7, 9) * k]), red, 2.2 * k, true)
	# range to whatever is under the reticle
	var cam := get_viewport().get_camera_3d()
	if cam != null and U.space != null:
		var from := cam.global_position
		var h := U.ray(from, from - cam.global_basis.z * 900.0, U.SHOT_MASK, [Player.I.unit.get_rid()] + (Player.I.unit._hb_rids if Player.I.unit is Soldier else []), true)
		if not h.is_empty(): _txt(Vector2(c.x + r * 0.42, c.y + r * 0.62), "%d m" % int(from.distance_to(h.position)), int(18 * k), Color(1.0, 0.45, 0.35))
	var br = Player.I.get("breath")
	if br != null and float(br) < 99.0:
		_meter(Rect2(c.x - 60, c.y + r * 0.8, 120, 5), float(br) / 100.0, Color(0.7, 0.85, 1.0))
		_txt(Vector2(c.x - 60, c.y + r * 0.8 - 6), "Breath", 11, CoreUI.DIM)

func _draw_crosshair(c: Vector2, gap: float, _col := Color.WHITE) -> void:
	cross(self, c, gap if CoreSettings.cross_dyn else 7.0)

## The player's own crosshair (also drawn in the settings page).
static func cross(ci: CanvasItem, c: Vector2, gap: float) -> void:
	var col: Color = CoreSettings.CROSS_COLS[CoreSettings.cross_col]
	var k := CoreSettings.cross_size
	var dark := Color(0, 0, 0, 0.55)
	var l := 8.0 * k
	var w := 1.8 * k
	gap = maxf(gap, 2.0) * lerpf(0.7, 1.0, k * 0.5)
	match CoreSettings.cross:
		0, 3:
			for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
				if CoreSettings.cross == 3 and d == Vector2.UP: continue
				ci.draw_line(c + d * (gap - 1.0), c + d * (gap + l + 1.0), dark, w + 2.0)
				ci.draw_line(c + d * gap, c + d * (gap + l), col, w)
			if CoreSettings.cross == 0: ci.draw_circle(c, 1.4 * k, col)
		1:
			ci.draw_circle(c, 3.2 * k, dark)
			ci.draw_circle(c, 2.2 * k, col)
		2:
			ci.draw_arc(c, gap + 5.0 * k, 0, TAU, 40, dark, w + 1.6, true)
			ci.draw_arc(c, gap + 5.0 * k, 0, TAU, 40, col, w, true)
			ci.draw_circle(c, 1.4 * k, col)
		4:
			var p := PackedVector2Array([c + Vector2(-9, 9) * k + Vector2(-gap, gap) * 0.25, c + Vector2(0, 1), c + Vector2(9, 9) * k + Vector2(gap, gap) * 0.25])
			ci.draw_polyline(p, dark, w + 2.0, true)
			ci.draw_polyline(p, col, w, true)

func _draw_hitmarker(c: Vector2) -> void:
	var cw = Player.I._cur_w if Player.I.mode == "soldier" else null
	if cw != null and cw.cls == Defs.WClass.GL:
		var rad := deg_to_rad(maxf(Player.I.pitch, 0.0))
		_txt(Vector2(c.x + 26, c.y + 44), "%d m" % int(cw.velocity * cw.velocity * sin(2.0 * rad) / cw.gravity), 20, CoreUI.ACCENT)
	_draw_popups(c)
	var t := float(Player.I.hit_marker_t)
	var kt := float(Player.I.kill_marker_t)
	var kill := kt > 0.0
	if kill: t = maxf(kt, t)
	if t <= 0.0: return
	var col := Color(1, 1, 1)
	if kill: col = Color(1, 0.2, 0.15)
	elif Player.I.hit_marker_down: col = Color(1, 0.6, 0.2)
	elif Player.I.hit_marker_head: col = Color(1, 0.85, 0.3)
	col.a = clampf(t * 5.0, 0.0, 1.0)
	# snaps outward then settles
	var life := 0.75 if kill else 0.26
	var pop := clampf((t - life * 0.7) / (life * 0.3), 0.0, 1.0)
	var k: float = Player.I.hit_marker_power * (1.0 + pop * 0.7)
	for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		draw_line(c + d * 5.0 * k, c + d * 12.0 * k, Color(0, 0, 0, col.a * 0.6), 4.5)
		draw_line(c + d * 5.0 * k, c + d * 12.0 * k, col, 2.4)
	if kill: draw_arc(c, 22.0 + (1.0 - t / 0.75) * 26.0, 0, TAU, 40, Color(1, 0.25, 0.2, col.a * 0.5 * (t / 0.75)), 2.0, true)

func _draw_popups(c: Vector2) -> void:
	var y := c.y + 92.0
	for q in Player.I.popups:
		var age: float = 2.4 - q.t
		var a := clampf(q.t * 2.0, 0.0, 1.0) * clampf(age * 12.0, 0.0, 1.0)
		var sz := int((24 if q.big else 17) * lerpf(0.4, 1.0, Ease.out_back(clampf(age / 0.22, 0.0, 1.0), 3.0)))
		var line := "%s   +%d" % [q.text, q.pts]
		_txt(Vector2(c.x - 300, y), line, sz, Color(q.col.r, q.col.g, q.col.b, a), HORIZONTAL_ALIGNMENT_CENTER, 600.0)
		y += 28.0 if q.big else 22.0

func _draw_damage_dir(u, c: Vector2) -> void:
	if _dmg_t <= 0.0 or not _dmg_has_dir: return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var to := _dmg_from - cam.global_position
	var fwd := -cam.global_basis.z
	var ang := atan2(to.x, to.z) - atan2(fwd.x, fwd.z)
	# screen angle: 0 = up, clockwise positive; world yaw grows toward +X which is to the left when facing +Z
	var sa := -ang
	var r := 120.0
	var a := clampf(_dmg_t / 1.6, 0.0, 1.0)
	draw_arc(c, r, sa - PI * 0.5 - 0.35, sa - PI * 0.5 + 0.35, 16, Color(1, 0.15, 0.1, 0.85 * a), 7.0)

func _draw_prompt(u, vs: Vector2) -> void:
	var t := ""
	var p = Player.I.get("prompt")
	if p != null: t = str(p)
	if t == "" and u.has_method("prompt_text"): t = str(u.prompt_text())
	if t != "":
		var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		_box(Rect2(vs.x * 0.5 - w * 0.5 - 14, vs.y * 0.68 - 24, w + 28, 34))
		_txt(Vector2(vs.x * 0.5 - w * 0.5, vs.y * 0.68), t, 18, CoreUI.ACCENT)

var _order_age := 9.0
var _order_last := Vector3.INF
## The spot you sent them to, with the distance.
func _draw_order(vs: Vector2) -> void:
	var P := Player.I
	if P.order_t <= 0.0 or P.order_mark == Vector3.INF: return
	if P.order_mark != _order_last: _order_last = P.order_mark; _order_age = 0.0
	_order_age += get_process_delta_time()
	var cam := get_viewport().get_camera_3d()
	var w: Vector3 = P.order_mark + Vector3.UP * 0.6
	if cam == null or cam.is_position_behind(w): return
	var p := cam.unproject_position(w) / scale
	var k := Ease.out_back(clampf(_order_age / 0.25, 0.0, 1.0), 2.5)
	var a := clampf(P.order_t, 0.0, 1.0)
	var col := Color(1.0, 0.34, 0.26, a) if P.order_kind == "attack" else Color(0.55, 1.0, 0.6, a)
	draw_colored_polygon(PackedVector2Array([p, p + Vector2(-13, -20) * k, p + Vector2(13, -20) * k]), col)
	_txt(p + Vector2(-100, -28 * k), "%s, %d m" % [{"attack": "Attack", "building": "Enter", "move": "Move"}.get(P.order_kind, "Move"), int(cam.global_position.distance_to(w))], 17, col, HORIZONTAL_ALIGNMENT_CENTER, 200.0)

const ROLE_ICON := {0: "star", 2: "bullet", 3: "scope", 4: "rocket", 5: "cross", 6: "wrench", 7: "scope", 8: "eye", 9: "flame", 10: "shell", 13: "eye"}
## Your squad: who they are, how they are, what they do, and the keys that command them.
func _draw_squad(s, vs: Vector2) -> void:
	var men: Array = _men if is_slow else slow._men
	men = men.filter(func(m): return m != s and is_instance_valid(m) and m.alive)
	var c := vs.x * 0.5
	if not is_slow:
		_draw_tags(men)
		return
	if men.is_empty():
		MenuUI.hints(self, c, vs.y - 34, [["U", "order everyone near"], ["F", "command"]], 22.0, 0.9)
		return
	var n := mini(men.size(), 8)
	var w := 54.0
	var x := c - n * w * 0.5
	var y := vs.y - 98.0
	_txt(Vector2(c - 200, y - 9), Player.I.squad_word, 18, CoreUI.ACCENT, HORIZONTAL_ALIGNMENT_CENTER, 400.0)
	for i in n:
		var m = men[i]
		var down: bool = m.is_downed()
		var r := Rect2(x + i * w + 3, y, w - 6, 40)
		_box(r, Color(0.45, 0.12, 0.09, 0.9) if down else Color(0.118, 0.165, 0.188, 0.85))
		BlockUI.draw_icon(self, "cross" if down else ROLE_ICON.get(m.role, "squad"), r.position + Vector2(6, 4), 3.0, Color(1, 0.6, 0.5) if down else BlockUI.BONE)
		var f := CoreUI.hp_frac(m)
		draw_rect(Rect2(r.position.x + 4, r.end.y - 9, r.size.x - 8, 4), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(r.position.x + 4, r.end.y - 9, (r.size.x - 8) * f, 4), CoreUI.hp_color(f))
	MenuUI.hints(self, c, vs.y - 44, [["Middle mouse", "attack or go there"], ["H", "on me"], ["J", "hold"], ["U", "everyone"], ["F", "command"]], 22.0, 0.9)

## A small tag over each man so you never lose them.
func _draw_tags(men: Array) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or Player.I.ads_t > 0.5: return
	for m in men:
		var wp: Vector3 = m.aim_point() + Vector3.UP * 1.0
		if cam.is_position_behind(wp): continue
		var d := cam.global_position.distance_to(wp)
		if d > 90.0: continue
		var p := cam.unproject_position(wp) / scale
		var col := Color(1, 0.4, 0.3, 0.95) if m.is_downed() else Color(Defs.TEAM_MAIN[m.team].lightened(0.35), clampf(1.1 - d / 90.0, 0.25, 0.85))
		draw_colored_polygon(PackedVector2Array([p, p + Vector2(-5, -8), p + Vector2(5, -8)]), col)

# ------------------------------------------------------------------ soldier
func _draw_soldier(s, vs: Vector2, c: Vector2) -> void:
	var ads = Player.I.get("ads")
	var downed: bool = s.has_method("is_downed") and s.is_downed()
	var pd = Player.I.get("downed")
	if pd == true: downed = true
	var adst = Player.I.get("ads_t")
	var aiming: bool = ads == true or (adst != null and float(adst) > 0.5)
	if not is_slow and not downed and Player.I.get("scoped") != true:
		var gap := 9.0
		var sp = Player.I.get("crosshair_spread")
		if sp != null:
			var f := deg_to_rad(float(Player.I.get("fov")) if Player.I.get("fov") != null else 75.0)
			gap = clampf(tan(deg_to_rad(float(sp) + Player.I.bloom)) / tan(f * 0.5) * vs.y * 0.5, 3.0, 60.0)
		elif s.velocity.length() > 3.0: gap = 16.0
		if not aiming or Sights.group(Player.I._cur_w) == "" : _draw_crosshair(c, gap)
	if not downed: _draw_squad(s, vs)
	if not is_slow: return
	# --- ammo / weapon (bottom right)
	var slot = s.current_weapon() if s.has_method("current_weapon") else null
	var wname := "Unarmed"
	var loaded := -1
	var spare := -1
	var w = null
	if slot != null:
		w = slot.get("w") if slot is Object else null
		if w == null and slot is Object and slot.get("name") != null: w = slot
		if w != null: wname = str(w.get("name"))
		var l = slot.get("loaded") if slot is Object else null
		if l == null and slot is Object: l = slot.get("mag")
		if l != null: loaded = int(l)
		var mg = slot.get("mags") if slot is Object else null
		if mg != null and w != null: spare = int(mg) * int(w.get("mag"))
		elif slot is Object and slot.get("spare") != null: spare = int(slot.get("spare"))
	var pw = Player.I.get("weapon_name")
	if pw != null and str(pw) != "": wname = str(pw)
	var pm = Player.I.get("ammo_mag")
	if pm != null and int(pm) >= 0: loaded = int(pm)
	var ps = Player.I.get("ammo_spare")
	if ps != null and int(ps) >= 0: spare = int(ps)
	var br := Vector2(vs.x - 30, vs.y - 30)
	_box(Rect2(br.x - 300, br.y - 118, 312, 128))
	_txt(Vector2(br.x - 288, br.y - 92), wname, 16, CoreUI.DIM)
	if loaded >= 0:
		var lc := CoreUI.TEXT
		if w != null and loaded <= int(w.get("mag")) / 4: lc = Color(1, 0.45, 0.3)
		_txt(Vector2(br.x - 288, br.y - 44), str(loaded), 46, lc)
		_txt(Vector2(br.x - 190, br.y - 46), "/ %d" % maxi(spare, 0), 22, CoreUI.DIM)
	var mode := ""
	var fm = Player.I.get("fire_mode")
	if fm == null: fm = s.get("fire_mode")
	if fm != null: mode = str(fm).to_lower().capitalize()
	elif w != null: mode = "Auto" if w.get("auto") == true else "Single"
	var rel = Player.I.get("reloading")
	if rel == null: rel = s.get("reloading")
	if rel == true:
		mode = "Reloading"
		var rf = Player.I.get("reload_frac")
		if rf != null: _meter(Rect2(br.x - 288, br.y - 30, 280, 4), float(rf), CoreUI.ACCENT)
	_txt(Vector2(br.x - 100, br.y - 92), mode, 14, CoreUI.ACCENT)
	var stn := ["Standing", "Crouched", "Lying down"]
	var st = s.get("stance")
	var stance_t: String = stn[clampi(int(st), 0, 2)] if st != null else ""
	_txt(Vector2(br.x - 100, br.y - 66), stance_t, 14, CoreUI.DIM)
	# grenades / meds from inventory
	var inv = s.get("inventory")
	if inv != null and inv is Object:
		var fr = inv.get("frags"); var sm = inv.get("smokes")
		if Player.I.get("grenades_frag") != null and int(Player.I.get("grenades_frag")) >= 0: fr = Player.I.get("grenades_frag")
		if Player.I.get("grenades_smoke") != null and int(Player.I.get("grenades_smoke")) >= 0: sm = Player.I.get("grenades_smoke")
		var meds = inv.get("meds")
		var got := [["shell", int(fr) if fr != null else 0, "G"], ["smoke", int(sm) if sm != null else 0, ""]]
		if meds is Dictionary: got.append(["cross", int(meds.get("bandage", 0)) + int(meds.get("medkit", 0)) + int(meds.get("tourniquet", 0)), ""])
		for q in got.size():
			BlockUI.draw_icon(self, got[q][0], Vector2(br.x - 288 + q * 84, br.y - 22), 2.0, BlockUI.BONE if got[q][1] > 0 else Color(BlockUI.BONE, 0.3))
			_txt(Vector2(br.x - 258 + q * 84, br.y - 7), str(got[q][1]), 18, CoreUI.TEXT if got[q][1] > 0 else CoreUI.DIM)
	# --- body diagram (bottom left)
	var body = s.get("body")
	var origin := Vector2(110, vs.y - 120)
	_box(Rect2(origin.x - 90, origin.y - 112, 292, 210))
	if body != null and body is Object and body.get("hp") != null:
		_draw_body(body, origin)
	# stamina
	var stam = s.get("stamina")
	if stam != null:
		_meter(Rect2(origin.x - 78, origin.y + 82, 226, 6), float(stam) / 100.0, Color(0.85, 0.85, 0.75))
		_txt(Vector2(origin.x - 78, origin.y + 78), "Stamina", 13, CoreUI.DIM)
	# downed banner
	if downed:
		var tleft := 0.0
		if body != null and body.get("downed_t") != null: tleft = float(body.get("downed_t"))
		var t := "You are down. %d seconds left, a medic can save you" % int(tleft)
		var w2 := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		_box(Rect2(c.x - w2 * 0.5 - 18, c.y + 60, w2 + 36, 44), Color(0.3, 0.0, 0.0, 0.6))
		_txt(Vector2(c.x - w2 * 0.5, c.y + 91), t, 24, Color(1, 0.4, 0.35))
	# dragging
	var dr = s.get("dragging")
	if dr != null and is_instance_valid(dr):
		_txt(Vector2(c.x - 70, c.y + 140), "Dragging a teammate", 16, CoreUI.ACCENT)

func _part_col(body, i: int) -> Color:
	var hp: Array = body.get("hp")
	var mx = body.get("mx")
	var m := 1.0
	if mx is Array and i < mx.size(): m = float(mx[i])
	elif i < BodyHealth.MAXHP.size(): m = float(BodyHealth.MAXHP[i])
	var f := clampf(float(hp[i]) / maxf(m, 1.0), 0.0, 1.0)
	var sev = body.get("severed")
	if sev is Array and i < sev.size() and sev[i]: return Color(0.08, 0.08, 0.08, 0.9)
	if f <= 0.0: return Color(0.15, 0.03, 0.03, 0.95)
	var col := CoreUI.hp_color(f)
	col.a = 0.9
	return col

func _flag(body, key: String, i: int) -> bool:
	var a = body.get(key)
	return a is Array and i < a.size() and bool(a[i])

func _draw_body(body, o: Vector2) -> void:
	# parts in HitInfo.Part order: head, thorax, stomach, larm, rarm, lleg, rleg
	var rects := [
		Rect2(o + Vector2(-9, -100), Vector2(18, 20)),
		Rect2(o + Vector2(-16, -76), Vector2(32, 30)),
		Rect2(o + Vector2(-14, -44), Vector2(28, 22)),
		Rect2(o + Vector2(-30, -76), Vector2(12, 50)),
		Rect2(o + Vector2(18, -76), Vector2(12, 50)),
		Rect2(o + Vector2(-14, -20), Vector2(13, 54)),
		Rect2(o + Vector2(1, -20), Vector2(13, 54)),
	]
	var hp: Array = body.get("hp")
	for i in mini(7, hp.size()):
		var r: Rect2 = rects[i]
		draw_rect(r, _part_col(body, i))
		draw_rect(r, Color(0, 0, 0, 0.8), false, 1.0)
		if _flag(body, "heavy", i): _drop(r.position + Vector2(r.size.x + 2, 4), 6.0, Color(0.75, 0.0, 0.0))
		elif _flag(body, "light", i): _drop(r.position + Vector2(r.size.x + 2, 4), 4.0, Color(1.0, 0.25, 0.2))
		if _flag(body, "fracture", i):
			var m := r.get_center()
			draw_polyline(PackedVector2Array([m + Vector2(-5, -6), m + Vector2(2, -1), m + Vector2(-2, 2), m + Vector2(5, 7)]), Color(1, 1, 1), 2.0)
		if _flag(body, "tourniquet", i): draw_rect(Rect2(r.position + Vector2(0, 4), Vector2(r.size.x, 3)), Color(1, 0.85, 0.2))
	# text column
	var x := o.x + 48
	var tot := 0.0
	if body.has_method("total"): tot = body.total()
	var mt := 440.0
	if body.has_method("max_total"): mt = body.max_total()
	_txt(Vector2(x, o.y - 88), "Health %d / %d" % [int(tot), int(mt)], 14, CoreUI.hp_color(tot / maxf(mt, 1.0)))
	var ac = body.get("armor_class")
	if ac != null and int(ac) > 0:
		var ad = body.get("armor_dur"); var am = body.get("armor_max")
		_txt(Vector2(x, o.y - 66), "Armor class %d" % int(ac), 13, CoreUI.TEXT)
		if ad != null and am != null: _meter(Rect2(x + 78, o.y - 75, 60, 5), float(ad) / maxf(float(am), 1.0), Color(0.6, 0.75, 0.95))
	var hc = body.get("helmet_class")
	if hc != null and int(hc) > 0:
		var hd = body.get("helmet_dur"); var hm = body.get("helmet_max")
		_txt(Vector2(x, o.y - 46), "Helmet class %d" % int(hc), 13, CoreUI.TEXT)
		if hd != null and hm != null: _meter(Rect2(x + 78, o.y - 55, 60, 5), float(hd) / maxf(float(hm), 1.0), Color(0.6, 0.75, 0.95))
	var y := o.y - 22
	if body.has_method("bleeding") and body.bleeding():
		_txt(Vector2(x, y), "Bleeding", 13, Color(1, 0.3, 0.25)); y += 18
	if body.has_method("has_fracture") and body.has_fracture():
		_txt(Vector2(x, y), "Broken bone", 13, Color(1, 1, 1)); y += 18
	if body.has_method("in_pain") and body.in_pain():
		_txt(Vector2(x, y), "PAIN", 13, Color(1, 0.7, 0.4)); y += 18
	var pk = body.get("painkiller")
	if pk != null and float(pk) > 0.0:
		_txt(Vector2(x, y), "Painkillers %d s" % int(pk), 13, Color(0.6, 0.9, 1.0))

func _drop(p: Vector2, r: float, col: Color) -> void:
	draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r * 1.6), p + Vector2(r * 0.8, 0), p + Vector2(0, r * 0.9), p + Vector2(-r * 0.8, 0)]), col)

# ------------------------------------------------------------------ tank
func _draw_tank(t, vs: Vector2, c: Vector2) -> void:
	_draw_crosshair(c, 4.0, Color(0.6, 1.0, 0.6, 0.9))
	draw_arc(c, 60.0, 0, TAU, 48, Color(0.6, 1.0, 0.6, 0.35), 1.0)
	var br := Vector2(vs.x - 30, vs.y - 30)
	_box(Rect2(br.x - 330, br.y - 210, 342, 220))
	var hpv = t.get("hp")
	var hpf := CoreUI.hp_frac(t)
	_txt(Vector2(br.x - 318, br.y - 182), String(t.title).to_upper(), 16, CoreUI.DIM)
	_meter(Rect2(br.x - 318, br.y - 172, 300, 8), hpf, CoreUI.hp_color(hpf))
	if hpv != null: _txt(Vector2(br.x - 130, br.y - 182), "HULL %d" % int(hpv), 13, CoreUI.TEXT)
	var names := ["AP", "HE"]
	var sel = t.get("ammo_sel")
	var am = t.get("ammo")
	var y := br.y - 140
	if t is LightVehicle:
		_txt(Vector2(br.x - 318, y), t.auto_w.name, 18, CoreUI.ACCENT)
		_txt(Vector2(br.x - 318, y + 34), "Reloading" if t._coax_reload > 0.0 else "%d / %d" % [t.coax_mag, t.coax_spare * t.auto_w.mag], 24, CoreUI.TEXT)
		_txt(Vector2(br.x - 150, y + 34), "%d of %d aboard%s" % [t.passengers.size(), t.SEATS, "   E  Let out" if not t.passengers.is_empty() else ""], 13, CoreUI.DIM)
		return
	for i in 2:
		var cnt := 0
		if am is Array and i < am.size(): cnt = int(am[i])
		var on: bool = sel != null and int(sel) == i
		_txt(Vector2(br.x - 318 + i * 110, y), "%s%s  %d" % ["> " if on else "  ", names[i], cnt], 20, CoreUI.ACCENT if on else CoreUI.DIM)
	var rt = t.get("reload_t"); var rtot = t.get("reload_total")
	var loaded = t.get("loaded")
	var vrf = Player.I.get("vehicle_reload_frac")
	if vrf != null and float(vrf) < 0.999 and (rt == null or float(rt) <= 0.0):
		_meter(Rect2(br.x - 318, y + 12, 300, 6), float(vrf), CoreUI.ACCENT)
		_txt(Vector2(br.x - 318, y + 36), "Loading", 14, Color(1, 0.7, 0.4))
	elif rt != null and float(rt) > 0.0:
		var f := 1.0 - float(rt) / maxf(float(rtot) if rtot != null else 6.5, 0.1)
		_meter(Rect2(br.x - 318, y + 12, 300, 6), f, CoreUI.ACCENT)
		_txt(Vector2(br.x - 318, y + 36), "Loading %.1f s" % float(rt), 14, Color(1, 0.7, 0.4))
	elif loaded != null and int(loaded) < 0:
		_txt(Vector2(br.x - 318, y + 36), "Gun empty", 14, CoreUI.BAD)
	else:
		_txt(Vector2(br.x - 318, y + 36), "READY", 14, CoreUI.GOOD)
	var cm = t.get("coax_mag")
	if cm != null: _txt(Vector2(br.x - 150, y + 36), "COAX %d" % int(cm), 14, CoreUI.TEXT)
	# modules
	var mods = t.get("modules")
	if mods is Dictionary:
		var x := br.x - 318
		var yy := y + 62
		for k in mods:
			var v := float(mods[k])
			var f2 := v / 100.0 if v > 1.0 else v
			var col := CoreUI.hp_color(f2) if f2 > 0.0 else Color(0.5, 0.1, 0.1)
			_txt(Vector2(x, yy), String(k).replace("_", " ").to_upper(), 11, col)
			x += 66
			if x > br.x - 40:
				x = br.x - 318
				yy += 16
	var spd = t.get("speed")
	if spd != null: _txt(Vector2(br.x - 318, br.y - 8), "%d km/h" % int(absf(float(spd)) * 3.6), 14, CoreUI.TEXT)
	# hull/turret orientation glyph
	var ty = t.get("turret_yaw")
	var g := Vector2(br.x - 60, br.y - 40)
	draw_rect(Rect2(g - Vector2(9, 14), Vector2(18, 28)), Color(0.6, 0.7, 0.55, 0.8), false, 2.0)
	if ty != null:
		var a := deg_to_rad(float(ty))
		draw_line(g, g + Vector2(-sin(a), -cos(a)) * 22.0, CoreUI.ACCENT, 3.0)
	draw_circle(g, 5.0, Color(0.6, 0.7, 0.55, 0.9))

# ------------------------------------------------------------------ heli
func _draw_heli(h, vs: Vector2, c: Vector2) -> void:
	_draw_crosshair(c, 6.0, Color(0.5, 1.0, 0.9, 0.9))
	var br := Vector2(vs.x - 30, vs.y - 30)
	_box(Rect2(br.x - 300, br.y - 176, 312, 186))
	var hpf := CoreUI.hp_frac(h)
	_txt(Vector2(br.x - 288, br.y - 150), "Gunship", 16, CoreUI.DIM)
	_meter(Rect2(br.x - 288, br.y - 140, 280, 8), hpf, CoreUI.hp_color(hpf))
	var gy := World.height(h.global_position.x, h.global_position.z)
	var alt = h.get("agl")
	if alt == null: alt = h.get("altitude")
	var altv: float = float(alt) if alt != null else h.global_position.y - gy
	var vel = h.get("vel")
	if vel == null: vel = h.velocity
	var spd := (vel as Vector3).length() if vel is Vector3 else 0.0
	_txt(Vector2(br.x - 288, br.y - 104), "ALT %3d m" % int(altv), 20, CoreUI.TEXT)
	_txt(Vector2(br.x - 140, br.y - 104), "%3d km/h" % int(spd * 3.6), 20, CoreUI.TEXT)
	var pas = h.get("passengers")
	if pas is Array: _txt(Vector2(br.x - 288, br.y - 74), "Troops %d / %d" % [pas.size(), Heli.SEATS], 15, CoreUI.ACCENT)
	var gun = h.get("gun_mag")
	if gun == null: gun = h.get("gun_ammo")
	var rk = h.get("rockets")
	if rk == null: rk = h.get("rockets_left")
	var line := ""
	if gun != null: line += "30MM %d   " % int(gun)
	if rk != null: line += "RKT %d" % int(rk)
	if line != "": _txt(Vector2(br.x - 288, br.y - 46), line, 15, CoreUI.TEXT)
	# artificial horizon
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var roll := cam.global_rotation.z
		var pitch := cam.global_rotation.x
		var off := Vector2(0, pitch * 180.0)
		var d := Vector2(cos(roll), sin(roll)) * 90.0
		draw_line(c + off - d, c + off - d * 0.3, Color(0.5, 1.0, 0.9, 0.5), 2.0)
		draw_line(c + off + d * 0.3, c + off + d, Color(0.5, 1.0, 0.9, 0.5), 2.0)
	if altv < 8.0 and spd > 2.0:
		_txt(Vector2(c.x - 40, c.y + 80), "Too low", 16, Color(1, 0.55, 0.3))
