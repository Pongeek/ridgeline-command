class_name HitInfo
extends RefCounted
## One hit on a unit: a bullet, a shell or a blast.

enum Part { HEAD, THORAX, STOMACH, LARM, RARM, LLEG, RLEG, NONE }

var point := Vector3.ZERO
var dir := Vector3.FORWARD
var normal := Vector3.UP
var damage := 0.0
var pen := 0.0                 # body armor penetration (0..60)
var vehicle_pen := 0.0         # mm vs vehicle armor
var part := Part.NONE
var explosive := false
var weapon = null              # Defs.Weapon or null
var source = null              # Unit or null (who fired)
var team := -1                 # team of the shooter

static func make(p: Vector3, d: Vector3, dmg: float, src = null) -> HitInfo:
	var h := HitInfo.new()
	h.point = p; h.dir = d; h.damage = dmg; h.source = src
	if src != null: h.team = src.team
	return h
