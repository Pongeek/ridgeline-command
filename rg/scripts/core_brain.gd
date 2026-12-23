class_name SquadBrain
## Squad tactics. A state machine says what the squad is doing (calm, contact, flank, assault, pinned, fall back);
## a behaviour tree picks the next state from what the squad knows. Soldiers read `tac` / `tac_pos` in their own tree.
## Your squads never change a clear order: they only use tactics while advancing, attacking or standing free.

const THINK := 0.6
const FIRE_TEAM := [Defs.Role.LEADER, Defs.Role.GUNNER, Defs.Role.MARKSMAN, Defs.Role.SNIPER, Defs.Role.SPOTTER, Defs.Role.MEDIC, Defs.Role.ANTITANK, Defs.Role.RADIO, Defs.Role.MORTAR]
const WORDS := {"calm": "", "contact": "In contact", "flank": "Flanking", "assault": "Assaulting", "pinned": "Pinned down", "fallback": "Falling back", "search": "Searching"}

var sq: Squad
var fsm := BT.FSM.new()
var bb := {}
var _t := randf() * THINK
var men: Array = []
var foes: Array = []
var center := Vector3.ZERO
var foe_c := Vector3.ZERO
var side := 1.0
var last_c := Vector3.INF        # where the enemy was when we lost him
var last_t := -99.0

## Lost contact a moment ago and nobody told us to do something else: go and look.
func may_search() -> bool:
	if last_c == Vector3.INF or sq.team == Game.I.player_team or men.size() < 2: return false
	var ago := Game.I.time - last_t
	if ago < 3.0 or ago > 30.0 or center.distance_to(last_c) > 90.0 or World.is_water(last_c.x, last_c.z): return false
	for m in men:
		if m.order_kind != Soldier.ORD_NONE or m.rush: return false
	return true

func start_search() -> void:
	var team := _maneuver_team()
	for m in men:
		m.tac = "search" if team.has(m) else "fire"
		m.tac_pos = Game.ground_at(last_c.x + randf_range(-6, 6), last_c.z + randf_range(-6, 6))

func pick_search() -> String:
	if not foes.is_empty(): return pick()
	if fsm.since > 22.0:
		last_c = Vector3.INF
		return "calm"
	return ""
static var _tree

func _init(s: Squad) -> void:
	sq = s
	fsm.add("calm", func(b): return b.pick(), func(b): b.clear_tac())
	fsm.add("contact", func(b): return b.pick(), func(b): b.base_of_fire())
	fsm.add("flank", func(b): return b.pick_flank(), func(b): b.start_flank())
	fsm.add("assault", func(b): return b.pick_assault(), func(b): b.start_assault())
	fsm.add("pinned", func(b): return b.pick() if b.fsm.since > 5.0 else "", func(b): b.start_pinned())
	fsm.add("search", func(b): return b.pick_search(), func(b): b.start_search())
	fsm.add("fallback", func(b): return "calm" if b.fsm.since > 14.0 else "", func(b): b.start_fallback())
	fsm.go(self, "calm")
	if _tree == null: _build_tree()

static func _build_tree() -> void:
	# most urgent first; each leaf writes the wanted state in bb.next
	var want := func(n: String): return BT.Leaf.new(n, func(b, x): x.next = n; return BT.OK)
	_tree = BT.Selector.new([
		BT.Sequence.new([BT.Check.new(func(b, x): return b.foes.is_empty() and b.may_search()), want.call("search")]),
		BT.Sequence.new([BT.Check.new(func(b, x): return b.foes.is_empty()), want.call("calm")]),
		BT.Sequence.new([BT.Check.new(func(b, x): return b.sq.team != Game.I.player_team and b.men.size() <= maxi(1, int(b.sq.layout.size() * 0.34)) and b.foes.size() >= b.men.size() * 2),
			BT.Cooldown.new("cd_back", 40.0, want.call("fallback"))]),
		BT.Sequence.new([BT.Check.new(func(b, x): return b.fear() > 0.75), BT.Cooldown.new("cd_pin", 14.0, want.call("pinned"))]),
		BT.Sequence.new([BT.Check.new(func(b, x): return b.may_maneuver() and b.can_assault()), BT.Cooldown.new("cd_ass", 10.0, want.call("assault"))]),
		BT.Sequence.new([BT.Check.new(func(b, x): return b.may_maneuver() and b.can_flank()), BT.Cooldown.new("cd_flank", 24.0, want.call("flank"))]),
		want.call("contact"),
	])

static func tick_all(dt: float) -> void:
	for t in 2:
		for s in Game.I.squads_of(t):
			if s.brain == null: s.brain = SquadBrain.new(s)
			s.brain.tick(dt)

func tick(dt: float) -> void:
	_t -= dt
	if _t > 0.0: return
	_t = THINK
	men = sq.alive_members().filter(func(m): return not m.is_downed() and m.vehicle == null and not m.possessed)
	if men.is_empty():
		foes = []
		return
	_look()
	fsm.tick(self, THINK)

