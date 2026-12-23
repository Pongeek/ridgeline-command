class_name Commander
extends Node
## OWNER: core agent. RTS camera, selection and orders.
## Camera: WASD/arrows pan (Shift faster), Q/E rotate, wheel zoom, middle-drag rotate/tilt, optional edge pan.
## Select: click (whole squad), Shift+click add/remove, drag box, double-click = all of that type on screen.
## Ctrl+right-click: set the rally point for new units.
## Right-click: move in formation / attack enemy / garrison building / board own heli / heli roof insert.
## Keys: H stop, R retreat, B sandbags, T reinforce at base, Ctrl+1-9 save group, 1-9 select (double tap = focus), Z/X/C buy,
## F1-F4 powers (then click to place, right-click/Esc cancel), F ride unit, Space focus selection, Home base.

static var I: Commander
var cam: Camera3D
var selection: Array = []
var focus := Vector3.ZERO
var yaw := 0.0                 # camera heading (deg), U.dir_yaw convention
var pitch := 52.0              # degrees looking down
var dist := 110.0
var _dist_goal := 110.0
var _focus_goal := Vector3.ZERO
var _smooth_focus := false
var groups := {}               # int -> Array of Unit
var _last_group := -1
var _last_group_t := -10.0
var dragging := false
var drag_start := Vector2.ZERO
var drag_rect := Rect2()       # read by HUD to draw the selection box
var _press_valid := false
var _last_click_t := -10.0
var _last_click_unit = null
var hovered = null             # Unit under the mouse (own or spotted enemy)
var hover_building = null
var placing_power := -1        # Defs.Power being placed, -1 none
var place_pos := Vector3.ZERO
var placing_build := -1        # Structure.SType being placed, -1 none
var place_why := ""            # reason the spot is bad (HUD shows it)
var _ghost: Structure
var _build_yaw := 0.0
var marker: MeshInstance3D
var marker_line: MeshInstance3D
var _marker_mat: StandardMaterial3D
var _last_ridden = null
var _sandbag_cd := {}          # Squad -> time
var _time := 0.0

func _init() -> void:
	I = self

func _ready() -> void:
	_make_markers()
	if Game.I != null and Game.I.points.size() > 0:
		focus = Vector3.ZERO
	_focus_goal = focus

func active() -> bool:
	return Game.I != null and Game.I.started and not (Player.I != null and Player.I.active())

# ================================================================== frame
func _process(dt: float) -> void:
	_time += dt
	if cam == null or Game.I == null: return
	var riding := Player.I != null and Player.I.active()
	if riding:
		_last_ridden = Player.I.unit
		_cancel_drag()
		_set_marker_visible(false)
		cancel_build()
		return
	if is_instance_valid(_last_ridden):
		# just came back from first person: centre on the unit we rode
		focus = _last_ridden.global_position
		_focus_goal = focus
		_last_ridden = null
	elif _last_ridden != null:
		_last_ridden = null
	if not Game.I.started:
		_menu_camera(dt)
		return
	if Game.I.over:
		_apply_camera(dt)
		return
	_prune_selection()
	var ui_block := HUD.I != null and (HUD.I.paused or HUD.I.mouse_over_ui())
	var modal := HUD.I != null and HUD.I.paused
	if not modal:
		_camera_input(dt, ui_block)
		_keys()
		_update_hover(ui_block)
		if placing_build >= 0: _build_placement(ui_block)
		elif placing_power >= 0: _placement(ui_block)
		else: _mouse(ui_block)
	_apply_camera(dt)

func _menu_camera(dt: float) -> void:
	yaw += dt * 2.5
	pitch = 30.0
	_dist_goal = 290.0
	dist = lerpf(dist, _dist_goal, minf(1.0, dt * 0.8))
	focus = Vector3(0, World.height(0, 0) if World.I != null else 0.0, 0)
	_focus_goal = focus
	_apply_camera(dt)

