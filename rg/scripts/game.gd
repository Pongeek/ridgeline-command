class_name Game
extends Node
## OWNER: core agent. Battle state and flow: units, teams, tickets, supply, capture points, production,
## off-map powers, fog of war (spotting), veterancy, enemy AI commander, win/lose, campaign credits.

signal message(text: String, color: Color)
signal battle_started
signal battle_ended(winner: int)

static var I: Game

const RANK_NAMES := ["Recruit", "Regular", "Veteran", "Elite"]
static var RANK_KILLS: Array = Config.list("battle", "ranks", "kills", [])
static var BUILD_TIME: Array = Config.list("units", "buy", "time", [])
static var AI_INCOME: Array = Config.list("battle", "economy", "ai_income", [])
static var SIGHT: Dictionary = {Unit.Kind.SOLDIER: Config.num("battle", "sight", "soldier", 85.0), Unit.Kind.TANK: Config.num("battle", "sight", "tank", 105.0),
	Unit.Kind.HELI: Config.num("battle", "sight", "helicopter", 160.0), Unit.Kind.STRUCTURE: Config.num("battle", "sight", "structure", 60.0)}

var units: Array = []          # every Unit alive or dead-but-not-freed
var points: Array = []         # CapturePoint
var structures := [[], []]     # Structure per team
var started := false
var over := false
var winner := -1
var supply := [800, 800]
var tickets := [300, 300]
var max_tickets := [300, 300]
var income := [0, 0]           # supply per income tick (every 5 s), for the HUD
var player_team := 0
var mission := -1              # campaign mission index, -1 = skirmish
var difficulty := 1
var units_root: Node3D
var time := 0.0
var power_cd := [[0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]]
var shields: Array = []        # interceptor shields {team, pos, r, till}
var queue := [[], []]          # production: Array of {kind, left, total, cost}
var messages: Array = []       # {text, color, t}
var kills := [0, 0]
var losses := [0, 0]
var earned := 0                # campaign credits earned this battle
var debris_count := 0
var ai: EnemyAI
var orders: CoreOrders
var events: Array = []         # scheduled {at, kind, pos, team, src}
var end_info := {}
var _supply_t := 5.0
var _bleed_t := 4.0
var _spot_t := 0.0
var _prune_t := 5.0
var _fog_hidden := {}
var _spot_offset := 0

func _init() -> void:
	I = self

# ================================================================== helpers (static)
static func mark_attacker(u, src) -> void:
	if not is_instance_valid(u): return
	if "last_attacker" in u: u.set("last_attacker", src)
	else: u.set_meta("last_attacker", src)

static func attacker_of(u):
	if not is_instance_valid(u): return null
	var a = null
	if "last_attacker" in u: a = u.get("last_attacker")
	if a == null and u.has_meta("last_attacker"): a = u.get_meta("last_attacker")
	if not is_instance_valid(a): return null
	return a

static func rank_for_kills(k: int) -> int:
	var r := 0
	for i in RANK_KILLS.size():
		if k >= RANK_KILLS[i]: r = i
	return r

static func ground_at(x: float, z: float) -> Vector3:
	return Vector3(x, World.height(x, z), z)

# ================================================================== map setup
## Called by Main after World.build(): capture points and both bases.
func build_map() -> void:
	units_root = Node3D.new()
	units_root.name = "Units"
	U.root.add_child(units_root)
	orders = CoreOrders.new()
	for i in World.POINTS.size():
		var cp := CapturePoint.new()
		cp.name = "Point%d" % i
		U.root.add_child(cp)
		var nm: String = World.POINT_NAMES[i] if i < World.POINT_NAMES.size() else "Point %d" % (i + 1)
		cp.setup(i, World.POINTS[i], nm)
		points.append(cp)
	for t in 2: _build_base(t)

func base_pos(t: int) -> Vector3:
	var b: Vector2 = World.BASES[t]
	return ground_at(b.x, b.y)

## Unit vector from a team's base toward the map centre.
func base_forward(t: int) -> Vector3:
	var b: Vector2 = World.BASES[t]
	var f := Vector3(-b.x, 0, -b.y)
	if f.length() < 1.0: f = Vector3(0, 0, 1 if t == 0 else -1)
	return f.normalized()

var rally_override: Array = [null, null]   # Vector3 set with Ctrl+right-click, or null

## Where new units gather (custom rally if set).
func gather_point(t: int) -> Vector3:
	if rally_override[t] != null: return rally_override[t]
	return rally_point(t)

func set_rally(t: int, p: Vector3) -> void:
	rally_override[t] = p
	if t == player_team:
		if _rally_marker == null:
			_rally_marker = Node3D.new()
			U.root.add_child(_rally_marker)
			U.cyl(_rally_marker, 0.05, 3.0, Vector3(0, 1.5, 0), Color(0.7, 0.7, 0.7), 0.4, 0.6)
			var f := U.box(_rally_marker, Vector3(0.9, 0.55, 0.04), Vector3(0.47, 2.7, 0), Defs.TEAM_MAIN[t], 0.8)
			f.material_override = U.glow(Defs.TEAM_MAIN[t], 1.5)
		_rally_marker.global_position = p
		msg("Rally point set", Color(0.75, 0.9, 1.0))

var _rally_marker: Node3D

func rally_point(t: int) -> Vector3:
	var p := base_pos(t) + base_forward(t) * 44.0
	return ground_at(p.x, p.z)

func _build_base(t: int) -> void:
	var fwd := base_forward(t)
	var right := Vector3(-fwd.z, 0, fwd.x)
	var yaw := rad_to_deg(atan2(fwd.x, fwd.z))
	var c := base_pos(t)
	for st in [Structure.SType.HQ, Structure.SType.BARRACKS]:
		place_structure(t, st, c + slot_offset(t, SLOTS[st][0]), yaw)

## Default building spots: [right, forward] from the base centre.
const SLOTS := {0: [Vector2(0, -14)], 1: [Vector2(21, 2), Vector2(44, 16)], 2: [Vector2(-21, -1), Vector2(-46, 8)], 3: [Vector2(19, -30), Vector2(-22, -30)],
	4: [Vector2(43, -8), Vector2(43, -26), Vector2(-42, -14), Vector2(-42, -34)], 5: [Vector2(-20, -28), Vector2(22, 24)],
	6: [Vector2(-14, 32), Vector2(14, 34), Vector2(-36, 26), Vector2(36, 28), Vector2(0, 44)]}

func slot_offset(t: int, o: Vector2) -> Vector3:
	var fwd := base_forward(t)
	return Vector3(-fwd.z, 0, fwd.x) * o.x + fwd * o.y

func base_yaw(t: int) -> float:
	var f := base_forward(t)
	return rad_to_deg(atan2(f.x, f.z))

