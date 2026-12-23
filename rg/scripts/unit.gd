class_name Unit
extends CharacterBody3D
## Base for every unit: soldier, tank, gunship, structure.
## Facing convention: a unit's model faces local +Z; yaw 0 = world +Z (see U.dir_yaw).

signal died(u)

enum Kind { SOLDIER, TANK, HELI, STRUCTURE }

var kind := Kind.SOLDIER
var team := 0
var alive := true
var possessed := false          # the player is riding it
var selected := false
var spotted := false            # visible to the enemy team (fog of war)
var spotted_t := 0.0
var title := "Unit"
var squad: Squad = null
var vehicle = null              # Heli this unit rides inside, or null
var target = null               # Unit to shoot at
var move_goal := Vector3.ZERO
var has_goal := false
var rank := 0                   # veterancy 0..3
var kills := 0
var last_attacker = null          # Unit that last hurt this one (kill credit)
var ring: MeshInstance3D
var boost_until := 0.0          # battle time: faster and tougher (rally, armoured charge)
var hide_until := 0.0           # cannot be spotted (vanish)
var stun_until := 0.0           # electronics out (blackout)
func boosted() -> bool: return boost_until > 0.0 and Game.I != null and Game.I.time < boost_until
func stunned() -> bool: return stun_until > 0.0 and Game.I != null and Game.I.time < stun_until

## Alive, on the field and not sitting inside a vehicle.
func is_active() -> bool: return alive and vehicle == null

## Where to aim when shooting at this unit.
func aim_point() -> Vector3: return global_position + Vector3(0, 1.2, 0)

## Radius of the unit on the ground, for picking and spacing.
func radius() -> float: return 0.6

# ---------- damage (override) ----------
func take_hit(_h: HitInfo) -> void: pass
func apply_blast(_pos: Vector3, _radius: float, _damage: float, _src) -> void: pass

func die() -> void:
	if not alive: return
	alive = false
	set_selected(false)
	died.emit(self)
	if Game.I != null: Game.I.on_unit_died(self)

# ---------- orders (override) ----------
func order_move(p: Vector3) -> void:
	move_goal = p; has_goal = true; target = null
func order_attack(u) -> void: target = u
func order_stop() -> void: has_goal = false; target = null

# ---------- player riding (override) ----------
func on_possess() -> void: pass
func on_release() -> void: pass

# ---------- selection ring ----------
func set_selected(b: bool) -> void:
	selected = b
	if ring == null and b:
		ring = MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = radius() * 1.25
		t.outer_radius = radius() * 1.25 + 0.12
		t.rings = 24
		ring.mesh = t
		ring.material_override = U.glow(Defs.TEAM_MAIN[team], 2.0)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ring)
		ring.position = Vector3(0, 0.1, 0)
	if ring != null: ring.visible = b and not possessed

## A shot passed close by (Ballistics calls this). Soldiers override to add suppression.
func on_near_miss(_from_pos: Vector3, _shooter) -> void: pass
