class_name Voice
extends Node
## Soldiers shout what they see and do. Every man keeps his own voice (one of two speakers, own pitch), nobody talks over
## himself, one team does not repeat the same shout at once, and only a few voices near the listener play at a time.

static var I: Voice
const TAKES := {contact = 4, tank = 2, heli = 2, sniper = 1, reload = 3, grenade = 2, incoming = 1, down = 3, hit = 2, kill = 3,
	suppressed = 2, moving = 3, attack = 3, follow = 2, hold = 2, building = 2, clear = 2}
## Bigger number = may interrupt nothing but plays even when the street is loud.
const URGENT := {incoming = 2, tank = 2, heli = 2, contact = 1, down = 1, sniper = 1, grenade = 1}
const POOL := 7
const REACH := 75.0
var _pool: Array[AudioStreamPlayer3D] = []
var _team_t := {}                # "team|id" -> time it may be said again
var _man_t := {}                 # soldier instance id -> time he may speak again
var _last := {}
var _now := 0.0
var said := {}                   # counters, for tests

func _init() -> void:
	I = self
	if AudioServer.get_bus_index("Voice") < 0:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, "Voice")
	apply_volume()

static func apply_volume() -> void:
	var b := AudioServer.get_bus_index("Voice")
	if b >= 0: AudioServer.set_bus_volume_db(b, linear_to_db(maxf(CoreSettings.voices, 0.0001)))

func _ready() -> void:
	for i in POOL:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 9.0
		p.max_distance = 95.0
		p.max_db = 2.0
		p.attenuation_filter_cutoff_hz = 6000.0
		p.bus = "Voice"
		add_child(p)
		_pool.append(p)

func _process(dt: float) -> void: _now += dt / maxf(Engine.time_scale, 0.05)

static func clip(n: String) -> AudioStream:
	var f := "res://audio/voice/%s.wav" % n
	return load(f) if ResourceLoader.exists(f) else null

## s = who shouts, id = what. chance skips some so squads do not chatter all the time.
static func shout(s, id: String, chance := 1.0) -> void:
	if I != null and TAKES.has(id) and (chance >= 1.0 or randf() < chance): I._shout(s, id)

func _shout(s, id: String) -> void:
	if s == null or not is_instance_valid(s) or not s.is_inside_tree(): return
	var key := "%d|%s" % [s.team, id]
	var urgent: int = URGENT.get(id, 0)
	if _now < float(_team_t.get(key, 0.0)) or _now < float(_man_t.get(s.get_instance_id(), 0.0)): return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var d := cam.global_position.distance_to(s.global_position)
	var high := clampf((cam.global_position.y - s.global_position.y) / 60.0, 0.0, 2.5)      # from the command view you hear further down
	if d > REACH * (1.0 + high): return
	var free: AudioStreamPlayer3D = null
	var busy := 0
	for p in _pool:
		if p.playing: busy += 1
		elif free == null: free = p
	if free == null or busy >= 3 + urgent * 2: return
	_team_t[key] = _now + ([5.0, 3.5, 2.5][urgent] as float)
	_man_t[s.get_instance_id()] = _now + 2.6
	if _man_t.size() > 300: _man_t.clear()
	said[id] = int(said.get(id, 0)) + 1
	var who := hash(s.get_instance_id())
	var take := randi() % int(TAKES[id])
	if take == int(_last.get(key, -1)): take = (take + 1) % int(TAKES[id])
	_last[key] = take
	free.stream = clip("%s_%d_%d" % [id, take, (who >> 3) & 1 if (who & 7) == 0 else 0])
	free.pitch_scale = 0.9 + float(who % 97) / 97.0 * 0.24 + randf_range(-0.02, 0.02)
	free.volume_db = (1.0 if urgent > 0 else -2.0) - (5.0 if s.team != Game.I.player_team else 0.0)
	free.unit_size = 9.0 + 14.0 * high
	free.max_distance = 95.0 * (1.0 + high)
	free.global_position = s.global_position + Vector3(0, 1.6, 0)
	free.play()