## Puts a finished building down (no cost, no checks).
func place_structure(t: int, st: int, p: Vector3, yaw: float) -> Structure:
	var s := Structure.new()
	s.name = "%s_%s_%d" % [Defs.TEAM_NAMES[t], Structure.NAMES[st].replace(" ", ""), structures[t].size()]
	# sit on the lowest ground under the footprint so nothing floats
	var lo := 1e9
	var f: float = Structure.FOOT[st] - 1.0
	for o in [Vector2(-f, -f), Vector2(f, -f), Vector2(-f, f), Vector2(f, f), Vector2.ZERO]:
		lo = minf(lo, World.height(p.x + o.x, p.z + o.y))
	s.position = Vector3(p.x, lo - (0.05 if st == Structure.SType.HELIPAD else 0.25), p.z)
	s.setup_structure(t, st, yaw)
	s.max_hp *= (1.0 + 0.25 * tech_level(t, "walls")) * Nations.mod(t, "walls")
	s.hp = s.max_hp
	units_root.add_child(s)
	add_unit(s)
	structures[t].append(s)
	if World.I != null and World.I.has_method("crush"):
		for x in [-0.6, 0.0, 0.6]:
			for z in [-0.6, 0.0, 0.6]: World.I.crush(s.position + Vector3(x, 0, z) * f, f * 0.6)
	return s

# ================================================================== base building
func count_of(t: int, st: int, ready_only := false) -> int:
	var n := 0
	for s in structures[t]:
		if is_instance_valid(s) and s.alive and s.stype == st and (s.is_ready() or not ready_only): n += 1
	return n

## "" when it can be started, else the reason.
func build_block(t: int, st: int) -> String:
	var d: Dictionary = Tech.BUILD[st]
	if not started or over: return "Not in battle"
	var h := hq(t)
	if h == null or not h.alive: return "HQ destroyed"
	if int(d.needs) >= 0 and count_of(t, int(d.needs), true) == 0: return "Needs " + Structure.NAMES[int(d.needs)].to_lower()
	if count_of(t, st) >= int(d.limit): return "Limit %d reached" % int(d.limit)
	if supply[t] < int(d.cost): return "Need %d supply" % int(d.cost)
	return ""

## "" when the ground is fine.
func place_block(t: int, st: int, p: Vector3) -> String:
	var f: float = Structure.FOOT[st]
	var near := p.distance_to(base_pos(t)) < Tech.RADIUS
	if not near and st == Structure.SType.TOWER:
		for cp in points:
			if cp.owner_team == t and p.distance_to(cp.global_position) < Tech.POINT_RADIUS: near = true
	if not near: return "Too far from the base"
	var lo := 1e9
	var hi := -1e9
	for x in [-1.0, 0.0, 1.0]:
		for z in [-1.0, 0.0, 1.0]:
			var h := World.height(p.x + x * f, p.z + z * f)
			lo = minf(lo, h); hi = maxf(hi, h)
			if World.is_water(p.x + x * f, p.z + z * f): return "Can't build on water"
	if hi - lo > 2.4: return "Ground too steep"
	for tt in 2:
		for s in structures[tt]:
			if is_instance_valid(s) and U.flat(s.global_position - p).length() < f + Structure.FOOT[s.stype] + 1.5: return "Blocked by a building"
	for cp in points:
		if U.flat(cp.global_position - p).length() < f + 7.0: return "Too close to the flag"
	for b in World.I.buildings_near(p, f):
		if not b.crushable: return "Blocked by a building"
	for u in units:
		if is_instance_valid(u) and u.alive and u.kind != Unit.Kind.STRUCTURE and u.is_active() and U.flat(u.global_position - p).length() < f * 0.8: return "Units in the way"
	return ""

func build_structure(t: int, st: int, p: Vector3, yaw: float) -> bool:
	if build_block(t, st) != "" or place_block(t, st, p) != "": return false
	var d: Dictionary = Tech.BUILD[st]
	supply[t] -= int(d.cost)
	var s := place_structure(t, st, p, yaw)
	s.start_construction(Nations.mod(t, "build") * float(d.time) * (1.0 - 0.15 * tech_level(t, "lines")) * (1.0 - 0.12 * upgrade_level("builders") if t == player_team else 1.0))
	if t == player_team:
		msg("%s under construction" % Structure.NAMES[st], Color(0.8, 0.9, 1.0))
		CoreAudio.ui("buy", -6.0)
	return true

func on_built(s: Structure) -> void:
	if s.team == player_team:
		msg("%s ready" % s.title, Color(0.7, 1.0, 0.75))
		CoreAudio.ui("capture", -8.0)
		if s.stype in [Structure.SType.FACTORY, Structure.SType.HELIPAD, Structure.SType.ARMORY]:
			unlocked.emit(s.title.to_upper(), {2: "Tanks and vehicle research", 3: "Gunships and aircraft research", 5: "Soldier research"}[s.stype])

signal unlocked(title: String, sub: String)      # HUD banner

# ================================================================== research
var tech := [{}, {}]
var research := [[], []]         # {id, left, total}, one at a time per building type

func tech_level(t: int, id: String) -> int:
	return int(tech[t].get(id, 0)) if t >= 0 and t < 2 else 0

func research_block(t: int, id: String) -> String:
	var d := Tech.find(id)
	if not started or over: return "Not in battle"
	if tech_level(t, id) >= int(d.max): return "Complete"
	if count_of(t, int(d.at), true) == 0: return "Needs " + Structure.NAMES[int(d.at)].to_lower()
	for r in research[t]:
		if r.id == id: return "In progress"
		if int(Tech.find(r.id).at) == int(d.at): return "%s is busy" % Structure.NAMES[int(d.at)]
	if supply[t] < Tech.cost(id, tech_level(t, id)): return "Need %d supply" % Tech.cost(id, tech_level(t, id))
	return ""

func start_research(t: int, id: String) -> bool:
	var why := research_block(t, id)
	if why != "":
		if t == player_team: msg("%s: %s" % [Tech.find(id).name, why.to_lower()], Color(1, 0.7, 0.4))
		return false
	var d := Tech.find(id)
	supply[t] -= Tech.cost(id, tech_level(t, id))
	research[t].append({id = id, left = float(d.time), total = float(d.time)})
	if t == player_team:
		CoreAudio.ui("buy", -8.0)
		msg("Researching %s" % String(d.name).to_lower(), Color(0.8, 0.9, 1.0))
	return true

func _tick_research(dt: float) -> void:
	for t in 2:
		var i := 0
		while i < research[t].size():
			var r: Dictionary = research[t][i]
			if count_of(t, int(Tech.find(r.id).at), true) == 0:
				research[t].remove_at(i)       # building lost, work lost
				continue
			r.left = float(r.left) - dt
			if float(r.left) > 0.0:
				i += 1
				continue
			research[t].remove_at(i)
			_finish_research(t, r.id)
	_heal_t -= dt
	if _heal_t <= 0.0:
		_heal_t = 1.0
		for u in units:
			if is_instance_valid(u) and u.alive and u.kind == Unit.Kind.SOLDIER and (tech_level(u.team, "fieldmed") > 0 or Nations.has(u.team, "heal")) and u.suppression < 0.1 and not u.is_downed(): u.heal(1.6)

var _heal_t := 1.0

func _finish_research(t: int, id: String) -> void:
	tech[t][id] = tech_level(t, id) + 1
	for u in units:
		if not is_instance_valid(u) or not u.alive or u.team != t: continue
		match id:
			"plates":
				if u.kind == Unit.Kind.SOLDIER: u.body.set_armor(mini(6, u.body.armor_class + 1))
			"drill":
				if u.kind == Unit.Kind.SOLDIER: u.reload_mult *= 0.88
			"hull", "loader":
				if u.kind == Unit.Kind.TANK: _refit(u)
			"airframe":
				if u.kind == Unit.Kind.HELI: _refit(u)
			"walls":
				if u.kind == Unit.Kind.STRUCTURE:
					var add: float = Structure.HP[u.stype] * 0.25
					u.max_hp += add
					u.hp += add
	if t == player_team:
		var d := Tech.find(id)
		msg("%s complete" % d.name, Color(1, 0.85, 0.4))
		CoreAudio.ui("capture", -5.0)
		unlocked.emit(String(d.name).to_upper(), String(d.desc))

