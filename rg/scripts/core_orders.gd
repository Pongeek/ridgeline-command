class_name CoreOrders
extends RefCounted
## OWNER: core agent. Group orders shared by the Commander (player) and EnemyAI:
## formation moves, garrison, retreat, board heli, heli insert (pick a squad up, drop it on a roof).

var tasks: Array = []     # Dictionary tasks ticked by Game

## Wedge slot i of a squad: x = right, y = forward (negative = behind the leader).
static func wedge(i: int) -> Vector2:
	if i == 0: return Vector2.ZERO
	var row := (i + 1) / 2
	var side := -1.0 if i % 2 == 1 else 1.0
	return Vector2(side * row * 3.0, -row * 2.6)

static func _ground(p: Vector3) -> Vector3:
	return Vector3(p.x, World.height(p.x, p.z), p.z)

static func _is_infantry(u) -> bool:
	return is_instance_valid(u) and u.alive and u.kind == Unit.Kind.SOLDIER

## Split a selection into move groups: one per squad, one per vehicle.
static func groups_of(sel: Array) -> Array:
	var by_squad := {}
	var out: Array = []
	for u in sel:
		if not is_instance_valid(u) or not u.alive or u.kind == Unit.Kind.STRUCTURE: continue
		if u.kind == Unit.Kind.SOLDIER and u.squad != null:
			if not by_squad.has(u.squad):
				by_squad[u.squad] = []
				out.append(by_squad[u.squad])
			by_squad[u.squad].append(u)
		else:
			out.append([u])
	return out

static func centroid(arr: Array) -> Vector3:
	var c := Vector3.ZERO
	var n := 0
	for u in arr:
		if is_instance_valid(u):
			c += u.global_position
			n += 1
	return c / maxf(n, 1)

## Move a selection to p in formation: groups side by side, squads in a wedge facing the move direction.
static func move_group(sel: Array, p: Vector3, retreat := false, advance := false, rush := false) -> void:
	var groups := groups_of(sel)
	if groups.is_empty(): return
	if Game.I != null and Game.I.orders != null: Game.I.orders.cancel_for(sel)
	var c := centroid(sel)
	var dir := Vector3(p.x - c.x, 0, p.z - c.z)
	if dir.length() < 1.0: dir = Vector3.FORWARD
	dir = dir.normalized()
	answer(sel, "moving")
	var right := Vector3(-dir.z, 0, dir.x)
	var on_roof := p.y > World.height(p.x, p.z) + 2.0
	var n := groups.size()
	var spacing := 14.0
	# sort groups left-to-right by their current position so paths don't cross
	groups.sort_custom(func(a, b): return centroid(a).dot(right) < centroid(b).dot(right))
	for gi in n:
		var g: Array = groups[gi]
		var off := (gi - (n - 1) * 0.5) * spacing
		var u0 = g[0]
		if u0.kind == Unit.Kind.HELI: off *= 1.6
		var gp := p + right * off
		if not on_roof: gp = _ground(gp)
		if u0.kind == Unit.Kind.SOLDIER:
			for k in g.size():
				var o := wedge(k)
				var sp := gp + right * o.x + dir * o.y
				if not on_roof: sp = _ground(sp)
				else: sp.y = p.y
				if advance: g[k].order_advance(sp)
				elif rush: g[k].order_rush(sp)
				else: _order_soldier_move(g[k], sp, retreat)
		else:
			if retreat: retreat_unit(g[0], gp)
			else: g[0].order_move(gp)

## Number of arguments a unit's method takes (other owners' signatures may differ from the contract).
static func argc(o, m: String) -> int:
	if not is_instance_valid(o) or not o.has_method(m): return -1
	return o.get_method_argument_count(m)

## Exact move to p (no extra formation offset if the unit offers order_move_exact).
static func move_exact(u, p: Vector3) -> void:
	if u.has_method("order_move_exact"): u.order_move_exact(p)
	else: u.order_move(p)

static func retreat_unit(u, p: Vector3) -> void:
	match argc(u, "order_retreat"):
		0: u.order_retreat()
		1: u.order_retreat(p)
		_: move_exact(u, p)

static func garrison_unit(s, p: Vector3, building) -> void:
	match argc(s, "order_garrison"):
		1: s.order_garrison(building)
		2: s.order_garrison(p, building)
		_: move_exact(s, p)

static func _order_soldier_move(s, p: Vector3, retreat: bool) -> void:
	if retreat: retreat_unit(s, p)
	else: move_exact(s, p)

## One of the men who got the order answers it.
static func answer(sel: Array, id: String) -> void:
	for u in sel:
		if is_instance_valid(u) and u is Soldier and u.alive and not u.possessed:
			u.call_out(id)
			return

static func attack(sel: Array, target) -> void:
	answer(sel, "attack")
	if Game.I != null and Game.I.orders != null: Game.I.orders.cancel_for(sel)
	for u in sel:
		if is_instance_valid(u) and u.alive and u.kind != Unit.Kind.STRUCTURE: u.order_attack(target)

static func stop(sel: Array) -> void:
	answer(sel, "hold")
	if Game.I != null and Game.I.orders != null: Game.I.orders.cancel_for(sel)
	for u in sel:
		if is_instance_valid(u) and u.alive and u.kind != Unit.Kind.STRUCTURE: u.order_stop()

static func retreat(sel: Array) -> void:
	if Game.I == null or sel.is_empty(): return
	var t: int = sel[0].team
	move_group(sel, Game.I.base_pos(t) + Game.I.base_forward(t) * 22.0, true)

