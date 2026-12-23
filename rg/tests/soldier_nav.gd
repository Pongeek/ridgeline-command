extends SceneTree
## Soldier navigation probe on the real map. Run: $G --headless --path . -s res://tests/soldier_nav.gd

func _initialize() -> void:
	if root.get_node_or_null("Inp") == null:
		var inp = load("res://scripts/inp.gd").new()
		inp.name = "Inp"
		root.add_child(inp)
	var d = load("res://tests/soldier_nav_driver.gd").new()
	d.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(d)
