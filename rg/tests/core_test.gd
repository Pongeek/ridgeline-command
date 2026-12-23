extends SceneTree
## Core smoke test launcher. Run:  $G --headless --path . -s res://tests/core_test.gd
## Boots main.tscn, starts a skirmish (Hard), runs ~60 s of game time at x4 with both commanders,
## buys units, orders moves, calls all four powers, tries a heli insert, rides/releases a unit,
## ends the battle and prints tickets/supply/points/unit counts. Logic lives in core_test_driver.gd
## (loaded at runtime so the Inp autoload exists before game scripts compile).

func _initialize() -> void:
	if root.get_node_or_null("Inp") == null:
		var inp = load("res://scripts/inp.gd").new()
		inp.name = "Inp"
		root.add_child(inp)
	var d = load("res://tests/core_test_driver.gd").new()
	d.name = "CoreTestDriver"
	d.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(d)