# ================================================================== camera
func _camera_input(dt: float, ui_block: bool) -> void:
	var f := U.dir_yaw(yaw)
	var right := f.cross(Vector3.UP)
	var mv := Vector3.ZERO
	if Inp.held(KEY_W) or Inp.held(KEY_UP): mv += f
	if Inp.held(KEY_S) or Inp.held(KEY_DOWN): mv -= f
	if Inp.held(KEY_D) or Inp.held(KEY_RIGHT): mv += right
	if Inp.held(KEY_A) or Inp.held(KEY_LEFT): mv -= right
	if CoreSettings.edge_pan and not ui_block and not dragging:
		var m := Inp.mouse_pos()
		var vs := get_viewport().get_visible_rect().size
		if m.x < 6: mv -= right
		elif m.x > vs.x - 6: mv += right
		if m.y < 6: mv += f
		elif m.y > vs.y - 6: mv -= f
	if mv.length() > 0.0:
		var spd := (25.0 + dist * 0.9) * (2.6 if Inp.held(KEY_SHIFT) else 1.0)
		_focus_goal += mv.normalized() * spd * dt
		_smooth_focus = false
		focus = _focus_goal
	if Inp.held(KEY_Q): yaw -= 90.0 * dt
	if Inp.held(KEY_E): yaw += 90.0 * dt
	if Inp.down(MOUSE_BUTTON_MIDDLE):
		yaw += Inp.mouse_delta.x * 0.25
		pitch = clampf(pitch + Inp.mouse_delta.y * 0.2 * (-1.0 if CoreSettings.invert_tilt else 1.0), 18.0, 88.0)
	if Inp.wheel != 0.0 and not ui_block:
		_dist_goal = clampf(_dist_goal * pow(0.86, Inp.wheel), 10.0, 340.0)
	var lim := World.HALF - 8.0
	_focus_goal.x = clampf(_focus_goal.x, -lim, lim)
	_focus_goal.z = clampf(_focus_goal.z, -lim, lim)

func _apply_camera(dt: float) -> void:
	if _smooth_focus:
		focus = focus.lerp(_focus_goal, minf(1.0, dt * 5.0))
		if focus.distance_to(_focus_goal) < 0.2: _smooth_focus = false
	else:
		focus.x = _focus_goal.x
		focus.z = _focus_goal.z
	var gy := World.height(focus.x, focus.z) if World.I != null else 0.0
	focus.y = lerpf(focus.y, gy, minf(1.0, dt * 6.0))
	dist = lerpf(dist, _dist_goal, minf(1.0, dt * 9.0))
	var f := U.dir_yaw(yaw)
	var pr := deg_to_rad(pitch)
	var pos := focus - f * cos(pr) * dist + Vector3.UP * sin(pr) * dist
	if World.I != null:
		var floor_y := World.height(pos.x, pos.z) + 4.0
		if pos.y < floor_y: pos.y = floor_y
	var shake := 0.0
	if FX.I != null and Game.I != null and Game.I.started: shake = clampf(float(FX.I.shake), 0.0, 2.5)
	var jitter := Vector3.ZERO
	if shake > 0.01:
		var k := shake * shake * 0.35 * clampf(dist / 80.0, 0.5, 2.0)
		jitter = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * k
	cam.global_position = pos + jitter
	cam.look_at(focus + jitter * 0.6, Vector3.UP)
	cam.fov = 55.0

## Move the camera to look at p (smooth unless instant).
func focus_on(p: Vector3, instant := false) -> void:
	_focus_goal = Vector3(p.x, p.y, p.z)
	if instant:
		focus = _focus_goal
		_smooth_focus = false
	else:
		_smooth_focus = true
	if Game.I != null and Game.I.started:
		# face the enemy side the first time
		pass

func face_yaw(y: float) -> void: yaw = y

