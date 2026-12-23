class_name EnemyAI
extends RefCounted
## OWNER: core agent. Enemy commander: buys units, sends squads to capture/defend points,
## pushes tanks, runs gunship roof inserts and gun runs, calls artillery/airstrikes/smoke/recon.
## Plays fair: only reacts to player units that are spotted.

const THINK := [6.0, 4.2, 3.0, 2.2]
const MAX_SQUADS := [6, 8, 10, 12]
const MAX_TANKS := [1, 2, 3, 4]
const MAX_HELIS := [0, 1, 1, 2]
const CLUSTER := [5, 4, 3, 3]

var g: Game
var team := 1
var diff := 1
var _think := 1.0
var _power_t := 20.0
var squad_goal := {}      # Squad -> {point:int, at:float}
var unit_goal := {}       # Unit -> {point:int, at:float}
var heli_t := {}          # Heli -> next decision time
var garrisoned := {}      # Squad -> true
var retreating := {}      # Squad -> true

func setup(game: Game, t: int, d: int) -> void:
	g = game
	team = t
	diff = clampi(d, 0, 3)
	_think = 1.0
	_power_t = [45.0, 30.0, 20.0, 12.0][diff]

func tick(dt: float) -> void:
	_think -= dt
	_power_t -= dt
	if _think > 0.0: return
	_think = THINK[diff] * randf_range(0.8, 1.2)
	_build()
	_buy()
	_squads()
	_tanks()
	_helis()
	if _power_t <= 0.0:
		_power_t = randf_range(8.0, 16.0) * (1.4 - diff * 0.15)
		_powers()

func on_produced(_kind: int, _made: Array) -> void:
	_think = minf(_think, 0.5)

# ------------------------------------------------------------------ helpers
func _enemy_team() -> int: return 1 - team

func _spotted_enemies() -> Array:
	var out: Array = []
	for u in g.units:
		if not is_instance_valid(u) or not u.alive or u.team == team: continue
		if u.kind == Unit.Kind.STRUCTURE: continue
		if u.spotted and u.is_active(): out.append(u)
	return out

## Point priorities: neutral/enemy points to take, our contested points to defend.
func _point_score(i: int, from: Vector3, assigned: int) -> float:
	var cp: CapturePoint = g.points[i]
	var s := 0.0
	if cp.owner_team != team: s += 10.0
	if cp.owner_team == -1: s += 3.0
	if cp.contested or (cp.owner_team == team and cp.counts[_enemy_team()] > 0): s += 14.0
	if cp.owner_team == team and not cp.contested: s -= 6.0
	s -= assigned * (4.0 if cp.owner_team != team else 7.0)
	s -= from.distance_to(cp.global_position) / 60.0
	return s

func _assigned_counts() -> Array:
	var c: Array = []
	c.resize(g.points.size())
	c.fill(0)
	for sq in squad_goal:
		if sq.alive_members().is_empty(): continue
		var pi: int = squad_goal[sq].point
		if pi >= 0 and pi < c.size(): c[pi] += 1
	for u in unit_goal:
		if is_instance_valid(u) and u.alive:
			var pi2: int = unit_goal[u].point
			if pi2 >= 0 and pi2 < c.size(): c[pi2] += 1
	return c

# ------------------------------------------------------------------ base and research
## Same rules as the player: pays supply, waits for construction, needs the right building first.
func _build() -> void:
	if g.stars[team] > 0:
		for p in ["bounty", "barrage", "elite", "eagle", "repair", "paradrop"]:
			if g.take_perk(team, p): break
	var want: Array = [4, 2, 5, 6]
	if MAX_HELIS[diff] > 0: want.append(3)
	want.append_array([4, 6, 4, 6, 6])
	var have := {}
	for st in want:
		have[st] = int(have.get(st, 0)) + 1
		if g.count_of(team, st) >= have[st]: continue
		if g.squads_of(team).size() < 3 and st != 4: break       # men first
		if g.build_block(team, st) != "": break
		for o in g.SLOTS[st]:
			var p := g.base_pos(team) + g.slot_offset(team, o)
			p = Game.ground_at(p.x, p.z)
			if g.build_structure(team, st, p, g.base_yaw(team)): return
		break
	if g.supply[team] > 420 and randf() < 0.25 + diff * 0.15:
		var d: Dictionary = Tech.LIST[randi() % Tech.LIST.size()]
		if g.research_block(team, d.id) == "": g.start_research(team, d.id)

