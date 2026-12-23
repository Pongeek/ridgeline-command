class_name Defs
## Weapons, roles, costs and team colors.

enum WClass { RIFLE, MARKSMAN, MG, SMG, PISTOL, LAUNCHER, TANK_GUN, TANK_MG, HELI_GUN, HELI_ROCKETS, SHOTGUN, FLAMER, GL }
enum Ammo { BULLET, AP, HE, ROCKET }
enum Snd { RIFLE, MARKSMAN, MG, SMG, PISTOL, CANNON, ROCKET, EXPLOSION, BIG_EXPLOSION, HELI_GUN, CRACK, IMPACT, CLICK, RELOAD, GRENADE, DEBRIS, STEP, HIT_FLESH }
enum Role { LEADER, RIFLEMAN, GUNNER, MARKSMAN, ANTITANK, MEDIC, ENGINEER, SNIPER, SPOTTER, FLAMER, MORTAR, GRENADIER, BREACHER, RADIO }
enum Buy { SQUAD, TANK, GUNSHIP, ASSAULT, RECON, ENGINEERS, HEAVY, JEEP, APC, SPECIAL }
enum Power { ARTILLERY, AIRSTRIKE, SMOKE, RECON, PARADROP, REPAIR, SIGNATURE }

class Weapon:
	var name := ""
	var cls := 0
	var ammo := 0
	var damage := 45.0
	var pen := 30.0          # vs body armor class (0..60)
	var velocity := 880.0
	var rpm := 650.0
	var mag := 30
	var spare := 5
	var auto := true
	var reload := 2.6
	var recoil_up := 1.1
	var recoil_side := 0.45
	var spread_hip := 2.2
	var spread_ads := 0.12
	var ai_spread := 1.4
	var ads_fov := 50.0
	var ads_time := 0.22
	var range_m := 300.0
	var tracer_every := 4
	var tracer_color := Color(1.0, 0.78, 0.45)
	var sound := 0
	var ex_radius := 0.0
	var ex_damage := 0.0
	var vehicle_pen := 0.0
	var gravity := 9.81
	var weight := 1.0
	var pellets := 1

	var engage := 85.0       # AI opens fire inside this distance (m)

	## From config/weapons.json: names for class, ammo and sound, "#rrggbb" for the tracer.
	static func load_from(id: String) -> Weapon:
		var w := Weapon.new()
		var d: Dictionary = Config.sect("weapons", id)
		if d.is_empty(): push_error("config/weapons.json has no \"%s\"" % id)
		for k in d:
			var v = d[k]
			match k:
				"cls": v = WClass.get(v, 0)
				"ammo": v = Ammo.get(v, 0)
				"sound": v = Snd.get(v, -1) if v is String else int(v)
				"tracer_color": v = Color(str(v))
			if not k in w: push_warning("weapons/%s: \"%s\" is not a known value" % [id, k]); continue
			w.set(k, type_convert(v, typeof(w.get(k))))
		return w

	static func make(d: Dictionary) -> Weapon:
		var w := Weapon.new()
		for k in d: w.set(k, d[k])
		return w

static var CARBINE := Weapon.load_from("carbine")
static var BATTLE_RIFLE := Weapon.load_from("battle_rifle")
static var MARKSMAN := Weapon.load_from("marksman")
static var MACHINE_GUN := Weapon.load_from("machine_gun")
static var SMG := Weapon.load_from("smg")
static var PISTOL := Weapon.load_from("pistol")
static var LAUNCHER := Weapon.load_from("launcher")
static var TANK_AP := Weapon.load_from("tank_ap")
static var TANK_HE := Weapon.load_from("tank_he")
static var TANK_MG := Weapon.load_from("tank_mg")
static var HMG := Weapon.load_from("hmg")
static var AUTOCANNON := Weapon.load_from("autocannon")
static var HELI_GUN := Weapon.load_from("heli_gun")
static var HELI_ROCKETS := Weapon.load_from("heli_rockets")

