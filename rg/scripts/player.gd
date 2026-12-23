class_name Player
extends Node
## OWNER: combat agent. First-person control of the ridden unit (soldier, tank, heli).
## Raw 1:1 mouse look (Inp.mouse_delta * sensitivity, no smoothing, no acceleration).
## Everything the HUD needs is a plain var below (see "HUD state").

static var I: Player

var unit: Unit = null
var cam: Camera3D
var switch_frame := -10

# ---------------- settings (core may overwrite; CoreSettings.sensitivity / fov are read every frame if present)
var sensitivity := 1.0           # multiplier on DEG_PER_PIXEL
const DEG_PER_PIXEL := 0.045
var base_fov := 75.0
var ads_sens_scale := true       # scale look speed with zoom while aiming (keeps 1:1 feel on screen)
var force_ads := false           # debug / tests

# ---------------- HUD state (read-only for others)
var mode := ""                   # "" | "soldier" | "tank" | "heli" | "passenger" | "dead"
var ads := false
var ads_t := 0.0                 # 0 hip .. 1 fully aimed
var fov := 75.0                  # current camera FOV
var scoped := false              # marksman scope fully up: HUD draws a scope overlay
var weapon_name := ""
var ammo_mag := -1               # rounds in the weapon (-1 unknown)
var ammo_spare := -1             # spare rounds/mags as the soldier reports them (-1 unknown)
var ammo_text := ""              # e.g. "27 / 120"
var reloading := false
var reload_frac := 0.0           # 0..1 progress of the current reload
var fire_mode := "AUTO"          # AUTO / BURST / SEMI
var stance := 0                  # 0 stand 1 crouch 2 prone
var stamina := 100.0
var breath := 100.0              # hold-breath meter
var holding_breath := false
var sprinting := false
var lean_v := 0.0                # -1 left .. 1 right
var crosshair_spread := 2.0      # degrees, for a dynamic crosshair (0 when ADS)
var hit_marker_t := 0.0          # >0: show hit X (seconds left)
var hit_marker_head := false
var kill_marker_t := 0.0         # >0: show kill marker
var last_damage_dir := Vector3.ZERO   # world direction FROM the player TOWARD whoever hit us
var damage_t := 99.0             # seconds since last damage
var hurt := 0.0                  # 0..1 red flash strength
var suppress_fx := 0.0           # 0..1 near-miss / suppression vignette
var blast_fx := 0.0              # 0..1 concussion (blur / ringing)
var prompt := ""                 # interaction prompt, e.g. "Tab: search the body"
var downed := false
var dead_cam := false
var death_t := 0.0
var view_mode := "fps"           # fps | sight | third | cockpit | chase
var vehicle_zoom := false
var vehicle_ammo := ""           # "AP" / "HE" / gun name
var vehicle_reload_frac := 1.0   # 1 = ready
var aim_dir := Vector3.FORWARD   # where shots go
var gun_dir := Vector3.FORWARD   # actual tank gun / heli gun direction (HUD can draw the gun marker)
var look_target = null           # node the prompt refers to
var grenades_frag := -1
var grenades_smoke := -1

# ---------------- internals
var yaw := 0.0
var pitch := 0.0
var _lens: CombatLens
var splat := 0.0                 # blood drops on the lens after a close kill
var splat_seed := 0.0
var low_hp := 0.0                # 0..1 grey-out when badly hurt
var kill_pulse := 0.0            # 0..1 warm flash on a kill
var hit_marker_down := false     # last hit put the target on the ground
var hit_marker_power := 1.0      # bigger marker for heavier results
var popups: Array = []           # score lines under the crosshair: {text, col, t, big}
var streak := 0
var battle_kills := 0            # by the player in person, this battle
var _streak_t := 0.0
var _fov_punch := 0.0
var _shots_row := 0              # rounds since the trigger was pressed (first shot is the most accurate and heaviest)
var _shot_gap := 9.0
var _kick := Vector2.ZERO        # transient recoil (deg) that recovers
var _sway := Vector2.ZERO
var _sway_t := 0.0
var _shake_t := 0.0
var _gasp := 0.0
var _lean_target := 0.0
var _vm: CombatViewModel
var _loot: CombatLootUI
var _cur_w = null
var _fire_held := false
var _click_pending := false
var _burst_left := 0
var _modes := {}                 # weapon name -> fire mode
var _scan_t := 0.0
var _step_dist := 0.0
var _last_pos := Vector3.ZERO
var _last_hp := -1.0
var _saved_fov := 75.0
var _saved_near := 0.05
var _death_from := Transform3D()
var _death_at := Vector3.ZERO
var _heart_t := 0.0
var _third_dist := 9.0
var _possess_frame := -10
var _reload_seen := false
var _reload_start := 0
var _tank_aim_yaw := 0.0
var _tank_aim_pitch := 0.0
var _heli_aim_yaw := 0.0
var _heli_aim_pitch := -5.0

func _init() -> void:
	I = self

func _ready() -> void:
	process_priority = 20      # after units moved this frame, before FX
	_loot = CombatLootUI.new()
	_loot.name = "LootUI"
	add_child(_loot)
	_lens = CombatLens.new()
	_lens.name = "Lens"
	add_child(_lens)

func active() -> bool:
	return unit != null and is_instance_valid(unit)

# =====================================================================================
#  POSSESS / RELEASE
# =====================================================================================
func possess(u: Unit) -> void:
	if u == null or not is_instance_valid(u) or not u.alive: return
	if active(): _release_unit()
	unit = u
	_possess_frame = Engine.get_process_frames()
	switch_frame = _possess_frame
	u.possessed = true
	if u.selected: u.set_selected(true)       # hides the ring while possessed
	u.on_possess()
	if cam == null: cam = get_viewport().get_camera_3d()
	if cam != null:
		_saved_fov = cam.fov
		_saved_near = cam.near
		cam.near = 0.03
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	dead_cam = false
	death_t = 0.0
	downed = false
	hurt = 0.0
	_kick = Vector2.ZERO
	_lean_target = 0.0
	lean_v = 0.0
	_last_hp = -1.0
	hit_marker_t = 0.0
	kill_marker_t = 0.0
	_cur_w = null
	match u.kind:
		Unit.Kind.TANK:
			mode = "tank"
			view_mode = "third"
			var ty = CU.prop(u, ["turret_yaw"], 0.0)
			_tank_aim_yaw = U.yaw_of(u.global_basis.z) + float(ty)
			_tank_aim_pitch = 0.0
		Unit.Kind.HELI:
			mode = "heli"
			view_mode = "chase"
			_heli_aim_yaw = float(CU.prop(u, ["yaw_deg"], U.yaw_of(u.global_basis.z)))
			_heli_aim_pitch = -8.0
		_:
			mode = "soldier"
			view_mode = "fps"
			yaw = float(CU.prop(u, ["yaw_deg"], U.yaw_of(u.global_basis.z)))
			pitch = float(CU.prop(u, ["pitch_deg"], 0.0))
			if u is Soldier and u.squad != null:
				var idle := true
				for m in troops():
					if m.order_kind != Soldier.ORD_NONE and m.order_kind != Soldier.ORD_FOLLOW: idle = false
				if idle: squad_follow()
				else: squad_word = "Carrying out orders"
			_last_pos = u.global_position
			if u.vehicle != null: mode = "passenger"
	if mode == "soldier" or mode == "passenger":
		_ensure_vm()
	elif _vm != null:
		_vm.visible = false
	if FX.I != null: FX.I.sound2d_key("click", 0.4)

