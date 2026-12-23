extends Node
## Lets the two AIs fight for a while and reports which squad states and soldier behaviours were used.
var states := {}
var leaves := {}
func _ready() -> void:
	seed(int(OS.get_environment("PART")) + 5)
	Campaign.pending = {mission = -1, diff = 2}
	get_tree().root.add_child(load("res://main.tscn").instantiate())
	await get_tree().create_timer(0.8).timeout
	var g := Game.I
	g.tickets = [900, 900]
	# our side attacks too, so both kinds of orders are used
	for i in 4:
		var a := g.spawn_squad(0, g.ground_at(-20 + i * 12, -70), [0, 3, 0, 9][i])
		g.spawn_squad(1, g.ground_at(-20 + i * 12, 70), [0, 3, 9, 0][i])
		CoreOrders.move_group(a.members, Vector3(-10 + i * 9, 0, 30), false, true)
	for i in 300:
		await get_tree().create_timer(0.2).timeout
		for t in 2:
			for s in g.squads_of(t):
				if s.brain != null: states[str(t) + s.brain.fsm.state] = states.get(str(t) + s.brain.fsm.state, 0) + 1
				for m in s.alive_members(): leaves[m.doing] = leaves.get(m.doing, 0) + 1
	print("brain states ", states)
	print("brain leaves ", leaves)
	print("brain result kills ", g.kills, " losses ", g.losses)
	get_tree().quit()
