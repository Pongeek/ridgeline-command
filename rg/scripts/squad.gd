class_name Squad
extends RefCounted
## A group of soldiers that move and fight together.

static var _next := 1
var id := 0
var team := 0
var kind := 0                 # Defs.Buy of the squad type
var layout: Array = Defs.LAYOUTS[0]
var brain = null              # SquadBrain, made on first use
var members: Array = []        # Array of Soldier

func _init(t: int) -> void:
	id = _next; _next += 1
	team = t

func label() -> String:
	if kind == Defs.Buy.SPECIAL: return "%s %d" % [Nations.of(team).sf.name, id]
	return "%s %d" % [Defs.SQUAD_NAMES.get(kind, "Squad"), id]

func has_role(r: int) -> bool:
	for m in members:
		if is_instance_valid(m) and m.alive and m.role == r and not m.body.downed: return true
	return false

func alive_members() -> Array:
	return members.filter(func(s): return is_instance_valid(s) and s.alive)

func leader():
	var a := alive_members()
	return a[0] if a.size() > 0 else null
