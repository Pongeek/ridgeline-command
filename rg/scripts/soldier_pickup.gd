class_name WeaponPickup
extends RigidBody3D
## OWNER: soldier agent. A weapon lying on the ground (dropped when swapping, lootable with its ammo).
## Loot it like a body: `inventory.items()`, `inventory.take(id, to)`, `inventory.take_all(to)`.

const LIFE := 180.0

var inventory: Inventory
var life := LIFE

static func spawn(slot, pos: Vector3, vel := Vector3.ZERO) -> WeaponPickup:
	if U.root == null: return null
	var p := WeaponPickup.new()
	p.inventory = Inventory.new(p, null)
	var idx := 0
	if slot.w.cls == Defs.WClass.PISTOL: idx = Inventory.SLOT_SECONDARY
	elif slot.w.cls == Defs.WClass.LAUNCHER: idx = Inventory.SLOT_LAUNCHER
	p.inventory.slots[idx] = slot
	p.inventory.credits = 0
	U.root.add_child(p)
	p.global_position = pos
	p.linear_velocity = vel
	p.angular_velocity = Vector3(randf_range(-3, 3), randf_range(-3, 3), randf_range(-3, 3))
	return p

func _ready() -> void:
	collision_layer = U.L_DEBRIS
	collision_mask = U.L_WORLD | U.L_DEBRIS
	mass = 3.5
	add_to_group("lootable")
	var w: Defs.Weapon = null
	for s in inventory.slots:
		if s != null: w = s.w
	if w == null: return
	var d := SoldierMesh.weapon(w)
	var mi := SoldierMesh.instance(self, d.mesh, "metal")
	mi.position = Vector3(0, -0.03, -0.1)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.07, 0.12, maxf(0.3, d.muzzle.z - d.stock.z))
	cs.shape = bs
	cs.position = Vector3(0, 0.0, (d.muzzle.z + d.stock.z) * 0.5 - 0.1)
	add_child(cs)

func _physics_process(dt: float) -> void:
	life -= dt
	if life <= 0.0:
		queue_free()
		return
	if life < LIFE - 8.0 and not freeze and linear_velocity.length_squared() < 0.02:
		freeze = true

func is_lootable() -> bool:
	return inventory != null and not inventory.is_empty()

func on_inventory_changed() -> void:
	if inventory.weapon_list().is_empty():
		queue_free()

## Display name for loot UIs.
func loot_title() -> String:
	var l := inventory.weapon_list()
	return l[0].w.name if not l.is_empty() else "Gear"
