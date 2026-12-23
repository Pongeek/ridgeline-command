class_name CoreSandbags
extends StaticBody3D
## OWNER: core agent. Field engineering: a short curved sandbag wall a squad builds (B key, costs supply).
## Breakable: blast() removes bags in a radius; hit_block() chips bags with heavy rounds.

var bags: Array = []     # [MeshInstance3D, CollisionShape3D, hp]

func build(center: Vector3, facing: Vector3) -> void:
	collision_layer = U.L_WORLD
	collision_mask = 0
	add_to_group("blastable")
	add_to_group("sandbags")
	var f := Vector3(facing.x, 0, facing.z).normalized()
	if f.length() < 0.1: f = Vector3.FORWARD
	var right := Vector3(-f.z, 0, f.x)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for row in 3:
		for i in 7:
			var x := (i - 3.0) * 0.82 + (0.41 if row % 2 == 1 else 0.0)
			if row % 2 == 1 and i == 6: continue
			var bend := -absf(x) * absf(x) * 0.09          # curve the wall around the squad
			var p := center + right * x + f * bend
			p.y = World.height(p.x, p.z) + 0.18 + row * 0.34
			var c := Color(0.52, 0.47, 0.34).lerp(Color(0.43, 0.39, 0.29), rng.randf())
			var mi := U.box(self, Vector3(0.8, 0.34, 0.5), Vector3.ZERO, c, 1.0)
			mi.position = p - center
			mi.rotation.y = atan2(f.x, f.z) + rng.randf_range(-0.08, 0.08)
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(0.8, 0.34, 0.5)
			cs.shape = bs
			cs.transform = mi.transform
			add_child(cs)
			bags.append([mi, cs, 60.0])
	global_position = center

## Explosion: remove bags in radius. Returns number removed.
func blast(pos: Vector3, radius: float, _power: float) -> int:
	var n := 0
	for b in bags:
		var mi: MeshInstance3D = b[0]
		if not mi.visible: continue
		if mi.global_position.distance_to(pos) < radius * 0.7:
			mi.visible = false
			(b[1] as CollisionShape3D).set_deferred("disabled", true)
			n += 1
	return n

## Bullet/shell hit on one bag. Sandbags stop rifle rounds; heavy rounds wear them down.
func hit_block(shape_idx: int, _point: Vector3, damage: float) -> bool:
	var owner_id := shape_find_owner(shape_idx)
	for b in bags:
		var cs: CollisionShape3D = b[1]
		if shape_owner_get_owner(owner_id) == cs:
			b[2] = float(b[2]) - damage * 0.25
			if float(b[2]) <= 0.0:
				(b[0] as MeshInstance3D).visible = false
				cs.set_deferred("disabled", true)
			break
	return true