func release() -> void:
	_release_unit()
	switch_frame = Engine.get_process_frames()

func _release_unit() -> void:
	if _loot != null and _loot.is_open(): _loot.close()
	if unit != null and is_instance_valid(unit):
		unit.possessed = false
		if unit.kind == Unit.Kind.SOLDIER:
			CU.call_if(unit, "fire_trigger", [false, aim_dir])
			if "ads" in unit: unit.set("ads", false)
			if "lean" in unit and not unit.has_method("lean"): unit.set("lean", 0.0)
			else: CU.call_if(unit, "lean", [0.0])
			CU.call_if(unit, "move_input", [Vector3.ZERO, false, 0.0])
		elif unit.kind == Unit.Kind.TANK:
			CU.call_if(unit, "drive_input", [0.0, 0.0, 0.0])
			CU.call_if(unit, "fire_coax", [false])
		elif unit.kind == Unit.Kind.HELI:
			CU.call_if(unit, "fire_gun", [false, aim_dir])
		unit.on_release()
		if unit.selected: unit.set_selected(true)
	unit = null
	mode = ""
	dead_cam = false
	ads = false
	ads_t = 0.0
	scoped = false
	prompt = ""
	look_target = null
	if _vm != null: _vm.visible = false
	if cam != null and is_instance_valid(cam):
		cam.fov = _saved_fov
		cam.near = _saved_near
		cam.h_offset = 0.0
		cam.v_offset = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _ensure_vm() -> void:
	if cam == null: return
	if _vm == null or not is_instance_valid(_vm):
		_vm = CombatViewModel.new()
		_vm.name = "ViewModel"
		cam.add_child(_vm)
	elif _vm.get_parent() != cam:
		_vm.get_parent().remove_child(_vm)
		cam.add_child(_vm)
	_vm.visible = true

# =====================================================================================
#  EVENTS (called by Ballistics / FX / Soldier)
# =====================================================================================
## Our unit fired a round (from Ballistics.fire).
func on_shot(w) -> void:
	if not active(): return
	if mode == "soldier":
		var k := 1.0
		if ads: k *= 0.75
		match stance:
			1: k *= 0.85
			2: k *= 0.6
		var fr = CU.prop(unit.get("body"), ["fractures"], null)
		if fr is Array and fr.size() > 4 and (fr[3] or fr[4]): k *= 1.4
		var up: float = w.recoil_up * k
		var side: float = w.recoil_side * k
		# part of the climb stays (player pulls down), part recovers
		if _shot_gap > 0.25: _shots_row = 0
		_shots_row += 1
		_shot_gap = 0.0
		# first round snaps hard, a burst then settles into a pattern that drifts sideways and can be learned
		var first := 1.35 if _shots_row == 1 else 0.92
		var drift := sin(float(_shots_row) * 0.55) * side * 0.35 if _shots_row > 3 else 0.0
		pitch += up * 0.45 * first
		yaw += randf_range(-1.0, 1.0) * side * 0.3 + drift
		_kick_sp.kick(Vector3(randf_range(-1.0, 1.0) * side * 22.0, up * 36.0 * first, 0) * CoreSettings.gun_kick)
		bloom = minf(bloom + 0.5 + up * 0.35, 3.5)
		_fov_punch = minf(_fov_punch + 0.7 + up * 0.45, 4.0)
		if _vm != null: _vm.on_shot(up, side)
		if _burst_left > 0:
			_burst_left -= 1
		if FX.I != null:
			FX.I.add_shake(0.16 + up * 0.09)
			FX.I.sound2d_key("punch", clampf(0.35 + up * 0.16, 0.3, 0.85), randf_range(0.94, 1.06))
			var left: int = ammo_mag - 1
			if left >= 0 and left <= maxi(int(w.mag * 0.2), 1) and w.mag > 1: FX.I.sound2d_key("click", 0.5, 1.5 - left * 0.03)
	elif mode == "tank":
		if w.cls == Defs.WClass.TANK_GUN:
			if FX.I != null: FX.I.add_shake(0.9)
			_kick.y += 1.2
	elif mode == "heli":
		if FX.I != null: FX.I.add_shake(0.08 if w.cls == Defs.WClass.HELI_GUN else 0.25)

## A round fired by our unit hit something.
func on_hit_confirmed(target, killed: bool, head: bool) -> void:
	hit_marker_t = 0.26
	hit_marker_head = head
	var is_soldier: bool = target is Unit and target.kind == Unit.Kind.SOLDIER
	if is_soldier and target.team == unit_team(): return       # no reward for hitting friends
	if killed: hit_stop(95 if head else 70, 0.04)
	else: hit_stop(28, 0.25)
	var down: bool = is_soldier and not killed and target.has_method("is_downed") and target.is_downed()
	hit_marker_down = down
	hit_marker_power = 1.7 if killed else (1.35 if head or down else 1.0)
	if FX.I != null:
		FX.I.sound2d_key("hitmark", 0.5, 1.3 if head else 1.0)
		if head: FX.I.sound2d_key("headshot", 0.75)
	if down and not target.has_meta("rl_downed"):
		target.set_meta("rl_downed", true)
		_popup("Enemy down", Color(1.0, 0.75, 0.4), 5)
		if FX.I != null: FX.I.sound2d_key("kill", 0.45, 0.85)
	if killed: _on_kill(target, head)

func unit_team() -> int:
	return unit.team if active() else 0

const STREAKS := ["", "", "Double kill", "Triple kill", "Squad breaker", "Unstoppable"]
func _on_kill(target, head: bool) -> void:
	kill_marker_t = 0.75
	kill_pulse = 1.0
	_fov_punch = minf(_fov_punch + 1.2, 4.5)
	battle_kills += 1
	streak = streak + 1 if _streak_t > 0.0 else 1
	_streak_t = 7.0
	var nm: String = CoreUI.unit_name(target) if target is Unit else "Target"
	var pts := 10
	if target is Unit and target.kind == Unit.Kind.TANK: pts = 60
	elif target is Unit and target.kind == Unit.Kind.HELI: pts = 80
	_popup(nm + " KILLED", Color(1, 0.36, 0.28), pts, true)
	if head: _popup("Headshot", Color(1, 0.85, 0.35), 10)
	if active() and target is Node3D:
		var d: float = unit.global_position.distance_to(target.global_position)
		if d > 120.0: _popup("Long shot, %d m" % int(d), Color(0.6, 0.85, 1.0), 10)
		if d < 5.5 and target.get("kind") == Unit.Kind.SOLDIER and target.burn_t <= 0.0:
			splat = 1.0
			splat_seed = randf() * 50.0
		if d < 6.0: _popup("Up close", Color(0.9, 0.8, 0.7), 5)
	if streak >= 2: _popup(STREAKS[mini(streak, STREAKS.size() - 1)], Color(1.0, 0.55, 0.15), 5 * streak, true)
	if FX.I != null:
		FX.I.sound2d_key("kill", 0.9, 1.0 + minf(streak - 1, 5) * 0.09)
		FX.I.add_shake(0.35)

