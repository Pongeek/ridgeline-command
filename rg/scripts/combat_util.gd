class_name CU
## OWNER: combat agent. Safe, late-bound access to other owners' APIs (so a missing or renamed
## function in another file never breaks parsing of combat scripts), plus small shared helpers.

static var _world_script = null
static var _settings_script = null

static func _ws():
	if _world_script == null and World.I != null:
		_world_script = World.I.get_script()
	return _world_script

static func height(x: float, z: float, fallback := 0.0) -> float:
	if World.I == null: return fallback
	return World.height(x, z)

static func normal_at(x: float, z: float) -> Vector3:
	if World.I == null: return Vector3.UP
	return World.normal_at(x, z)

static func surface_y(x: float, z: float, fallback := 0.0) -> float:
	if World.I == null: return fallback
	if World.I.has_method("surface_y"): return float(World.I.call("surface_y", x, z))
	return World.height(x, z)

static func water_y() -> float:
	var s = _ws()
	if s != null:
		var v = s.get("WATER_Y")
		if v != null: return float(v)
	return -1000.0

static func is_water(x: float, z: float) -> bool:
	if World.I == null or not World.I.has_method("is_water"): return false
	return bool(World.I.call("is_water", x, z))

## Surface name of a ray hit: collider meta "surface", Building.surface_of(shape), or terrain/water guesses.
static func surface_of(hit: Dictionary) -> String:
	var col = hit.get("collider")
	if col == null or not is_instance_valid(col): return "dirt"
	if col.has_method("surface_of"):
		var s = col.call("surface_of", int(hit.get("shape", 0)), hit.get("position", Vector3.ZERO))
		if s is String and s != "": return s
	if col.has_meta("surface"): return str(col.get_meta("surface"))
	var p: Vector3 = hit.get("position", Vector3.ZERO)
	if col is Unit: return "metal"
	if col is RigidBody3D: return "stone"
	if World.I != null and absf(p.y - World.height(p.x, p.z)) < 0.4: return "dirt"
	return "stone"

## CoreSettings static var (sensitivity, fov, volume) without a hard dependency.
static func setting(nm: String, def):
	if _settings_script == null:
		if ResourceLoader.exists("res://scripts/core_settings.gd"):
			_settings_script = load("res://scripts/core_settings.gd")
		else:
			_settings_script = false
	if _settings_script is Script:
		var v = _settings_script.get(nm)
		if v != null: return v
	return def

## Read a property from an object or dictionary trying several names.
static func prop(o, names: Array, def = null):
	if o == null: return def
	if o is Object and not is_instance_valid(o): return def
	for n in names:
		var v = o.get(n)
		if v != null: return v
	return def

static func call_if(o, m: String, args: Array = []):
	if o == null or not (o is Object) or not is_instance_valid(o) or not o.has_method(m): return null
	return o.callv(m, args)

static func is_soldier(u) -> bool:
	return u != null and is_instance_valid(u) and u is Unit and u.kind == Unit.Kind.SOLDIER

static func closest_on_segment(a: Vector3, b: Vector3, p: Vector3) -> Vector3:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-8: return a
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return a + ab * t
