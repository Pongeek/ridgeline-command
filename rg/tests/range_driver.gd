extends Node
## A real battle, both sides busy. How far away are they when they shoot, and does the new behaviour happen?
var d := {}
var seen := {}
var last := {}
func _ready() -> void:
	seed(7)
	Campaign.pending = {mission = -1, diff = 2}
	get_tree().root.add_child.call_deferred(load("res://main.tscn").instantiate())
	while Game.I == null or not Game.I.started: await get_tree().physics_frame
	var g := Game.I
	g.supply = [4000, 4000]
	var o := World.ground2(World.POINTS[1])
	for t in 2:
		var b := g.base_forward(0) * (1 - 2 * t)
		for i in 4:
			var p := o - b * 85.0 + b.cross(Vector3.UP) * (i - 1.5) * 18.0
			CoreOrders.move_group(g.spawn_squad(t, Game.ground_at(p.x, p.z), [0, 3, 0, 4][i]).members, o + b * 20.0, false, true)
		g.spawn_tank(t, Game.ground_at((o - b * 110.0).x, (o - b * 110.0).z), Defs.Buy.TANK).order_move(o)
	var n := 0
	for f in 60 * 75:
		await get_tree().physics_frame
		if f % 4 != 0: continue
		for u in g.units:
			if not is_instance_valid(u) or not u.alive or u.kind != Unit.Kind.SOLDIER or u.vehicle != null: continue
			if u.tac != "": seen[u.tac] = int(seen.get(u.tac, 0)) + 1
			if u._blocked: seen["held fire, friend in the way"] = int(seen.get("held fire, friend in the way", 0)) + 1
			var had: int = last.get(u, u.shots_fired)
			last[u] = u.shots_fired
			if u.shots_fired <= had: continue
			if u._los and u.target != null and is_instance_valid(u.target):
				var w = u.current_weapon()
				var k: String = w.w.name if w != null else "?"
				if not d.has(k): d[k] = []
				d[k].append(u.global_position.distance_to(u.target.global_position))
			elif u._seen_t > g.time - 8.0: seen["covering fire"] = int(seen.get("covering fire", 0)) + 1
	var all: Array = []
	for k in d:
		var a: Array = d[k]; a.sort(); all.append_array(a)
		print("  %-22s shots at %3.0f m usually, longest %3.0f m  (%d)" % [k, a[a.size() / 2], a[-1], a.size()])
	all.sort()
	print("  everyone: half inside %.0f m, 95%% inside %.0f m, losses %s, behaviour %s" % [all[all.size() / 2], all[int(all.size() * 0.95)], g.losses, seen])
	print("range_test: done"); get_tree().quit()
