class_name Ease
## Easing functions, x and result 0..1 (out_back and out_elastic overshoot on purpose). Used by UI, camera, weapons and effects.
static func in_quad(x: float) -> float: return x * x
static func out_quad(x: float) -> float: return 1.0 - (1.0 - x) * (1.0 - x)
static func in_cubic(x: float) -> float: return x * x * x
static func out_cubic(x: float) -> float: return 1.0 - pow(1.0 - x, 3.0)
static func in_out(x: float) -> float: return x * x * (3.0 - 2.0 * x)
static func in_out_cubic(x: float) -> float: return 4.0 * x * x * x if x < 0.5 else 1.0 - pow(-2.0 * x + 2.0, 3.0) / 2.0
static func out_expo(x: float) -> float: return 1.0 if x >= 1.0 else 1.0 - pow(2.0, -10.0 * x)
static func out_back(x: float, s := 1.70158) -> float: return 1.0 + (s + 1.0) * pow(x - 1.0, 3.0) + s * pow(x - 1.0, 2.0)
static func out_elastic(x: float) -> float:
	if x <= 0.0 or x >= 1.0: return clampf(x, 0.0, 1.0)
	return pow(2.0, -10.0 * x) * sin((x * 10.0 - 0.75) * TAU / 3.0) + 1.0
static func out_bounce(x: float) -> float:
	if x < 1.0 / 2.75: return 7.5625 * x * x
	if x < 2.0 / 2.75: x -= 1.5 / 2.75; return 7.5625 * x * x + 0.75
	if x < 2.5 / 2.75: x -= 2.25 / 2.75; return 7.5625 * x * x + 0.9375
	x -= 2.625 / 2.75
	return 7.5625 * x * x + 0.984375
## Rise and fall in one: 0 at both ends, 1 at `peak`.
static func pulse(x: float, peak := 0.2) -> float: return out_cubic(clampf(x / peak, 0.0, 1.0)) * (1.0 - in_out(clampf((x - peak) / (1.0 - peak), 0.0, 1.0)))

## Damped spring for recoil, landing and UI pops. Call kick() to hit it, step() every frame.
class Spring:
	var x := Vector3.ZERO
	var v := Vector3.ZERO
	var k := 180.0
	var c := 16.0
	func _init(stiff := 180.0, damp := 16.0) -> void: k = stiff; c = damp
	func kick(i: Vector3) -> void: v += i
	func step(dt: float) -> Vector3:
		var n := maxi(1, ceili(dt / 0.008))
		var h := dt / n
		for i in n:
			v += (-k * x - c * v) * h
			x += v * h
		return x
