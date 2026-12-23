class_name Explode
## OWNER: world agent. Explosions and world damage, shared by everyone.

## Big blast: damages units (Unit.apply_blast), breaks blocks, props and trees, pushes debris and ragdolls,
## digs a crater and calls FX. radius = lethal/effect radius (m), damage = peak damage.
## safe_team: units of this team are not hurt, except src itself. Units' own weapons pass their team;
## support strikes, barrels and burning wrecks leave it at -1 and hurt everybody.
static func blast(pos: Vector3, radius: float, damage: float, src = null, crater := true, safe_team := -1) -> void:
	radius = maxf(radius, 0.5)
	# units
	if Game.I != null:
		for u in UnitGrid.near(pos, radius * 1.35 + 14.0):
			if not is_instance_valid(u) or not u.alive: continue
			if safe_team >= 0 and u.team == safe_team and u != src: continue
			var reach: float = radius * 1.35 + u.radius()
			if (u.aim_point() as Vector3).distance_to(pos) < reach or u.global_position.distance_to(pos) < reach:
				u.apply_blast(pos, radius, damage, src)
	if Life.I != null: Life.I.blast(pos, radius)
	var w := World.I
	var in_water := w != null and pos.y < World.WATER_Y + 0.3 and World.is_water(pos.x, pos.z)
	# blocks
	var br := clampf(radius * 0.22 + damage / 350.0, 0.5, 5.5)
	var power := damage * 1.5
	if w != null:
		for b in w.buildings_near(pos, br + 1.0):
			(b as Building).blast(pos, br, power)
	# trees
	if w != null:
		for t in w.trees_near(pos, radius * 0.55 + damage / 200.0):
			var tr := t as TreeProp
			var d := U.flat(tr.global_position - pos).length()
			if damage >= 120.0 or d < 1.5: tr.knock(pos, damage * (1.2 - d / maxf(radius, 1.0)))
	# props (fences, crates, barrels...)
	if WorldProps.I != null: WorldProps.I.blast(pos, radius * 0.55 + 0.8)
	# other destructible nodes (e.g. player-built sandbags) join group "blastable" with blast(pos, radius, power)
	if U.root != null and U.root.is_inside_tree():
		for n in U.root.get_tree().get_nodes_in_group("blastable"):
			if n is Node3D and n.has_method("blast") and (n as Node3D).global_position.distance_to(pos) < br + 4.0:
				n.call("blast", pos, br, power)
	# push loose rigid bodies (debris, ragdolls, fallen trees)
	if U.space != null:
		var seen := {}
		for hit in U.sphere_query(pos, radius * 1.4, U.L_DEBRIS, false, 64):
			var c = hit.get("collider")
			if c is RigidBody3D and not seen.has(c):
				seen[c] = true
				var rb := c as RigidBody3D
				var dir: Vector3 = rb.global_position - pos
				var d2 := maxf(dir.length(), 0.3)
				var k := clampf(1.0 - d2 / (radius * 1.4), 0.0, 1.0)
				var imp := dir.normalized() * damage * 0.25 * k * clampf(rb.mass / 30.0, 0.3, 12.0) + Vector3.UP * damage * 0.12 * k * clampf(rb.mass / 30.0, 0.3, 12.0)
				rb.apply_impulse(imp, Vector3(randf_range(-0.2, 0.2), randf_range(-0.2, 0.2), randf_range(-0.2, 0.2)))
	# crater
	if crater and w != null and not in_water:
		var gy := World.height(pos.x, pos.z)
		if pos.y - gy < radius * 0.35 + 0.6:
			var cr := clampf(radius * 0.42 + damage / 600.0, 0.8, 7.0)
			var depth := clampf(damage / 190.0, 0.4, 3.2) * (1.0 - clampf((pos.y - gy) / (radius * 0.35 + 0.6), 0.0, 0.9))
			w.crater(Vector3(pos.x, gy, pos.z), cr, depth)
			if FX.I != null: FX.I.decal(Vector3(pos.x, gy + 0.05, pos.z), World.normal_at(pos.x, pos.z), "scorch")
	if FX.I != null:
		FX.I.explosion(pos, radius)
		if in_water: FX.I.impact(Vector3(pos.x, World.WATER_Y, pos.z), Vector3.UP, "water")

## A bullet or shell hit a world collider (a U.ray result). Returns true if the shot stops (false = it goes on).
## Damage only: chips building blocks, breaks props, knocks trees with heavy rounds. Ballistics draws the impact
## FX/decals itself (use surface_of / meta "surface" for the surface name).
static func hit_world(hit: Dictionary, damage: float, dir: Vector3) -> bool:
	if hit.is_empty(): return true
	var c = hit.get("collider")
	var p: Vector3 = hit.get("position", Vector3.ZERO)
	var shape: int = hit.get("shape", -1)
	if dir.length_squared() > 1e-6: dir = dir.normalized()
	if c is Building:
		return (c as Building).hit_block(shape, p, damage, dir)
	if c is TreeProp:
		if damage >= 200.0: (c as TreeProp).knock(p - dir * 2.0, damage)
		return true
	if c is WorldProps:
		(c as WorldProps).hit(p, damage)
		return true
	if c is Object and c.has_method("hit_block"):
		return bool(c.call("hit_block", shape, p, damage))
	return true

## Surface name ("dirt", "stone", "wood", "metal", "water") of a world hit, for FX.
static func surface_of_hit(hit: Dictionary) -> String:
	if hit.is_empty(): return "dirt"
	var c = hit.get("collider")
	var p: Vector3 = hit.get("position", Vector3.ZERO)
	if World.I != null and p.y < World.WATER_Y + 0.05 and World.is_water(p.x, p.z): return "water"
	if c is Object and c.has_method("surface_of"): return String(c.call("surface_of", hit.get("shape", -1), p))
	if c is Node and (c as Node).has_meta("terrain"):
		var n: Vector3 = hit.get("normal", Vector3.UP)
		if n.y < 0.6: return "stone"
		if World.I != null:
			var k := World.I.surf[WorldLayout._k(p.x, p.z)]
			if k == World.G_ROCK or k == World.G_PAVED or k == World.G_BASE: return "stone"
		return "dirt"
	if c is Node and (c as Node).has_meta("surface"): return String((c as Node).get_meta("surface"))
	return "stone"
