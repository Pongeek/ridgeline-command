class_name Config
## Game numbers live in res://config/*.json (weapons, units, battle), not in code.
## A "config" folder next to the game's .exe overrides them: only the values written there change, the rest stays.
static var _d := {}

static func file(name: String) -> Dictionary:
	if _d.has(name): return _d[name]
	var d := _read("res://config/%s.json" % name)
	if not OS.has_feature("editor"): _merge(d, _read(OS.get_executable_path().get_base_dir().path_join("config/%s.json" % name)), name)
	_d[name] = d
	return d

static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var j := JSON.new()
	if j.parse(FileAccess.get_file_as_string(path)) != OK:
		push_warning("%s line %d: %s. The file is ignored." % [path, j.get_error_line(), j.get_error_message()])
		return {}
	return j.data if j.data is Dictionary else {}

static func _merge(a: Dictionary, b: Dictionary, where: String) -> void:
	for k in b:
		if not a.has(k): push_warning("config %s: \"%s\" is not a known value" % [where, k])
		elif a[k] is Dictionary and b[k] is Dictionary: _merge(a[k], b[k], where + "/" + str(k))
		elif typeof(a[k]) != typeof(b[k]) or (a[k] is Array and a[k].size() != b[k].size()): push_warning("config %s: \"%s\" has the wrong form" % [where, k])
		else: a[k] = b[k]

static func sect(f: String, s: String) -> Dictionary: return file(f).get(s, {})
static func num(f: String, s: String, k: String, or_else: float) -> float: return float(sect(f, s).get(k, or_else))
static func list(f: String, s: String, k: String, or_else: Array) -> Array: return sect(f, s).get(k, or_else)