## Put soldiers at the window spots of one building (World.building_spots()).
static func garrison(sel: Array, building, click: Vector3) -> int:
	answer(sel, "building")
	var inf := sel.filter(func(u): return _is_infantry(u) and u.vehicle == null)
	if inf.is_empty(): return 0
	if Game.I != null and Game.I.orders != null: Game.I.orders.cancel_for(inf)
	var spots: Array = []
	if World.I != null and World.I.has_method("building_spots"):
		for sp in World.I.building_spots():
			if typeof(sp) == TYPE_DICTIONARY and sp.get("building") == building:
				spots.append(sp.pos)
	if spots.is_empty():
		move_group(inf, click)
		return 0
	spots.sort_custom(func(a, b): return a.distance_squared_to(click) < b.distance_squared_to(click))
	for i in inf.size():
		var s = inf[i]
		var p: Vector3 = spots[i % spots.size()]
		garrison_unit(s, p, building)
	return mini(inf.size(), spots.size())

## Nearest flat roof spot to p (World.roof_spots()), or p itself.
static func roof_near(p: Vector3, max_d := 40.0) -> Vector3:
	if World.I == null or not World.I.has_method("roof_spots"): return p
	var best := p
	var bd := max_d * max_d
	for r in World.I.roof_spots():
		var d := (r as Vector3).distance_squared_to(p)
		if d < bd:
			bd = d
			best = r
	return best

static func heli_landed(h) -> bool:
	if not is_instance_valid(h): return false
	if h.has_method("is_landed"): return h.is_landed()
	var l = h.get("landed")
	if l != null: return bool(l)
	var gy := World.height(h.global_position.x, h.global_position.z)
	return h.global_position.y - gy < 3.0 and h.velocity.length() < 2.0

static func heli_free_seats(h) -> int:
	if not is_instance_valid(h): return 0
	return h.seats_free()

# ------------------------------------------------------------------ tasks
func cancel_for(sel: Array) -> void:
	if tasks.is_empty(): return
	tasks = tasks.filter(func(t):
		for u in sel:
			if u == t.heli or (t.soldiers as Array).has(u): return false
		return true)

## Infantry walk to a heli and climb in.
func board(soldiers: Array, heli) -> void:
	var inf := soldiers.filter(func(u): return _is_infantry(u) and u.vehicle == null)
	if inf.is_empty() or not is_instance_valid(heli): return
	cancel_for(inf)
	tasks.append({kind = "board", soldiers = inf, heli = heli, state = "walk", t = 0.0, re = 0.0, target = Vector3.ZERO})

## Heli lands next to the squad, the squad boards, the heli flies to target and unloads (roof or ground).
func insert(soldiers: Array, heli, target: Vector3) -> void:
	var inf := soldiers.filter(func(u): return _is_infantry(u))
	if not is_instance_valid(heli): return
	cancel_for(inf + [heli])
	var all_in := true
	for s in inf:
		if s.vehicle != heli: all_in = false
	var st := "deliver" if all_in or inf.is_empty() else "pickup"
	var task := {kind = "insert", soldiers = inf, heli = heli, state = st, t = 0.0, re = 0.0, target = target, sent = false}
	if st == "deliver": heli.order_insert(target)
	tasks.append(task)

func tick(dt: float) -> void:
	var keep: Array = []
	for t in tasks:
		if _tick_task(t, dt): keep.append(t)
	tasks = keep

func _tick_task(t: Dictionary, dt: float) -> bool:
	var h = t.heli
	if not is_instance_valid(h) or not h.alive: return false
	t.t = float(t.t) + dt
	t.re = float(t.re) - dt
	var sol: Array = (t.soldiers as Array).filter(func(u): return is_instance_valid(u) and u.alive)
	t.soldiers = sol
	match String(t.state):
		"walk", "pickup":
			if String(t.state) == "pickup" and not t.get("sent", false):
				var c: Vector3 = centroid(sol) if not sol.is_empty() else h.global_position
				var away: Vector3 = h.global_position - c
				away.y = 0
				if away.length() < 1.0: away = Vector3.RIGHT
				var lp := _ground(c + away.normalized() * 14.0)
				h.order_land(lp)
				t.sent = true
				t.landing = lp
			var outside := 0
			if heli_landed(h): t.landed_t = float(t.get("landed_t", 0.0)) + dt
			for s in sol:
				if s.vehicle == h: continue
				if s.has_method("is_downed") and s.is_downed(): continue     # can't walk; leave them
				outside += 1
				var d: float = s.global_position.distance_to(h.global_position)
				if d < 7.5 and heli_landed(h):
					if h.has_method("board"):
						if not h.board(s): s.order_stop()       # heli full
				elif float(t.re) <= 0.0:
					if heli_landed(h) and s.has_method("order_board"):
						s.order_board(h)
					else:
						var goal: Vector3 = h.global_position if heli_landed(h) else t.get("landing", h.global_position)
						move_exact(s, _ground(goal))
			if float(t.re) <= 0.0: t.re = 2.0
			var timeout := 60.0 if String(t.state) == "walk" else 80.0
			var waited_long := float(t.get("landed_t", 0.0)) > 25.0 and outside <= 2
			if outside == 0 or heli_free_seats(h) == 0 or float(t.t) > timeout or waited_long:
				if String(t.state) == "walk": return false
				var aboard := 0
				for s in sol:
					if s.vehicle == h: aboard += 1
				if aboard == 0: return false
				h.order_insert(t.target)
				t.state = "deliver"
				t.t = 0.0
		"deliver":
			if h.passengers.is_empty() and float(t.t) > 3.0:
				for s in sol:
					if s.vehicle == null and not (s.has_method("is_downed") and s.is_downed()): s.order_move(t.target)
				return false
			if float(t.t) > 150.0: return false
	return true

func has_task(u) -> bool:
	for t in tasks:
		if t.heli == u or (t.soldiers as Array).has(u): return true
	return false
