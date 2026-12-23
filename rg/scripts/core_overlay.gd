class_name CoreOverlay
extends Control
## OWNER: core agent. Command-view overlay: selection box, health bars + rank chevrons over selected
## units, hover tooltip, garrison/insert hints, power placement hint, off-screen marker for the camera focus.

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _process(_dt: float) -> void:
	queue_redraw()

func _draw() -> void:
	var cmd := Commander.I
	if cmd == null or not cmd.active() or Game.I == null: return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var font := get_theme_default_font()
	# selection box
	if cmd.dragging and cmd.drag_rect.size.length() > 4.0:
		draw_rect(cmd.drag_rect, Color(0.5, 0.8, 1.0, 0.12))
		draw_rect(cmd.drag_rect, Color(0.6, 0.85, 1.0, 0.85), false, 1.2)
	_orders(cam, cmd)
	_hint_bar(cmd)
	# bars over selected + hovered units
	var drawn := {}
	for u in cmd.selection:
		if is_instance_valid(u) and u.alive and u.is_active():
			_unit_bar(cam, font, u, true)
			drawn[u] = true
	var hv = cmd.hovered
	if is_instance_valid(hv) and not drawn.has(hv):
		_unit_bar(cam, font, hv, false)
	# hover tooltip
	var m := get_local_mouse_position()
	if is_instance_valid(hv) and hv.alive:
		var own: bool = hv.team == Game.I.player_team
		var t := CoreUI.unit_name(hv)
		if hv.rank > 0: t += "  -  " + Game.RANK_NAMES[hv.rank]
		if hv.kills > 0: t += "  (%d kills)" % hv.kills
		if hv.kind == Unit.Kind.HELI and hv.get("passengers") != null: t += "  [%d/%d aboard]" % [hv.passengers.size(), Heli.SEATS]
		if not own: t = "Enemy " + t.to_lower()
		_tip(font, m + Vector2(16, 18), t, Color(1, 0.55, 0.45) if not own else CoreUI.TEXT)
		if own and hv.kind == Unit.Kind.HELI and _has_infantry(cmd.selection):
			_tip(font, m + Vector2(16, 40), "Right-click: board", CoreUI.ACCENT)
		elif not own and not cmd.selection.is_empty():
			_tip(font, m + Vector2(16, 40), "Right-click: attack", Color(1, 0.6, 0.5))
			_bracket(cam, hv)
	# construction progress over our buildings
	for s in Game.I.structures[Game.I.player_team]:
		if not is_instance_valid(s) or not s.alive or s.progress >= 1.0: continue
		var wp: Vector3 = s.global_position + Vector3(0, s.size.y + 3.0, 0)
		if cam.is_position_behind(wp): continue
		var q := cam.unproject_position(wp)
		for i in 10:
			var on: bool = i < int(s.progress * 10.0)
			draw_rect(Rect2(q.x - 60 + i * 12, q.y, 10, 10), BlockUI.OCHRE if on else Color(0, 0, 0, 0.55))
		draw_string(CoreUI.font_bold(), q + Vector2(-100, -6), s.title, HORIZONTAL_ALIGNMENT_CENTER, 200, 16, CoreUI.TEXT)
	# power placement hint
	if cmd.placing_power >= 0:
		var k := cmd.placing_power
		var tx := "%s  -  left-click to call it in, right-click to cancel" % Defs.power_name(k)
		if k == Defs.Power.AIRSTRIKE: tx += "  (jet flies along the camera direction)"
		_tip(font, m + Vector2(18, -26), tx, CoreUI.ACCENT)

## Where everyone is going: moving dashes from each group to its goal, red when it is an attack.
func _orders(cam: Camera3D, cmd: Commander) -> void:
	var t := fmod(Time.get_ticks_msec() * 0.001, 1.0)
	for gr in CoreOrders.groups_of(cmd.selection):
		var u = gr[0]
		for m in gr:
			if m.has_goal: u = m; break
		if not is_instance_valid(u) or not u.has_goal: continue
		var foe = u.get("target")
		var att: bool = u.kind == Unit.Kind.SOLDIER and u.order_kind == Soldier.ORD_ATTACK
		var a := CoreOrders.centroid(gr)
		var b: Vector3 = u.move_goal
		if att and foe != null and is_instance_valid(foe): b = foe.global_position
		var L := U.flat(b - a).length()
		if L < 3.0: continue
		var c := Color(1.0, 0.34, 0.26) if att else Color(0.55, 1.0, 0.6)
		var n := clampi(int(L / 5.0), 2, 60)
		for i in n:
			var p := a.lerp(b, (i + t) / n)
			var q := a.lerp(b, minf((i + t + 0.5) / n, 1.0))
			p.y = maxf(World.height(p.x, p.z), World.WATER_Y) + 0.4
			q.y = maxf(World.height(q.x, q.z), World.WATER_Y) + 0.4
			if cam.is_position_behind(p) or cam.is_position_behind(q): continue
			draw_line(cam.unproject_position(p), cam.unproject_position(q), Color(c, 0.7), 2.5, true)
		if not cam.is_position_behind(b):
			var e := cam.unproject_position(b + Vector3.UP * 0.4)
			draw_colored_polygon(PackedVector2Array([e, e + Vector2(-8, -13), e + Vector2(8, -13)]), c)

