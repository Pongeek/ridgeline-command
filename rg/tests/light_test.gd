extends SceneTree
func _initialize() -> void:
	var s = load("res://tests/light_test_driver.gd")
	if s == null or not s.can_instantiate():
		print("[light] driver_loads = false"); quit(1); return
	root.add_child(s.new())
