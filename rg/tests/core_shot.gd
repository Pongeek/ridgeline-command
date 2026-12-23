extends SceneTree
## Screenshots of menu / battle HUD / pause / settings / FPS HUD / end screen.
## Run: xvfb-run -s "-screen 0 1920x1080x24" $G --path . --rendering-method gl_compatibility -s res://tests/core_shot.gd
func _initialize() -> void:
	if root.get_node_or_null("Inp") == null:
		var inp = load("res://scripts/inp.gd").new()
		inp.name = "Inp"
		root.add_child(inp)
	var d = load("res://tests/core_shot_driver.gd").new()
	d.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(d)