func _popup(text: String, col: Color, pts: int, big := false) -> void:
	popups.append({text = text, col = col, t = 2.4, pts = pts, big = big})
	while popups.size() > 6: popups.pop_front()
	if Game.I != null and Game.I.started and not Game.I.over: Game.I.earned += pts

## Our unit took a hit travelling along dir.
func on_damaged(dir: Vector3, dmg: float, src) -> void:
	if src != null and is_instance_valid(src) and active():
		last_damage_dir = (src.global_position - unit.global_position).normalized()
	else:
		last_damage_dir = -dir.normalized()
	damage_t = 0.0
	hurt = clampf(hurt + dmg / 60.0, 0.0, 1.0)
	if FX.I != null:
		FX.I.add_shake(clampf(dmg / 80.0, 0.1, 0.8))
	_kick_sp.kick(Vector3(randf_range(-2.0, 2.0), randf_range(1.0, 3.0), 0) * 24.0 * clampf(dmg / 50.0, 0.3, 1.5))

## A bullet passed close to the camera.
func on_near_miss(_p: Vector3, d: float, _w) -> void:
	suppress_fx = clampf(suppress_fx + (0.35 - d * 0.04), 0.0, 1.0)
	if FX.I != null: FX.I.add_shake(0.05)

## Explosion close to the camera: concussion.
func on_blast_near(p: Vector3, r: float) -> void:
	if cam == null: return
	var d := cam.global_position.distance_to(p)
	var k := clampf(1.0 - d / (r * 2.5), 0.0, 1.0)
	blast_fx = maxf(blast_fx, k * CoreSettings.blast_flash * lerpf(1.0, 0.5, ads_t))
	if k > 0.5 and FX.I != null: FX.I.sound2d_key("tinnitus", k * 0.6)

# =====================================================================================
#  MAIN LOOP
# =====================================================================================
# =====================================================================================
#  ORDERS WHILE RIDING
# =====================================================================================
var order_mark := Vector3.INF    # last ordered spot, drawn by the HUD
var order_t := 0.0
var order_kind := "move"
var squad_word := "Following you"

## Soldiers who take our orders: our own squad, or the closest squad when we sit in a vehicle.
func troops() -> Array:
	if not active(): return []
	if unit is Soldier and unit.squad != null: return unit.squad.alive_members().filter(func(m): return m != unit and m.vehicle == null)
	var best = null
	var bd := 90.0
	for sq in Game.I.squads_of(unit.team):
		var l = sq.leader()
		if l == null or l.vehicle != null: continue
		var d: float = l.global_position.distance_to(unit.global_position)
		if d < bd: bd = d; best = sq
	return best.alive_members() if best != null else []

## Everyone of ours close by (soldiers and vehicles), for "all units here".
func _everyone(r: float) -> Array:
	var out: Array = []
	for u in Game.I.units_of(unit.team):
		if u != unit and u.is_active() and u.kind != Unit.Kind.STRUCTURE and u.global_position.distance_to(unit.global_position) < r: out.append(u)
	return out

func squad_follow() -> void:
	for m in troops(): m.order_follow(unit)
	CoreOrders.answer(troops(), "follow")
	squad_word = "Following you"

func _squad_orders() -> void:
	if Game.I == null or not Game.I.started or Game.I.over: return
	if Inp.pressed(KEY_H):
		squad_follow()
		_said("Squad, on me!")
	if Inp.pressed(KEY_J):
		CoreOrders.stop(troops())
		squad_word = "Holding here"
		_said("Squad, hold here!")
	var all := Inp.pressed(KEY_U)
	if not all and not Inp.clicked(MOUSE_BUTTON_MIDDLE): return
	var who := _everyone(130.0) if all else troops()
	if who.is_empty():
		Game.I.msg("Nobody close enough to order", Color(1, 0.8, 0.5))
		return
	var name_ := "Everyone" if all else "Squad"
	var from := cam.global_position
	var ex: Array = [unit.get_rid()]
	if unit is Soldier: ex.append_array(unit._hb_rids)
	# an enemy at or close to the crosshair
	var foe = null
	var bd := 5.0
	for e in Game.I.enemies_of(unit.team):
		if not e.is_active() or not Game.I.is_spotted(e): continue
		var to: Vector3 = e.aim_point() - from
		if to.length() > 320.0: continue
		var a := rad_to_deg(aim_dir.angle_to(to))
		if a < bd: bd = a; foe = e
	if foe != null:
		CoreOrders.attack(who, foe)
		order_mark = foe.global_position
		order_kind = "attack"
		order_t = 4.0
		if not all: squad_word = "Attacking"
		_said(name_ + ", attack that %s!" % CoreUI.unit_name(foe).to_lower())
		return
	var h := U.ray(from, from + aim_dir * 400.0, U.L_WORLD, ex)
	if h.is_empty(): return
	order_mark = h.position
	order_t = 4.0
	var b = Commander.building_of(h.collider)
	if b != null and not b.windows.is_empty():
		var inf := who.filter(func(u): return u is Soldier)
		CoreOrders.garrison(inf, b, h.position)
		order_kind = "building"
		if not all: squad_word = "Taking a building"
		_said(name_ + ", get in that building!")
		return
	CoreOrders.move_group(who, h.position, false, true)
	order_kind = "move"
	if not all: squad_word = "Moving up"
	_said(name_ + ", move up!")

func _said(t: String) -> void:
	Game.I.msg(t, Color(0.75, 0.9, 1.0))
	CoreAudio.ui("click", -12.0)

## Impact freeze: the world stops for a blink when your round lands. Longer for a kill.
var _stop_until := 0
var bloom := 0.0                 # crosshair opens with every shot
var _kick_sp := Ease.Spring.new(420.0, 24.0)
var _stop_rest := 0
func hit_stop(ms: int, k: float) -> void:
	if not CoreSettings.hit_stop or Game.I == null or Game.I.over or DisplayServer.get_name() == "headless": return
	var now := Time.get_ticks_msec()
	if ms < 50 and now < _stop_rest: return
	_stop_rest = now + 240
	_stop_until = maxi(_stop_until, now + ms)
	Engine.time_scale = Game.I.speed * k