# ------------------------------------------------------------------ buying
func _buy() -> void:
	if g.queue[team].size() >= 2: return
	var squads := g.squads_of(team).size()
	var tanks := g.units_of(team, Unit.Kind.TANK).size()
	var helis := g.units_of(team, Unit.Kind.HELI).size()
	var enemy_tanks := 0
	for u in _spotted_enemies():
		if u.kind == Unit.Kind.TANK: enemy_tanks += 1
	var options: Array = []
	if squads < MAX_SQUADS[diff]: options.append([Defs.Buy.SQUAD, 6.0 if squads < 3 else 3.0])
	for k in [Defs.Buy.ASSAULT, Defs.Buy.RECON, Defs.Buy.ENGINEERS, Defs.Buy.HEAVY]:
		if squads >= 3 and squads < MAX_SQUADS[diff] and g.producer(team, k) != null: options.append([k, 1.6 if k != Defs.Buy.ENGINEERS else 0.7])
	if squads >= 3 and squads < MAX_SQUADS[diff] and g.producer(team, Defs.Buy.SPECIAL) != null: options.append([Defs.Buy.SPECIAL, 1.4 + diff * 0.4])
	if tanks < MAX_TANKS[diff] and g.producer(team, Defs.Buy.TANK) != null: options.append([Defs.Buy.TANK, 2.0 + enemy_tanks * 2.0])
	if tanks < MAX_TANKS[diff] + 2 and g.producer(team, Defs.Buy.APC) != null:
		options.append([Defs.Buy.JEEP, 1.2])
		options.append([Defs.Buy.APC, 1.6])
	if helis < MAX_HELIS[diff] and g.producer(team, Defs.Buy.GUNSHIP) != null: options.append([Defs.Buy.GUNSHIP, 1.5])
	if options.is_empty(): return
	var total := 0.0
	for o in options: total += float(o[1])
	var r := randf() * total
	var pick: int = options[0][0]
	for o in options:
		r -= float(o[1])
		if r <= 0.0:
			pick = o[0]
			break
	# keep some supply for powers on higher difficulties
	var reserve := 0 if diff < 2 else 150
	if g.supply[team] - g.buy_cost(team, pick) >= reserve: g.buy(team, pick)

# ------------------------------------------------------------------ infantry
func _squads() -> void:
	var counts := _assigned_counts()
	for sq in g.squads_of(team):
		var mem: Array = sq.alive_members()
		if mem.is_empty(): continue
		if mem.size() <= 3 and g.can_reinforce(sq) and g.supply[team] > 250:
			g.reinforce(sq)
			retreating.erase(sq)
			mem = sq.alive_members()
		elif mem.size() <= 2 and diff >= 1 and mem[0].vehicle == null:
			# battered squads fall back to the barracks to refill (Normal and up)
			if mem[0].global_position.distance_to(g.base_pos(team)) > 70.0:
				if not retreating.has(sq):
					retreating[sq] = true
					CoreOrders.retreat(mem)
					squad_goal.erase(sq)
				continue
			retreating.erase(sq)
		var lead = mem[0]
		if lead.vehicle != null: continue                  # flying in a heli
		if g.orders.has_task(lead): continue
		var cur = squad_goal.get(sq)
		var keep := false
		if cur != null:
			var cp: CapturePoint = g.points[int(cur.point)]
			var age := g.time - float(cur.at)
			var held_ok := cp.owner_team == team and not cp.contested
			# keep going to a point we don't hold; once held, one squad garrisons it, others move on
			if not held_ok: keep = age < 40.0
			else: keep = garrisoned.has(sq) or _squads_holding(int(cur.point)) <= 1
			if keep and age > 22.0 and not held_ok:
				_send(sq, mem, int(cur.point))          # refresh the push
			if keep and held_ok and not garrisoned.has(sq) and diff >= 1:
				_garrison_near(sq, mem, cp)
		if keep: continue
		var best := -1
		var bs := -1e9
		for i in g.points.size():
			var s := _point_score(i, lead.global_position, counts[i])
			if s > bs:
				bs = s
				best = i
		if best < 0: continue
		if cur != null and int(cur.point) < counts.size(): counts[int(cur.point)] -= 1
		counts[best] += 1
		garrisoned.erase(sq)
		_send(sq, mem, best)

func _squads_holding(pi: int) -> int:
	var n := 0
	for sq in squad_goal:
		if int(squad_goal[sq].point) == pi and not sq.alive_members().is_empty(): n += 1
	return n

