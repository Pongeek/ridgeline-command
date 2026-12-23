class_name CoreRing
extends MeshInstance3D
## OWNER: core agent. Expanding glowing ground ring (recon sweep pulse, order confirmations).

var t := 0.0
var dur := 2.0
var max_r := 50.0
var col := Color.WHITE
var _m: StandardMaterial3D

func setup(pos: Vector3, radius: float, c: Color, duration := 2.0) -> void:
	max_r = radius
	col = c
	dur = duration
	var tm := TorusMesh.new()
	tm.inner_radius = 0.96
	tm.outer_radius = 1.0
	tm.rings = 64
	tm.ring_segments = 4
	mesh = tm
	_m = StandardMaterial3D.new()
	_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_m.albedo_color = c
	material_override = _m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	global_position = pos + Vector3(0, 0.6, 0)
	scale = Vector3(1, 1, 1) * 0.5

func _process(dt: float) -> void:
	t += dt
	var f := clampf(t / dur, 0.0, 1.0)
	var r := maxf(lerpf(0.5, max_r, 1.0 - pow(1.0 - f, 2.0)), 0.5)
	scale = Vector3(r, 2.0 + r * 0.02, r)
	var c := col
	c.a = (1.0 - f) * 0.9
	_m.albedo_color = c
	if f >= 1.0: queue_free()