func _refit(u: Unit) -> void:
	var frac: float = u.hp / maxf(u.max_hp, 1.0)
	_vehicle_upgrades(u)
	Nations.vehicle_stats(u)
	u.hp = u.max_hp * frac

func _vehicle_upgrades(u: Unit) -> void:
	var camp := u.team == player_team
	var a := upgrade_level("armor") if camp else maxi(difficulty - 1, 0)
	var r := upgrade_level("reload") if camp else maxi(difficulty - 1, 0)
	if u.kind == Unit.Kind.TANK: a += tech_level(u.team, "hull"); r += tech_level(u.team, "loader")
	elif u.kind == Unit.Kind.HELI: a += tech_level(u.team, "airframe"); r += tech_level(u.team, "airframe")
	if u.has_method("apply_upgrades"): u.apply_upgrades({armor = a, reload = r, medic = 0})

func damage_mult(t: int, w: Defs.Weapon) -> float:
	if t < 0 or t > 1: return 1.0
	if w.cls == Defs.WClass.LAUNCHER: return (1.0 + 0.1 * tech_level(t, "ammo")) * Nations.mod(t, "at")
	if w.cls <= Defs.WClass.LAUNCHER or w.cls >= Defs.WClass.SHOTGUN: return 1.0 + 0.1 * tech_level(t, "ammo")
	if w.cls == Defs.WClass.TANK_GUN: return (1.0 + 0.1 * tech_level(t, "loader")) * Nations.mod(t, "tank_dmg")
	return 1.0

# ================================================================== commander rank
var xp := [0, 0]
var stars := [0, 0]
var perks := [{}, {}]

func command_level(t: int) -> int:
	var n := 0
	for v in Tech.XP_LEVELS:
		if xp[t] >= v: n += 1
	return n

func has_perk(t: int, id: String) -> bool: return perks[t].has(id)

func add_xp(t: int, n: int) -> void:
	var before := command_level(t)
	xp[t] += n
	var gained := command_level(t) - before
	if gained <= 0: return
	stars[t] += gained
	if t == player_team:
		msg("Promoted to %s: pick a perk" % Tech.RANKS[command_level(t)], Color(1, 0.85, 0.4))
		unlocked.emit(String(Tech.RANKS[command_level(t)]).to_upper(), "Commander star earned: choose a perk")
		CoreAudio.ui("capture", -4.0)

func take_perk(t: int, id: String) -> bool:
	if stars[t] <= 0 or has_perk(t, id): return false
	stars[t] -= 1
	perks[t][id] = true
	if t == player_team: CoreAudio.ui("buy", -4.0)
	return true

# ================================================================== unit cap
func pop_of(kind: int) -> int:
	if kind == Defs.Buy.JEEP: return 2
	if kind == Defs.Buy.APC: return 4
	return Defs.LAYOUTS[kind].size() if Defs.is_squad(kind) else 5

func pop_used(t: int) -> int:
	var n := 0
	for u in units:
		if not is_instance_valid(u) or not u.alive or u.team != t: continue
		if u.kind == Unit.Kind.SOLDIER: n += 1
		elif u.kind != Unit.Kind.STRUCTURE: n += u.pop if u is LightVehicle else 5
	for q in queue[t]: n += pop_of(int(q.kind))
	return n

func pop_cap(t: int) -> int:
	return mini(48 + 12 * count_of(t, Structure.SType.DEPOT, true) + 4 * points_held(t), 100)

func structure_of(t: int, st: int) -> Structure:
	var any: Structure = null
	for s in structures[t]:
		if not is_instance_valid(s) or s.stype != st: continue
		if s.is_ready(): return s
		if any == null or not any.alive: any = s
	return any

func hq(t: int) -> Structure: return structure_of(t, Structure.SType.HQ)

func producer(t: int, buy_kind: int) -> Structure:
	var st := Structure.SType.BARRACKS
	if buy_kind in [Defs.Buy.ASSAULT, Defs.Buy.RECON, Defs.Buy.HEAVY] and count_of(t, Structure.SType.ARMORY, true) == 0: return null
	if buy_kind in [Defs.Buy.TANK, Defs.Buy.JEEP, Defs.Buy.APC]: st = Structure.SType.FACTORY
	elif buy_kind == Defs.Buy.GUNSHIP: st = Structure.SType.HELIPAD
	var s := structure_of(t, st)
	if s != null and s.is_ready(): return s
	if buy_kind == Defs.Buy.SQUAD:      # HQ can still train infantry if the barracks is gone
		var h := hq(t)
		if h != null and h.alive: return h
	return null

# ================================================================== battle start / end
## mission_idx >= 0 plays a campaign mission; -1 = skirmish at difficulty diff (0..3).
func start_battle(mission_idx := -1, diff := 1) -> void:
	if started: return
	mission = mission_idx
	difficulty = clampi(diff, 0, 3)
	CoreSettings.mission_tod = [1, 0, 3, 4, 2][mission_idx] if mission_idx >= 0 and mission_idx < 5 else -1
	CoreSettings.mission_weather = [0, 0, 2, 3, 4][mission_idx] if mission_idx >= 0 and mission_idx < 5 else -1
	if Main.I != null: Main.I.apply_time_of_day()
	var blue := [2, 1, 0]
	var red := [2, 1, 0]
	var red_points: Array = []
	if mission >= 0 and mission < Campaign.MISSIONS.size():
		var md: Dictionary = Campaign.MISSIONS[mission]
		difficulty = int(md.diff)
		blue = md.blue; red = md.red
		supply = [int(md.supply[0]), int(md.supply[1])]
		tickets = [int(md.tickets[0]), int(md.tickets[1])]
		red_points = md.red_points
	else:
		supply = [800, [600, 800, 1000, 1200][difficulty]]
		tickets = [250, 250]
		red = [2 + difficulty / 2, 1 if difficulty >= 1 else 0, 1 if difficulty >= 3 else 0]
		blue = [2, 1, 0]
	supply[player_team] += 150 * upgrade_level("reserves")
	for t in 2: tickets[t] = int(tickets[t] * CoreSettings.LEN_MULT[CoreSettings.battle_len])
	max_tickets = tickets.duplicate()
	set_speed(1.0)
	for pi in red_points:
		if int(pi) < points.size(): points[int(pi)].set_owner_now(1)
	# missions that hand you vehicles also hand you their building; otherwise you build it yourself
	if mission >= 0:
		for t in 2:
			var c: Array = blue if t == 0 else red
			if int(c[1]) > 0: place_structure(t, Structure.SType.FACTORY, base_pos(t) + slot_offset(t, SLOTS[2][0]), base_yaw(t))
			if int(c[2]) > 0: place_structure(t, Structure.SType.HELIPAD, base_pos(t) + slot_offset(t, SLOTS[3][0]), base_yaw(t))
	_spawn_forces(0, blue, [])
	var back := rally_point(0) - base_forward(0) * 14.0
	var side := base_forward(0).cross(Vector3.UP)
	if Service.has_unlock("Scout jeep"): spawn_tank(0, back + side * 24.0, Defs.Buy.JEEP)
	if Service.has_unlock("Troop carrier"): spawn_tank(0, back - side * 24.0, Defs.Buy.APC)
	if Service.has_unlock("Engineer team"): spawn_squad(0, back + side * 34.0, Defs.Buy.ENGINEERS)
	_spawn_forces(1, red, red_points)
	ai = EnemyAI.new()
	ai.setup(self, 1 - player_team, difficulty)
	started = true
	over = false
	time = 0.0
	battle_started.emit()
	var title := "Skirmish (%s)" % Campaign.DIFF_NAMES[difficulty]
	if mission >= 0: title = "Mission %d: %s" % [mission + 1, Campaign.MISSIONS[mission].name]
	msg(title + " - capture the flags, drain enemy tickets.", Color(1, 0.9, 0.6))
	if Commander.I != null and Commander.I.has_method("focus_on"):
		var bf := base_forward(player_team)
		Commander.I.face_yaw(rad_to_deg(atan2(bf.x, bf.z)))
		Commander.I.pitch = 52.0
		Commander.I._dist_goal = 120.0
		Commander.I.focus_on(rally_point(player_team) - bf * 20.0, true)
	if HUD.I != null and HUD.I.has_method("on_battle_started"): HUD.I.on_battle_started()

