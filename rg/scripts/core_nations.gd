class_name Nations
## Countries: colours, flag, rifle, elite squad, tank, gunship, airstrike, one signature support call and passive skills.
## Defs.TEAM_* arrays are filled from here by apply(). Vehicle and unit names are our own, not copied from any game.
## Numbers in `mod` are multipliers (1.1 = 10% more) except armor (extra armor classes) and rank.

const R := Defs.Role
const STRIKES := {
	"stick": ["Bomb run", "A jet drops six bombs in a line along your camera direction."],
	"carpet": ["Carpet bombing", "A heavy bomber drops fourteen bombs over 170 m. Keep your own men far away."],
	"guided": ["Guided bombs", "Two heavy bombs steer themselves onto the best targets within 40 m."],
	"cannon": ["Strafing run", "A ground attack jet rakes a 90 m line with its cannon, then drops two bombs."],
	"fire": ["Fire strike", "A jet lays a wall of fire that burns for half a minute."],
	"pair": ["Twin jets", "Two jets one after the other, four bombs each."],
	"rockets": ["Rocket run", "A jet empties sixteen rockets into the target area."],
}
## type, name, cost, cooldown, radius for the marker, description
const SIGNS := {
	"gunship": ["Orbiting gunship", 550, 150.0, 45.0, "A gunship circles for 22 seconds and fires at every enemy it sees in the circle."],
	"rockets": ["Rocket storm", 500, 130.0, 42.0, "Forty rockets land all over a wide area. Not accurate, very loud."],
	"drones": ["Drone swarm", 400, 100.0, 60.0, "Ten small drones each pick an enemy in the circle and dive on it."],
	"shield": ["Interceptor shield", 350, 110.0, 70.0, "For 45 seconds enemy shells, bombs, rockets and drones aimed at this area are shot down in the air."],
	"rally": ["Rally", 300, 100.0, 45.0, "Your men in the circle get back up, shake off fear, move 30% faster and take less damage for 25 seconds."],
	"precise": ["Precision guns", 450, 110.0, 35.0, "Five guided shells. Each one goes for a vehicle first, then for a soldier."],
	"commando": ["Commando drop", 500, 140.0, 22.0, "Your special forces parachute onto the target."],
	"mobilise": ["Mobilise", 450, 140.0, 25.0, "Two full infantry squads arrive at your base at once."],
	"blackout": ["Blackout", 400, 110.0, 55.0, "Enemy vehicles, towers and gunships in the circle stop working for 14 seconds."],
	"charge": ["Armoured charge", 350, 110.0, 50.0, "Vehicles in the circle drive 45% faster and take far less damage for 25 seconds."],
	"creep": ["Creeping barrage", 450, 120.0, 30.0, "A wall of shells walks 90 m forward along your camera direction. Follow it in."],
	"vanish": ["Vanish", 300, 100.0, 45.0, "Smoke, and nobody in the circle can be spotted for 25 seconds."],
}

