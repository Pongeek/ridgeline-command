class_name Tech
## In-battle economy data: buildings you construct, research done inside them, commander perks, point bonuses.

## By Structure.SType. needs = building that must stand first (-1 none). limit = how many per team.
const BUILD := {
	1: {cost = 300, time = 14.0, needs = -1, limit = 2, desc = "Trains infantry squads and refills lost men."},
	2: {cost = 500, time = 22.0, needs = 1, limit = 2, desc = "Builds tanks. Researches armor and guns."},
	3: {cost = 600, time = 24.0, needs = 2, limit = 2, desc = "Builds and lands gunships. Researches aircraft."},
	4: {cost = 250, time = 12.0, needs = -1, limit = 4, desc = "+16 supply every 5 s and room for 12 more units."},
	5: {cost = 350, time = 16.0, needs = 1, limit = 1, desc = "Researches weapons, plates and training for soldiers."},
	6: {cost = 200, time = 10.0, needs = 1, limit = 6, desc = "Machine gun tower. Can also be built beside flags you own."},
}
const ORDER := [4, 5, 2, 3, 6, 1]      # order shown in the build menu
const RADIUS := 105.0                  # build distance from HQ
const POINT_RADIUS := 48.0             # towers near owned flags

## at = building that researches it.
const LIST := [
	{id = "ammo", at = 5, cat = "SOLDIERS", name = "Hardened rounds", max = 3, cost = 200, time = 20.0, desc = "Infantry weapons hit 10% harder and pierce more armor."},
	{id = "plates", at = 5, cat = "SOLDIERS", name = "Rifle plates", max = 2, cost = 250, time = 25.0, desc = "Body armor one class better, on every soldier at once."},
	{id = "drill", at = 5, cat = "SOLDIERS", name = "Weapon drill", max = 2, cost = 180, time = 18.0, desc = "Reload 12% faster and shoot straighter."},
	{id = "fieldmed", at = 5, cat = "SOLDIERS", name = "Field medicine", max = 1, cost = 220, time = 20.0, desc = "Resting soldiers slowly recover from wounds."},
	{id = "hull", at = 2, cat = "VEHICLES", name = "Composite armor", max = 2, cost = 300, time = 28.0, desc = "Tanks take less damage and have 10% more health."},
	{id = "loader", at = 2, cat = "VEHICLES", name = "Autoloader", max = 2, cost = 280, time = 24.0, desc = "Tank gun reloads 7% faster and hits 10% harder."},
	{id = "airframe", at = 3, cat = "VEHICLES", name = "Armored airframe", max = 2, cost = 300, time = 26.0, desc = "Gunships have 10% more health and rearm faster."},
	{id = "walls", at = 0, cat = "BASE", name = "Reinforced walls", max = 2, cost = 250, time = 22.0, desc = "Buildings have 25% more health."},
	{id = "crews", at = 0, cat = "BASE", name = "Repair crews", max = 1, cost = 250, time = 20.0, desc = "Damaged buildings repair themselves."},
	{id = "convoys", at = 0, cat = "BASE", name = "Supply convoys", max = 3, cost = 300, time = 24.0, desc = "+12% supply income."},
	{id = "lines", at = 0, cat = "BASE", name = "Assembly lines", max = 2, cost = 260, time = 22.0, desc = "Units and buildings finish 15% faster."},
	{id = "towers", at = 0, cat = "BASE", name = "Tower rockets", max = 1, cost = 300, time = 24.0, desc = "Towers also fire guided rockets at vehicles."},
]

## Commander perks: one star each. Stars come from command XP (kills, captures).
const PERKS := [
	{id = "bounty", name = "Bounty", desc = "Every kill pays supply."},
	{id = "paradrop", name = "Paradrop", desc = "Unlocks F5: drop a squad anywhere."},
	{id = "repair", name = "Field repair", desc = "Unlocks F6: heal men, vehicles and buildings in an area."},
	{id = "barrage", name = "Heavy barrage", desc = "Artillery fires 18 shells instead of 10."},
	{id = "eagle", name = "Eagle eyes", desc = "All units see 25% further."},
	{id = "elite", name = "Elite recruits", desc = "New units arrive one rank higher."},
]
const XP_LEVELS := [50, 130, 250, 420, 640, 900]
const RANKS := ["Command 1", "Command 2", "Command 3", "Command 4", "Command 5", "Command 6", "Command 7"]     # in-battle level; career ranks live in core_service.gd

const POINT_BONUS := [
	{tag = "DEPOT", desc = "+18 supply every 5 s"},
	{tag = "RADIO", desc = "Support powers recharge 35% faster"},
	{tag = "FUEL", desc = "Vehicles 15% cheaper"},
]

static func find(id: String) -> Dictionary:
	for t in LIST:
		if t.id == id: return t
	return {}

static func cost(id: String, lvl: int) -> int:
	return int(int(find(id).cost) * (1.0 + 0.6 * lvl))
