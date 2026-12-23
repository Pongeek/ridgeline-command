extends SceneTree
func _initialize() -> void:
	if root.get_node_or_null("Inp") == null:
		var inp = load("res://scripts/inp.gd").new()
		inp.name = "Inp"
		root.add_child(inp)
	root.add_child(load("res://tests/pc_weather_driver.gd").new())