func _send(sq, mem: Array, pi: int) -> void:
	var cp: CapturePoint = g.points[pi]
	var p := cp.global_position + Vector3(randf_range(-17, 17), 0, randf_range(-17, 17))
	CoreOrders.move_group(mem, p, false, true)
	squad_goal[sq] = {point = pi, at = g.time}

func _garrison_near(sq, mem: Array, cp: CapturePoint) -> void:
	garrisoned[sq] = true
	if World.I == null or not World.I.has_method("building_spots"): return
	var best = null
	var bd := 45.0
	for sp in World.I.building_spots():
		if typeof(sp) != TYPE_DICTIONARY: continue
		var d: float = (sp.pos as Vector3).distance_to(cp.global_position)
		if d < bd:
			bd = d
			best = sp
	if best != null: CoreOrders.garrison(mem, best.building, best.pos)

# ------------------------------------------------------------------ armor
func _tanks() -> void:
	var enemies := _spotted_enemies()
	var counts := _assigned_counts()
	for t in g.units_of(team, Unit.Kind.TANK):
		if t.possessed or g.orders.has_task(t): continue
		if t is LightVehicle and t.v == LightVehicle.V.APC and t.passengers.is_empty() and t.global_position.distance_to(g.base_pos(team)) < 110.0:
			var rs = _idle_squad_near(t.global_position, 70.0)
			if rs != null and rs.alive_members().size() <= t.SEATS:
				t.order_stop()
				g.orders.board(rs.alive_members(), t)
				unit_goal.erase(t)
				continue
		# engage the most dangerous spotted target in range (tanks first)
		var tgt = null
		var bd := 170.0
		for e in enemies:
			var d: float = t.global_position.distance_to(e.global_position)
			var w := d * (0.6 if e.kind == Unit.Kind.TANK else 1.0)
			if w < bd:
				bd = w
				tgt = e
		if tgt != null:
			t.order_attack(tgt)
		var cur = unit_goal.get(t)
		if cur != null and g.time - float(cur.at) < 30.0: continue
		var best := 0
		var bs := -1e9
		for i in g.points.size():
			var s := _point_score(i, t.global_position, counts[i])
			if s > bs:
				bs = s
				best = i
		var cp: CapturePoint = g.points[best]
		# armor stops short of the village and supports from range
		var from_dir: Vector3 = (t.global_position - cp.global_position)
		from_dir.y = 0
		var p := cp.global_position + from_dir.normalized() * 22.0
		t.order_move(Vector3(p.x, World.height(p.x, p.z), p.z))
		unit_goal[t] = {point = best, at = g.time}
		counts[best] += 1

# ------------------------------------------------------------------ gunships
func _helis() -> void:
	for h in g.units_of(team, Unit.Kind.HELI):
		if h.possessed or g.orders.has_task(h): continue
		var next: float = heli_t.get(h, 0.0)
		if g.time < next: continue
		heli_t[h] = g.time + 25.0
		# roof insert: an idle squad near base + a roof near the best target point
		var target_pi := _best_attack_point()
		if target_pi < 0: continue
		var cp: CapturePoint = g.points[target_pi]
		var roof := CoreOrders.roof_near(cp.global_position, 45.0)
		var sq = _idle_squad_near(g.base_pos(team), 90.0)
		if sq != null and randf() < 0.75 and CoreOrders.heli_free_seats(h) >= 3:
			var mem: Array = sq.alive_members()
			g.orders.insert(mem, h, roof)
			squad_goal[sq] = {point = target_pi, at = g.time + 60.0}
			if g.is_spotted(h) and g.player_team != team:
				g.msg("Enemy gunship inserting troops near %s" % cp.point_name, Color(1, 0.6, 0.4))
			heli_t[h] = g.time + 90.0
		else:
			# gun run over the point
			var p := cp.global_position + Vector3(randf_range(-30, 30), 35.0, randf_range(-30, 30))
			h.order_move(p)
			var enemies := _spotted_enemies()
			for e in enemies:
				if e.global_position.distance_to(cp.global_position) < 70.0:
					h.order_attack(e)
					break

func _best_attack_point() -> int:
	var best := -1
	var bs := -1e9
	var from := g.base_pos(team)
	for i in g.points.size():
		var s := _point_score(i, from, 0)
		if s > bs:
			bs = s
			best = i
	return best