const LIST := [
	{id = "usa", name = "United States", adj = "American", main = Color(0.30, 0.52, 0.95), uni = Color(0.42, 0.40, 0.29), dark = Color(0.27, 0.25, 0.18), veh = Color(0.55, 0.48, 0.34),
		skill = "Supply chain: 10% more supply. Aircraft reload 20% faster.", mod = {income = 1.10, heli_reload = 0.8},
		rifle = {name = "5.56 carbine", rpm = 760.0, recoil_up = 0.92},
		sf = {name = "Night raiders", roles = [R.LEADER, R.BREACHER, R.MARKSMAN, R.GUNNER, R.GRENADIER, R.MEDIC], armor = 1, rank = 2, speed = 1.08, desc = "Six veterans with better plates. Good at everything, cheap at nothing."},
		tank = {name = "Longhorn", hp = 1.1, armor = 1.15, reload = 1.0, speed = 0.95, look = 0}, heli = {name = "Kestrel", hp = 1.0, reload = 0.8}, strike = "guided", sign = "gunship"},
	{id = "russia", name = "Russia", adj = "Russian", main = Color(0.86, 0.26, 0.24), uni = Color(0.30, 0.34, 0.22), dark = Color(0.19, 0.22, 0.14), veh = Color(0.29, 0.35, 0.22),
		skill = "Massed guns: support calls recharge 15% faster. Tanks 12% cheaper.", mod = {power = 0.85, veh_cost = 0.88},
		rifle = {name = "5.45 rifle", rpm = 620.0, damage = 52.0, recoil_up = 1.12},
		sf = {name = "Winter wolves", roles = [R.LEADER, R.BREACHER, R.BREACHER, R.FLAMER, R.GUNNER, R.ANTITANK], armor = 1, rank = 2, speed = 1.0, desc = "Shock troops in heavy plates with shotguns, fire and a rocket."},
		tank = {name = "Medved", hp = 1.0, armor = 1.2, reload = 0.9, speed = 1.05, look = 1}, heli = {name = "Stormcrow", hp = 1.25, reload = 1.0}, strike = "carpet", sign = "rockets"},
	{id = "ukraine", name = "Ukraine", adj = "Ukrainian", main = Color(0.98, 0.80, 0.16), uni = Color(0.36, 0.40, 0.27), dark = Color(0.23, 0.26, 0.17), veh = Color(0.36, 0.41, 0.28),
		skill = "Eyes everywhere: units see 15% further. Rockets and AT weapons hit 20% harder.", mod = {sight = 1.15, at = 1.2},
		rifle = {name = "5.56 assault rifle", rpm = 700.0, recoil_up = 0.98},
		sf = {name = "Steppe hunters", roles = [R.LEADER, R.ANTITANK, R.ANTITANK, R.SNIPER, R.SPOTTER, R.RADIO], armor = 0, rank = 2, speed = 1.12, desc = "Two rockets, a sniper and a drone operator. Tanks fear them."},
		tank = {name = "Zubr", hp = 0.95, armor = 1.0, reload = 0.85, speed = 1.15, look = 2}, heli = {name = "Lelek", hp = 0.95, reload = 0.85}, strike = "cannon", sign = "drones"},
	{id = "israel", name = "Israel", adj = "Israeli", main = Color(0.35, 0.66, 0.98), uni = Color(0.41, 0.42, 0.29), dark = Color(0.27, 0.28, 0.19), veh = Color(0.58, 0.54, 0.40),
		skill = "Crew first: vehicles have 12% more health. Medics and engineers work 25% faster.", mod = {veh_hp = 1.12, support = 1.25},
		rifle = {name = "Compact 5.56 rifle", rpm = 800.0, damage = 45.0, ads_time = 0.18},
		sf = {name = "Desert ghosts", roles = [R.LEADER, R.BREACHER, R.BREACHER, R.MARKSMAN, R.ENGINEER, R.MEDIC], armor = 1, rank = 2, speed = 1.1, desc = "House clearing specialists with an engineer and a medic."},
		tank = {name = "Lavi", hp = 1.2, armor = 1.3, reload = 1.05, speed = 0.85, look = 3}, heli = {name = "Sufa", hp = 1.05, reload = 0.85}, strike = "guided", sign = "shield"},
	{id = "uk", name = "United Kingdom", adj = "British", main = Color(0.80, 0.28, 0.42), uni = Color(0.38, 0.37, 0.26), dark = Color(0.25, 0.24, 0.17), veh = Color(0.33, 0.37, 0.27),
		skill = "Drilled marksmen: infantry aim 15% tighter and reload 8% faster.", mod = {aim = 0.85, inf_reload = 0.92},
		rifle = {name = "5.56 bullpup", rpm = 680.0, recoil_up = 0.85, ads_time = 0.24},
		sf = {name = "Black lanterns", roles = [R.LEADER, R.BREACHER, R.MARKSMAN, R.SNIPER, R.MEDIC], armor = 1, rank = 3, speed = 1.12, desc = "Five men at the highest rank. Small, quiet, deadly."},
		tank = {name = "Ironside", hp = 1.05, armor = 1.35, reload = 1.1, speed = 0.82, look = 3}, heli = {name = "Merlin Grey", hp = 1.0, reload = 0.9}, strike = "pair", sign = "commando"},
	{id = "france", name = "France", adj = "French", main = Color(0.25, 0.38, 0.86), uni = Color(0.35, 0.36, 0.25), dark = Color(0.22, 0.24, 0.16), veh = Color(0.34, 0.38, 0.27),
		skill = "Elan: infantry run 10% faster and shake off fear sooner.", mod = {inf_speed = 1.1, nerve = 0.8},
		rifle = {name = "5.56 long rifle", rpm = 850.0, recoil_up = 1.1, spread_ads = 0.1},
		sf = {name = "Foreign company", roles = [R.LEADER, R.GUNNER, R.GRENADIER, R.GRENADIER, R.RIFLEMAN, R.RIFLEMAN, R.MEDIC], armor = 0, rank = 2, speed = 1.08, desc = "Seven hard men with two grenade launchers."},
		tank = {name = "Mistral", hp = 0.95, armor = 0.95, reload = 0.75, speed = 1.2, look = 0}, heli = {name = "Faucon", hp = 0.9, reload = 0.8}, strike = "pair", sign = "rally"},
	{id = "germany", name = "Germany", adj = "German", main = Color(0.93, 0.68, 0.14), uni = Color(0.33, 0.36, 0.28), dark = Color(0.20, 0.22, 0.18), veh = Color(0.29, 0.33, 0.27),
		skill = "Engineering: tanks hit 10% harder and buildings go up 15% faster.", mod = {tank_dmg = 1.1, build = 0.85},
		rifle = {name = "5.56 modular rifle", rpm = 750.0, recoil_up = 0.88},
		sf = {name = "Grey wardens", roles = [R.LEADER, R.MARKSMAN, R.MARKSMAN, R.BREACHER, R.ENGINEER, R.MEDIC], armor = 2, rank = 2, speed = 1.0, desc = "The best armor of any infantry, and two marksmen."},
		tank = {name = "Luchs", hp = 1.0, armor = 1.2, reload = 0.85, speed = 1.12, look = 0}, heli = {name = "Habicht", hp = 1.0, reload = 0.9}, strike = "stick", sign = "precise"},
	{id = "poland", name = "Poland", adj = "Polish", main = Color(0.92, 0.36, 0.46), uni = Color(0.34, 0.38, 0.25), dark = Color(0.22, 0.25, 0.16), veh = Color(0.33, 0.39, 0.27),
		skill = "Winged riders: vehicles 12% faster and 5% cheaper.", mod = {veh_speed = 1.12, veh_cost = 0.95},
		rifle = {name = "5.56 service rifle", rpm = 720.0, damage = 49.0},
		sf = {name = "Silent hussars", roles = [R.LEADER, R.BREACHER, R.GUNNER, R.ANTITANK, R.MARKSMAN, R.MEDIC], armor = 1, rank = 2, speed = 1.12, desc = "Fast, balanced, and ready for tanks."},
		tank = {name = "Zadra", hp = 1.0, armor = 1.1, reload = 0.95, speed = 1.15, look = 2}, heli = {name = "Bocian", hp = 1.0, reload = 0.95}, strike = "rockets", sign = "charge"},
	{id = "turkiye", name = "Türkiye", adj = "Turkish", main = Color(0.90, 0.20, 0.26), uni = Color(0.40, 0.38, 0.27), dark = Color(0.26, 0.25, 0.18), veh = Color(0.46, 0.43, 0.32),
		skill = "Own workshops: vehicles and aircraft are built 20% faster.", mod = {veh_build = 0.8},
		rifle = {name = "7.62 rifle", rpm = 600.0, damage = 58.0, mag = 20, recoil_up = 1.4},
		sf = {name = "Crimson berets", roles = [R.LEADER, R.BREACHER, R.SNIPER, R.SPOTTER, R.GRENADIER, R.MEDIC], armor = 1, rank = 2, speed = 1.08, desc = "Mountain fighters with a sniper pair and a grenade launcher."},
		tank = {name = "Bozkurt", hp = 1.05, armor = 1.1, reload = 0.95, speed = 1.0, look = 1}, heli = {name = "Atmaca", hp = 1.0, reload = 0.8}, strike = "rockets", sign = "drones"},
	{id = "southkorea", name = "South Korea", adj = "Korean", main = Color(0.24, 0.62, 0.86), uni = Color(0.36, 0.38, 0.30), dark = Color(0.23, 0.25, 0.20), veh = Color(0.33, 0.37, 0.29),
		skill = "Fast loaders: tanks reload 12% faster and artillery lands quicker.", mod = {tank_reload = 0.88, power = 0.92},
		rifle = {name = "5.56 folding rifle", rpm = 760.0},
		sf = {name = "White tigers", roles = [R.LEADER, R.BREACHER, R.BREACHER, R.MARKSMAN, R.RADIO, R.MEDIC], armor = 1, rank = 2, speed = 1.1, desc = "Raiders with a radio operator who speeds up support."},
		tank = {name = "Horangi", hp = 1.0, armor = 1.1, reload = 0.8, speed = 1.1, look = 0}, heli = {name = "Maesa", hp = 0.95, reload = 0.85}, strike = "stick", sign = "blackout"},
	{id = "japan", name = "Japan", adj = "Japanese", main = Color(0.95, 0.42, 0.50), uni = Color(0.31, 0.36, 0.27), dark = Color(0.20, 0.23, 0.17), veh = Color(0.32, 0.36, 0.27),
		skill = "Careful work: buildings have 25% more health, repairs 25% faster.", mod = {walls = 1.25, support = 1.25},
		rifle = {name = "5.56 island rifle", rpm = 650.0, recoil_up = 0.82},
		sf = {name = "Tide company", roles = [R.LEADER, R.MARKSMAN, R.BREACHER, R.ANTITANK, R.ENGINEER, R.ENGINEER], armor = 1, rank = 2, speed = 1.05, desc = "Coast raiders with two engineers who repair in the field."},
		tank = {name = "Kaminari", hp = 0.92, armor = 1.05, reload = 0.8, speed = 1.18, look = 0}, heli = {name = "Tsubame", hp = 0.95, reload = 0.85}, strike = "stick", sign = "shield"},
	{id = "china", name = "China", adj = "Chinese", main = Color(0.92, 0.30, 0.16), uni = Color(0.32, 0.37, 0.30), dark = Color(0.20, 0.24, 0.19), veh = Color(0.34, 0.39, 0.29),
		skill = "Numbers: infantry 15% cheaper and trained 15% faster.", mod = {inf_cost = 0.85, inf_build = 0.85},
		rifle = {name = "5.8 rifle", rpm = 750.0, recoil_up = 0.95},
		sf = {name = "Jade swords", roles = [R.LEADER, R.RIFLEMAN, R.RIFLEMAN, R.GUNNER, R.MARKSMAN, R.GRENADIER, R.ANTITANK, R.MEDIC], armor = 0, rank = 2, speed = 1.0, desc = "Eight veterans: the largest special squad."},
		tank = {name = "Tianlang", hp = 1.0, armor = 1.1, reload = 0.92, speed = 1.0, look = 1}, heli = {name = "Leiniao", hp = 1.0, reload = 0.9}, strike = "carpet", sign = "mobilise"},
	{id = "india", name = "India", adj = "Indian", main = Color(1.0, 0.58, 0.20), uni = Color(0.40, 0.39, 0.27), dark = Color(0.26, 0.25, 0.18), veh = Color(0.48, 0.45, 0.31),
		skill = "High ground: infantry have more nerve and 10% more supply comes from flags.", mod = {nerve = 0.75, income = 1.06},
		rifle = {name = "7.62 battle carbine", rpm = 600.0, damage = 56.0, recoil_up = 1.3},
		sf = {name = "Snow leopards", roles = [R.LEADER, R.SNIPER, R.SPOTTER, R.GUNNER, R.GUNNER, R.MEDIC], armor = 1, rank = 2, speed = 1.1, desc = "Mountain troops with two machine guns and a sniper pair."},
		tank = {name = "Vajra", hp = 1.05, armor = 1.15, reload = 1.0, speed = 0.98, look = 1}, heli = {name = "Garud", hp = 1.0, reload = 0.9}, strike = "rockets", sign = "creep"},
	{id = "brazil", name = "Brazil", adj = "Brazilian", main = Color(0.24, 0.78, 0.36), uni = Color(0.28, 0.37, 0.21), dark = Color(0.17, 0.24, 0.13), veh = Color(0.27, 0.36, 0.22),
		skill = "Jungle school: soldiers are spotted 15% later and heal slowly when resting.", mod = {hide = 0.85, heal = 1.0},
		rifle = {name = "5.56 jungle rifle", rpm = 700.0},
		sf = {name = "Jaguar troop", roles = [R.LEADER, R.BREACHER, R.MARKSMAN, R.GRENADIER, R.FLAMER, R.MEDIC], armor = 0, rank = 2, speed = 1.15, desc = "The fastest special squad. Fire and grenades up close."},
		tank = {name = "Jacare", hp = 0.95, armor = 1.0, reload = 0.95, speed = 1.15, look = 2}, heli = {name = "Harpia", hp = 1.05, reload = 0.9}, strike = "fire", sign = "vanish"},
	{id = "meridian", name = "Black Meridian", adj = "Meridian", main = Color(1.0, 0.36, 0.24), uni = Color(0.24, 0.23, 0.24), dark = Color(0.14, 0.13, 0.15), veh = Color(0.26, 0.24, 0.25),
		skill = "Paid in full: special forces and aircraft 12% cheaper.", mod = {sf_cost = 0.88, heli_cost = 0.88},
		rifle = {name = "Contract rifle", rpm = 720.0, damage = 50.0},
		sf = {name = "Collectors", roles = [R.LEADER, R.BREACHER, R.FLAMER, R.GUNNER, R.SNIPER, R.MEDIC], armor = 2, rank = 2, speed = 1.0, desc = "Hired killers in the best plates money buys."},
		tank = {name = "Creditor", hp = 1.05, armor = 1.1, reload = 0.95, speed = 1.0, look = 3}, heli = {name = "Bailiff", hp = 1.1, reload = 0.9}, strike = "fire", sign = "blackout"},
]