# ================================================================== keys
func _keys() -> void:
	var ctrl := Inp.held(KEY_CTRL) or Inp.held(KEY_META)
	# control groups
	var nums := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9]
	for i in nums.size():
		if not Inp.pressed(nums[i]): continue
		var g := i + 1
		if ctrl:
			groups[g] = selection.duplicate()
			Game.I.msg("Group %d saved (%d units)" % [g, selection.size()], Color(0.75, 0.85, 1.0))
		else:
			var arr: Array = groups.get(g, [])
			arr = arr.filter(func(u): return is_instance_valid(u) and u.alive)
			groups[g] = arr
			if arr.is_empty(): continue
			set_selection(arr)
			if _last_group == g and _time - _last_group_t < 0.4: focus_on(CoreOrders.centroid(arr))
			_last_group = g
			_last_group_t = _time
	if Inp.pressed(KEY_G): start_attack()
	if Inp.pressed(KEY_H): CoreOrders.stop(selection)
	if Inp.pressed(KEY_R) and placing_build < 0 and not selection.is_empty():
		CoreOrders.retreat(selection)
		Game.I.msg("Retreat!", Color(1, 0.8, 0.5))
	if Inp.pressed(KEY_MINUS): Game.I.step_speed(-1)
	if Inp.pressed(KEY_EQUAL): Game.I.step_speed(1)
	if Inp.pressed(KEY_B): build_sandbags()
	if Inp.pressed(KEY_T): reinforce_selected()
	if Inp.pressed(KEY_Z): Game.I.buy(Game.I.player_team, Defs.Buy.SQUAD)
	if Inp.pressed(KEY_X): Game.I.buy(Game.I.player_team, Defs.Buy.TANK)
	if Inp.pressed(KEY_C): Game.I.buy(Game.I.player_team, Defs.Buy.GUNSHIP)
	if Inp.pressed(KEY_V): HUD.I.command.show_tab(1)
	if Inp.pressed(KEY_N): HUD.I.command.show_tab(2)
	var pk := [KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6, KEY_F7]
	for k in 7:
		if Inp.pressed(pk[k]): start_power(k)
	if Inp.pressed(KEY_SPACE) and not selection.is_empty(): focus_on(CoreOrders.centroid(selection))
	if Inp.pressed(KEY_HOME): focus_on(Game.I.base_pos(Game.I.player_team))
	if Inp.pressed(KEY_F) and Player.I != null and Engine.get_process_frames() != Player.I.switch_frame:
		var u = _ride_candidate()
		if u != null:
			Player.I.possess(u)
			Player.I.switch_frame = Engine.get_process_frames()

func _ride_candidate():
	var pt := Game.I.player_team
	var c = null
	if is_instance_valid(hovered) and hovered.alive and hovered.team == pt and hovered.kind != Unit.Kind.STRUCTURE:
		c = hovered
	if c == null:
		for u in selection:
			if is_instance_valid(u) and u.alive and u.kind != Unit.Kind.STRUCTURE:
				c = u
				break
	if c == null:
		var bd := 1e18
		for u in Game.I.units_of(pt):
			var d: float = u.global_position.distance_squared_to(focus)
			if d < bd:
				bd = d
				c = u
	if c != null and c.get("vehicle") != null and is_instance_valid(c.vehicle): c = c.vehicle
	return c

## Escape handling for the HUD: returns true if the commander used the key (cancel placement / drag).
func cancel_mode() -> bool:
	if placing_build >= 0:
		cancel_build()
		return true
	if attack_mode:
		attack_mode = false
		return true
	if placing_power >= 0:
		placing_power = -1
		_set_marker_visible(false)
		return true
	if dragging:
		_cancel_drag()
		return true
	return false

# ================================================================== picking
static func unit_of(c):
	var n = c
	for i in 5:
		if n == null or not is_instance_valid(n): return null
		if n is Unit: return n
		if n is Object and n.has_meta("unit"): return n.get_meta("unit")
		if not (n is Node): return null
		n = n.get_parent()
	return null

static func building_of(c):
	var n = c
	for i in 6:
		if n == null or not is_instance_valid(n) or not (n is Node): return null
		if n is Building: return n
		n = n.get_parent()
	return null

func _mouse_ray(mask: int, areas := false) -> Dictionary:
	var m := Inp.mouse_pos()
	var from := cam.project_ray_origin(m)
	var dir := cam.project_ray_normal(m)
	return U.ray(from, from + dir * 2500.0, mask, [], areas)

func ground_under_mouse() -> Dictionary:
	return _mouse_ray(U.L_WORLD)