static var SNIPER_RIFLE := Weapon.load_from("sniper_rifle")
static var SHOTGUN := Weapon.load_from("shotgun")
static var FLAMETHROWER := Weapon.load_from("flamethrower")
static var GRENADE_LAUNCHER := Weapon.load_from("grenade_launcher")
static var MORTAR_TUBE := Weapon.load_from("mortar_tube")

const LAYOUTS := {
	0: [Role.LEADER, Role.RIFLEMAN, Role.GUNNER, Role.MARKSMAN, Role.ANTITANK, Role.MEDIC],
	3: [Role.LEADER, Role.BREACHER, Role.BREACHER, Role.FLAMER, Role.GRENADIER, Role.MEDIC],
	4: [Role.SPOTTER, Role.SNIPER, Role.RADIO, Role.MARKSMAN],
	5: [Role.ENGINEER, Role.ENGINEER, Role.ENGINEER, Role.ANTITANK],
	9: [Role.LEADER, Role.BREACHER, Role.BREACHER, Role.GUNNER, Role.MARKSMAN, Role.MEDIC],   # special forces: Nations.layout()
	6: [Role.LEADER, Role.MORTAR, Role.MORTAR, Role.GUNNER, Role.GUNNER, Role.ANTITANK],
}
const SQUAD_NAMES := {0: "Squad", 3: "Assault", 4: "Recon", 5: "Engineers", 6: "Heavy", 9: "Special"}
static func is_squad(k: int) -> bool: return LAYOUTS.has(k)

const SQUAD_LAYOUT := [Role.LEADER, Role.RIFLEMAN, Role.GUNNER, Role.MARKSMAN, Role.ANTITANK, Role.MEDIC]

static func role_name(r: int) -> String:
	match r:
		Role.LEADER: return "Squad leader"
		Role.RIFLEMAN: return "Rifleman"
		Role.GUNNER: return "Machine gunner"
		Role.MARKSMAN: return "Marksman"
		Role.ANTITANK: return "AT soldier"
		Role.ENGINEER: return "Engineer"
		Role.SNIPER: return "Sniper"
		Role.SPOTTER: return "Spotter"
		Role.FLAMER: return "Flamethrower"
		Role.MORTAR: return "Mortarman"
		Role.GRENADIER: return "Grenadier"
		Role.BREACHER: return "Breacher"
		Role.RADIO: return "Radio operator"
	return "Medic"

static func primary(r: int) -> Weapon:
	match r:
		Role.LEADER: return BATTLE_RIFLE
		Role.GUNNER: return MACHINE_GUN
		Role.MARKSMAN: return MARKSMAN
		Role.MEDIC, Role.ENGINEER, Role.SPOTTER, Role.MORTAR: return SMG
		Role.SNIPER: return SNIPER_RIFLE
		Role.FLAMER: return FLAMETHROWER
		Role.BREACHER: return SHOTGUN
	return CARBINE

static func buy_cost(k: int) -> int: return int(Config.list("units", "buy", "cost", [])[k])
static func buy_name(k: int) -> String: return Config.list("units", "buy", "names", [])[k]
static func power_cost(k: int) -> int: return int(Config.list("battle", "powers", "cost", [])[k])
static func power_cooldown(k: int) -> float: return Config.list("battle", "powers", "cooldown", [])[k]
static func power_name(k: int) -> String: return Config.list("battle", "powers", "names", [])[k]

## Filled in by Nations.apply()
static var TEAM_MAIN := [Color(0.31, 0.55, 1.0), Color(1.0, 0.36, 0.24)]
static var TEAM_UNIFORM := [Color(0.22, 0.32, 0.43), Color(0.50, 0.29, 0.20)]
static var TEAM_UNIFORM_DARK := [Color(0.14, 0.20, 0.29), Color(0.32, 0.17, 0.12)]
static var TEAM_VEHICLE := [Color(0.27, 0.35, 0.40), Color(0.54, 0.37, 0.26)]
static var TEAM_NAMES := ["Blue", "Red"]