func _process(dt: float) -> void:
	if _stop_until > 0 and Time.get_ticks_msec() >= _stop_until:
		_stop_until = 0
		if Game.I != null and not Game.I.over: Engine.time_scale = Game.I.speed
	hit_marker_t = maxf(0.0, hit_marker_t - dt)
	kill_marker_t = maxf(0.0, kill_marker_t - dt)
	damage_t += dt
	_shot_gap += dt
	_streak_t = maxf(0.0, _streak_t - dt)
	bloom = lerpf(bloom, 0.0, clampf(dt * 8.0, 0.0, 1.0))
	kill_pulse = maxf(0.0, kill_pulse - dt * 3.5)
	_fov_punch = lerpf(_fov_punch, 0.0, clampf(dt * 16.0, 0.0, 1.0))
	for q in popups: q.t -= dt
	while not popups.is_empty() and popups[0].t <= 0.0: popups.pop_front()
	if not active(): low_hp = 0.0
	splat = maxf(0.0, splat - dt * 0.16)
	_lens.update(self)
	hurt = maxf(0.0, hurt - dt * 0.6)
	suppress_fx = maxf(0.0, suppress_fx - dt * 0.5)
	blast_fx = maxf(0.0, blast_fx - dt * 0.45)
	if unit == null: return
	if not is_instance_valid(unit):
		unit = null
		_release_unit()
		switch_frame = Engine.get_process_frames()
		return
	if cam == null or not is_instance_valid(cam):
		cam = get_viewport().get_camera_3d()
		if cam == null: return
	var paused := HUD.I != null and HUD.I.paused
	var loot_open := _loot != null and _loot.is_open()
	if not paused and not loot_open and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and DisplayServer.window_is_focused():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# death -> death cam -> back to command
	if dead_cam:
		_death_cam(dt)
		return
	if not unit.alive:
		_start_death_cam()
		return
	# F returns to command
	if not paused and Inp.pressed(KEY_F) and Engine.get_process_frames() != switch_frame:
		release()
		return
	var base_sens: float = float(CU.setting("sensitivity", sensitivity)) * DEG_PER_PIXEL
	base_fov = float(CU.setting("fov", base_fov))
	var md: Vector2 = Inp.mouse_delta if not paused and not loot_open else Vector2.ZERO
	if mode == "soldier" and unit.vehicle != null: mode = "passenger"
	elif mode == "passenger" and unit.vehicle == null: mode = "soldier"
	match mode:
		"soldier": _soldier_frame(dt, md, base_sens, paused or loot_open)
		"passenger": _passenger_frame(dt, md, base_sens)
		"tank": _tank_frame(dt, md, base_sens, paused)
		"heli": _heli_frame(dt, md, base_sens, paused)
	order_t = maxf(order_t - dt, 0.0)
	if not paused and not loot_open and not downed: _squad_orders()
	if not paused and Game.I != null:
		if Inp.pressed(KEY_MINUS): Game.I.step_speed(-1)
		if Inp.pressed(KEY_EQUAL): Game.I.step_speed(1)
	_apply_shake(dt)
	fov = cam.fov

func _physics_process(dt: float) -> void:
	if not active() or dead_cam or not unit.alive: return
	var paused := HUD.I != null and HUD.I.paused
	match mode:
		"soldier": _soldier_physics(dt, paused or (_loot != null and _loot.is_open()))
		"tank": _tank_physics(dt, paused)
		"heli": _heli_physics(dt, paused)

func _apply_shake(dt: float) -> void:
	if FX.I == null: return
	var s := FX.I.shake
	if s <= 0.001:
		cam.h_offset = 0.0
		cam.v_offset = 0.0
		return
	_shake_t += dt * 30.0
	# aiming holds the view still, and a zoomed view never shakes more than a wide one
	s *= lerpf(1.0, CoreSettings.aim_shake, clampf(ads_t * 1.5, 0.0, 1.0)) * clampf(cam.fov / 60.0, 0.15, 1.0)
	var a := s * s * 0.06
	cam.h_offset = (sin(_shake_t * 1.3) + sin(_shake_t * 2.9) * 0.5) * a
	cam.v_offset = (sin(_shake_t * 1.7 + 1.0) + sin(_shake_t * 3.3) * 0.5) * a
	cam.rotate_object_local(Vector3.FORWARD, sin(_shake_t * 1.1) * s * 0.01)
	cam.rotate_object_local(Vector3.RIGHT, sin(_shake_t * 2.1) * s * 0.006)

func _interp_origin(n: Node3D) -> Vector3:
	return n.get_global_transform_interpolated().origin