## The enemy the player most likely means: exact hit first, then the nearest one around the cursor.
func enemy_at(m: Vector2, r := 75.0):
	var pt := Game.I.player_team
	var u = pick_unit(m)
	if u != null and u.team != pt: return u
	if u != null: return null
	var best = null
	for e in Game.I.units:
		if not is_instance_valid(e) or not e.alive or e.team == pt or not e.is_active() or not e.visible or not Game.I.is_spotted(e): continue
		var ap: Vector3 = e.aim_point()
		if cam.is_position_behind(ap): continue
		var d := cam.unproject_position(ap).distance_to(m)
		if d < r: r = d; best = e
	return best

func can_order() -> bool:
	for u in selection:
		if is_instance_valid(u) and u.alive and u.kind != Unit.Kind.STRUCTURE: return true
	return false

func start_attack() -> void:
	attack_mode = can_order()
	if not attack_mode: Game.I.msg("Select some units first, then choose Attack", Color(1, 0.8, 0.5))

func _attack_click() -> void:
	attack_mode = false
	var e = enemy_at(Inp.mouse_pos(), 110.0)
	if e != null:
		CoreOrders.attack(selection, e)
		_order_fx(e.global_position, Color(1, 0.3, 0.25))
		return
	var h := ground_under_mouse()
	if h.is_empty(): return
	CoreOrders.move_group(selection, h.position, false, true)
	_order_fx(h.position, Color(1, 0.45, 0.25))

var attack_mode := false
var _rc_t := -9.0
var _rc_p := Vector2.ZERO

func pick_unit(m: Vector2):
	var from := cam.project_ray_origin(m)
	var dir := cam.project_ray_normal(m)
	var hit := U.ray(from, from + dir * 2500.0, U.L_UNIT | U.L_HITBOX | U.L_VEHICLE | U.L_WORLD, [], true)
	if not hit.is_empty():
		var u = unit_of(hit.collider)
		if u != null and u.alive and u.visible and Game.I.is_spotted(u): return u
	var best = null
	var bd := 30.0
	for u in Game.I.units:
		if not is_instance_valid(u) or not u.alive or not u.is_active() or not u.visible: continue
		if not Game.I.is_spotted(u): continue
		if u.kind == Unit.Kind.STRUCTURE: continue
		var ap: Vector3 = u.aim_point()
		if cam.is_position_behind(ap): continue
		var d := cam.unproject_position(ap).distance_to(m)
		if d < bd:
			bd = d
			best = u
	return best

func _update_hover(ui_block: bool) -> void:
	hovered = null
	hover_building = null
	if ui_block or dragging: return
	hovered = pick_unit(Inp.mouse_pos())

func _on_screen(u) -> bool:
	var ap: Vector3 = u.aim_point()
	if cam.is_position_behind(ap): return false
	var sp := cam.unproject_position(ap)
	return get_viewport().get_visible_rect().has_point(sp)

# ================================================================== selection
func set_selection(arr: Array) -> void:
	for u in selection:
		if is_instance_valid(u) and not arr.has(u): u.set_selected(false)
	selection = []
	for u in arr:
		if is_instance_valid(u) and u.alive and not selection.has(u):
			selection.append(u)
			u.set_selected(true)

func _expand(u) -> Array:
	if u.kind == Unit.Kind.SOLDIER and u.squad != null:
		return u.squad.alive_members()
	return [u]

func _prune_selection() -> void:
	var dirty := false
	for u in selection:
		if not is_instance_valid(u) or not u.alive:
			dirty = true
			break
	if dirty: selection = selection.filter(func(u): return is_instance_valid(u) and u.alive)

