class_name CombatFlame
extends Node3D
## Flamethrower jet: burning particles from the nozzle, short cone damage, leaves fire where it lands.

const REACH := 17.0
var owner_s = null
var jet: CPUParticles3D
var light: OmniLight3D
var snd: AudioStreamPlayer3D
var _on := 0.0
var _n := 0

static var _mat: StandardMaterial3D
## Fire that stays orange against a bright sky (normal blending, not additive).
static func solid_fire() -> StandardMaterial3D:
	if _mat == null and FX.I != null:
		_mat = FX.I._fire_mat()
		_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	return _mat

static func of(s) -> CombatFlame:
	if s.has_meta("flame") and is_instance_valid(s.get_meta("flame")): return s.get_meta("flame")
	var f := CombatFlame.new()
	f.owner_s = s
	U.root.add_child(f)
	s.set_meta("flame", f)
	return f

func _ready() -> void:
	jet = CPUParticles3D.new()
	jet.amount = 120
	jet.lifetime = 0.62
	jet.local_coords = false
	jet.emitting = false
	var q := QuadMesh.new()
	q.size = Vector2(0.55, 0.55)
	jet.mesh = q
	jet.material_override = solid_fire()
	jet.direction = Vector3(0, 0, 1)
	jet.spread = 6.5
	jet.initial_velocity_min = 22.0
	jet.initial_velocity_max = 30.0
	jet.gravity = Vector3(0, -3.5, 0)
	jet.angle_max = 360.0
	jet.scale_amount_min = 0.7
	jet.scale_amount_max = 1.5
	var c := Curve.new()
	c.add_point(Vector2(0, 0.34)); c.add_point(Vector2(0.4, 1.15)); c.add_point(Vector2(1, 2.3))
	jet.scale_amount_curve = c
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.35, 0.75, 1.0])
	g.colors = PackedColorArray([Color(1.5, 0.85, 0.25, 0.95), Color(1.5, 0.42, 0.05, 0.9), Color(0.55, 0.1, 0.02, 0.65), Color(0.08, 0.07, 0.07, 0.0)])
	jet.color_ramp = g
	add_child(jet)
	light = OmniLight3D.new()
	light.light_color = Color(1.0, 0.55, 0.2)
	light.omni_range = 12.0
	light.position = Vector3(0, 0, 5)
	light.visible = false
	add_child(light)
	if FX.I != null: snd = FX.I.loop("fire", self)

func spray(origin: Vector3, d: Vector3, muzzle: Vector3) -> void:
	_on = 0.16
	_n += 1
	global_position = muzzle
	global_basis = Basis.looking_at(-d, Vector3.UP if absf(d.y) < 0.98 else Vector3.RIGHT)
	var wall := U.ray(origin, origin + d * REACH, U.L_WORLD | U.L_VEHICLE, [owner_s.get_rid()])
	var reach := REACH if wall.is_empty() else origin.distance_to(wall.position)
	for u in UnitGrid.near(origin, reach + 10.0):
		if not is_instance_valid(u) or not u.alive or u == owner_s or u.vehicle != null: continue
		var to: Vector3 = u.aim_point() - origin
		var along := to.dot(d)
		if along < 0.3 or along > reach + 1.5: continue
		if (to - d * along).length() > 0.7 + along * 0.1 + (u.radius() if u.kind != Unit.Kind.SOLDIER else 0.0): continue
		var h := HitInfo.make(u.aim_point(), d, 17.0 if u.team != owner_s.team else 5.0, owner_s)
		h.pen = 100.0
		h.weapon = Defs.FLAMETHROWER
		if u.kind == Unit.Kind.SOLDIER:
			h.part = [HitInfo.Part.THORAX, HitInfo.Part.STOMACH, HitInfo.Part.LARM, HitInfo.Part.RARM, HitInfo.Part.LLEG, HitInfo.Part.RLEG].pick_random()
			var was: bool = u.alive
			u.take_hit(h)
			u.suppress(0.35, origin)
			if Player.I != null and Player.I.unit == owner_s: Player.I.on_hit_confirmed(u, was and not u.alive, false)
		elif u.kind == Unit.Kind.STRUCTURE: u._damage(9.0, u.aim_point())
		elif "hp" in u: u.hp = maxf(u.hp - 1.6, 1.0)
	if _n % 7 == 0 and FX.I != null:
		if not wall.is_empty(): FX.I.fire_at(wall.position, 5.0, 0.8)
		else:
			var e := origin + d * REACH
			FX.I.fire_at(Vector3(e.x, World.height(e.x, e.z), e.z), 4.0, 0.9)

func _process(dt: float) -> void:
	_on -= dt
	var on := _on > 0.0
	jet.emitting = on
	light.visible = on
	if on: light.light_energy = randf_range(2.5, 4.5)
	if snd != null and is_instance_valid(snd) and snd.stream != null:
		if on and not snd.playing: snd.play()
		elif not on and snd.playing: snd.stop()
	if not is_instance_valid(owner_s): queue_free()