# =====================================================================================
#  SOLDIER
# =====================================================================================
func _soldier_frame(dt: float, md: Vector2, base_sens: float, blocked: bool) -> void:
	var s = unit
	downed = bool(CU.call_if(s, "is_downed")) if s.has_method("is_downed") else false
	stance = int(CU.prop(s, ["stance"], 0))
	stamina = float(CU.prop(s, ["stamina"], 100.0))
	# --- weapon change -> rebuild viewmodel
	var w = _weapon_def()
	if w != _cur_w:
		_cur_w = w
		_ensure_vm()
		if _vm != null:
			_vm.build(w, s.team, Sights.of(w))
			_vm.visible = true
		weapon_name = w.name if w != null else ""
		var modes := _fire_modes(w)
		if not _modes.has(weapon_name) or not modes.has(_modes[weapon_name]): _modes[weapon_name] = modes[0]
	if w != null: fire_mode = _modes.get(weapon_name, "AUTO")
	# --- ADS + FOV
	var want_ads: bool = (force_ads or not blocked and Inp.down(MOUSE_BUTTON_RIGHT)) and not sprinting and not downed and w != null and not reloading
	ads = want_ads
	if "ads" in s: s.set("ads", ads)
	var ads_time: float = w.ads_time if w != null else 0.2
	ads_t = move_toward(ads_t, 1.0 if ads else 0.0, dt / maxf(ads_time, 0.05))
	var e := ads_t * ads_t * (3.0 - 2.0 * ads_t)
	var target_fov: float = lerpf(base_fov, Sights.fov(w) if w != null else base_fov, e)
	scoped = w != null and Sights.is_scope(w) and ads_t > 0.92
	cam.fov = target_fov - _fov_punch * (target_fov / 75.0)
	# --- mouse look (raw, 1:1)
	var sens := base_sens
	if ads_sens_scale and ads_t > 0.0:
		sens *= tan(deg_to_rad(target_fov) * 0.5) / tan(deg_to_rad(base_fov) * 0.5)
	yaw -= md.x * sens
	pitch = clampf(pitch - md.y * sens, -86.0, 86.0)
	# --- recoil recovery
	# snaps up in two frames, sinks back past the aim point and settles
	var kx := _kick_sp.step(dt)
	_kick = Vector2(kx.x, kx.y)
	# --- breath / sway
	var shift := Inp.held(KEY_SHIFT)
	holding_breath = ads and shift and breath > 0.0 and _gasp <= 0.0 and not blocked
	if holding_breath:
		breath = maxf(0.0, breath - dt * 16.0)
		if breath <= 0.0:
			_gasp = 2.5
			if FX.I != null: FX.I.sound2d_key("breath", 0.6)
	else:
		breath = minf(100.0, breath + dt * 11.0)
		_gasp = maxf(0.0, _gasp - dt)
	var body = s.get("body")
	var pain: bool = body != null and body.has_method("in_pain") and body.in_pain()
	var arm_hurt := false
	if body != null and body.get("fractures") is Array:
		var fr: Array = body.fractures
		arm_hurt = fr.size() > 4 and (fr[3] or fr[4])
	var supp01 := clampf(float(CU.prop(s, ["suppression"], 0.0)) / (1.6 if s.has_method("suppress") else 100.0), 0.0, 1.0)
	suppress_fx = maxf(suppress_fx, supp01 * 0.6)
	var amp := 0.12 + (1.0 - stamina / 100.0) * 0.9 + (0.7 if pain else 0.0) + (0.8 if arm_hurt else 0.0) + supp01 * 0.8 + _gasp * 0.5
	match stance:
		1: amp *= 0.7
		2: amp *= 0.35
	if holding_breath: amp *= 0.12
	if not ads: amp *= 0.35
	_sway_t += dt * (1.0 + (1.0 - stamina / 100.0) * 0.8)
	_sway = Vector2(sin(_sway_t * 1.13) + sin(_sway_t * 2.71) * 0.35, sin(_sway_t * 0.87 * 2.0) * 0.7 + sin(_sway_t * 3.1) * 0.2) * amp * CoreSettings.sway
	# --- lean
	_lean_target = 0.0
	if not blocked and not sprinting and not downed:
		if Inp.held(KEY_Q): _lean_target -= 1.0
		if Inp.held(KEY_E): _lean_target += 1.0
	lean_v = move_toward(lean_v, _lean_target, dt * 4.0)
	var lean_is_var: bool = "lean" in s and not s.has_method("lean")
	if lean_is_var: s.set("lean", lean_v)
	else: CU.call_if(s, "lean", [lean_v])
	# --- camera
	var vy := yaw + _kick.x + _sway.x
	var vp := clampf(pitch + _kick.y + _sway.y, -89.0, 89.0)
	aim_dir = U.dir_yaw_pitch(vy, vp)
	if "yaw_deg" in s: s.set("yaw_deg", yaw)
	if "pitch_deg" in s: s.set("pitch_deg", pitch)
	var eye: Vector3 = s.eye_position() if s.has_method("eye_position") else s.global_position + Vector3(0, 1.6, 0)
	eye += _interp_origin(s) - s.global_position
	var right := U.dir_yaw(yaw).cross(Vector3.UP).normalized()
	if not s.has_method("lean") and not lean_is_var:
		eye += right * lean_v * 0.35
	# head bob
	var hv := Vector2(s.velocity.x, s.velocity.z).length()
	var on_floor: bool = s.is_on_floor() if s.has_method("is_on_floor") else true
	var bob := Vector3.ZERO
	if on_floor and hv > 0.4 and not downed:
		var ph := Time.get_ticks_msec() * 0.001 * (7.0 + hv * 0.9)
		bob = Vector3(0, -absf(sin(ph)) * 0.035, 0) * clampf(hv / 5.0, 0.0, 1.3) * (1.0 - e * 0.8)
		bob += right * sin(ph) * 0.02 * clampf(hv / 5.0, 0.0, 1.3) * (1.0 - e * 0.8)
	cam.global_position = eye + bob * CoreSettings.bob
	U.look_dir(cam, aim_dir)
	cam.rotate_object_local(Vector3.FORWARD, -lean_v * deg_to_rad(11.0))
	# --- footsteps (own body: quiet, 2D)
	if on_floor:
		_step_dist += s.global_position.distance_to(_last_pos) * (1.0 if stance == 0 else 0.6)
		var stride := 1.9 if sprinting else 1.45
		if _step_dist > stride:
			_step_dist = 0.0
			if FX.I != null and hv > 0.5:
				FX.I.sound2d_key("step", (0.35 if not sprinting else 0.55) * (0.6 if stance > 0 else 1.0), randf_range(0.9, 1.1))
	_last_pos = s.global_position
	# --- damage detection by HP poll (explosions, bleeding)
	if body != null and body.has_method("total"):
		var hp: float = body.total()
		if _last_hp >= 0.0 and hp < _last_hp - 0.5:
			var lost := _last_hp - hp
			hurt = clampf(hurt + lost / 80.0, 0.0, 1.0)
			if damage_t > 0.2: damage_t = 0.0
		_last_hp = hp
		low_hp = lerpf(low_hp, 1.0 if downed else clampf(1.0 - hp / 180.0, 0.0, 1.0), clampf(dt * 3.0, 0.0, 1.0))
		if hp < 120.0 or downed:
			_heart_t -= dt
			if _heart_t <= 0.0:
				_heart_t = 0.75 if downed else 0.95
				if FX.I != null: FX.I.sound2d_key("heartbeat", 0.5)
	# --- ammo / reload state for the HUD
	_read_ammo(s, w)
	# --- inputs (one-shot actions)
	if not blocked:
		_soldier_actions(s, w)
	elif _loot != null and _loot.is_open():
		if Inp.pressed(KEY_TAB) or Inp.pressed(KEY_ESCAPE): _loot.close()
	if Inp.clicked(MOUSE_BUTTON_LEFT) and not blocked: _click_pending = true
	# --- interaction scan
	_scan_t -= dt
	if _scan_t <= 0.0:
		_scan_t = 0.1
		_scan_interact(s, eye)
	# --- crosshair spread
	if w != null:
		var hv01 := clampf(hv / 5.0, 0.0, 1.0)
		crosshair_spread = lerpf(w.spread_hip * (1.0 + hv01 * 0.8) * (0.7 if stance == 1 else (0.5 if stance == 2 else 1.0)), 0.0, e)
	# --- viewmodel
	if _vm != null and is_instance_valid(_vm):
		_vm.visible = not scoped and view_mode == "fps"
		_vm.tick(dt, {ads = ads, ads_time = ads_time, speed = hv, sprint = sprinting, mouse = md, crouch = 1.0 if stance > 0 else 0.0,
			lean = lean_v, cam_fov = cam.fov, grounded = on_floor, stamina = stamina, vy = s.velocity.y})