## Gear sets: how the whole army is equipped. `rifle` swaps the primary weapon of riflemen and leaders.
const SETS := [
	{id = "standard", name = "Standard issue", icon = "squad", desc = "A bit of everything. No weak spots.", mod = {}},
	{id = "heavy", name = "Heavy plates", icon = "plate", desc = "Armor one class better. Soldiers run 10% slower.", mod = {armor = 1, inf_speed = 0.9}},
	{id = "light", name = "Light and fast", icon = "clock", desc = "Run 15% faster and reload 10% faster. Armor one class worse.", mod = {armor = -1, inf_speed = 1.15, inf_reload = 0.9}},
	{id = "long", name = "Long range", icon = "scope", desc = "Riflemen carry battle rifles with a scope and see 10% further. Slower fire up close.", mod = {sight = 1.1}, rifle = "BATTLE_RIFLE"},
	{id = "house", name = "House clearing", icon = "flame", desc = "Riflemen carry submachine guns and two more grenades. Weak past 45 m.", mod = {frags = 2}, rifle = "SMG"},
]

static var team := ["usa", "meridian"]
static var gear := [0, 0]
static var _rifles := {}
static var _flags := {}
static var _d := [LIST[0], LIST[LIST.size() - 1]]

static func find(id: String) -> Dictionary:
	for n in LIST:
		if n.id == id: return n
	return LIST[0]