func _click_select(m: Vector2, add: bool) -> void:
	var u = pick_unit(m)
	var pt := Game.I.player_team
	if u == null:
		# maybe our own structure
		var hit := U.ray(cam.project_ray_origin(m), cam.project_ray_origin(m) + cam.project_ray_normal(m) * 2500.0, U.L_VEHICLE)
		if not hit.is_empty():
			var s = unit_of(hit.collider)
			if s != null and s.alive and s.team == pt and s.kind == Unit.Kind.STRUCTURE: u = s
	if u == null or u.team != pt:
		if not add: set_selection([])
		return
	# double click: every own unit of that type on screen
	if u == _last_click_unit and _time - _last_click_t < 0.35 and u.kind != Unit.Kind.STRUCTURE:
		var arr: Array = []
		for o in Game.I.units_of(pt, u.kind):
			if o.is_active() and _on_screen(o): arr.append(o)
		set_selection(arr)
		_last_click_t = -10.0
		return
	_last_click_unit = u
	_last_click_t = _time
	if u.kind == Unit.Kind.STRUCTURE and HUD.I != null: HUD.I.command.on_structure(u.stype)
	var grp := _expand(u)
	if add:
		var cur := selection.duplicate()
		if selection.has(u):
			for g in grp: cur.erase(g)
			for g in grp:
				if is_instance_valid(g): g.set_selected(false)
		else:
			cur.append_array(grp)
		set_selection(cur)
	else:
		set_selection(grp)
	CoreAudio.ui("click", -14.0)

func _box_select(r: Rect2, add: bool) -> void:
	var arr: Array = selection.duplicate() if add else []
	var pt := Game.I.player_team
	for u in Game.I.units_of(pt):
		if not u.is_active(): continue
		var ap: Vector3 = u.global_position + Vector3(0, 0.8, 0)
		if cam.is_position_behind(ap): continue
		if r.has_point(cam.unproject_position(ap)) and not arr.has(u): arr.append(u)
	set_selection(arr)
	if not arr.is_empty(): CoreAudio.ui("click", -14.0)

func _cancel_drag() -> void:
	dragging = false
	_press_valid = false
	drag_rect = Rect2()

# ================================================================== mouse
func _mouse(ui_block: bool) -> void:
	var m := Inp.mouse_pos()
	if attack_mode:
		if not can_order(): attack_mode = false
		elif Inp.clicked(MOUSE_BUTTON_LEFT) and not ui_block:
			_attack_click()
			return
		elif Inp.clicked(MOUSE_BUTTON_RIGHT):
			attack_mode = false
			return
	if Inp.clicked(MOUSE_BUTTON_LEFT):
		_press_valid = not ui_block
		drag_start = m
		dragging = false
	if _press_valid and Inp.down(MOUSE_BUTTON_LEFT):
		if m.distance_to(drag_start) > 8.0: dragging = true
		if dragging: drag_rect = Rect2(drag_start, m - drag_start).abs()
	if Inp.released(MOUSE_BUTTON_LEFT) and _press_valid:
		var add := Inp.held(KEY_SHIFT)
		if dragging: _box_select(Rect2(drag_start, m - drag_start).abs(), add)
		else: _click_select(m, add)
		_cancel_drag()
	if Inp.clicked(MOUSE_BUTTON_RIGHT) and not ui_block:
		if Inp.held(KEY_CTRL):
			var gh := ground_under_mouse()
			if not gh.is_empty(): Game.I.set_rally(Game.I.player_team, gh.position)
		else:
			order_at_mouse()