func _soldier_actions(s, w) -> void:
	if Inp.pressed(KEY_R) and w != null:
		CU.call_if(s, "start_reload")
		_reload_start = Engine.get_process_frames()
		if not s.has_method("action") and not _reload_state(s) and ammo_mag >= 0 and ammo_mag < w.mag and ammo_spare != 0:
			_vm_reload(w)
	if Inp.pressed(KEY_B) and w != null:
		var ms := _fire_modes(w)
		var cur: String = _modes.get(weapon_name, ms[0])
		_modes[weapon_name] = ms[(ms.find(cur) + 1) % ms.size()]
		if "fire_mode" in s: s.set("fire_mode", _modes[weapon_name])
		if FX.I != null: FX.I.sound2d_key("click", 0.5, 1.2)
	for k in 3:
		if Inp.pressed((KEY_1 + k) as Key):
			CU.call_if(s, "switch_weapon", [k])
			if _vm != null: _vm.lower(0.1)
	if Inp.pressed(KEY_G) or Inp.pressed(KEY_T):
		var smoke := Inp.pressed(KEY_T)
		CU.call_if(s, "throw_grenade", [aim_dir, smoke])
		if _vm != null: _vm.lower(0.45)
	var meds := ["bandage", "tourniquet", "splint", "medkit", "painkillers"]
	for k in 5:
		if Inp.pressed((KEY_4 + k) as Key):
			var tgt = look_target if _is_teammate(look_target) and look_target.alive else s
			CU.call_if(s, "use_med", [meds[k], tgt])
			if _vm != null: _vm.lower(1.0)
			if FX.I != null: FX.I.sound2d_key("bandage", 0.5)
	if Inp.pressed(KEY_X):
		var dr = s.get("dragging")
		if dr != null and is_instance_valid(dr):
			CU.call_if(s, "stop_drag")
		elif _is_teammate(look_target) and look_target.has_method("is_downed") and look_target.is_downed():
			CU.call_if(s, "start_drag", [look_target])
	if Inp.pressed(KEY_TAB):
		_open_loot(s)
	if Inp.pressed(KEY_I) and _vm != null: _vm.start_inspect()
	if Inp.pressed(KEY_V) and w != null and not reloading:
		var nm := Sights.cycle(w)
		if nm != "":
			Game.I.msg("Sight: " + nm)
			if FX.I != null: FX.I.sound2d_key("mag_in", 0.5, 1.4)
			if _vm != null: _vm.build(w, s.team, Sights.of(w))
	# stance
	if Inp.pressed(KEY_C) or Inp.pressed(KEY_CTRL):
		CU.call_if(s, "set_stance", [0 if stance == 1 else 1])
	if Inp.pressed(KEY_Z):
		CU.call_if(s, "set_stance", [0 if stance == 2 else 2])
	if Inp.pressed(KEY_SPACE):
		if s is Soldier and s.try_mantle(U.dir_yaw(yaw)):
			if _vm != null: _vm.lower(s._mant_len * 0.8)
		elif stance != 0: CU.call_if(s, "set_stance", [0])
		else: CU.call_if(s, "jump")
	elif Inp.held(KEY_SPACE) and s is Soldier and not s.is_on_floor() and s.try_mantle(U.dir_yaw(yaw)):
		if _vm != null: _vm.lower(s._mant_len * 0.8)

func _soldier_physics(dt: float, blocked: bool) -> void:
	var s = unit
	var f := 0.0
	var r := 0.0
	if not blocked:
		if Inp.held(KEY_W): f += 1.0
		if Inp.held(KEY_S): f -= 1.0
		if Inp.held(KEY_D): r += 1.0
		if Inp.held(KEY_A): r -= 1.0
	var fwd := U.dir_yaw(yaw)
	var right := fwd.cross(Vector3.UP).normalized()
	var mv := fwd * f + right * r
	if mv.length() > 1.0: mv = mv.normalized()
	sprinting = not blocked and Inp.held(KEY_SHIFT) and f > 0.5 and not ads and stance == 0 and stamina > 3.0 and not downed
	CU.call_if(s, "move_input", [mv, sprinting, dt])
	# trigger
	var w = _weapon_def()
	var held := false
	if not blocked and w != null and not sprinting:
		match fire_mode:
			"SEMI":
				held = _click_pending
			"BURST":
				if _click_pending: _burst_left = 3
				held = _burst_left > 0 and Inp.down(MOUSE_BUTTON_LEFT) or _click_pending
				if not Inp.down(MOUSE_BUTTON_LEFT) and not _click_pending: _burst_left = 0
			_:
				held = Inp.down(MOUSE_BUTTON_LEFT) or _click_pending
	_click_pending = false
	if held and ammo_mag == 0 and Inp.clicked(MOUSE_BUTTON_LEFT) and FX.I != null:
		FX.I.sound2d_key("click", 0.6)
	CU.call_if(s, "fire_trigger", [held, aim_dir])

func _fire_modes(w) -> Array:
	if w == null: return ["SEMI"]
	if not w.auto: return ["SEMI"]
	if w.cls == Defs.WClass.MG: return ["AUTO"]
	if w.cls == Defs.WClass.SMG: return ["AUTO", "SEMI"]
	return ["AUTO", "BURST", "SEMI"]

## Current weapon as a Defs.Weapon (soldier slot objects may wrap it).
func _weapon_def():
	if not active() or not unit.has_method("current_weapon"): return null
	var slot = unit.current_weapon()
	if slot == null: return null
	if slot is Defs.Weapon: return slot
	var w = CU.prop(slot, ["w", "weapon", "def"], null)
	return w if w is Defs.Weapon else null

func _reload_state(s) -> bool:
	if s.has_method("action"): return str(s.action()) == "reload"
	var slot = s.current_weapon() if s.has_method("current_weapon") else null
	var r = CU.prop(slot, ["reloading"], null) if slot != null and not (slot is Defs.Weapon) else null
	if r == null: r = CU.prop(s, ["reloading"], null)
	if r == null and s.has_method("is_reloading"): r = s.is_reloading()
	return bool(r) if r != null else false

func _vm_reload(w) -> void:
	if _vm != null and _vm.reload_t < 0.0:
		_vm.start_reload(w.reload)
		reload_frac = 0.0

func _read_ammo(s, w) -> void:
	var slot = s.current_weapon() if s.has_method("current_weapon") else null
	var mag = null
	var spare = null
	if s.has_method("ammo_in_mag"): mag = s.ammo_in_mag()
	if s.has_method("ammo_spare"): spare = s.ammo_spare()
	if slot != null and not (slot is Defs.Weapon):
		if mag == null: mag = CU.prop(slot, ["in_mag", "loaded", "rounds", "mag"], null)
		if spare == null:
			var mg = CU.prop(slot, ["mags"], null)
			if mg != null and w != null: spare = int(mg) * w.mag
			else: spare = CU.prop(slot, ["spare_rounds", "reserve", "spare"], null)
	ammo_mag = int(mag) if mag != null else -1
	ammo_spare = int(spare) if spare != null else -1
	ammo_text = ("%d / %d" % [ammo_mag, ammo_spare]) if ammo_mag >= 0 else ""
	var r := _reload_state(s)
	if r and _vm != null and w != null:
		var tot = s.get("_act_total")
		var left = s.get("_act_t")
		if tot != null and left != null and float(tot) > 0.0:
			# follow the soldier's real reload timer (reload speed upgrades, injuries)
			if _vm.reload_t < 0.0: _vm.start_reload(float(tot))
			_vm.reload_t = clampf(1.0 - float(left) / float(tot), 0.0, 0.999)
		elif not reloading:
			_vm_reload(w)      # reload started by the soldier itself (auto-reload on empty)
	elif not r and _vm != null and _vm.reload_t >= 0.0 and s.has_method("action"):
		_vm.reload_t = -1.0    # finished or cancelled
	reloading = r or (_vm != null and _vm.reload_t >= 0.0)
	reload_frac = _vm.reload_t if _vm != null and _vm.reload_t >= 0.0 else (1.0 if not reloading else reload_frac)
	if _vm != null and s.has_method("action"):
		var act := str(s.action())
		if act == "throw" or act == "med" or act == "switch" or act == "loot": _vm.lower(0.06)
	var inv = s.get("inventory")
	if inv != null:
		grenades_frag = int(CU.prop(inv, ["frags", "frag", "grenades"], -1))
		grenades_smoke = int(CU.prop(inv, ["smokes", "smoke"], -1))