static func of(t: int) -> Dictionary: return _d[clampi(t, 0, 1)]
static func set_of(t: int) -> Dictionary: return SETS[clampi(gear[clampi(t, 0, 1)], 0, SETS.size() - 1)]

static func apply(a: String, b: String, ga := 0, gb := 0) -> void:
	team = [a, b]
	gear = [ga, gb]
	_d = [find(a), find(b)]
	for t in 2:
		var n: Dictionary = _d[t]
		Defs.TEAM_MAIN[t] = n.main
		Defs.TEAM_UNIFORM[t] = n.uni
		Defs.TEAM_UNIFORM_DARK[t] = n.dark
		Defs.TEAM_VEHICLE[t] = n.veh
		Defs.TEAM_NAMES[t] = n.name
	# friend and foe must never look alike: move the enemy colour and darken his cloth when they are close
	var x: Color = Defs.TEAM_MAIN[0]
	var y: Color = Defs.TEAM_MAIN[1]
	var dh := absf(x.h - y.h)
	if minf(dh, 1.0 - dh) < 0.12:
		Defs.TEAM_MAIN[1] = Color(1.0, 0.36, 0.24) if minf(absf(x.h - 0.02), 1.0 - absf(x.h - 0.02)) > 0.12 else Color(0.62, 0.42, 1.0)
	if _dist(Defs.TEAM_UNIFORM[0], Defs.TEAM_UNIFORM[1]) < 0.2:
		Defs.TEAM_UNIFORM[1] = (Defs.TEAM_UNIFORM[1] as Color).lerp(Color(0.46, 0.27, 0.19), 0.6)
		Defs.TEAM_UNIFORM_DARK[1] = (Defs.TEAM_UNIFORM_DARK[1] as Color).lerp(Color(0.28, 0.15, 0.11), 0.6)
	SoldierMesh._cache.clear()