func _spawn_forces(t: int, counts: Array, owned_points: Array) -> void:
	var fwd := base_forward(t)
	var right := Vector3(-fwd.z, 0, fwd.x)
	var rp := rally_point(t)
	var sq_n := int(counts[0])
	var k := 0
	for i in sq_n:
		var p: Vector3
		if k < owned_points.size():
			var cp: CapturePoint = points[int(owned_points[k])]
			p = cp.global_position + Vector3(randf_range(-6, 6), 0, randf_range(-6, 6))
			k += 1
		else:
			p = rp + right * ((i - k) - (sq_n - k - 1) * 0.5) * 13.0 - fwd * 6.0
		spawn_squad(t, p)
	for i in int(counts[1]):
		var p := rp + right * (i - (int(counts[1]) - 1) * 0.5) * 12.0 - fwd * 20.0
		spawn_tank(t, p)
	for i in int(counts[2]):
		var hp_s := structure_of(t, Structure.SType.HELIPAD)
		var p := hp_s.spawn_point() if hp_s != null else rp
		spawn_heli(t, p + right * i * 14.0)

const SPEEDS := [0.5, 1.0, 1.5, 2.0, 3.0]
var speed := 1.0

func set_speed(s: float) -> void:
	speed = s
	if not over: Engine.time_scale = s

func step_speed(d: int) -> void:
	var i := clampi(SPEEDS.find(speed) + d, 0, SPEEDS.size() - 1)
	if SPEEDS[i] == speed: return
	set_speed(SPEEDS[i])
	msg("Game speed x%s" % str(speed).trim_suffix(".0"), Color(0.75, 0.9, 1.0))

## The last shot plays out in slow motion, then the field freezes and the results come up.
func _freeze() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = true
	if HUD.I != null: HUD.I.show_end(end_info)

func end_battle(w: int) -> void:
	if over: return
	over = true
	winner = w
	var won := w == player_team
	var reward := 0
	if won:
		if mission >= 0: reward = int(Campaign.MISSIONS[mission].reward)
		else: reward = 150 * (difficulty + 1)
	var total := int((earned + reward if won else int(earned * 0.5)) * (1.0 + 0.15 * upgrade_level("salvage")))
	var sp0 := Service.points
	Service.points += Service.gain(kills[player_team], won, difficulty, Player.I.battle_kills if Player.I != null else 0)
	Campaign.finish_battle(mission, won, total, kills[player_team])
	end_info = {won = won, winner = w, reward = reward, earned = earned, total = total,
		kills = kills.duplicate(), losses = losses.duplicate(), tickets = tickets.duplicate(), time = time, mission = mission, service = [sp0, Service.points]}
	msg("Victory" if won else "Defeat", Color(0.5, 1, 0.5) if won else Color(1, 0.4, 0.4))
	battle_ended.emit(w)
	if Player.I != null and Player.I.active(): Player.I.release()
	if DisplayServer.get_name() == "headless": _freeze()
	else:
		Engine.time_scale = 0.35
		get_tree().create_timer(2.4, true, false, true).timeout.connect(_freeze)

func _check_end() -> void:
	if over: return
	if tickets[0] <= 0: end_battle(1)
	elif tickets[1] <= 0: end_battle(0)

# ================================================================== units
func add_unit(u: Unit) -> void:
	if u == null or units.has(u): return
	units.append(u)

func enemies_of(team: int) -> Array:
	return units.filter(func(u): return is_instance_valid(u) and u.alive and u.team != team)

func units_of(team: int, kind := -1, active_only := true) -> Array:
	var out: Array = []
	for u in units:
		if not is_instance_valid(u) or not u.alive or u.team != team: continue
		if kind >= 0 and u.kind != kind: continue
		if active_only and kind != Unit.Kind.STRUCTURE and u.kind == Unit.Kind.STRUCTURE: continue
		out.append(u)
	return out

## Squads of a team that still have living members.
func squads_of(team: int) -> Array:
	var seen := {}
	var out: Array = []
	for u in units:
		if not is_instance_valid(u) or not u.alive or u.team != team or u.squad == null: continue
		if seen.has(u.squad): continue
		seen[u.squad] = true
		out.append(u.squad)
	return out

func spawn_squad(team: int, pos: Vector3, kind := 0) -> Squad:
	var sq := Squad.new(team)
	sq.kind = kind
	sq.layout = Nations.layout(team, kind)
	var fwd := base_forward(team)
	var right := Vector3(-fwd.z, 0, fwd.x)
	var yaw := rad_to_deg(atan2(fwd.x, fwd.z))
	for i in sq.layout.size():
		var role: int = sq.layout[i]
		var o := CoreOrders.wedge(i)
		var p := pos + right * o.x + fwd * o.y
		p = ground_at(p.x, p.z) + Vector3(0, 0.15, 0)
		var s := Soldier.new()
		s.position = p
		s.rotation.y = deg_to_rad(yaw)
		if "yaw_deg" in s: s.set("yaw_deg", yaw)
		s.setup(team, role, sq)
		units_root.add_child(s)
		if not sq.members.has(s): sq.members.append(s)
		add_unit(s)
		_apply_upgrades(s)
	return sq

func spawn_tank(team: int, pos: Vector3, buy := Defs.Buy.TANK) -> Unit:
	var t: Tank = Tank.new() if buy == Defs.Buy.TANK else LightVehicle.make(LightVehicle.V.JEEP if buy == Defs.Buy.JEEP else LightVehicle.V.APC)
	t.position = ground_at(pos.x, pos.z) + Vector3(0, 0.4, 0)
	var fwd := base_forward(team)
	t.rotation.y = atan2(fwd.x, fwd.z)
	t.team = team                    # so _ready() builds the model in the right colors
	units_root.add_child(t)
	t.setup(team)
	add_unit(t)
	_apply_upgrades(t)
	return t

