extends SceneTree
## Soldier agent test launcher. Run:  $G --headless --path . -s res://tests/soldier_test.gd
## Adds the Inp autoload first, then loads soldier_test_driver.gd at runtime so every game script compiles.

func _initialize() -> void:
	if root.get_node_or_null("Inp") == null:
		var inp = load("res://scripts/inp.gd").new()
		inp.name = "Inp"
		root.add_child(inp)
	var d = load("res://tests/soldier_test_driver.gd").new()
	d.name = "SoldierTestDriver"
	d.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(d)