static func _dist(a: Color, b: Color) -> float: return absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)

## Combined multiplier of the country skill and the gear set.
static func mod(t: int, key: String, base := 1.0) -> float:
	if t < 0 or t > 1: return base
	return base * float(_d[t].mod.get(key, 1.0)) * float(set_of(t).mod.get(key, 1.0))
static func has(t: int, key: String) -> bool: return t >= 0 and t < 2 and _d[t].mod.has(key)
static func armor(t: int) -> int: return int(set_of(t).mod.get("armor", 0))

## The country's own rifle: the standard carbine with its own numbers.
static func rifle(t: int) -> Defs.Weapon:
	var n := of(t)
	if _rifles.has(n.id): return _rifles[n.id]
	var w := Defs.Weapon.new()
	for p in Defs.CARBINE.get_property_list():
		if int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE: w.set(p.name, Defs.CARBINE.get(p.name))
	for k in n.rifle: w.set(k, n.rifle[k])
	_rifles[n.id] = w
	return w

static func primary(t: int, role: int) -> Defs.Weapon:
	var w := Defs.primary(role)
	var r := String(set_of(t).get("rifle", ""))
	if role in [Defs.Role.RIFLEMAN, Defs.Role.LEADER, Defs.Role.ANTITANK, Defs.Role.RADIO] and r != "":
		return Defs.BATTLE_RIFLE if r == "BATTLE_RIFLE" else Defs.SMG
	return rifle(t) if w == Defs.CARBINE else w