func spawn_heli(team: int, pos: Vector3) -> Unit:
	var h := Heli.new()
	h.position = ground_at(pos.x, pos.z) + Vector3(0, 0.25, 0)
	var fwd := base_forward(team)
	h.rotation.y = atan2(fwd.x, fwd.z)
	if "yaw_deg" in h: h.set("yaw_deg", rad_to_deg(atan2(fwd.x, fwd.z)))
	h.team = team
	units_root.add_child(h)
	h.setup(team)
	add_unit(h)
	_apply_upgrades(h)
	return h

## Squads near their own barracks/HQ can refill lost men for supply (T key / Reinforce button).
func squad_missing(sq: Squad) -> Array:
	var need: Array = sq.layout.duplicate()
	for m in sq.alive_members():
		var r = m.get("role")
		if r != null and need.has(int(r)): need.erase(int(r))
		elif not need.is_empty(): need.pop_back()
	return need

func reinforce_cost(sq: Squad) -> int: return squad_missing(sq).size() * 35

func can_reinforce(sq: Squad) -> bool:
	if sq == null or not started or over: return false
	var lead = sq.leader()
	if lead == null or lead.vehicle != null: return false
	var st := producer(sq.team, Defs.Buy.SQUAD)
	if st == null: return false
	var n := squad_missing(sq).size()
	return n > 0 and lead.global_position.distance_to(st.global_position) < 70.0 and supply[sq.team] >= n * 35

func reinforce(sq: Squad) -> int:
	if not can_reinforce(sq): return 0
	var need := squad_missing(sq)
	var st := producer(sq.team, Defs.Buy.SQUAD)
	supply[sq.team] -= need.size() * 35
	var lead = sq.leader()
	for role in need:
		var p := st.spawn_point() + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
		var s := Soldier.new()
		s.position = ground_at(p.x, p.z) + Vector3(0, 0.15, 0)
		s.setup(sq.team, int(role), sq)
		units_root.add_child(s)
		if not sq.members.has(s): sq.members.append(s)
		add_unit(s)
		_apply_upgrades(s)
		if lead != null: CoreOrders.move_exact(s, lead.global_position + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4)))
	if sq.team == player_team: msg("Squad %d reinforced (+%d)" % [sq.id, need.size()], Color(0.7, 1.0, 0.75))
	return need.size()

func _apply_upgrades(u: Unit) -> void:
	if has_perk(u.team, "elite"): u.rank = maxi(u.rank, 1)
	if u.kind != Unit.Kind.SOLDIER:
		_vehicle_upgrades(u)
		Nations.outfit(u)
		return
	_soldier_upgrades(u)
	u.reload_mult *= pow(0.88, tech_level(u.team, "drill"))
	var pl := tech_level(u.team, "plates")
	if pl > 0: u.body.set_armor(mini(6, u.body.armor_class + pl))
	Nations.outfit(u)

func _soldier_upgrades(u: Unit) -> void:
	if u.team == player_team:
		if u.kind == Unit.Kind.SOLDIER: u.rank = maxi(u.rank, upgrade_level("veterans"))
		if u.has_method("apply_upgrades"):
			u.apply_upgrades({armor = upgrade_level("armor"), reload = upgrade_level("reload"), medic = upgrade_level("kits")})
		if u.kind == Unit.Kind.SOLDIER:
			for s in u.inventory.slots:
				if s != null: s.mags += upgrade_level("mags")
			if Service.has_unlock("Extra grenade"): u.inventory.frags += 1
	else:
		if difficulty >= 3 and u.kind == Unit.Kind.SOLDIER: u.rank = maxi(u.rank, 1)
		if difficulty >= 2 and u.has_method("apply_upgrades"):
			u.apply_upgrades({armor = difficulty - 1, reload = difficulty - 1, medic = 0})

func upgrade_level(key: String) -> int: return Campaign.level(key)

func is_spotted(u) -> bool:
	return is_instance_valid(u) and (u.team == player_team or u.spotted or u.kind == Unit.Kind.STRUCTURE)

func _ticket_cost(u: Unit) -> int:
	match u.kind:
		Unit.Kind.TANK: return 4
		Unit.Kind.HELI: return 5
		Unit.Kind.STRUCTURE: return 10
	return 1

func _credit_value(u: Unit) -> int:
	match u.kind:
		Unit.Kind.TANK: return 25
		Unit.Kind.HELI: return 30
		Unit.Kind.STRUCTURE: return 40
	return 5

func on_unit_died(u: Unit) -> void:
	if not is_instance_valid(u): return
	var t := u.team
	losses[t] += 1
	if started and not over: tickets[t] = maxi(tickets[t] - _ticket_cost(u), 0)
	var killer = attacker_of(u)
	var kteam := 1 - t
	if killer != null and killer is Unit:
		kteam = killer.team
		if killer.team != t:
			killer.kills += 1
			_check_rank(killer)
			var drv = killer.get("vehicle")
			if drv != null and is_instance_valid(drv) and drv is Unit: drv.kills += 1
	if killer != null and killer is Unit and killer.team != t and (killer.possessed or (killer.get("vehicle") != null and is_instance_valid(killer.vehicle) and killer.vehicle.possessed)):
		if u.kind == Unit.Kind.SOLDIER: msg("You killed an enemy %s" % CoreUI.unit_name(u).to_lower(), Color(1, 0.9, 0.55))
	if kteam != t:
		kills[kteam] += 1
		if started and not over:
			add_xp(kteam, _credit_value(u))
			if has_perk(kteam, "bounty"): supply[kteam] += 60 if u.kind != Unit.Kind.SOLDIER else 10
		if kteam == player_team and started and not over: earned += _credit_value(u)
	if _fog_hidden.has(u):
		u.visible = true
		_fog_hidden.erase(u)
	var ours := t == player_team
	match u.kind:
		Unit.Kind.TANK: msg(("Our %s was destroyed" if ours else "Enemy %s destroyed") % ("tank" if not u is LightVehicle else ("jeep" if u.v == 0 else "APC")), Color(1, 0.5, 0.4) if ours else Color(0.6, 1, 0.6))
		Unit.Kind.HELI: msg("Our gunship is down" if ours else "Enemy gunship shot down", Color(1, 0.5, 0.4) if ours else Color(0.6, 1, 0.6))
		Unit.Kind.STRUCTURE: msg(("Our " if ours else "Enemy ") + u.title.to_lower() + " destroyed", Color(1, 0.5, 0.4) if ours else Color(0.6, 1, 0.6))
		_:
			if u.squad != null and u.squad.alive_members().is_empty():
				msg(("Our squad %d was wiped out" if ours else "Enemy squad %d eliminated") % u.squad.id, Color(1, 0.6, 0.45) if ours else Color(0.65, 1, 0.65))
	if u is Structure and (u as Structure).stype == Structure.SType.HQ and started and not over:
		end_battle(1 - t)

func _check_rank(u: Unit) -> void:
	var r := maxi(u.rank, rank_for_kills(u.kills))
	if r > u.rank:
		u.rank = r
		if u.has_method("on_rank_up"): u.on_rank_up(r)
		if u.team == player_team:
			msg("%s promoted to %s" % [u.title, RANK_NAMES[r]], Color(1, 0.85, 0.4))