## Right-click order at the mouse.
func order_at_mouse() -> void:
	var sel: Array = selection.filter(func(u): return is_instance_valid(u) and u.alive and u.kind != Unit.Kind.STRUCTURE)
	if sel.is_empty(): return
	var pt := Game.I.player_team
	var tu = pick_unit(Inp.mouse_pos())
	var inf: Array = sel.filter(func(u): return u.kind == Unit.Kind.SOLDIER and u.vehicle == null)
	var helis: Array = sel.filter(func(u): return u.kind == Unit.Kind.HELI)
	var others: Array = sel.filter(func(u): return u.kind == Unit.Kind.TANK)
	if tu == null:
		var vh := _mouse_ray(U.L_VEHICLE)
		if not vh.is_empty():
			var s = unit_of(vh.collider)
			if s != null and s.alive and s.team != pt: tu = s
	if tu == null: tu = enemy_at(Inp.mouse_pos())
	if tu != null and tu.team != pt:
		CoreOrders.attack(sel, tu)
		_order_fx(tu.global_position, Color(1, 0.3, 0.25))
		return
	if tu != null and tu.team == pt and tu.kind == Unit.Kind.HELI and not inf.is_empty() and not helis.has(tu):
		Game.I.orders.board(inf, tu)
		_order_fx(tu.global_position, Color(0.5, 1, 0.6))
		Game.I.msg("Boarding gunship", Color(0.75, 0.9, 1.0))
		return
	if tu != null and tu.team == pt and tu is LightVehicle and not inf.is_empty() and not others.has(tu):
		tu.order_stop()
		Game.I.orders.board(inf, tu)
		_order_fx(tu.global_position, Color(0.5, 1, 0.6))
		Game.I.msg("Boarding the %s" % ("jeep" if tu.v == 0 else "APC"), Color(0.75, 0.9, 1.0))
		return
	var wh := _mouse_ray(U.L_WORLD)
	if wh.is_empty(): return
	var p: Vector3 = wh.position
	var bld = building_of(wh.collider)
	var high := p.y > World.height(p.x, p.z) + 2.0
	if not helis.is_empty():
		var target := p
		if bld != null or high: target = CoreOrders.roof_near(p, 25.0)
		var h = helis[0]
		if not inf.is_empty():
			Game.I.orders.insert(inf, h, target)
			Game.I.msg("Gunship insert %s" % ("onto the roof" if (bld != null or high) else "ordered"), Color(0.75, 0.9, 1.0))
		elif h.passengers.size() > 0:
			for hh in helis:
				if hh.passengers.size() > 0: hh.order_insert(target)
				else: hh.order_move(target + Vector3(0, 30, 0))
		else:
			CoreOrders.move_group(helis, p)
		if not others.is_empty(): CoreOrders.move_group(others, p)
		_order_fx(target, Color(0.6, 0.9, 1.0))
		CoreAudio.ui("click", -12.0)
		return
	if bld != null and not inf.is_empty():
		var n := CoreOrders.garrison(inf, bld, p)
		if n > 0: Game.I.msg("Garrisoning building (%d windows)" % n, Color(0.75, 0.9, 1.0))
		if not others.is_empty(): CoreOrders.move_group(others, p)
		_order_fx(p, Color(0.9, 0.85, 0.5))
		CoreAudio.ui("click", -12.0)
		return
	# once = advance and fight on the way, twice = run there without stopping
	var m2 := Inp.mouse_pos()
	var twice := _time - _rc_t < 0.4 and m2.distance_to(_rc_p) < 30.0
	_rc_t = _time
	_rc_p = m2
	CoreOrders.move_group(sel, p, false, not twice, twice)
	_order_fx(p, Color(1, 0.9, 0.4) if twice else Defs.TEAM_MAIN[pt].lightened(0.3))
	if twice: Game.I.msg("Run!", Color(1, 0.9, 0.5))
	CoreAudio.ui("click", -12.0)

## Order from the minimap (right-click there).
func order_move_to(p: Vector3) -> void:
	var sel: Array = selection.filter(func(u): return is_instance_valid(u) and u.alive and u.kind != Unit.Kind.STRUCTURE)
	if sel.is_empty(): return
	CoreOrders.move_group(sel, Vector3(p.x, World.height(p.x, p.z), p.z))
	_order_fx(Vector3(p.x, World.height(p.x, p.z), p.z), Defs.TEAM_MAIN[Game.I.player_team].lightened(0.3))

func _order_fx(p: Vector3, c: Color) -> void:
	var r := CoreRing.new()
	U.root.add_child(r)
	r.setup(p, 4.0, c, 0.5)

# ================================================================== reinforce
func reinforce_selected() -> void:
	var done := {}
	var n := 0
	var tried := 0
	for u in selection:
		if not is_instance_valid(u) or not u.alive or u.kind != Unit.Kind.SOLDIER or u.squad == null: continue
		if done.has(u.squad): continue
		done[u.squad] = true
		if Game.I.squad_missing(u.squad).is_empty(): continue
		tried += 1
		n += Game.I.reinforce(u.squad)
	if tried > 0 and n == 0:
		Game.I.msg("Reinforce: bring the squad within 70 m of the barracks (35 supply per man)", Color(1, 0.75, 0.45))