func _is_teammate(o) -> bool:
	return o != null and is_instance_valid(o) and o is Unit and o != unit and o.team == unit.team and o.kind == Unit.Kind.SOLDIER

## What are we looking at within reach? Sets prompt + look_target.
func _scan_interact(s, eye: Vector3) -> void:
	look_target = null
	prompt = ""
	if downed:
		prompt = "Wait for a medic, or press F for command"
		return
	var best = null
	var best_score := 0.0
	var fwd := aim_dir
	var cands: Array = []
	if Game.I != null:
		for u in UnitGrid.near(s.global_position, 4.0):
			if is_instance_valid(u) and u != s and u.global_position.distance_squared_to(s.global_position) < 16.0:
				cands.append(u)
	for grp in ["pickup", "lootable"]:
		for p in get_tree().get_nodes_in_group(grp):
			if is_instance_valid(p) and p is Node3D and not (p is Unit) and not cands.has(p) and p.global_position.distance_squared_to(s.global_position) < 16.0:
				cands.append(p)
	for c in cands:
		var at: Vector3 = c.global_position + Vector3(0, 0.35 if not (c is Unit) or c.alive else 0.25, 0)
		if c is Unit and c.alive and c.kind == Unit.Kind.SOLDIER:
			at = c.aim_point()
			if c.has_method("is_downed") and c.is_downed(): at = c.global_position + Vector3(0, 0.3, 0)
		var to := at - eye
		var d := to.length()
		if d > 2.8: continue
		var dot := to.normalized().dot(fwd)
		if dot < 0.72: continue
		var score := dot - d * 0.08
		if score > best_score:
			best_score = score
			best = c
	if best == null:
		var dr = s.get("dragging")
		if dr != null and is_instance_valid(dr): prompt = "X  Drop"
		return
	look_target = best
	var nm := str(CU.prop(best, ["title"], "body"))
	if best is Unit:
		if not best.alive:
			if not best.has_method("is_lootable") or best.is_lootable(): prompt = "Tab: search the body"
		elif best.team == s.team and best.kind == Unit.Kind.SOLDIER:
			var dr2 = s.get("dragging")
			if best.has_method("is_downed") and best.is_downed():
				prompt = ("X  Drop" if dr2 == best else "X  Drag %s" % nm) + "    4-8  Treat"
			else:
				prompt = "4-8  Treat %s" % nm
	else:
		if best.has_method("is_lootable") and not best.is_lootable(): return
		prompt = "Tab: pick up %s" % _loot_title(best)

func _loot_title(o) -> String:
	if o.has_method("loot_title"): return str(o.loot_title())
	return str(CU.prop(o, ["title", "weapon_name"], "Weapon"))

func _open_loot(s) -> void:
	if _loot == null: return
	var my_inv = s.get("inventory")
	var other = null
	var other_name := ""
	if look_target != null and is_instance_valid(look_target):
		if look_target is Unit and not look_target.alive:
			other = look_target.get("inventory")
			other_name = str(CU.prop(look_target, ["title"], "Body"))
		elif not (look_target is Unit):
			other = look_target.get("inventory")
			if other == null and look_target.has_method("items"): other = look_target
			other_name = _loot_title(look_target)
	_loot.open(s, my_inv, other, other_name, look_target)

# --------------------------------------------------- passenger (soldier inside a heli)
func _passenger_frame(_dt: float, md: Vector2, sens: float) -> void:
	yaw -= md.x * sens
	pitch = clampf(pitch - md.y * sens, -80.0, 80.0)
	cam.fov = base_fov
	var v = unit.vehicle
	var p: Vector3 = unit.global_position + Vector3(0, 1.5, 0)
	if v != null and is_instance_valid(v):
		p = (v as Node3D).get_global_transform_interpolated() * (v.to_local(unit.global_position) + Vector3(0, 1.0, 0))
	cam.global_position = p
	aim_dir = U.dir_yaw_pitch(yaw, pitch)
	U.look_dir(cam, aim_dir)
	if _vm != null: _vm.visible = false
	prompt = "Passenger   F  Command"

# =====================================================================================
#  TANK
# =====================================================================================
func _tank_frame(dt: float, md: Vector2, sens: float, paused: bool) -> void:
	var t = unit
	if not paused:
		if Inp.pressed(KEY_V): view_mode = "sight" if view_mode == "third" else "third"
		if Inp.pressed(KEY_1): CU.call_if(t, "select_ammo", [0])
		if Inp.pressed(KEY_2): CU.call_if(t, "select_ammo", [1])
		if Inp.clicked(MOUSE_BUTTON_LEFT): CU.call_if(t, "fire_main")
		if t is LightVehicle and Inp.pressed(KEY_E):
			if t.is_landed(): t.unload()
			elif Game.I != null: Game.I.msg("Stop first to let the squad out")
	vehicle_zoom = not paused and Inp.down(MOUSE_BUTTON_RIGHT)
	var gw = CU.prop(t, ["main_weapon", "ammo_weapon", "shell"], null)
	vehicle_ammo = str(CU.prop(gw, ["name"], "")) if gw != null else ""
	var ai = CU.prop(t, ["ammo_idx", "ammo_type"], null)
	if ai != null: vehicle_ammo = ["AP", "HE"][clampi(int(ai), 0, 1)]
	var rl = CU.prop(t, ["reload_left", "reload_t", "reload"], null)
	vehicle_reload_frac = 1.0 if rl == null else clampf(1.0 - float(rl) / Defs.TANK_AP.reload, 0.0, 1.0)
	var zoom_fov: float = Defs.TANK_AP.ads_fov
	var s2 := sens
	var target_fov := base_fov
	if view_mode == "sight":
		target_fov = zoom_fov if vehicle_zoom else 42.0
	elif vehicle_zoom:
		target_fov = base_fov * 0.6
	cam.fov = lerpf(cam.fov, target_fov, clampf(dt * 12.0, 0.0, 1.0))
	if ads_sens_scale: s2 *= tan(deg_to_rad(cam.fov) * 0.5) / tan(deg_to_rad(base_fov) * 0.5)
	_tank_aim_yaw -= md.x * s2
	_tank_aim_pitch = clampf(_tank_aim_pitch - md.y * s2, -25.0, 35.0)
	_kick = _kick.lerp(Vector2.ZERO, clampf(dt * 5.0, 0.0, 1.0))
	var look := U.dir_yaw_pitch(_tank_aim_yaw, _tank_aim_pitch + _kick.y)
	var ip := _interp_origin(t)
	if view_mode == "sight":
		var anchor = CU.call_if(t, "camera_anchor")
		var p: Vector3 = (anchor as Node3D).get_global_transform_interpolated().origin if anchor is Node3D else ip + Vector3(0, 2.6, 0)
		cam.global_position = p
		U.look_dir(cam, look)
		aim_dir = look
	else:
		var pivot := ip + Vector3(0, 2.8, 0)
		var tp = CU.call_if(t, "third_person_anchor")
		if tp is Node3D: pivot = (tp as Node3D).get_global_transform_interpolated().origin
		var want := pivot - look * _third_dist + Vector3(0, 1.2, 0)
		var h := U.ray(pivot, want, U.L_WORLD)
		if not h.is_empty(): want = h.position + h.normal * 0.4
		cam.global_position = want
		U.look_dir(cam, look)
		# aim at what the camera centre sees
		var far := cam.global_position + look * 1500.0
		var hit := U.ray(cam.global_position + look * 2.0, far, U.L_WORLD | U.L_VEHICLE | U.L_HITBOX, [t.get_rid()], true)
		var tgt: Vector3 = hit.position if not hit.is_empty() else far
		var gun_from: Vector3 = (CU.call_if(t, "camera_anchor") as Node3D).global_position if CU.call_if(t, "camera_anchor") is Node3D else ip + Vector3(0, 2.4, 0)
		aim_dir = (tgt - gun_from).normalized()
	var gy = CU.prop(t, ["turret_yaw"], 0.0)
	var gp = CU.prop(t, ["gun_pitch"], 0.0)
	gun_dir = U.dir_yaw_pitch(U.yaw_of(t.global_basis.z) + float(gy), float(gp))
	if _vm != null: _vm.visible = false
	prompt = ""