func add_credits(n: int, reason := "") -> void:
	earned += n
	msg("+%d credits%s" % [n, (" (" + reason + ")") if reason != "" else ""], Color(1, 0.85, 0.35))

func msg(text: String, color := Color(0.92, 0.92, 0.88)) -> void:
	messages.append({text = text, color = color, t = time})
	if messages.size() > 50: messages.pop_front()
	message.emit(text, color)
	if DisplayServer.get_name() == "headless": print("[game %.1fs] %s" % [time, text])

func on_point_changed(cp: CapturePoint, before: int, after: int) -> void:
	if not started: return
	if after >= 0: add_xp(after, 30)
	if after == player_team:
		msg("We captured %s" % cp.point_name, Defs.TEAM_MAIN[player_team].lightened(0.3))
		CoreAudio.ui("capture", -6.0)
	elif after >= 0:
		msg("Enemy captured %s" % cp.point_name, Color(1, 0.5, 0.4))
		CoreAudio.ui("lost", -6.0)
	elif before == player_team:
		msg("We are losing %s" % cp.point_name, Color(1, 0.7, 0.4))
		CoreAudio.ui("alert", -8.0)

func points_held(t: int) -> int:
	var n := 0
	for cp in points:
		if cp.owner_team == t: n += 1
	return n

# ================================================================== production
func maker_name(kind: int) -> String:
	if kind in [Defs.Buy.ASSAULT, Defs.Buy.RECON, Defs.Buy.HEAVY, Defs.Buy.SPECIAL]: return "armory"
	if Defs.is_squad(kind): return "barracks"
	return "helipad" if kind == Defs.Buy.GUNSHIP else "vehicle factory"

func buy_cost(team: int, kind: int) -> int:
	var c := float(Defs.buy_cost(kind))
	if kind == Defs.Buy.SPECIAL: c *= Nations.mod(team, "sf_cost")
	elif Defs.is_squad(kind): c *= Nations.mod(team, "inf_cost")
	else: c *= Nations.mod(team, "heli_cost" if kind == Defs.Buy.GUNSHIP else "veh_cost")
	if team == player_team and not Defs.is_squad(kind): c *= 1.0 - 0.1 * upgrade_level("factory")
	if not Defs.is_squad(kind) and points.size() > 2 and points[2].owner_team == team: c *= 0.85
	return int(round(c))

func can_buy(team: int, kind: int) -> bool:
	return started and not over and producer(team, kind) != null and supply[team] >= buy_cost(team, kind) and queue[team].size() < 6 and pop_used(team) + pop_of(kind) <= pop_cap(team)

func buy(team: int, kind: int) -> bool:
	if not started or over: return false
	var ours := team == player_team
	if producer(team, kind) == null:
		if ours: msg("Can't build %s: build a %s first" % [Defs.buy_name(kind).to_lower(), maker_name(kind)], Color(1, 0.5, 0.4))
		return false
	if pop_used(team) + pop_of(kind) > pop_cap(team):
		if ours: msg("Unit limit reached: build a supply depot", Color(1, 0.7, 0.4))
		return false
	if queue[team].size() >= 6:
		if ours: msg("Production queue full", Color(1, 0.7, 0.4))
		return false
	var cost := buy_cost(team, kind)
	if supply[team] < cost:
		if ours:
			msg("Not enough supply for %s (%d)" % [Defs.buy_name(kind).to_lower(), cost], Color(1, 0.7, 0.4))
			CoreAudio.ui("alert", -12.0)
		return false
	supply[team] -= cost
	var bt: float = BUILD_TIME[kind]
	if ours: bt *= 1.0 - 0.2 * upgrade_level("production")
	bt *= 1.0 - 0.15 * tech_level(team, "lines")
	bt *= Nations.mod(team, "inf_build" if Defs.is_squad(kind) else "veh_build")
	queue[team].append({kind = kind, left = bt, total = bt, cost = cost})
	if ours:
		CoreAudio.ui("buy", -8.0)
		msg("%s queued" % Nations.buy_name(team, kind), Color(0.8, 0.9, 1.0))
	return true

func _tick_queue(dt: float) -> void:
	for t in 2:
		var q: Array = queue[t]
		if q.is_empty(): continue
		var it: Dictionary = q[0]
		var st := producer(t, int(it.kind))
		if st == null:
			supply[t] += int(it.cost)        # refund: the factory is gone
			q.pop_front()
			continue
		it.left = float(it.left) - dt
		if float(it.left) <= 0.0:
			q.pop_front()
			_produce(t, int(it.kind), st)

func _produce(t: int, kind: int, st: Structure) -> void:
	var p := st.spawn_point() + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
	var made: Array = []
	match kind:
		Defs.Buy.SQUAD, Defs.Buy.ASSAULT, Defs.Buy.RECON, Defs.Buy.ENGINEERS, Defs.Buy.HEAVY, Defs.Buy.SPECIAL:
			var sq := spawn_squad(t, p, kind)
			made = sq.members.duplicate()
		Defs.Buy.TANK:
			made = [spawn_tank(t, p)]
		Defs.Buy.JEEP, Defs.Buy.APC:
			made = [spawn_tank(t, p, kind)]
		Defs.Buy.GUNSHIP:
			# don't stack helis on the pad
			var pp := st.spawn_point()
			for u in units_of(t, Unit.Kind.HELI):
				if u.global_position.distance_to(pp) < 8.0: pp += base_forward(t).cross(Vector3.UP) * 14.0
			made = [spawn_heli(t, pp)]
	if t == player_team:
		msg("%s ready" % Nations.buy_name(t, kind), Color(0.7, 1.0, 0.75))
		CoreAudio.ui("radio", -10.0)
		if kind != Defs.Buy.GUNSHIP:
			CoreOrders.move_group(made, gather_point(t) + Vector3(randf_range(-8, 8), 0, randf_range(-8, 8)))
	elif ai != null:
		ai.on_produced(kind, made)

# ================================================================== powers
func power_cooldown(team: int, k: int) -> float:
	var c: float = float(Nations.sign_of(team)[2]) if k == Defs.Power.SIGNATURE else Defs.power_cooldown(k)
	c *= Nations.mod(team, "power")
	if team == player_team: c *= 1.0 - 0.15 * upgrade_level("doctrine")
	if points.size() > 1 and points[1].owner_team == team: c *= 0.65
	var ops := 0
	for u in units:
		if is_instance_valid(u) and u.alive and u.team == team and u.kind == Unit.Kind.SOLDIER and u.role == Defs.Role.RADIO: ops += 1
	c *= 1.0 - 0.08 * mini(ops, 3)
	return c

func power_unlocked(team: int, k: int) -> bool:
	if k == Defs.Power.PARADROP: return has_perk(team, "paradrop")
	if k == Defs.Power.REPAIR: return has_perk(team, "repair")
	return true

func can_use_power(team: int, k: int) -> bool:
	var h := hq(team)
	return started and not over and h != null and h.alive and power_unlocked(team, k) and power_cd[team][k] <= 0.0 and supply[team] >= power_cost(team, k)

func power_cost(team: int, k: int) -> int: return int(Nations.sign_of(team)[1]) if k == Defs.Power.SIGNATURE else Defs.power_cost(k)

