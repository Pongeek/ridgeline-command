extends SceneTree
func _initialize() -> void:
	var n := Node.new()
	n.set_script(load("res://tests/roles_test_driver.gd"))
	root.add_child(n)