func _tank_physics(dt: float, paused: bool) -> void:
	var t = unit
	var th := 0.0
	var st := 0.0
	if not paused:
		if Inp.held(KEY_W): th += 1.0
		if Inp.held(KEY_S): th -= 1.0
		if Inp.held(KEY_D): st += 1.0
		if Inp.held(KEY_A): st -= 1.0
	CU.call_if(t, "drive_input", [th, st, dt])
	CU.call_if(t, "aim_turret", [U.yaw_of(aim_dir), rad_to_deg(asin(clampf(aim_dir.y, -1.0, 1.0)))])
	CU.call_if(t, "fire_coax", [not paused and (Inp.held(KEY_SPACE) or t is LightVehicle and Inp.down(MOUSE_BUTTON_LEFT))])

# =====================================================================================
#  HELI
# =====================================================================================
func _heli_frame(dt: float, md: Vector2, sens: float, paused: bool) -> void:
	var h = unit
	if not paused:
		if Inp.pressed(KEY_V): view_mode = "cockpit" if view_mode == "chase" else "chase"
		if Inp.clicked(MOUSE_BUTTON_RIGHT): CU.call_if(h, "fire_rockets", [aim_dir])
		if Inp.pressed(KEY_E):
			if _heli_landed(h): CU.call_if(h, "unload")
			elif Game.I != null: Game.I.msg("Land first to unload troops")
	_heli_aim_yaw -= md.x * sens
	_heli_aim_pitch = clampf(_heli_aim_pitch - md.y * sens, -60.0, 25.0)
	cam.fov = lerpf(cam.fov, base_fov, clampf(dt * 8.0, 0.0, 1.0))
	var look := U.dir_yaw_pitch(_heli_aim_yaw, _heli_aim_pitch)
	var ip := _interp_origin(h)
	if view_mode == "cockpit":
		var anchor = CU.call_if(h, "camera_anchor")
		cam.global_position = (anchor as Node3D).get_global_transform_interpolated().origin if anchor is Node3D else ip + Vector3(0, 1.4, 0) + h.global_basis.z * 2.0
		U.look_dir(cam, look)
		aim_dir = look
	else:
		var pivot := ip + Vector3(0, 2.0, 0)
		var want := pivot - look * 16.0 + Vector3(0, 3.5, 0)
		var hr := U.ray(pivot, want, U.L_WORLD)
		if not hr.is_empty(): want = hr.position + hr.normal * 0.5
		cam.global_position = want
		U.look_dir(cam, (pivot + look * 40.0 - want).normalized())
		var far := ip + look * 1200.0
		var hit := U.ray(ip + look * 4.0, far, U.L_WORLD | U.L_VEHICLE | U.L_HITBOX, [h.get_rid()], true)
		var tgt: Vector3 = hit.position if not hit.is_empty() else far
		aim_dir = (tgt - (ip + Vector3(0, -0.5, 0))).normalized()
	gun_dir = aim_dir
	var pc: int = (h.get("passengers") as Array).size() if h.get("passengers") is Array else 0
	prompt = ("E  Unload %d troops" % pc) if pc > 0 and _heli_landed(h) else ""
	vehicle_ammo = "30mm / Rockets"
	if _vm != null: _vm.visible = false

func _heli_landed(h) -> bool:
	var l = CU.prop(h, ["landed", "on_ground", "grounded"], null)
	if l != null: return bool(l)
	var p: Vector3 = h.global_position
	var g := U.ray(p + Vector3.UP * 0.5, p + Vector3.DOWN * 4.0, U.L_WORLD)
	return not g.is_empty() and p.y - g.position.y < 2.5 and h.velocity.length() < 3.0

func _heli_physics(dt: float, paused: bool) -> void:
	var h = unit
	var mv := Vector3.ZERO
	if not paused:
		if Inp.held(KEY_W): mv.z += 1.0
		if Inp.held(KEY_S): mv.z -= 1.0
		if Inp.held(KEY_D): mv.x += 1.0
		if Inp.held(KEY_A): mv.x -= 1.0
		if Inp.held(KEY_SPACE): mv.y += 1.0
		if Inp.held(KEY_CTRL) or Inp.held(KEY_C): mv.y -= 1.0
	var hy := float(CU.prop(h, ["yaw_deg"], U.yaw_of(h.global_basis.z)))
	var yr := clampf(U.angle_diff(hy, _heli_aim_yaw) * 2.2, -75.0, 75.0)
	CU.call_if(h, "fly_input", [mv, yr, dt])
	CU.call_if(h, "fire_gun", [not paused and Inp.down(MOUSE_BUTTON_LEFT), aim_dir])

# =====================================================================================
#  DEATH CAM
# =====================================================================================
func _start_death_cam() -> void:
	dead_cam = true
	death_t = 0.0
	mode = "dead"
	ads = false
	scoped = false
	prompt = ""
	if _vm != null: _vm.visible = false
	if _loot != null and _loot.is_open(): _loot.close()
	_death_from = cam.global_transform
	_death_at = unit.global_position if is_instance_valid(unit) else cam.global_position
	if unit != null and is_instance_valid(unit):
		CU.call_if(unit, "fire_trigger", [false, aim_dir])
	if FX.I != null: FX.I.sound2d_key("body_fall", 0.7)

func _death_cam(dt: float) -> void:
	death_t += dt
	var k := clampf(death_t / 2.2, 0.0, 1.0)
	var e := k * k * (3.0 - 2.0 * k)
	var at := _death_at
	if unit != null and is_instance_valid(unit): at = unit.global_position
	var ang := death_t * 0.25
	var orbit := at + Vector3(sin(ang) * 6.0, 5.5, cos(ang) * 6.0)
	cam.global_position = _death_from.origin.lerp(orbit, e)
	U.look_dir(cam, (at + Vector3(0, 0.4, 0) - cam.global_position).normalized())
	cam.fov = lerpf(cam.fov, 60.0, clampf(dt * 2.0, 0.0, 1.0))
	if death_t > 3.2 or Inp.pressed(KEY_F) or Inp.pressed(KEY_SPACE):
		release()