## Enemy interceptor shields shoot down whatever `team` sends to `p`. High ones burst 30 m up.
func intercept(team: int, p: Vector3, high := true) -> bool:
	for i in range(shields.size() - 1, -1, -1):
		var s: Dictionary = shields[i]
		if time > float(s.till):
			shields.remove_at(i)
			continue
		if int(s.team) == team or U.flat(p - s.pos).length() > float(s.r): continue
		if FX.I != null: FX.I.explosion(p + Vector3(randf_range(-3, 3), 30.0 if high else 0.0, randf_range(-3, 3)), 2.5)
		return true
	return false

## Off-map support. pos = target on the ground; dir = approach direction for airstrike / smoke line.
func use_power(team: int, k: int, pos: Vector3, dir := Vector3.ZERO) -> bool:
	if not can_use_power(team, k): return false
	supply[team] -= power_cost(team, k)
	power_cd[team][k] = power_cooldown(team, k)
	var src = hq(team)
	var ours := team == player_team
	if dir.length() < 0.1: dir = base_forward(team)
	dir = Vector3(dir.x, 0, dir.z).normalized()
	pos = ground_at(pos.x, pos.z)
	match k:
		Defs.Power.ARTILLERY:
			for i in (18 if has_perk(team, "barrage") else 10):
				var r := randf_range(0.0, 17.0) * sqrt(randf())
				var a := randf() * TAU
				var p := pos + Vector3(cos(a) * r, 0, sin(a) * r)
				var at := time + 2.5 + i * 0.55 + randf_range(0.0, 0.4)
				events.append({at = at - 1.6, kind = "whistle", pos = p})
				events.append({at = at, kind = "shell", pos = p, src = src, team = team})
			if ours: msg("Artillery barrage on the way", Color(1, 0.85, 0.5))
			elif _player_near(pos, 60.0): msg("Incoming artillery!", Color(1, 0.35, 0.3))
		Defs.Power.AIRSTRIKE:
			var jet := CoreJet.new()
			U.root.add_child(jet)
			jet.setup(team, pos, dir, src, false, Nations.of(team).strike)
			if ours: msg("%s inbound" % Nations.power_name(team, k), Color(1, 0.85, 0.5))
			elif _player_near(pos, 80.0): msg("Enemy jet inbound!", Color(1, 0.35, 0.3))
		Defs.Power.SMOKE:
			var side := Vector3(-dir.z, 0, dir.x)
			for i in 5:
				var p := pos + side * (i - 2) * 9.0 + dir * randf_range(-2, 2)
				var at := time + 1.8 + i * 0.25
				events.append({at = at - 1.5, kind = "whistle_small", pos = p})
				events.append({at = at, kind = "smoke", pos = p})
			if ours: msg("Smoke screen requested", Color(0.85, 0.9, 1.0))
		Defs.Power.PARADROP:
			var plane := CoreJet.new()
			U.root.add_child(plane)
			plane.setup(team, pos, dir, src, true)
			events.append({at = time + 2.8, kind = "drop", pos = pos, team = team, dir = dir})
			if ours: msg("Paratroopers over the target", Color(0.75, 0.9, 1.0))
		Defs.Power.REPAIR:
			var fixed := 0
			for u in units_of(team, -1, false):
				if u.global_position.distance_to(pos) > 40.0: continue
				if u.kind == Unit.Kind.SOLDIER: u.heal(120.0)
				else: u.hp = minf(u.hp + u.max_hp * 0.4, u.max_hp)
				if u.kind == Unit.Kind.TANK:
					for m in u.modules: u.modules[m] = maxf(float(u.modules[m]), 80.0)
				fixed += 1
			var rr := CoreRing.new()
			U.root.add_child(rr)
			rr.setup(pos, 40.0, Color(0.4, 1.0, 0.5), 2.0)
			if ours:
				msg("Field repair: %d units treated" % fixed, Color(0.6, 1.0, 0.65))
				CoreAudio.ui("capture", -8.0)
		Defs.Power.SIGNATURE:
			CoreSignature.call_in(Nations.of(team).sign, team, pos, dir, src)
			if ours:
				msg("%s on the way" % Nations.power_name(team, k), Color(1, 0.85, 0.5))
				CoreAudio.ui("radio", -8.0)
			elif _player_near(pos, 80.0): msg("Enemy support: %s!" % Nations.power_name(team, k).to_lower(), Color(1, 0.35, 0.3))
		Defs.Power.RECON:
			var n := 0
			for u in enemies_of(team):
				if u.kind == Unit.Kind.STRUCTURE: continue
				if u.global_position.distance_to(pos) < 170.0:
					u.spotted_t = maxf(u.spotted_t, 25.0)
					u.spotted = true
					n += 1
			var ring := CoreRing.new()
			U.root.add_child(ring)
			ring.setup(pos, 170.0, Defs.TEAM_MAIN[team], 2.5)
			if ours:
				msg("Recon sweep: %d contacts marked" % n, Color(0.7, 0.95, 1.0))
				CoreAudio.ui("radio", -10.0)
	return true

func _player_near(p: Vector3, r: float) -> bool:
	for u in units_of(player_team):
		if u.global_position.distance_to(p) < r: return true
	return false

func _tick_events(_dt: float) -> void:
	if events.is_empty(): return
	var i := 0
	while i < events.size():
		var e: Dictionary = events[i]
		if float(e.at) > time:
			i += 1
			continue
		events.remove_at(i)
		var p: Vector3 = e.pos
		match String(e.kind):
			"whistle": CoreAudio.play3d("whistle", p + Vector3(0, 30, 0), 4.0, 700.0)
			"whistle_small": CoreAudio.play3d("whistle", p + Vector3(0, 30, 0), -2.0, 500.0, 1.3)
			"shell":
				var src = e.get("src")
				if src != null and not is_instance_valid(src): src = null
				var tg = e.get("tgt")
				if tg != null and is_instance_valid(tg) and tg.alive: p = tg.global_position
				if not intercept(int(e.get("team", -1)), p): Explode.blast(ground_at(p.x, p.z) + Vector3(0, 0.3, 0), float(e.get("r", 7.5)), float(e.get("dmg", 320.0)), src, true)
				if FX.I != null: FX.I.shake = maxf(FX.I.shake, _shake_at(p, 0.7))
			"burn":
				var bs = e.get("src")
				if bs != null and not is_instance_valid(bs): bs = null
				for u in units:
					if not is_instance_valid(u) or not u.alive or u.vehicle != null or u.global_position.distance_to(p) > 4.2: continue
					if u.kind == Unit.Kind.SOLDIER: u.ignite(bs)
					elif u.kind == Unit.Kind.TANK: u.hp -= 4.0 if u.hp > 30.0 else 0.0
				if int(e.left) > 0: events.append({at = time + 0.6, kind = "burn", pos = p, src = bs, left = int(e.left) - 1})
			"jet":
				var j2 := CoreJet.new()
				U.root.add_child(j2)
				j2.setup(int(e.team), p, e.dir, e.src if is_instance_valid(e.src) else null, false, "four")
			"drop":
				var dteam := int(e.team)
				var sq := spawn_squad(dteam, p, int(e.get("squad", 0)))
				var side := (e.dir as Vector3)
				for k in sq.members.size():
					var m = sq.members[k]
					var q := p + side * (k - 2.5) * 6.0 + Vector3(randf_range(-2, 2), 0, randf_range(-2, 2))
					m.global_position = Vector3(q.x, World.height(q.x, q.z) + 62.0 + k * 1.5, q.z)
					m.reset_physics_interpolation()
					m.open_chute()
			"smoke":
				if FX.I != null:
					FX.I.smoke(ground_at(p.x, p.z) + Vector3(0, 1.5, 0), 10.0, 55.0)
					FX.I.impact(ground_at(p.x, p.z), Vector3.UP, "dirt")