static func buy_name(t: int, k: int) -> String:
	match k:
		Defs.Buy.SPECIAL: return of(t).sf.name
		Defs.Buy.TANK: return "%s tank" % of(t).tank.name
		Defs.Buy.GUNSHIP: return "%s gunship" % of(t).heli.name
	return Defs.buy_name(k)
static func power_name(t: int, k: int) -> String:
	if k == Defs.Power.AIRSTRIKE: return STRIKES[of(t).strike][0]
	if k == Defs.Power.SIGNATURE: return SIGNS[of(t).sign][0]
	return Defs.power_name(k)
static func sign_of(t: int) -> Array: return SIGNS[of(t).sign]

static func layout(t: int, kind: int) -> Array:
	return of(t).sf.roles if kind == Defs.Buy.SPECIAL else Defs.LAYOUTS[kind]

## Called once for every new unit.
static func outfit(u: Unit) -> void:
	var t := u.team
	match u.kind:
		Unit.Kind.SOLDIER:
			u.reload_mult *= mod(t, "inf_reload")
			u.speed_mult = mod(t, "inf_speed")
			var arm := armor(t)
			var sq = u.squad
			if sq != null and sq.kind == Defs.Buy.SPECIAL:
				var sf: Dictionary = of(t).sf
				arm += int(sf.armor)
				u.rank = maxi(u.rank, int(sf.rank))
				u.speed_mult *= float(sf.speed)
			if arm != 0: u.body.set_armor(clampi(u.body.armor_class + arm, 0, 6))
			u.inventory.frags += int(set_of(t).mod.get("frags", 0))
		Unit.Kind.TANK:
			if u is Tank: vehicle_stats(u)
			if not u is LightVehicle:
				u.title = of(t).tank.name
				dress(u, int(of(t).tank.look))
		Unit.Kind.HELI:
			vehicle_stats(u)
			u.title = of(t).heli.name

## Country numbers on top of the freshly set base values (also after research refits a vehicle).
static func vehicle_stats(u) -> void:
	var t: int = u.team
	match u.kind:
		Unit.Kind.TANK:
			var light := u is LightVehicle
			var k: Dictionary = of(t).tank
			var hpm := mod(t, "veh_hp") * (1.0 if light else float(k.hp))
			u.max_hp *= hpm
			u.hp = u.max_hp
			if not u.has_meta("base_fwd"): u.set_meta("base_fwd", u.MAX_FWD)
			u.MAX_FWD = float(u.get_meta("base_fwd")) * mod(t, "veh_speed") * (1.0 if light else float(k.speed))
			if not light:
				u.armor_mult *= float(k.armor)
				u.reload_mult *= float(k.reload) * mod(t, "tank_reload")
		Unit.Kind.HELI:
			var h: Dictionary = of(t).heli
			u.max_hp *= float(h.hp)
			u.hp = u.max_hp
			u.reload_mult *= float(h.reload) * mod(t, "heli_reload")

