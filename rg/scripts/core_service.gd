class_name Service
## Career of the player: service points from every battle, ranks, and what each rank unlocks for good.

const RANKS := [
	{name = "Recruit", at = 0, unlock = "", desc = ""},
	{name = "Private", at = 300, unlock = "Woodland camo", desc = "A new uniform for your army."},
	{name = "Corporal", at = 800, unlock = "Extra grenade", desc = "Every soldier carries one more frag grenade."},
	{name = "Sergeant", at = 1600, unlock = "Scout jeep", desc = "Every battle starts with a jeep of your own."},
	{name = "Lieutenant", at = 2800, unlock = "Winter camo", desc = "A new uniform for your army."},
	{name = "Captain", at = 4500, unlock = "Engineer team", desc = "Every battle starts with an engineer squad."},
	{name = "Major", at = 6800, unlock = "Night camo", desc = "A new uniform for your army."},
	{name = "Colonel", at = 10000, unlock = "Troop carrier", desc = "Every battle starts with an APC."},
]
## name, rank needed, uniform, dark parts
const CAMOS := [
	["National", 0, Color(0.42, 0.40, 0.29), Color(0.27, 0.25, 0.18)],
	["Woodland", 1, Color(0.27, 0.35, 0.21), Color(0.17, 0.22, 0.13)],
	["Winter", 4, Color(0.70, 0.74, 0.78), Color(0.45, 0.50, 0.56)],
	["Night", 6, Color(0.13, 0.14, 0.18), Color(0.08, 0.08, 0.11)],
]
static var points := 0
static var camo := 0

static func rank_for(p: int) -> int:
	var r := 0
	for i in RANKS.size():
		if p >= int(RANKS[i].at): r = i
	return r
static func rank() -> int: return rank_for(points)
## 0..1 from this rank to the next one.
static func progress(p: int) -> float:
	var r := rank_for(p)
	if r >= RANKS.size() - 1: return 1.0
	return float(p - int(RANKS[r].at)) / float(int(RANKS[r + 1].at) - int(RANKS[r].at))
static func has_unlock(n: String) -> bool:
	for i in rank() + 1:
		if RANKS[i].unlock == n: return true
	return false

static func gain(kills: int, won: bool, difficulty: int, own_kills: int) -> int:
	return kills * 6 + own_kills * 12 + (200 + 80 * difficulty if won else 80)

static func pick_camo(i: int) -> void:
	if i < 0 or i >= CAMOS.size() or rank() < int(CAMOS[i][1]): return
	camo = i
	SoldierMesh._cache.clear()       # uniforms are baked into the meshes
	Campaign.save()

static func uniform(team: int) -> Color: return CAMOS[camo][2] if team == 0 and camo > 0 else Defs.TEAM_UNIFORM[team]
static func uniform_dark(team: int) -> Color: return CAMOS[camo][3] if team == 0 and camo > 0 else Defs.TEAM_UNIFORM_DARK[team]