func _bracket(cam: Camera3D, u) -> void:
	var w: Vector3 = u.aim_point()
	if cam.is_position_behind(w): return
	var p := cam.unproject_position(w)
	var r := clampf(900.0 * u.radius() / maxf(cam.global_position.distance_to(w), 1.0), 16.0, 90.0) + 3.0 * sin(Time.get_ticks_msec() * 0.012)
	for s in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		draw_line(p + s * r, p + s * r - Vector2(s.x * r * 0.5, 0), Color(1, 0.32, 0.24), 3.0)
		draw_line(p + s * r, p + s * r - Vector2(0, s.y * r * 0.5), Color(1, 0.32, 0.24), 3.0)

## Always says what the mouse can do right now.
func _hint_bar(cmd: Commander) -> void:
	var list: Array
	var k: float = HUD.I.ui_scale
	var m := get_local_mouse_position()
	if cmd.attack_mode:
		var e = cmd.enemy_at(Inp.mouse_pos())
		var red := Color(1.0, 0.28, 0.2)
		draw_arc(m, 17 * k, 0, TAU, 32, red, 3.0 * k, true)
		for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]: draw_line(m + d * 10 * k, m + d * 25 * k, red, 3.0 * k)
		if e != null: _bracket(get_viewport().get_camera_3d(), e)
		list = [["Left click", "attack that %s" % CoreUI.unit_name(e).to_lower() if e != null else "advance there and fight"], ["Right click", "cancel"]]
	elif cmd.placing_power >= 0: list = [["Left click", "call it in"], ["Right click", "cancel"]]
	elif cmd.placing_build >= 0: list = [["Left click", "build here"], ["R", "turn it"], ["Right click", "cancel"]]
	elif cmd.can_order(): list = [["Right click", "move, attack or enter a house"], ["G", "attack"], ["H", "stop"], ["R", "retreat"], ["F", "ride"]]
	else: list = [["Left click", "select a squad"], ["Drag", "select many"], ["Z", "buy a squad"], ["F", "ride a unit"]]
	MenuUI.hints(self, size.x * 0.5 - 120.0 * k, size.y - 214.0 * k, list, 25.0 * k)

func _has_infantry(sel: Array) -> bool:
	for u in sel:
		if is_instance_valid(u) and u.alive and u.kind == Unit.Kind.SOLDIER and u.vehicle == null: return true
	return false

func _unit_bar(cam: Camera3D, font: Font, u, sel: bool) -> void:
	var top: Vector3 = u.aim_point() + Vector3(0, 1.1 + (u.radius() * 0.6 if u.kind != Unit.Kind.SOLDIER else 0.0), 0)
	if cam.is_position_behind(top): return
	var sp := cam.unproject_position(top)
	var d := cam.global_position.distance_to(top)
	var w := clampf(1400.0 / maxf(d, 1.0), 16.0, 46.0)
	if u.kind != Unit.Kind.SOLDIER: w *= 1.5
	var f := CoreUI.hp_frac(u)
	var r := Rect2(sp - Vector2(w * 0.5, 0), Vector2(w, 4))
	draw_rect(r.grow(1), Color(0, 0, 0, 0.7))
	draw_rect(Rect2(r.position, Vector2(w * f, 4)), CoreUI.hp_color(f))
	if u.team != Game.I.player_team:
		draw_rect(r.grow(2), Color(1, 0.3, 0.25, 0.8), false, 1.0)
	if u.rank > 0: CoreUI.draw_chevrons(self, sp + Vector2(-w * 0.5 - 8, 4), u.rank, 4.0)
	# downed / bleeding marker
	if u.kind == Unit.Kind.SOLDIER and u.has_method("is_downed") and u.is_downed():
		draw_string(font, sp + Vector2(w * 0.5 + 4, 6), "Down", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 0.35, 0.3))
	if sel and u.kind == Unit.Kind.SOLDIER and u.squad != null and u.squad.leader() == u:
		draw_string(font, sp + Vector2(-w * 0.5, -4), "S%d" % u.squad.id, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.8, 0.9, 1.0, 0.9))

func _tip(font: Font, p: Vector2, t: String, c: Color) -> void:
	var sz := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
	var r := Rect2(p - Vector2(6, 15), sz + Vector2(12, 8))
	draw_rect(r, CoreUI.BG)
	draw_rect(Rect2(r.position.x, r.end.y, r.size.x, 3), CoreUI.BG.darkened(0.5))
	draw_string(font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, c)