## Extra armor that tells the tanks apart: 0 clean, 1 reactive bricks, 2 slat cage, 3 slab sides and defence boxes.
static func dress(t, look: int) -> void:
	var tur: Node3D = t.get("turret")
	var hull: Node3D = t.get("hull")
	if tur == null or hull == null or look == 0: return
	var base: Color = Defs.TEAM_VEHICLE[t.team]
	var b := VehicleUtil.Builder.new()
	var h := VehicleUtil.Builder.new()
	match look:
		1:
			for sx in [-1.0, 1.0]:
				for i in 5:
					for j in 2: b.box(Vector3(0.12, 0.2, 0.3), Vector3(sx * (1.5 - i * 0.02), 0.3 + j * 0.23, 1.0 - i * 0.34), VehicleUtil.vary(base.darkened(0.12), 0.07))
			for i in 7:
				for j in 2: h.box(Vector3(0.36, 0.13, 0.26), Vector3(-1.2 + i * 0.4, 1.36 + j * 0.13, 3.05 - j * 0.32), VehicleUtil.vary(base.darkened(0.08), 0.07), Vector3(-25, 0, 0))
		2:
			var st := Color(0.2, 0.2, 0.18)
			for sx in [-1.0, 1.0]:
				for j in 5: h.box(Vector3(0.03, 0.03, 5.6), Vector3(sx * 2.05, 0.8 + j * 0.17, -0.3), st)
				for i in 8: h.box(Vector3(0.04, 0.75, 0.04), Vector3(sx * 2.05, 1.14, -3.0 + i * 0.78), st)
			for sx in [-1.0, 1.0]:
				for sz in [-1.2, 1.1]: b.box(Vector3(0.05, 0.95, 0.05), Vector3(sx * 1.05, 1.25, sz), st)
			for i in 9: b.box(Vector3(2.3, 0.03, 0.04), Vector3(0, 1.72, -1.2 + i * 0.29), st)
			for sx in [-1.1, 0.0, 1.1]: b.box(Vector3(0.04, 0.03, 2.4), Vector3(sx, 1.74, -0.05), st)
		3:
			for sx in [-1.0, 1.0]:
				h.box(Vector3(0.2, 0.62, 5.4), Vector3(sx * 1.96, 1.02, -0.3), base.darkened(0.06))
				for i in 4: h.box(Vector3(0.22, 0.04, 0.05), Vector3(sx * 1.97, 1.2, -2.4 + i * 1.4), base.darkened(0.3))
				b.box(Vector3(0.26, 0.34, 0.5), Vector3(sx * 1.52, 0.72, -0.5), base.darkened(0.18))
				b.box(Vector3(0.28, 0.24, 0.06), Vector3(sx * 1.52, 0.72, -0.22), Color(0.1, 0.1, 0.1))
			h.box(Vector3(2.9, 0.14, 0.9), Vector3(0, 1.56, 2.6), base.darkened(0.04), Vector3(-22, 0, 0))
	b.commit(tur, VehicleUtil.paint_mat(), "Extra")
	h.commit(hull, VehicleUtil.paint_mat(), "Extra")

