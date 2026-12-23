extends SceneTree
func _initialize() -> void: root.add_child.call_deferred(load("res://tests/path_driver.gd").new())
