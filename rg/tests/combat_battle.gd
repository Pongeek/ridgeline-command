extends Node
## Combat agent: full-game smoke test. Loads main.tscn, starts a battle, lets the AI fight, then rides a
## soldier, a tank and a heli with simulated input. Run: $G --headless --path . res://tests/combat_battle.tscn
var n := 0
var main: Node
var rode := ""
func _ready() -> void:
	main = load("res://main.tscn").instantiate()
	add_child(main)
func _key(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = down
	Input.parse_input_event(e)
func _mouse(b: MouseButton, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = b
	e.pressed = down
	Input.parse_input_event(e)
func _move(dx: float, dy: float) -> void:
	var e := InputEventMouseMotion.new()
	e.relative = Vector2(dx, dy)
	e.screen_relative = Vector2(dx, dy)
	Input.parse_input_event(e)
func _pick(kind: int):
	for u in Game.I.units:
		if is_instance_valid(u) and u.alive and u.team == 0 and u.kind == kind and u.vehicle == null: return u
	return null
func _physics_process(_d: float) -> void:
	n += 1
	if n == 30 and Game.I != null and not Game.I.started:
		Game.I.start_battle(-1, 1)
		print("[battle] started")
	if n == 60:
		# a close firefight in open ground near the middle point
		var a := World.ground(20, -40)
		var b := World.ground(20, 30)
		Game.I.spawn_squad(0, a)
		Game.I.spawn_squad(1, b)
		Game.I.spawn_squad(1, b + Vector3(12, 0, 0))
		Game.I.spawn_heli(0, a + Vector3(-15, 0, -10))
		for u in Game.I.units:
			if is_instance_valid(u) and u.alive and u.kind == Unit.Kind.SOLDIER and u.global_position.distance_to(b) < 25.0:
				u.order_move(a)
			elif is_instance_valid(u) and u.alive and u.kind == Unit.Kind.SOLDIER and u.global_position.distance_to(a) < 25.0:
				u.order_move(b)
	if n == 850:
		print("[battle] firefight stats %s" % [Ballistics.I.stats])
	if n == 900:
		var s = null
		var best := 1e9
		for u in Game.I.units:
			if is_instance_valid(u) and u.alive and u.team == 0 and u.kind == Unit.Kind.SOLDIER and u.vehicle == null:
				var d: float = u.global_position.distance_to(World.ground(20, 0))
				if d < best: best = d; s = u
		if s != null:
			Player.I.possess(s)
			rode = "soldier"
			print("[battle] possess soldier %s mode=%s weapon=%s" % [s.title, Player.I.mode, Player.I.weapon_name])
	if rode == "soldier" and n > 900 and n < 1300:
		if n == 905: _key(KEY_W, true)
		if n % 7 == 0: _move(12.0, -2.0)
		if n == 950: _mouse(MOUSE_BUTTON_RIGHT, true)
		if n == 960: _mouse(MOUSE_BUTTON_LEFT, true)
		if n == 1000: _mouse(MOUSE_BUTTON_LEFT, false)
		if n == 1005: _mouse(MOUSE_BUTTON_RIGHT, false)
		if n == 1010: _key(KEY_R, true)
		if n == 1011: _key(KEY_R, false)
		if n == 1060: _key(KEY_B, true)
		if n == 1061: _key(KEY_B, false)
		if n == 1080: _key(KEY_C, true)
		if n == 1081: _key(KEY_C, false)
		if n == 1100: _key(KEY_G, true)
		if n == 1101: _key(KEY_G, false)
		if n == 1120: _key(KEY_2, true)
		if n == 1121: _key(KEY_2, false)
		if n == 1140: _key(KEY_TAB, true)
		if n == 1141: _key(KEY_TAB, false)
		if n == 1160: _key(KEY_TAB, true)
		if n == 1161: _key(KEY_TAB, false)
		if n == 1170: _key(KEY_4, true)
		if n == 1171: _key(KEY_4, false)
		if n == 1200: _key(KEY_W, false)
		if n == 1250:
			var P := Player.I
			print("[battle] soldier state: mode=%s ammo='%s' fire_mode=%s stance=%d stamina=%.0f prompt='%s' reloading=%s fov=%.1f" % [
				P.mode, P.ammo_text, P.fire_mode, P.stance, P.stamina, P.prompt, P.reloading, P.fov])
		if n == 1290:
			_key(KEY_F, true)
		if n == 1291:
			_key(KEY_F, false)
	if n == 1300:
		print("[battle] after F: active=%s" % Player.I.active())
		var t = _pick(Unit.Kind.TANK)
		if t != null:
			Player.I.possess(t); rode = "tank"
			print("[battle] possess tank mode=%s" % Player.I.mode)
	if rode == "tank" and n > 1300 and n < 1600:
		if n == 1305: _key(KEY_W, true)
		if n % 5 == 0: _move(8.0, 1.0)
		if n == 1350: _mouse(MOUSE_BUTTON_LEFT, true)
		if n == 1351: _mouse(MOUSE_BUTTON_LEFT, false)
		if n == 1400: _key(KEY_V, true)
		if n == 1401: _key(KEY_V, false)
		if n == 1420: _key(KEY_2, true)
		if n == 1421: _key(KEY_2, false)
		if n == 1450: _key(KEY_SPACE, true)
		if n == 1500: _key(KEY_SPACE, false)
		if n == 1550: _key(KEY_W, false)
		if n == 1590: print("[battle] tank: view=%s ammo=%s reload=%.2f" % [Player.I.view_mode, Player.I.vehicle_ammo, Player.I.vehicle_reload_frac])
	if n == 1600:
		Player.I.release()
		var h = _pick(Unit.Kind.HELI)
		if h != null:
			Player.I.possess(h); rode = "heli"
			print("[battle] possess heli mode=%s" % Player.I.mode)
	if rode == "heli" and n > 1600 and n < 1900:
		if n == 1605: _key(KEY_SPACE, true)
		if n == 1700: _key(KEY_SPACE, false); _key(KEY_W, true)
		if n % 6 == 0: _move(-6.0, 2.0)
		if n == 1750: _mouse(MOUSE_BUTTON_LEFT, true)
		if n == 1780: _mouse(MOUSE_BUTTON_LEFT, false)
		if n == 1790: _mouse(MOUSE_BUTTON_RIGHT, true)
		if n == 1791: _mouse(MOUSE_BUTTON_RIGHT, false)
		if n == 1850: _key(KEY_W, false)
	if n == 1900:
		Player.I.release()
		print("[battle] ballistics stats %s in flight %d" % [Ballistics.I.stats, Ballistics.I.shots.size()])
		print("[battle] FX decals holes=%d blood=%d scorch=%d" % [FX.I._decals.bullet_hole.size(), FX.I._decals.blood.size(), FX.I._decals.scorch.size()])
		print("[battle] DONE")
		get_tree().quit()