# ------------------------------------------------------------------ flags, painted pixel by pixel
static func flag(id: String) -> ImageTexture:
	if _flags.has(id): return _flags[id]
	var W := 60
	var H := 40
	var im := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var white := Color(0.95, 0.95, 0.93)
	var bands := func(cols: Array, vert: bool):
		for i in cols.size():
			if vert: im.fill_rect(Rect2i(W * i / cols.size(), 0, W / cols.size() + 1, H), cols[i])
			else: im.fill_rect(Rect2i(0, H * i / cols.size(), W, H / cols.size() + 1), cols[i])
	match id:
		"usa":
			for i in 13: im.fill_rect(Rect2i(0, i * H / 13, W, H / 13 + 1), Color(0.72, 0.13, 0.2) if i % 2 == 0 else white)
			im.fill_rect(Rect2i(0, 0, 25, 21), Color(0.16, 0.2, 0.42))
			for y in 5:
				for x in 6: im.fill_rect(Rect2i(2 + x * 4, 2 + y * 4, 2, 2), white)
		"russia": bands.call([white, Color(0.1, 0.25, 0.65), Color(0.82, 0.15, 0.15)], false)
		"ukraine": bands.call([Color(0.1, 0.38, 0.74), Color(1.0, 0.84, 0.1)], false)
		"israel":
			im.fill(white)
			var bl := Color(0.08, 0.25, 0.65)
			im.fill_rect(Rect2i(0, 5, W, 5), bl); im.fill_rect(Rect2i(0, 30, W, 5), bl)
			for k in 2:
				var pts: Array = []
				for i in 3: pts.append(Vector2(30, 20) + Vector2.UP.rotated(TAU * i / 3.0 + PI * k) * 9.0)
				for i in 3: _line(im, pts[i], pts[(i + 1) % 3], bl, 1)
		"uk":
			im.fill(Color(0.06, 0.15, 0.42))
			for a in [[Vector2(0, 0), Vector2(59, 39)], [Vector2(59, 0), Vector2(0, 39)]]:
				_line(im, a[0], a[1], white, 7)
				_line(im, a[0], a[1], Color(0.8, 0.1, 0.18), 3)
			im.fill_rect(Rect2i(24, 0, 12, H), white); im.fill_rect(Rect2i(0, 14, W, 12), white)
			im.fill_rect(Rect2i(27, 0, 6, H), Color(0.8, 0.1, 0.18)); im.fill_rect(Rect2i(0, 17, W, 6), Color(0.8, 0.1, 0.18))
		"france": bands.call([Color(0.1, 0.2, 0.55), white, Color(0.9, 0.18, 0.22)], true)
		"germany": bands.call([Color(0.06, 0.06, 0.06), Color(0.85, 0.08, 0.1), Color(1.0, 0.8, 0.05)], false)
		"poland": bands.call([white, Color(0.84, 0.1, 0.24)], false)
		"turkiye":
			im.fill(Color(0.87, 0.06, 0.12))
			_disc(im, Vector2(22, 20), 10, white); _disc(im, Vector2(25, 20), 8, Color(0.87, 0.06, 0.12)); _star(im, Vector2(36, 20), 5, white)
		"southkorea":
			im.fill(white)
			var c := Vector2(30, 20)
			for y in H:
				for x in W:
					var p := Vector2(x + 0.5, y + 0.5) - c
					if p.length() > 10.0: continue
					var red := p.y < 0.0
					if (p - Vector2(-5, 0)).length() < 5.0: red = true
					elif (p - Vector2(5, 0)).length() < 5.0: red = false
					im.set_pixel(x, y, Color(0.8, 0.12, 0.2) if red else Color(0.02, 0.2, 0.5))
			for q in [[Vector2(11, 8), 1.0], [Vector2(49, 32), 1.0], [Vector2(49, 8), -1.0], [Vector2(11, 32), -1.0]]:
				for i in [-1, 0, 1]:
					var d := Vector2(1, float(q[1])).normalized()
					var s := Vector2(-d.y, d.x) * 4.0
					_line(im, q[0] + d * i * 3.0 - s, q[0] + d * i * 3.0 + s, Color(0.08, 0.08, 0.08), 1)
		"japan":
			im.fill(white); _disc(im, Vector2(30, 20), 12, Color(0.75, 0.0, 0.16))
		"china":
			im.fill(Color(0.87, 0.12, 0.08)); _star(im, Vector2(11, 11), 7, Color(1, 0.86, 0.1))
			for p in [Vector2(21, 4), Vector2(25, 9), Vector2(25, 15), Vector2(21, 20)]: _star(im, p, 2.6, Color(1, 0.86, 0.1))
		"india":
			bands.call([Color(1.0, 0.6, 0.2), white, Color(0.08, 0.53, 0.1)], false)
			_disc(im, Vector2(30, 20), 6, Color(0.05, 0.1, 0.5)); _disc(im, Vector2(30, 20), 4.6, white)
			for i in 6: _line(im, Vector2(30, 20) - Vector2(5, 0).rotated(PI * i / 6.0), Vector2(30, 20) + Vector2(5, 0).rotated(PI * i / 6.0), Color(0.05, 0.1, 0.5), 1)
		"brazil":
			im.fill(Color(0.0, 0.6, 0.25))
			for y in H:
				for x in W:
					if absf(x + 0.5 - 30) / 25.0 + absf(y + 0.5 - 20) / 16.0 < 1.0: im.set_pixel(x, y, Color(1, 0.87, 0.0))
			_disc(im, Vector2(30, 20), 8.5, Color(0.0, 0.15, 0.45))
			_line(im, Vector2(22, 18), Vector2(38, 23), white, 2)
		_:
			im.fill(Color(0.1, 0.09, 0.1))
			im.fill_rect(Rect2i(28, 0, 4, H), Color(1.0, 0.42, 0.18))
			_disc(im, Vector2(30, 20), 9, Color(1.0, 0.42, 0.18)); _disc(im, Vector2(30, 20), 6, Color(0.1, 0.09, 0.1))
			im.fill_rect(Rect2i(28, 0, 4, H), Color(1.0, 0.42, 0.18))
	var tx := ImageTexture.create_from_image(im)
	_flags[id] = tx
	return tx

static func _disc(im: Image, c: Vector2, r: float, col: Color) -> void:
	for y in im.get_height():
		for x in im.get_width():
			if Vector2(x + 0.5, y + 0.5).distance_to(c) < r: im.set_pixel(x, y, col)
static func _star(im: Image, c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 10: pts.append(c + Vector2.UP.rotated(TAU * i / 10.0) * (r if i % 2 == 0 else r * 0.42))
	for y in im.get_height():
		for x in im.get_width():
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), pts): im.set_pixel(x, y, col)
static func _line(im: Image, a: Vector2, b: Vector2, col: Color, w: int) -> void:
	var n := int(a.distance_to(b)) * 2 + 1
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		for y in w:
			for x in w:
				var q := Vector2i(int(p.x) + x - w / 2, int(p.y) + y - w / 2)
				if q.x >= 0 and q.y >= 0 and q.x < im.get_width() and q.y < im.get_height(): im.set_pixelv(q, col)

static func flag_mat(id: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = flag(id)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.9
	return m