func _idle_squad_near(p: Vector3, r: float):
	for sq in g.squads_of(team):
		var mem: Array = sq.alive_members()
		if mem.size() < 3: continue
		var lead = mem[0]
		if lead.vehicle != null or g.orders.has_task(lead): continue
		if lead.global_position.distance_to(p) < r: return sq
	return null

# ------------------------------------------------------------------ off-map powers
## The country's own support call, used where it makes sense for its type.
func _signature(enemies: Array, c: Vector3, n: int, has_tank: bool, sup: int) -> bool:
	var k := Defs.Power.SIGNATURE
	if not g.can_use_power(team, k) or sup < g.power_cost(team, k) + 150: return false
	var kind: String = Nations.of(team).sign
	match kind:
		"gunship", "rockets", "drones", "precise", "creep":
			if n < CLUSTER[diff] and not has_tank: return false
			if c == Vector3.ZERO: return false
			var from := g.base_pos(team)
			return g.use_power(team, k, c, U.flat(c - from))
		"blackout":
			for e in enemies:
				if e.kind == Unit.Kind.TANK or e.kind == Unit.Kind.HELI: return g.use_power(team, k, e.global_position)
		"mobilise":
			if g.squads_of(team).size() < MAX_SQUADS[diff] - 1: return g.use_power(team, k, g.base_pos(team))
		"commando":
			for cp in g.points:
				if cp.owner_team == _enemy_team(): return g.use_power(team, k, cp.global_position + Vector3(randf_range(-25, 25), 0, randf_range(-25, 25)))
		"shield", "rally", "vanish", "charge":
			for cp in g.points:
				var here := 0
				for u in g.units_of(team, -1, false):
					if u.global_position.distance_to(cp.global_position) < 40.0 and (u.kind == Unit.Kind.TANK if kind == "charge" else u.kind == Unit.Kind.SOLDIER): here += 1
				if here >= (2 if kind == "charge" else 6) and (cp.contested or cp.owner_team != team or kind == "shield"): return g.use_power(team, k, cp.global_position)
	return false

func _powers() -> void:
	var enemies := _spotted_enemies()
	var sup: int = g.supply[team]
	# artillery / airstrike on a cluster of spotted enemies
	var best_c := Vector3.ZERO
	var best_n := 0
	var has_tank := false
	for e in enemies:
		var n := 0
		for o in enemies:
			if o.global_position.distance_to(e.global_position) < 16.0: n += 1
		if n > best_n:
			best_n = n
			best_c = e.global_position
		if e.kind == Unit.Kind.TANK: has_tank = true
	if _signature(enemies, best_c, best_n, has_tank, sup): return
	var err: float = [12.0, 7.0, 4.0, 2.0][diff]
	var aim := best_c + Vector3(randf_range(-err, err), 0, randf_range(-err, err))
	if best_n >= CLUSTER[diff] and g.can_use_power(team, Defs.Power.ARTILLERY) and sup > 500:
		g.use_power(team, Defs.Power.ARTILLERY, aim)
		return
	if (has_tank or best_n >= CLUSTER[diff] + 1) and g.can_use_power(team, Defs.Power.AIRSTRIKE) and sup > 700:
		var tgt := aim
		for e in enemies:
			if e.kind == Unit.Kind.TANK:
				tgt = e.global_position
				break
		g.use_power(team, Defs.Power.AIRSTRIKE, tgt, g.base_forward(team))
		return
	# smoke in front of squads pushing into an enemy-held point
	if diff >= 1 and g.can_use_power(team, Defs.Power.SMOKE) and sup > 300:
		for sq in squad_goal:
			var mem: Array = sq.alive_members()
			if mem.is_empty(): continue
			var cp: CapturePoint = g.points[int(squad_goal[sq].point)]
			if cp.owner_team != _enemy_team(): continue
			var d: float = mem[0].global_position.distance_to(cp.global_position)
			if d < 90.0 and d > 35.0:
				var mid: Vector3 = mem[0].global_position.lerp(cp.global_position, 0.55)
				g.use_power(team, Defs.Power.SMOKE, mid, cp.global_position - mem[0].global_position)
				return
	# recon when blind
	if enemies.size() < 2 and g.can_use_power(team, Defs.Power.RECON) and sup > 250:
		var tp := g.rally_point(_enemy_team())
		for cp in g.points:
			if cp.owner_team == _enemy_team():
				tp = cp.global_position
				break
		g.use_power(team, Defs.Power.RECON, tp)
