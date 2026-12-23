extends SceneTree
func _initialize() -> void:
	var s = load("res://tests/service_test_driver.gd")
	if s == null or not s.can_instantiate():
		print("[service] driver_loads = false"); quit(1); return
	root.add_child(s.new())