# ================================================================== field engineering
func build_sandbags() -> void:
	var done := {}
	var pt := Game.I.player_team
	var n := 0
	for u in selection:
		if not is_instance_valid(u) or not u.alive or u.kind != Unit.Kind.SOLDIER or u.vehicle != null: continue
		if u.squad == null or done.has(u.squad): continue
		done[u.squad] = true
		if _time < float(_sandbag_cd.get(u.squad, -100.0)): continue
		if Game.I.supply[pt] < 40:
			Game.I.msg("Not enough supply for sandbags (40)", Color(1, 0.7, 0.4))
			break
		var lead = u.squad.leader()
		if lead == null: continue
		var f := U.dir_yaw(yaw)
		var yd = lead.get("yaw_deg")
		if yd != null and lead.has_goal == false: f = U.dir_yaw(float(yd))
		var sb := CoreSandbags.new()
		U.root.add_child(sb)
		sb.build(lead.global_position + f * 2.6, f)
		Game.I.supply[pt] -= 40
		_sandbag_cd[u.squad] = _time + 12.0
		n += 1
	if n > 0: Game.I.msg("Sandbags placed (%d)" % n, Color(0.85, 0.8, 0.6))

# ================================================================== powers
func start_power(k: int) -> void:
	var pt := Game.I.player_team
	if Game.I.power_cd[pt][k] > 0.0:
		Game.I.msg("%s ready in %ds" % [Nations.power_name(pt, k), int(ceil(Game.I.power_cd[pt][k]))], Color(1, 0.75, 0.45))
		return
	if Game.I.supply[pt] < Game.I.power_cost(pt, k):
		Game.I.msg("Not enough supply for %s (%d)" % [Nations.power_name(pt, k).to_lower(), Game.I.power_cost(pt, k)], Color(1, 0.7, 0.4))
		return
	if not Game.I.can_use_power(pt, k):
		if not Game.I.power_unlocked(pt, k): Game.I.msg("%s needs a commander star" % Defs.power_name(k), Color(1, 0.75, 0.45))
		else: Game.I.msg("HQ needed for off-map support", Color(1, 0.5, 0.4))
		return
	cancel_build()
	placing_power = k
	_cancel_drag()

# ================================================================== base building
func start_build(st: int) -> void:
	var why := Game.I.build_block(Game.I.player_team, st)
	if why != "":
		Game.I.msg("%s: %s" % [Structure.NAMES[st], why.to_lower()], Color(1, 0.7, 0.4))
		CoreAudio.ui("alert", -12.0)
		return
	cancel_build()
	placing_power = -1
	_set_marker_visible(false)
	_cancel_drag()
	placing_build = st
	_build_yaw = Game.I.base_yaw(Game.I.player_team)
	_ghost = Structure.new()
	_ghost.setup_structure(Game.I.player_team, st, _build_yaw)
	_ghost.make_ghost()
	U.root.add_child(_ghost)
	if focus.distance_to(Game.I.base_pos(Game.I.player_team)) > 130.0 and st != Structure.SType.TOWER: focus_on(Game.I.base_pos(Game.I.player_team))

func cancel_build() -> void:
	placing_build = -1
	place_why = ""
	if _ghost != null and is_instance_valid(_ghost): _ghost.queue_free()
	_ghost = null

func _build_placement(ui_block: bool) -> void:
	if Inp.clicked(MOUSE_BUTTON_RIGHT):
		cancel_build()
		return
	if Inp.pressed(KEY_R): _build_yaw += 45.0
	var hit := ground_under_mouse()
	_ghost.visible = not hit.is_empty() and not ui_block
	if not _ghost.visible: return
	var p: Vector3 = hit.position
	p = Vector3(snappedf(p.x, 1.0), World.height(p.x, p.z), snappedf(p.z, 1.0))
	_ghost.global_position = p
	_ghost.rotation.y = deg_to_rad(_build_yaw)
	_ghost.reset_physics_interpolation()
	var pt := Game.I.player_team
	place_why = Game.I.place_block(pt, placing_build, p)
	if place_why == "": place_why = Game.I.build_block(pt, placing_build)
	_ghost.set_ghost(place_why == "")
	if Inp.clicked(MOUSE_BUTTON_LEFT):
		if place_why != "":
			Game.I.msg(place_why, Color(1, 0.7, 0.4))
			CoreAudio.ui("alert", -12.0)
		elif Game.I.build_structure(pt, placing_build, p, _build_yaw):
			var again := placing_build
			cancel_build()
			if Inp.held(KEY_SHIFT) and Game.I.build_block(pt, again) == "": start_build(again)