## What the squad knows: living enemies its own men can see or that are marked nearby.
func _look() -> void:
	center = CoreOrders.centroid(men)
	foes = []
	foe_c = Vector3.ZERO
	for u in UnitGrid.near(center, 105.0):
		if not is_instance_valid(u) or not u.alive or u.team == sq.team or u.kind != Unit.Kind.SOLDIER or u.vehicle != null or not u.spotted: continue
		if u.is_downed() or u.global_position.distance_to(center) > 105.0: continue
		foes.append(u)
	# the nearest bunch, not the average of everybody
	if foes.is_empty(): return
	foes.sort_custom(func(a, b): return a.global_position.distance_squared_to(center) < b.global_position.distance_squared_to(center))
	var near: Vector3 = foes[0].global_position
	foes = foes.filter(func(u): return u.global_position.distance_to(near) < 26.0)
	foe_c = CoreOrders.centroid(foes)
	last_c = foe_c
	last_t = Game.I.time

func pick() -> String:
	bb.next = ""
	_tree.tick(self, bb)
	return bb.next

func fear() -> float:
	var s := 0.0
	for m in men: s += m.suppression
	return s / men.size()

func foe_fear() -> float:
	var s := 0.0
	for m in foes: s += m.suppression
	return s / maxi(foes.size(), 1)

## Free to use own judgment: advancing, attacking or no order at all (the enemy's squads count as free).
func may_maneuver() -> bool:
	var ours := sq.team == Game.I.player_team
	for m in men:
		if m.order_kind in [Soldier.ORD_GARRISON, Soldier.ORD_RETREAT, Soldier.ORD_BOARD, Soldier.ORD_FOLLOW] or m.rush: return false
		if ours and m.order_kind == Soldier.ORD_NONE: return false
	return true

func can_flank() -> bool:
	var d := center.distance_to(foe_c)
	return men.size() >= 4 and d > 24.0 and d < 90.0 and absf(center.y - foe_c.y) < 9.0

func can_assault() -> bool:
	var d := center.distance_to(foe_c)
	return d < 55.0 and men.size() >= foes.size() + 1 and (foe_fear() > 0.55 or men.size() >= foes.size() * 3)

func _maneuver_team() -> Array:
	var a := men.filter(func(m): return not m.role in FIRE_TEAM)
	if a.size() < 2:
		for m in men:
			if not a.has(m) and not m.role in [Defs.Role.GUNNER, Defs.Role.SNIPER, Defs.Role.MEDIC, Defs.Role.MORTAR] and a.size() < 2: a.append(m)
	return a

func clear_tac() -> void:
	for m in sq.alive_members(): m.tac = ""

func base_of_fire() -> void: clear_tac()

func start_flank() -> void:
	var to := U.flat(foe_c - center).normalized()
	var perp := Vector3(-to.z, 0, to.x)
	# choose the side with more cover (more hits against the world on the way to the enemy)
	var sc := [0.0, 0.0]
	for i in 2:
		var p := foe_c + perp * (38.0 if i == 0 else -38.0) - to * 8.0
		if World.is_water(p.x, p.z): sc[i] -= 5.0
		for k in 4:
			var q := center.lerp(p, 0.25 + k * 0.25)
			q.y = World.height(q.x, q.z) + 1.0
			if not U.ray(q, foe_c + Vector3(0, 1, 0), U.L_WORLD).is_empty(): sc[i] += 1.0
	side = 1.0 if sc[0] + randf() * 0.5 > sc[1] else -1.0
	var goal := foe_c + perp * 34.0 * side - to * 4.0
	var team := _maneuver_team()
	for m in men:
		if team.has(m):
			m.tac = "flank"
			m.tac_pos = Game.ground_at(goal.x + randf_range(-4, 4), goal.z + randf_range(-4, 4))
		else: m.tac = "fire"

func pick_flank() -> String:
	if foes.is_empty(): return "calm"
	var there := 0
	var n := 0
	for m in men:
		if m.tac != "flank": continue
		n += 1
		if U.flat(m.global_position - m.tac_pos).length() < 9.0 or (m._los and m.global_position.distance_to(foe_c) < 30.0): there += 1
	if n == 0: return "contact"
	if there * 2 >= n or fsm.since > 22.0: return "assault"
	return "pinned" if fear() > 1.0 else ""

func start_assault() -> void:
	var team := _maneuver_team()
	for m in men:
		m.tac = "assault" if team.has(m) or men.size() <= 3 else "fire"
		m.tac_pos = foe_c
	if not men.is_empty() and sq.team >= 0: men[0].call_out("attack")

func pick_assault() -> String:
	if foes.is_empty(): return "calm"
	for m in men:
		if m.tac == "assault": m.tac_pos = foe_c
	return pick() if fsm.since > 14.0 else ""

## Smoke between us and them, everybody into cover.
func start_pinned() -> void:
	clear_tac()
	for m in men:
		if m.inventory.smokes > 0 and m._act == "":
			var to: Vector3 = foe_c - m.global_position
			var d := clampf(U.flat(to).length() * 0.35, 8.0, 18.0)
			if m._throw(U.flat(to).normalized() * d * 0.75 + Vector3(0, 5.0, 0), true): break
	men[0].call_out("suppressed")

func start_fallback() -> void:
	clear_tac()
	var best := Game.I.base_pos(sq.team)
	for cp in Game.I.points:
		if cp.owner_team == sq.team and cp.global_position.distance_to(foe_c) > 60.0 and cp.global_position.distance_to(center) < best.distance_to(center): best = cp.global_position
	for m in men: CoreOrders.move_exact(m, best + Vector3(randf_range(-6, 6), 0, randf_range(-6, 6)))
	for m in men: m.rush = true

func word() -> String: return WORDS.get(fsm.state, "")
