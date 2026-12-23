extends Node
## (driver for soldier_nav.gd) Walks soldiers across the real map and logs where they get stuck.

var main: Node
var frame := 0
var t := 0.0
var probes: Array = []
const CASES := [[Vector3(-109, 0, 163), Vector3(-240, 0, 40)], [Vector3(-14, 0, 270), Vector3(1, 0, 6)],
	[Vector3(45, 0, 189), Vector3(227, 0, -34)], [Vector3(140, 0, 63), Vector3(237, 0, -43)], [Vector3(-3, 0, 74), Vector3(8, 0, 6)]]

func _ready() -> void:
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)

func _process(dt: float) -> void:
	frame += 1
	if Game.I == null or World.I == null: return
	if frame == 20:
		HUD.I.start_battle_from_menu(-1, 2)
	if frame == 40:
		Engine.time_scale = 4.0
		for c in CASES:
			var sq := Squad.new(0)
			var p: Vector3 = c[0]
			p.y = World.surface_y(p.x, p.z) + 0.1
			var s := Soldier.spawn(0, Defs.Role.RIFLEMAN, sq, p, Game.I.get("units_root") if Game.I.get("units_root") != null else main)
			s.global_position = p
			var g: Vector3 = c[1]
			g.y = World.surface_y(g.x, g.z)
			s.order_move_exact(g)
			probes.append({s = s, goal = g, last = p})
	if frame > 40:
		t += dt
		if fmod(t, 6.0) < dt:
			for i in probes.size():
				var e: Dictionary = probes[i]
				var s = e.s
				if not is_instance_valid(s) or not s.alive:
					print("[nav] %d dead" % i)
					continue
				print("[nav] t=%.0f #%d mg=%s ng=%s ok=%d pos=%s goal_d=%.0f moved=%.1f nav=%s route=%d/%d stuck=%d task=%s tgt=%s supp=%.2f stance=%d wish=%s cover=%s floor=%s" % [t, i, str(s.move_goal.snapped(Vector3.ONE)), str(s._nav_goal.snapped(Vector3.ONE)), s.order_kind, str(s.global_position.snapped(Vector3.ONE)),
					U.flat(e.goal - s.global_position).length(), s.global_position.distance_to(e.last), s._nav_on, s._route_i, s._route.size(), s._stuck_n, s._task, s.target != null, s.suppression, s.stance, str(s._wish.snapped(Vector3(0.1, 0.1, 0.1))), s._in_cover, s.is_on_floor()])
				e.last = s.global_position
		if t > 120.0: get_tree().quit()