func _make_markers() -> void:
	_marker_mat = StandardMaterial3D.new()
	_marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_marker_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_marker_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_marker_mat.no_depth_test = true
	_marker_mat.albedo_color = Color(1, 0.4, 0.2, 0.8)
	marker = MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.95; t.outer_radius = 1.0; t.rings = 64; t.ring_segments = 4
	marker.mesh = t
	marker.material_override = _marker_mat
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(marker)
	marker_line = MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(1, 0.2, 1)
	marker_line.mesh = b
	marker_line.material_override = _marker_mat
	marker_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(marker_line)
	_set_marker_visible(false)

func _set_marker_visible(b: bool) -> void:
	if marker != null: marker.visible = b
	if marker_line != null: marker_line.visible = b and (placing_power in [Defs.Power.AIRSTRIKE, Defs.Power.SMOKE] or (placing_power == Defs.Power.SIGNATURE and Nations.of(Game.I.player_team).sign == "creep"))

func _placement(ui_block: bool) -> void:
	var hit := ground_under_mouse()
	var ok := not hit.is_empty() and not ui_block
	_set_marker_visible(ok)
	var f := U.dir_yaw(yaw)
	if ok:
		place_pos = hit.position
		var r := 17.0
		match placing_power:
			Defs.Power.AIRSTRIKE: r = 8.0
			Defs.Power.SMOKE: r = 6.0
			Defs.Power.RECON: r = 170.0
			Defs.Power.PARADROP: r = 20.0
			Defs.Power.REPAIR: r = 40.0
			Defs.Power.SIGNATURE: r = float(Nations.sign_of(Game.I.player_team)[3])
		var pulse := 1.0 + sin(_time * 8.0) * 0.04
		marker.global_position = place_pos + Vector3(0, 0.8, 0)
		marker.scale = Vector3(r * pulse, 3.0, r * pulse)
		var colr: Color = [Color(1, 0.35, 0.2, 0.85), Color(1, 0.55, 0.15, 0.85), Color(0.8, 0.85, 0.9, 0.7), Color(0.4, 0.9, 1.0, 0.6), Color(0.5, 0.75, 1.0, 0.8), Color(0.4, 1.0, 0.5, 0.8), Color(1.0, 0.8, 0.25, 0.85)][placing_power]
		_marker_mat.albedo_color = colr
		if marker_line.visible:
			marker_line.global_position = place_pos + Vector3(0, 0.8, 0)
			marker_line.global_basis = Basis.looking_at(f, Vector3.UP)
			if placing_power == Defs.Power.AIRSTRIKE: marker_line.scale = Vector3(3.0, 1.0, float(CoreJet.STYLE[Nations.of(Game.I.player_team).strike][0]) * float(CoreJet.STYLE[Nations.of(Game.I.player_team).strike][1]) if Nations.of(Game.I.player_team).strike != "cannon" else 90.0)
			elif placing_power == Defs.Power.SIGNATURE:
				marker_line.scale = Vector3(44.0, 1.0, 98.0)
				marker_line.global_position += f * 34.0
			else: marker_line.scale = Vector3(46.0, 1.0, 3.0)
	if Inp.clicked(MOUSE_BUTTON_RIGHT) or (Inp.clicked(MOUSE_BUTTON_LEFT) and ui_block):
		placing_power = -1
		_set_marker_visible(false)
		return
	if Inp.clicked(MOUSE_BUTTON_LEFT) and ok:
		var k := placing_power
		placing_power = -1
		_set_marker_visible(false)
		Game.I.use_power(Game.I.player_team, k, place_pos, f)
