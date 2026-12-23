class_name Campaign
## OWNER: core agent. Campaign missions, credits and persistent HQ upgrades (saved to user://campaign.json).

const PATH := "user://campaign.json"
const DIFF_NAMES := ["Easy", "Normal", "Hard", "Brutal"]

## Five short missions. start = [squads, tanks, helis]; red_points = point indices red holds at start.
const MISSIONS := [
	{name = "First Light", diff = 0, reward = 300,
	 brief = "Dawn patrol. Take the three crossroads villages before the enemy garrison wakes up.",
	 blue = [2, 0, 0], red = [2, 0, 0], supply = [700, 500], tickets = [160, 140], red_points = []},
	{name = "River Line", diff = 1, reward = 400,
	 brief = "The enemy holds the Ridge. One tank platoon is attached to you. Push across and hold two points.",
	 blue = [2, 1, 0], red = [3, 0, 0], supply = [700, 700], tickets = [200, 200], red_points = [1]},
	{name = "Steel Rain", diff = 1, reward = 500,
	 brief = "Enemy armor is moving in. Use AT soldiers, artillery and the gunship to stop the column.",
	 blue = [2, 1, 1], red = [3, 2, 0], supply = [800, 800], tickets = [220, 220], red_points = []},
	{name = "Rooftops", diff = 2, reward = 650,
	 brief = "The town is a fortress. Insert squads on the roofs by gunship and clear it from above.",
	 blue = [2, 0, 2], red = [4, 1, 1], supply = [900, 900], tickets = [240, 260], red_points = [0, 1]},
	{name = "Ridgeline", diff = 3, reward = 900,
	 brief = "Last stand. The enemy holds two villages and outnumbers you. Break them on the ridge.",
	 blue = [3, 1, 1], red = [5, 2, 1], supply = [900, 1200], tickets = [260, 320], red_points = [1, 2]},
]

## Persistent upgrades bought with credits.
const UPGRADES := [
	{id = "logistics", name = "Supply Logistics", max = 3, cost = 250, desc = "+15% supply income per level."},
	{id = "reserves", name = "Strategic Reserves", max = 3, cost = 200, desc = "+150 starting supply per level."},
	{id = "armor", name = "Ceramic Plates", max = 3, cost = 350, desc = "Infantry body armor one class better per level."},
	{id = "reload", name = "Drill Training", max = 3, cost = 300, desc = "Reload 10% faster per level."},
	{id = "veterans", name = "Veteran Cadre", max = 2, cost = 450, desc = "New squads start one rank higher per level."},
	{id = "factory", name = "Factory Contracts", max = 3, cost = 300, desc = "Tanks and gunships 10% cheaper per level."},
	{id = "production", name = "Rapid Deployment", max = 2, cost = 350, desc = "Units are produced 20% faster per level."},
	{id = "doctrine", name = "Fire Support Doctrine", max = 3, cost = 300, desc = "Off-map power cooldowns 15% shorter per level."},
	{id = "kits", name = "Field Dressings", max = 3, cost = 200, desc = "One more bandage per level, and a spare tourniquet. Medics carry more medkits."},
	{id = "mags", name = "Extra Magazines", max = 2, cost = 250, desc = "Every weapon gets one more magazine per level."},
	{id = "builders", name = "Construction Corps", max = 3, cost = 250, desc = "Buildings go up 12% faster per level."},
	{id = "salvage", name = "Salvage Rights", max = 2, cost = 400, desc = "Earn 15% more credits per level."},
]

static var credits := 0
static var unlocked := 1            # missions playable (1..5)
static var completed: Array = []    # mission indices won
static var upgrades := {}           # id -> level
static var total_kills := 0
static var people := {}              # mission -> villagers who got out
static var battles := 0
static var wins := 0
## Battle the next scene load should start right away: {} or {mission:int, diff:int}
static var pending := {}
static var _loaded := false

static func load_save() -> void:
	if _loaded: return
	_loaded = true
	if not FileAccess.file_exists(PATH): return
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null: return
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY: return
	credits = int(d.get("credits", 0))
	unlocked = clampi(int(d.get("unlocked", 1)), 1, MISSIONS.size())
	completed = []
	var comp = d.get("completed", [])
	if typeof(comp) == TYPE_ARRAY:
		for v in comp: completed.append(int(v))
	var up = d.get("upgrades", {})
	if typeof(up) == TYPE_DICTIONARY:
		for k in up: upgrades[str(k)] = int(up[k])
	total_kills = int(d.get("kills", 0))
	battles = int(d.get("battles", 0))
	var ppl = d.get("people", {})
	if typeof(ppl) == TYPE_DICTIONARY: people = ppl
	wins = int(d.get("wins", 0))
	Service.points = int(d.get("service", total_kills * 6 + battles * 80 + wins * 120))
	Service.camo = clampi(int(d.get("camo", 0)), 0, Service.CAMOS.size() - 1)

static func save() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null: return
	f.store_string(JSON.stringify({credits = credits, unlocked = unlocked, completed = completed,
		upgrades = upgrades, kills = total_kills, people = people, battles = battles, wins = wins, service = Service.points, camo = Service.camo}, "  "))

static func level(id: String) -> int: return int(upgrades.get(id, 0))

static func upgrade_def(id: String) -> Dictionary:
	for u in UPGRADES:
		if u.id == id: return u
	return {}

static func next_cost(id: String) -> int:
	var d := upgrade_def(id)
	if d.is_empty(): return 0
	return int(d.cost) * (level(id) + 1)

static func can_buy(id: String) -> bool:
	var d := upgrade_def(id)
	return not d.is_empty() and level(id) < int(d.max) and credits >= next_cost(id)

static func buy(id: String) -> bool:
	if not can_buy(id): return false
	credits -= next_cost(id)
	upgrades[id] = level(id) + 1
	save()
	return true

## Called by Game when a battle ends.
static func finish_battle(mission: int, won: bool, earned: int, kills: int) -> void:
	credits += earned
	total_kills += kills
	battles += 1
	if won:
		wins += 1
		if mission >= 0 and not completed.has(mission): completed.append(mission)
		if mission >= 0: unlocked = clampi(maxi(unlocked, mission + 2), 1, MISSIONS.size())
	save()

static func reset() -> void:
	credits = 0; unlocked = 1; completed = []; upgrades = {}; people = {}; total_kills = 0; battles = 0; wins = 0; Service.points = 0; Service.camo = 0
	save()
