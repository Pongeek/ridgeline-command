class_name CapturePoint
extends Node3D
## OWNER: core agent. A flag that teams capture by standing near it.
## progress: -1 = blue (team 0) holds it fully, +1 = red (team 1), 0 = neutral.
## Capture by presence over time; both teams present = contested (no change).

signal captured(point, team)
signal lost(point, team)

const RADIUS := 28.0
const RATE := 0.035           # progress per second per extra soldier (capped)

var owner_team := -1
var progress := 0.0
var point_name := ""
var index := 0
var contested := false
var counts := [0, 0]
var _t := 0.0

var pole: MeshInstance3D
var cloth: MeshInstance3D
var cloth_mat: ShaderMaterial
var ring: MeshInstance3D
var ring_mat: StandardMaterial3D
var disc: MeshInstance3D
var disc_mat: StandardMaterial3D
var label: Label3D
var light: OmniLight3D

const FLAG_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform vec4 color : source_color = vec4(0.8, 0.8, 0.8, 1.0);
uniform float wind = 1.0;
varying float vx;
void vertex() {
	// x runs from 0 (pole) to 1 (free end); wave grows towards the free end
	float x = clamp(VERTEX.x / 2.4 + 0.5, 0.0, 1.0);
	vx = x;
	float t = TIME * 3.2 * wind;
	VERTEX.z += sin(VERTEX.x * 2.6 - t) * 0.22 * x + sin(VERTEX.y * 3.0 - t * 1.3) * 0.07 * x;
	VERTEX.y -= x * x * 0.12;
}
void fragment() {
	float fold = 0.82 + 0.18 * sin(UV.x * 18.0 - TIME * 3.2);
	ALBEDO = color.rgb * fold;
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
	BACKLIGHT = color.rgb * 0.35;
}
"""

func setup(i: int, p: Vector2, nm: String) -> void:
	index = i
	point_name = nm
	var y := World.height(p.x, p.y)
	position = Vector3(p.x, y, p.y)
	_build()
	_refresh_visual(0.0)

func _build() -> void:
	# concrete base with sandbags around it
	U.box(self, Vector3(1.6, 0.5, 1.6), Vector3(0, 0.1, 0), Color(0.55, 0.54, 0.5), 0.95)
	for k in 10:
		var a := TAU * k / 10.0
		var b := U.box(self, Vector3(0.9, 0.38, 0.5), Vector3(cos(a) * 2.2, 0.15 + (k % 2) * 0.05, sin(a) * 2.2), Color(0.5, 0.45, 0.33).lerp(Color(0.42, 0.38, 0.28), randf()), 1.0)
		b.rotation.y = -a + PI * 0.5
	pole = U.cyl(self, 0.07, 9.0, Vector3(0, 4.6, 0), Color(0.62, 0.62, 0.6), 0.35, 0.8)
	U.sphere(self, 0.14, Vector3(0, 9.15, 0), Color(0.8, 0.7, 0.3), 0.3)
	# waving cloth
	cloth = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2.4, 1.5)
	pm.subdivide_width = 16
	pm.subdivide_depth = 8
	pm.orientation = PlaneMesh.FACE_Z
	cloth.mesh = pm
	cloth_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = FLAG_SHADER
	cloth_mat.shader = sh
	cloth.material_override = cloth_mat
	add_child(cloth)
	cloth.position = Vector3(1.27, 8.2, 0)
	# capture ring on the ground (glowing torus) + translucent disc
	ring = MeshInstance3D.new()
	ring_mat = StandardMaterial3D.new()
	# painted band that follows the ground
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 120
	for i in seg:
		if i % 5 == 4: continue
		var q := []
		for e in [[i, -0.22], [i, 0.22], [i + 1, -0.22], [i + 1, 0.22]]:
			var a: float = TAU * float(e[0]) / seg
			var l := Vector3(cos(a), 0, sin(a)) * (RADIUS + float(e[1]))
			l.y = maxf(World.height(position.x + l.x, position.z + l.z), World.WATER_Y) - position.y + 0.14
			q.append(l)
		for k in [0, 1, 2, 1, 3, 2]: st.add_vertex(q[k])
	ring.mesh = st.commit()
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.emission_enabled = true
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	disc = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = RADIUS; cm.bottom_radius = RADIUS; cm.height = 0.05; cm.radial_segments = 48
	disc.mesh = cm
	disc_mat = StandardMaterial3D.new()
	disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disc_mat.no_depth_test = false
	disc.material_override = disc_mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(disc)
	disc.position = Vector3(0, 0.25, 0)
	disc.visible = false
	label = Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.fixed_size = true
	label.pixel_size = 0.0009
	label.font_size = 28
	label.outline_size = 8
	label.modulate = Color(1, 1, 1, 0.92)
	label.position = Vector3(0, 11.0, 0)
	add_child(label)
	light = OmniLight3D.new()
	light.omni_range = 9.0
	light.light_energy = 0.0
	light.shadow_enabled = false
	light.position = Vector3(0, 2.0, 0)
	add_child(light)

func team_color() -> Color:
	if owner_team < 0: return Color(0.85, 0.85, 0.82)
	return Defs.TEAM_MAIN[owner_team]

func _physics_process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 0.25
		_count()
	if Game.I == null or not Game.I.started or Game.I.over: return
	_step(dt)

func _count() -> void:
	counts = [0, 0]
	if Game.I == null: return
	var r2 := RADIUS * RADIUS
	for u in Game.I.units:
		if not is_instance_valid(u) or not u.alive or not u.is_active(): continue
		if u.kind == Unit.Kind.STRUCTURE or u.kind == Unit.Kind.HELI: continue
		var d: Vector3 = u.global_position - global_position
		if absf(d.y) > 12.0: continue
		if d.x * d.x + d.z * d.z > r2: continue
		if u.has_method("is_downed") and u.is_downed(): continue
		counts[u.team] += 2 if u.kind == Unit.Kind.TANK else 1

func _step(dt: float) -> void:
	var b: int = counts[0]
	var r: int = counts[1]
	contested = b > 0 and r > 0
	var before := owner_team
	if not contested and (b > 0 or r > 0):
		var push := clampf(float(maxi(b, r)), 1.0, 6.0) * RATE * dt
		if b > 0: progress = maxf(progress - push, -1.0)
		else: progress = minf(progress + push, 1.0)
	# ownership: full flag = owner; crossing back through the middle = neutral
	if progress <= -0.999: owner_team = 0
	elif progress >= 0.999: owner_team = 1
	elif owner_team == 0 and progress > 0.0: owner_team = -1
	elif owner_team == 1 and progress < 0.0: owner_team = -1
	if owner_team != before:
		if before >= 0: lost.emit(self, before)
		if owner_team >= 0: captured.emit(self, owner_team)
		if Game.I != null and Game.I.has_method("on_point_changed"): Game.I.on_point_changed(self, before, owner_team)
	_refresh_visual(dt)

## Team currently pulling the flag (-1 none).
func capturing_team() -> int:
	if contested: return -1
	if counts[0] > 0 and progress > -1.0: return 0
	if counts[1] > 0 and progress < 1.0: return 1
	return -1

func _refresh_visual(_dt: float) -> void:
	var c := team_color()
	var lean := Color(0.85, 0.85, 0.82)
	if owner_team < 0 and absf(progress) > 0.02:
		lean = Defs.TEAM_MAIN[0] if progress < 0.0 else Defs.TEAM_MAIN[1]
		c = Color(0.85, 0.85, 0.82).lerp(lean, absf(progress))
	cloth_mat.set_shader_parameter("color", c)
	# flag height follows how strongly the point is held
	var h := lerpf(2.2, 8.2, absf(progress)) if owner_team < 0 else 8.2
	cloth.position.y = lerpf(cloth.position.y, h, 0.2)
	var blink := 1.0
	if contested: blink = 0.45 + 0.55 * absf(sin(Time.get_ticks_msec() * 0.008))
	var rc := c
	rc.a = 0.85 * blink
	ring_mat.albedo_color = rc
	ring_mat.emission = c
	ring_mat.emission_energy_multiplier = 1.6 * blink
	var dc := c
	dc.a = 0.07 * blink
	disc_mat.albedo_color = dc
	light.light_color = c
	light.light_energy = 0.8 * blink
	var tag := "%s  %s" % [String.chr(65 + index), point_name]
	if contested: tag += "\nContested"
	elif owner_team >= 0: tag += "\n" + Defs.TEAM_NAMES[owner_team]
	label.text = tag
	label.modulate = Color(c.r, c.g, c.b, 0.95)

func set_owner_now(t: int) -> void:
	owner_team = t
	progress = -1.0 if t == 0 else (1.0 if t == 1 else 0.0)
	_refresh_visual(0.0)
	cloth.position.y = 8.2 if t >= 0 else 2.2

func show_disc(b: bool) -> void:
	if disc != null: disc.visible = b
