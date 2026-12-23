extends Node
## Input for this frame: keys and buttons pressed since the last frame, raw mouse motion, wheel.
## Runs before every other node each frame, so all scripts see the same presses.

var _pk := {}
var _k := {}
var _pb := {}
var _b := {}
var _pr := {}
var _r := {}
var _pd := Vector2.ZERO
var mouse_delta := Vector2.ZERO
var _pw := 0.0
var wheel := 0.0

func _ready() -> void:
	process_priority = -1000
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.use_accumulated_input = false

func _input(e: InputEvent) -> void:
	if e is InputEventKey:
		if e.pressed and not e.echo:
			_pk[e.physical_keycode] = true
	elif e is InputEventMouseButton:
		if e.pressed:
			if e.button_index == MOUSE_BUTTON_WHEEL_UP: _pw += 1.0
			elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN: _pw -= 1.0
			else: _pb[e.button_index] = true
		else:
			_pr[e.button_index] = true
	elif e is InputEventMouseMotion:
		_pd += e.screen_relative

func _process(_d: float) -> void:
	_k = _pk; _pk = {}
	_b = _pb; _pb = {}
	_r = _pr; _pr = {}
	mouse_delta = _pd; _pd = Vector2.ZERO
	wheel = _pw; _pw = 0.0

func pressed(k: Key) -> bool: return _k.has(k)
func held(k: Key) -> bool: return Input.is_physical_key_pressed(k)
func clicked(b: MouseButton) -> bool: return _b.has(b)
func released(b: MouseButton) -> bool: return _r.has(b)
func down(b: MouseButton) -> bool: return Input.is_mouse_button_pressed(b)
func mouse_pos() -> Vector2: return get_viewport().get_mouse_position()
