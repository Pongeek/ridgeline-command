class_name CoreSettings
## OWNER: core agent. Player settings, saved to user://settings.cfg. Read these anywhere (static).

const PATH := "user://settings.cfg"
const QUALITY_NAMES := ["Low", "High", "Ultra"]
const TIME_NAMES := ["Noon", "Golden hour", "Dusk", "Overcast", "Night"]
const WEATHER_NAMES := ["Sunny", "Rain", "Thunderstorm", "Snow", "Hurricane", "Desert", "Sandstorm"]
static var weather := 0
static var mission_weather := -1
static func sky() -> int: return mission_weather if mission_weather >= 0 else weather

static var sensitivity := 1.0      # multiplier on raw mouse pixels (1.0 = 1:1 feel)
static var fov := 75.0             # first-person field of view (degrees, vertical)
static var volume := 0.8           # master volume 0..1
static var voices := 0.9           # shouts and radio 0..1
static var quality := 1            # 0 Low, 1 High, 2 Ultra
static var time_of_day := 1        # 0 noon, 1 golden hour, 2 dusk
static var mission_tod := -1        # campaign missions bring their own time of day
static func tod() -> int: return mission_tod if mission_tod >= 0 else time_of_day
static var edge_pan := false
static var show_fps := true
static var invert_tilt := false
static var battle_len := 1          # 0 quick, 1 full, 2 long war
const LEN_NAMES := ["Quick (about 10 min)", "Full (about 25 min)", "Long war (45 min and up)"]
const LEN_MULT := [1.0, 2.5, 5.0]
static var nation := "usa"          # the country you lead
static var foe := "russia"           # skirmish enemy
static var gear := 0                 # Nations.SETS index
# aiming and feel
const CROSS_NAMES := ["Cross", "Dot", "Circle", "T shape", "Chevron", "Off"]
const CROSS_COLS := [Color(1, 1, 1), Color(0.35, 1.0, 0.45), Color(0.3, 0.95, 1.0), Color(1.0, 0.85, 0.25), Color(1.0, 0.3, 0.25), Color(1.0, 0.45, 0.95)]
const CROSS_COL_NAMES := ["White", "Green", "Cyan", "Yellow", "Red", "Pink"]
static var sights := {}              # weapon group -> sight id
static var cross := 0
static var cross_col := 0
static var cross_size := 1.0
static var cross_dyn := true         # opens up with spread
static var hit_stop := true
static var shake := 0.7
static var bob := 0.8                # head movement when walking and running
static var blast_shake := 0.6        # how hard explosions shake the view
static var aim_shake := 0.2          # share of all shaking that is left while aiming
static var blast_flash := 0.6        # white flash and blur after a close explosion
static var gun_kick := 1.0           # how far the view jumps when you fire
static var sway := 0.8               # how much the aim drifts
static var lens := 1.0               # blur and colour edges while aiming
const COMFORT := ["shake", "bob", "blast_shake", "aim_shake", "blast_flash", "gun_kick", "sway", "lens"]
## Ready-made camera feels: values in the order of COMFORT.
const FEELS := {"Steady": [0.2, 0.0, 0.1, 0.0, 0.15, 0.7, 0.4, 0.4], "Normal": [0.7, 0.8, 0.6, 0.2, 0.6, 1.0, 0.8, 1.0], "Intense": [1.2, 1.2, 1.3, 0.7, 1.0, 1.2, 1.2, 1.2]}
static func set_feel(n: String) -> void:
	for i in COMFORT.size(): (CoreSettings as GDScript).set(COMFORT[i], FEELS[n][i])
	save_cfg()
static var reflections := true
static var gi := 1                   # 0 off, 1 SDFGI (large, soft), 2 voxel GI (sharp, around the fight)
const GI_NAMES := ["Off", "Wide (SDFGI)", "Voxel GI"]
static var _loaded := false

static func load_cfg() -> void:
	if _loaded: return
	_loaded = true
	var c := ConfigFile.new()
	if c.load(PATH) != OK: return
	sensitivity = float(c.get_value("input", "sensitivity", sensitivity))
	fov = float(c.get_value("video", "fov", fov))
	volume = float(c.get_value("audio", "volume", volume))
	voices = float(c.get_value("audio", "voices", voices))
	quality = int(c.get_value("video", "quality", quality))
	time_of_day = int(c.get_value("video", "time_of_day", time_of_day))
	weather = clampi(int(c.get_value("video", "weather", weather)), 0, 6)
	sights = c.get_value("aim", "sights", {})
	cross = clampi(int(c.get_value("aim", "cross", cross)), 0, CROSS_NAMES.size() - 1)
	cross_col = clampi(int(c.get_value("aim", "cross_col", cross_col)), 0, CROSS_COLS.size() - 1)
	cross_size = float(c.get_value("aim", "cross_size", cross_size))
	cross_dyn = bool(c.get_value("aim", "cross_dyn", cross_dyn))
	hit_stop = bool(c.get_value("aim", "hit_stop", hit_stop))
	for k in COMFORT: (CoreSettings as GDScript).set(k, float(c.get_value("camera", k, (CoreSettings as GDScript).get(k))))
	reflections = bool(c.get_value("video", "reflections", reflections))
	gi = clampi(int(c.get_value("video", "gi", gi)), 0, 2)
	edge_pan = bool(c.get_value("input", "edge_pan", edge_pan))
	show_fps = bool(c.get_value("video", "show_fps", show_fps))
	battle_len = clampi(int(c.get_value("game", "battle_len", battle_len)), 0, 2)
	nation = String(c.get_value("game", "nation", nation))
	foe = String(c.get_value("game", "foe", foe))
	gear = int(c.get_value("game", "gear", gear))
	invert_tilt = bool(c.get_value("input", "invert_tilt", invert_tilt))

static func save_cfg() -> void:
	var c := ConfigFile.new()
	c.set_value("input", "sensitivity", sensitivity)
	c.set_value("input", "edge_pan", edge_pan)
	c.set_value("input", "invert_tilt", invert_tilt)
	c.set_value("video", "fov", fov)
	c.set_value("video", "quality", quality)
	c.set_value("video", "time_of_day", time_of_day)
	c.set_value("video", "show_fps", show_fps)
	c.set_value("video", "weather", weather)
	c.set_value("audio", "volume", volume)
	c.set_value("audio", "voices", voices)
	c.set_value("game", "battle_len", battle_len)
	c.set_value("game", "nation", nation)
	c.set_value("game", "foe", foe)
	c.set_value("game", "gear", gear)
	for k in ["sights", "cross", "cross_col", "cross_size", "cross_dyn", "hit_stop"]: c.set_value("aim", k, (CoreSettings as GDScript).get(k))
	c.set_value("video", "reflections", reflections)
	for k in COMFORT: c.set_value("camera", k, (CoreSettings as GDScript).get(k))
	c.set_value("video", "gi", gi)
	c.save(PATH)

static func apply_volume() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(0, volume <= 0.001)
