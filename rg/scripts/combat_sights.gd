class_name Sights
## Sights you can put on your guns (settings, or V while aiming on foot). Each weapon class remembers its own choice.

const LIST := [
	{id = "iron", name = "Iron sights", zoom = 1.15},
	{id = "dot", name = "Red dot", zoom = 1.35},
	{id = "holo", name = "Holo ring", zoom = 1.35},
	{id = "x3", name = "Scope 3x", zoom = 3.0},
	{id = "x6", name = "Scope 6x", zoom = 6.0},
	{id = "x10", name = "Scope 10x", zoom = 10.0},
]
const GUNS := {"RIFLE": ["iron", "dot", "holo", "x3"], "SMG": ["iron", "dot", "holo"], "MG": ["iron", "dot", "holo", "x3"], "MARKSMAN": ["dot", "x3", "x6", "x10"]}
const DEFAULT := {"RIFLE": "dot", "SMG": "holo", "MG": "dot", "MARKSMAN": "x6"}
const GUN_NAMES := {"RIFLE": "Rifles", "SMG": "Submachine guns", "MG": "Machine guns", "MARKSMAN": "Marksman rifles"}

static func group(w) -> String:
	if w == null: return ""
	match w.cls:
		Defs.WClass.RIFLE: return "RIFLE"
		Defs.WClass.SMG: return "SMG"
		Defs.WClass.MG: return "MG"
		Defs.WClass.MARKSMAN: return "MARKSMAN"
	return ""

static func get_def(id: String) -> Dictionary:
	for s in LIST:
		if s.id == id: return s
	return LIST[1]

static func chosen(g: String) -> String:
	if not GUNS.has(g): return ""
	var id := String(CoreSettings.sights.get(g, DEFAULT[g]))
	return id if id in GUNS[g] else DEFAULT[g]

static func of(w) -> String: return chosen(group(w))

static func fov(w) -> float:
	var id := of(w)
	if id == "": return w.ads_fov
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(35.0)) / float(get_def(id).zoom)))

static func is_scope(w) -> bool: return of(w) in ["x3", "x6", "x10"]

static func cycle(w) -> String:
	var g := group(w)
	if g == "": return ""
	var a: Array = GUNS[g]
	CoreSettings.sights[g] = a[(a.find(chosen(g)) + 1) % a.size()]
	CoreSettings.save_cfg()
	return get_def(CoreSettings.sights[g]).name