func _shake_at(p: Vector3, strength: float) -> float:
	var cam := get_viewport().get_camera_3d()
	if cam == null: return 0.0
	var d := cam.global_position.distance_to(p)
	return strength * clampf(1.0 - d / 160.0, 0.0, 1.0)

# ================================================================== economy / tickets 
func _tick_supply(dt: float) -> void:
	_supply_t -= dt
	if _supply_t > 0.0: return
	_supply_t = 5.0
	for t in 2:
		var inc := Config.num("battle", "economy", "base_income", 20.0) + Config.num("battle", "economy", "per_point", 22.0) * points_held(t)
		if t == player_team: inc *= 1.0 + 0.15 * upgrade_level("logistics")
		else: inc *= AI_INCOME[difficulty]
		inc *= (1.0 + 0.12 * tech_level(t, "convoys")) * Nations.mod(t, "income")
		inc += Config.num("battle", "economy", "per_depot", 16.0) * count_of(t, Structure.SType.DEPOT, true)
		if points.size() > 0 and points[0].owner_team == t: inc += 18.0
		income[t] = int(inc)
		supply[t] = mini(supply[t] + income[t], int(Config.num("battle", "economy", "max_supply", 6000.0)))

func _tick_bleed(dt: float) -> void:
	_bleed_t -= dt
	if _bleed_t > 0.0: return
	_bleed_t = 4.0
	var d := points_held(0) - points_held(1)
	if d > 0: tickets[1] = maxi(tickets[1] - d, 0)
	elif d < 0: tickets[0] = maxi(tickets[0] + d, 0)

# ================================================================== fog of war
## Closest enemy of `team` that is spotted within r of p, or null.
func spotted_near(team: int, p: Vector3, r: float):
	var best = null
	for u in UnitGrid.near(p, r):
		if not is_instance_valid(u) or not u.alive or u.team == team or not u.spotted: continue
		var d: float = U.flat(u.global_position - p).length()
		if d < r: r = d; best = u
	return best

func _sight(u: Unit) -> float:
	var s: float = SIGHT.get(u.kind, 80.0) * (0.75 if CoreWeather.night else 1.0) * CoreWeather.sight
	if u.kind == Unit.Kind.SOLDIER and u.role == Defs.Role.SNIPER: s *= 1.9
	elif u.kind == Unit.Kind.SOLDIER and u.role == Defs.Role.MARKSMAN: s *= 1.4
	elif u.kind == Unit.Kind.SOLDIER and u.role == Defs.Role.SPOTTER: s *= 2.0
	if has_perk(u.team, "eagle"): s *= 1.25
	s *= Nations.mod(u.team, "sight")
	return s * (1.0 + 0.08 * u.rank)

func _tick_spotting(dt: float) -> void:
	for u in units:
		if not is_instance_valid(u) or not u.alive: continue
		if u.kind == Unit.Kind.STRUCTURE:
			u.spotted = true
			continue
		u.spotted_t = maxf(u.spotted_t - dt, 0.0)
		u.spotted = u.spotted_t > 0.0
	_spot_some()
	_spot_t -= dt
	if _spot_t > 0.0: return
	_spot_t = 0.35
	if _spot_i < _spot_q.size(): return          # the last look round is still running
	_spot_q = []
	_spot_eyes = [[], []]
	_spot_i = 0
	for u in units:
		if not is_instance_valid(u) or not u.alive: continue
		if u.vehicle != null and u.kind == Unit.Kind.SOLDIER: continue
		_spot_eyes[u.team].append([u, _sight(u)])
		if u.kind != Unit.Kind.STRUCTURE: _spot_q.append(u)
	_spot_q.shuffle()

var _spot_q: Array = []          # units still to be looked for in this round
var _spot_eyes: Array = [[], []] # per team: [unit, how far it sees]
var _spot_i := 0

## A few units per frame, so looking for each other never costs a whole frame.
func _spot_some() -> void:
	var rays := 26
	var n := 10
	while _spot_i < _spot_q.size() and n > 0 and rays > 0:
		var e = _spot_q[_spot_i]
		_spot_i += 1
		if not is_instance_valid(e) or not e.alive or e.spotted_t > 1.2 or e.hide_until > time: continue
		n -= 1
		var ep: Vector3 = e.global_position
		var k := 1.0
		if e.kind == Unit.Kind.HELI: k = 1.7
		elif e.kind == Unit.Kind.SOLDIER:
			# lying still is hard to see, running is easy
			k = Nations.mod(e.team, "hide") * [1.0, 0.88, 0.7][e.stance] * (1.12 if e.sprinting else 1.0)
		elif e.kind == Unit.Kind.TANK: k = 1.25
		for a in _spot_eyes[1 - e.team]:
			var s = a[0]
			if not is_instance_valid(s) or not s.alive: continue
			var r: float = a[1] * k
			var d2 := (s.global_position as Vector3).distance_squared_to(ep)
			if d2 > r * r: continue
			var seen: bool = d2 < 900.0 or e.kind == Unit.Kind.HELI
			if not seen:
				if rays <= 0: break
				rays -= 1
				seen = U.ray(s.aim_point() + Vector3(0, 0.4, 0), e.aim_point(), U.L_WORLD).is_empty()
			if seen:
				e.spotted_t = 2.5
				e.spotted = true
				break

func _apply_fog() -> void:
	var cmd_view := Player.I == null or not Player.I.active()
	for u in units:
		if not is_instance_valid(u): continue
		if u.team == player_team or u.kind == Unit.Kind.STRUCTURE: continue
		if not u.alive or u.vehicle != null:
			if _fog_hidden.has(u):
				u.visible = true
				_fog_hidden.erase(u)
			continue
		var want: bool = u.spotted or not cmd_view or over
		if not want and u.visible:
			u.visible = false
			_fog_hidden[u] = true
		elif want and _fog_hidden.has(u):
			u.visible = true
			_fog_hidden.erase(u)

# ================================================================== frame
func _process(dt: float) -> void:
	if not started or over: return
	time += dt
	_tick_events(dt)
	for t in 2:
		for k in 7: power_cd[t][k] = maxf(power_cd[t][k] - dt, 0.0)
	_tick_queue(dt)
	_tick_research(dt)
	_tick_supply(dt)
	_tick_bleed(dt)
	_tick_spotting(dt)
	_apply_fog()
	if ai != null: ai.tick(dt)
	if orders != null: orders.tick(dt)
	SquadBrain.tick_all(dt)
	_prune_t -= dt
	if _prune_t <= 0.0:
		_prune_t = 5.0
		units = units.filter(func(u): return is_instance_valid(u))
		for k in _fog_hidden.keys():
			if not is_instance_valid(k): _fog_hidden.erase(k)
	_check_end()
