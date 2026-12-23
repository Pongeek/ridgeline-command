extends Node
## Measures how far a planted foot moves over the ground while a soldier walks, runs, sprints, strafes and jumps.
var s: Soldier
func _ready() -> void:
	Campaign.pending = {mission = -1, diff = 1}
	get_tree().root.add_child(load("res://main.tscn").instantiate())
	await get_tree().create_timer(0.5).timeout
	Game.I.ai = null
	var root := Node3D.new(); get_tree().root.add_child(root)
	var fl := StaticBody3D.new(); fl.collision_layer = U.L_WORLD
	var cs := CollisionShape3D.new(); var bx := BoxShape3D.new(); bx.size = Vector3(300, 1, 300); cs.shape = bx; fl.add_child(cs)
	root.add_child(fl); fl.global_position = Vector3(0, 199.5, 0)
	s = Soldier.spawn(0, Defs.Role.RIFLEMAN, Squad.new(0), Vector3(0, 200.05, 0), Game.I.units_root)
	s.possessed = true          # no AI: the test drives it
	await get_tree().create_timer(0.3).timeout
	for c in [["idle", Vector3.ZERO, false, 0], ["walk slow", Vector3(0, 0, 0.4), false, 0], ["run", Vector3(0, 0, 1), false, 0], ["sprint", Vector3(0, 0, 1), true, 0], ["back", Vector3(0, 0, -0.6), false, 0], ["strafe", Vector3(1, 0, 0), false, 0], ["crouch walk", Vector3(0, 0, 1), false, 1]]:
		s.global_position = Vector3(0, 200.05, 0)
		s.stance = c[3]
		var slide := 0.0; var tm := 0.0; var jump := 0.0; var last := [null, null]; var lr := Vector3.ZERO; var n := 0; var up := 0.0
		for i in 200:
			s.move_input(c[1], c[2], 0.016); s.stamina = 100.0
			await get_tree().process_frame
			var dt := 1.0 / 60.0
			if i > 60:
				for f in 2:
					var k: Node3D = s.kn_l if f == 0 else s.kn_r
					var p := k.global_transform * Vector3(0, -Soldier.SHIN, 0)
					if s.foot_down[f]:
						up += absf(p.y - 200.0); n += 1
						if last[f] != null: slide += U.flat(p - last[f]).length(); tm += dt
						last[f] = p
					else: last[f] = null
				var r: Vector3 = s.kn_l.rotation
				jump = maxf(jump, r.distance_to(lr)) if lr != Vector3.ZERO else 0.0
				lr = r
		var v := Vector2(s.velocity.x, s.velocity.z).length()
		print("anim %-12s speed %.2f m/s  planted foot slides %.3f m/s (%.1f%%)  height off ground %.3f m  biggest knee step %.2f rad/frame" % [c[0], v, slide / maxf(tm, 0.01), 100.0 * slide / maxf(tm, 0.01) / maxf(v, 0.01) if v > 0.05 else 0.0, up / maxi(n, 1), jump])
	s.stance = 0; s.move_input(Vector3(0, 0, 1), false, 0.016)
	var big := 0.0; var lr2 := s.th_l.rotation
	s.velocity.y = 5.2
	var air := 0
	for i in 70:
		s.move_input(Vector3(0, 0, 1), false, 0.016)
		await get_tree().process_frame
		big = maxf(big, s.th_l.rotation.distance_to(lr2)); lr2 = s.th_l.rotation
		if s._w_air > 0.5: air += 1
	print("anim jump: %d frames in the air pose, biggest hip step %.2f rad/frame" % [air, big])
	get_tree().quit()
