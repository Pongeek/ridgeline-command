extends SceneTree
## Lead showcase screenshots. Run: xvfb-run -s "-screen 0 1600x900x24" $G --path . -s res://tests/lead_shots.gd
func _initialize() -> void:
	if root.get_node_or_null("Inp") == null:
		var inp = load("res://scripts/inp.gd").new()
		inp.name = "Inp"
		root.add_child(inp)
	var d = load("res://tests/lead_shots_driver.gd").new()
	d.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(d)
