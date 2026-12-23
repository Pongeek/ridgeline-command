class_name CombatViewModel
extends Node3D
## OWNER: combat agent. First-person arms + weapon, procedurally modelled per weapon class.
## Drawn with a custom shader that (a) always renders in front of the world (no clipping into walls)
## and (b) uses its own fixed FOV, so ADS zoom changes the world but not the size of the gun.

const VM_FOV := 74.0
const LAYER := 1 << 19

const VM_SHADER := """
shader_type spatial;
render_mode cull_back, depth_draw_opaque, shadows_disabled;
uniform vec4 albedo : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform float roughness = 0.6;
uniform float metallic = 0.0;
uniform vec4 emit : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emit_energy = 0.0;
uniform float fov_scale = 1.0;
varying vec3 lp;
varying vec3 sz;
float h3(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }
void vertex() {
	lp = VERTEX;
	sz = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec4 vp = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec4 clip = PROJECTION_MATRIX * vp;
	vec4 nearc = PROJECTION_MATRIX * vec4(0.0, 0.0, -0.06, 1.0);
	float nz = nearc.z / nearc.w;
	float rz = clip.z / clip.w;
	clip.xy *= fov_scale;
	clip.z = (nz + (rz - nz) * 0.02) * clip.w;
	POSITION = clip;
}
void fragment() {
	// worn edges and small colour blocks, so the gun reads as built from parts
	vec3 dl = (0.5 - abs(lp)) * sz;
	float e1 = min(dl.x, min(dl.y, dl.z));
	float e3 = max(dl.x, max(dl.y, dl.z));
	float e2 = dl.x + dl.y + dl.z - e1 - e3;
	float n = h3(floor(lp * sz * 160.0) + 3.0);
	float wear = (1.0 - smoothstep(0.0009, 0.0026, e2)) * (0.35 + 0.65 * n);
	vec3 c = albedo.rgb * (0.88 + 0.22 * n);
	c = mix(c, albedo.rgb * 1.5 + vec3(0.12, 0.115, 0.10), wear * 0.75);
	ALBEDO = c;
	ROUGHNESS = mix(roughness, roughness * 0.55, wear);
	METALLIC = metallic;
	SPECULAR = 0.5;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = emit.rgb * emit_energy + albedo.rgb * (0.06 + rim * 0.25);
}
"""

const VM_FLASH_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap, hint_default_white;
uniform vec4 col : source_color = vec4(1.0, 0.65, 0.3, 1.0);
uniform float energy = 6.0;
uniform float fov_scale = 1.0;
void vertex() {
	vec4 vp = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec4 clip = PROJECTION_MATRIX * vp;
	vec4 nearc = PROJECTION_MATRIX * vec4(0.0, 0.0, -0.06, 1.0);
	float nz = nearc.z / nearc.w;
	float rz = clip.z / clip.w;
	clip.xy *= fov_scale;
	clip.z = (nz + (rz - nz) * 0.02) * clip.w;
	POSITION = clip;
}
void fragment() {
	ALBEDO = col.rgb * energy * texture(tex, UV).a;
}
"""

static var _shader: Shader
static var _flash_shader: Shader
static var _mats := {}
var _flash_mats: Array = []

var cls := -1
var weapon_name := ""
var sight_y := 0.065
var ads_z := 0.30
var hip := Vector3(0.16, -0.165, -0.36)
var weapon: Node3D
var mag: Node3D
var bolt: Node3D
var muzzle: Node3D
var eject: Node3D
var hand_r_local := Vector3(0, -0.07, 0.05)
var hand_l_local := Vector3(0, -0.04, -0.3)
var arm_parts: Array = []        # [forearm, upper, glove] x2
var flash: Node3D
var _flash_t := 0.0
var _flash_roll := 0.0
var _flash_scale := 1.0
var sleeve := Color(0.3, 0.35, 0.28)
var glove := Color(0.11, 0.1, 0.09)

# animation state
var ads_t := 0.0
var kick_roll := 0.0
var kick := 0.0
var kick_rot := 0.0
var kick_side := 0.0
var lag := Vector2.ZERO
var bob_phase := 0.0
var bob_amt := 0.0
var sprint_t := 0.0
var lower_t := 0.0               # draw / throw / meds: weapon pulled down
var lower_hold := 0.0
var reload_t := -1.0
var reload_len := 1.0
var inspect_t := -1.0
var crouch_t := 0.0
var lean := 0.0
var _snd_marks := {}
var _casings: Array = []         # [mesh, vel, t]
var _ci := 0
var fov_scale := 1.0
var sp_pos := Ease.Spring.new(520.0, 27.0)
var sp_rot := Ease.Spring.new(380.0, 21.0)
var sp_land := Ease.Spring.new(170.0, 15.0)
var _bolt_t := 0.0
var _heat := 0.0
var _air := false
var _fall := 0.0

func _init() -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = VM_SHADER
		_flash_shader = Shader.new()
		_flash_shader.code = VM_FLASH_SHADER

func vmat(c: Color, rough := 0.6, metal := 0.0, emit := Color(0, 0, 0), e := 0.0) -> ShaderMaterial:
	var key := "%s|%.2f|%.2f|%s|%.1f" % [c.to_html(), rough, metal, emit.to_html(), e]
	if _mats.has(key): return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("albedo", c)
	m.set_shader_parameter("roughness", rough)
	m.set_shader_parameter("metallic", metal)
	m.set_shader_parameter("emit", emit)
	m.set_shader_parameter("emit_energy", e)
	_mats[key] = m
	return m

func _part(parent: Node3D, mesh: Mesh, pos: Vector3, m: Material, rot := Vector3.ZERO, sc := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.scale = sc
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = LAYER
	mi.extra_cull_margin = 2.0
	parent.add_child(mi)
	return mi

var _bm := BoxMesh.new()
var _cm: CylinderMesh

func _box(parent: Node3D, size: Vector3, pos: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	return _part(parent, _bm, pos, m, rot, size)

func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, m: Material, along_z := true) -> MeshInstance3D:
	if _cm == null:
		_cm = CylinderMesh.new()
		_cm.top_radius = 0.5; _cm.bottom_radius = 0.5; _cm.height = 1.0; _cm.radial_segments = 14
	return _part(parent, _cm, pos, m, Vector3(PI * 0.5, 0, 0) if along_z else Vector3.ZERO, Vector3(r * 2.0, h, r * 2.0))

# ------------------------------------------------------------------ build
func build(w, team := 0, sight := "") -> void:
	for c in get_children(): c.queue_free()
	arm_parts.clear()
	_flash_mats.clear()
	_casings.clear()
	if w == null:
		cls = -1
		return
	cls = w.cls
	weapon_name = w.name
	if team >= 0 and team < Defs.TEAM_UNIFORM.size(): sleeve = Service.uniform(team)
	weapon = Node3D.new()
	add_child(weapon)
	var poly := vmat(Color(0.1, 0.1, 0.105), 0.55, 0.1)
	var steel := vmat(Color(0.2, 0.2, 0.21), 0.3, 0.8)
	var dark := vmat(Color(0.065, 0.065, 0.07), 0.4, 0.6)
	var furn := vmat([Color(0.40, 0.34, 0.23), Color(0.27, 0.30, 0.20)][hash(w.name) % 2], 0.75, 0.0)      # sand or olive furniture
	if w.name.to_lower().contains("battle"): furn = vmat(Color(0.42, 0.35, 0.24), 0.7, 0.0)
	if cls == Defs.WClass.MARKSMAN: furn = vmat(Color(0.3, 0.31, 0.24), 0.7, 0.0)
	mag = Node3D.new()
	weapon.add_child(mag)
	bolt = Node3D.new()
	weapon.add_child(bolt)
	muzzle = Node3D.new()
	weapon.add_child(muzzle)
	eject = Node3D.new()
	weapon.add_child(eject)
	eject.position = Vector3(0.03, 0.03, -0.04)
	hip = Vector3(0.165, -0.18, -0.42)
	sight_y = 0.065
	ads_z = 0.30
	hand_r_local = Vector3(0, -0.075, 0.05)
	hand_l_local = Vector3(0, -0.035, -0.3)
	match cls:
		Defs.WClass.PISTOL:
			_box(weapon, Vector3(0.03, 0.035, 0.19), Vector3(0, 0.02, -0.06), steel)          # slide
			_box(weapon, Vector3(0.028, 0.025, 0.16), Vector3(0, -0.005, -0.05), poly)         # frame
			_box(weapon, Vector3(0.028, 0.1, 0.045), Vector3(0, -0.06, 0.0), poly, Vector3(-0.25, 0, 0))
			_box(weapon, Vector3(0.006, 0.01, 0.01), Vector3(0, 0.042, -0.14), dark)            # front sight
			_box(weapon, Vector3(0.02, 0.01, 0.01), Vector3(0, 0.042, 0.02), dark)              # rear sight
			_box(mag, Vector3(0.022, 0.09, 0.035), Vector3(0, -0.06, 0.003), dark, Vector3(-0.25, 0, 0))
			_box(bolt, Vector3(0.031, 0.012, 0.06), Vector3(0, 0.032, 0.01), steel)
			muzzle.position = Vector3(0, 0.02, -0.165)
			sight_y = 0.047
			ads_z = 0.34
			hip = Vector3(0.12, -0.14, -0.38)
			hand_r_local = Vector3(0, -0.07, 0.01)
			hand_l_local = Vector3(-0.012, -0.075, 0.0)
		Defs.WClass.SMG:
			_box(weapon, Vector3(0.045, 0.065, 0.26), Vector3(0, 0.0, -0.05), poly)
			_cyl(weapon, 0.009, 0.14, Vector3(0, 0.01, -0.25), steel)
			_box(weapon, Vector3(0.05, 0.05, 0.12), Vector3(0, -0.005, -0.2), poly)
			_box(weapon, Vector3(0.03, 0.09, 0.04), Vector3(0, -0.07, 0.03), poly, Vector3(-0.3, 0, 0))
			_box(weapon, Vector3(0.02, 0.02, 0.2), Vector3(0, -0.0, 0.18), steel)               # wire stock
			_box(weapon, Vector3(0.035, 0.06, 0.02), Vector3(0, -0.02, 0.28), poly)
			_box(mag, Vector3(0.025, 0.16, 0.035), Vector3(0, -0.11, -0.1), dark)
			_box(bolt, Vector3(0.01, 0.015, 0.03), Vector3(-0.026, 0.015, -0.11), steel)
			muzzle.position = Vector3(0, 0.01, -0.33)
			sight_y = _sight(sight, 0.033, -0.04, -0.27, dark)
			hand_l_local = Vector3(0, -0.05, -0.19)
		Defs.WClass.MG:
			_box(weapon, Vector3(0.07, 0.09, 0.36), Vector3(0, 0.0, -0.05), poly)
			_cyl(weapon, 0.014, 0.45, Vector3(0, 0.01, -0.45), steel)
			_box(weapon, Vector3(0.075, 0.07, 0.24), Vector3(0, -0.005, -0.32), dark)             # heat shield
			_box(weapon, Vector3(0.012, 0.03, 0.10), Vector3(-0.048, 0.05, -0.1), steel, Vector3(0, 0, 0.5))   # carry handle, folded to the side
			_box(weapon, Vector3(0.012, 0.25, 0.012), Vector3(-0.02, -0.06, -0.5), steel, Vector3(1.35, 0, 0.12))  # bipod
			_box(weapon, Vector3(0.012, 0.25, 0.012), Vector3(0.02, -0.06, -0.5), steel, Vector3(1.35, 0, -0.12))
			_box(weapon, Vector3(0.05, 0.1, 0.24), Vector3(0, -0.03, 0.22), poly)
			_box(weapon, Vector3(0.035, 0.1, 0.045), Vector3(0, -0.08, 0.05), poly, Vector3(-0.3, 0, 0))
			_box(mag, Vector3(0.09, 0.11, 0.12), Vector3(-0.065, -0.07, -0.05), vmat(Color(0.2, 0.22, 0.16), 0.8))  # ammo box
			_box(bolt, Vector3(0.015, 0.02, 0.04), Vector3(0.04, 0.0, -0.12), steel)
			muzzle.position = Vector3(0, 0.01, -0.68)
			sight_y = _sight(sight, 0.045, 0.03, -0.62, dark)
			ads_z = 0.33
			hip = Vector3(0.17, -0.19, -0.36)
			hand_l_local = Vector3(0, -0.05, -0.26)
		Defs.WClass.LAUNCHER:
			var tube := vmat(Color(0.25, 0.28, 0.2), 0.75, 0.05)
			_cyl(weapon, 0.045, 1.05, Vector3(0, 0, -0.15), tube)
			_cyl(weapon, 0.052, 0.12, Vector3(0, 0, -0.66), dark)
			_cyl(weapon, 0.05, 0.1, Vector3(0, 0, 0.36), dark)
			_box(weapon, Vector3(0.035, 0.1, 0.045), Vector3(0, -0.09, -0.05), poly, Vector3(-0.2, 0, 0))
			_box(weapon, Vector3(0.035, 0.1, 0.045), Vector3(0, -0.09, -0.32), poly, Vector3(-0.2, 0, 0))
			_box(weapon, Vector3(0.03, 0.05, 0.12), Vector3(-0.07, 0.03, -0.1), dark)               # sight box
			_cyl(mag, 0.04, 0.3, Vector3(0, 0, -0.78), vmat(Color(0.32, 0.33, 0.27), 0.6))          # warhead
			_cyl(mag, 0.03, 0.12, Vector3(0, 0, -0.98), vmat(Color(0.28, 0.3, 0.24), 0.6))
			muzzle.position = Vector3(0, 0, -0.7)
			sight_y = 0.0
			ads_z = 0.22
			hip = Vector3(0.18, -0.08, -0.3)
			hand_r_local = Vector3(0, -0.13, -0.03)
			hand_l_local = Vector3(0, -0.13, -0.3)
		Defs.WClass.SHOTGUN:
			var wd := vmat(Color(0.2, 0.115, 0.06), 0.6)
			_box(weapon, Vector3(0.05, 0.07, 0.26), Vector3(0, 0, -0.05), steel)
			_cyl(weapon, 0.015, 0.5, Vector3(0, 0.022, -0.42), steel)
			_cyl(weapon, 0.014, 0.42, Vector3(0, -0.012, -0.38), dark)
			_box(bolt, Vector3(0.056, 0.05, 0.16), Vector3(0, -0.014, -0.36), wd)                  # pump
			_box(weapon, Vector3(0.036, 0.075, 0.24), Vector3(0, -0.045, 0.2), wd)
			_box(weapon, Vector3(0.03, 0.095, 0.042), Vector3(0, -0.07, 0.05), wd, Vector3(-0.35, 0, 0))
			_box(weapon, Vector3(0.008, 0.012, 0.008), Vector3(0, 0.044, -0.65), vmat(Color(0.8, 0.5, 0.1), 0.3, 0.0, Color(1.0, 0.5, 0.1), 2.0))
			for x in [-0.013, 0.013]: _box(weapon, Vector3(0.008, 0.014, 0.012), Vector3(x, 0.042, 0.03), dark)
			for i in 5: _box(mag, Vector3(0.012, 0.028, 0.05), Vector3(0.032, 0.0, -0.13 + i * 0.03), vmat(Color(0.65, 0.12, 0.08), 0.5))
			muzzle.position = Vector3(0, 0.022, -0.68)
			sight_y = 0.05
			ads_z = 0.32
			hand_l_local = Vector3(0, -0.05, -0.36)
		Defs.WClass.FLAMER:
			_cyl(weapon, 0.024, 0.62, Vector3(0, 0, -0.25), steel)
			_cyl(weapon, 0.042, 0.09, Vector3(0, 0, -0.58), dark)
			_cyl(weapon, 0.013, 0.3, Vector3(0, -0.045, -0.42), vmat(Color(0.72, 0.42, 0.12), 0.3, 0.7))
			_box(weapon, Vector3(0.012, 0.012, 0.02), Vector3(0, -0.045, -0.6), vmat(Color(0.2, 0.3, 0.9), 0.2, 0.0, Color(0.3, 0.5, 1.0), 6.0))   # pilot flame
			_box(weapon, Vector3(0.032, 0.1, 0.042), Vector3(0, -0.07, 0.02), poly)
			_box(weapon, Vector3(0.032, 0.09, 0.042), Vector3(0, -0.065, -0.28), poly)
			_cyl(mag, 0.02, 0.4, Vector3(0.03, -0.03, 0.22), vmat(Color(0.1, 0.09, 0.08), 0.9))      # hose
			muzzle.position = Vector3(0, 0, -0.64)
			sight_y = 0.07
			hand_l_local = Vector3(0, -0.09, -0.28)
		Defs.WClass.GL:
			var mo: bool = w.name == "Mortar"
			var ol := vmat(Color(0.22, 0.25, 0.19), 0.6, 0.2)
			_cyl(weapon, 0.05 if mo else 0.034, 0.5 if mo else 0.34, Vector3(0, 0, -0.38), ol)
			if not mo: _cyl(mag, 0.058, 0.14, Vector3(0, -0.035, -0.14), steel)
			_box(weapon, Vector3(0.032, 0.1, 0.042), Vector3(0, -0.085, 0.03), poly, Vector3(-0.3, 0, 0))
			_box(weapon, Vector3(0.032, 0.09, 0.042), Vector3(0, -0.075, -0.4), poly)
			_box(weapon, Vector3(0.036, 0.045, 0.2), Vector3(0, -0.04, 0.12), poly)
			_box(weapon, Vector3(0.05, 0.008, 0.008), Vector3(0, 0.095, -0.2), dark)                 # ladder sight
			for x in [-0.022, 0.022]: _box(weapon, Vector3(0.006, 0.06, 0.008), Vector3(x, 0.068, -0.2), dark)
			muzzle.position = Vector3(0, 0, -0.62)
			sight_y = 0.075
			ads_z = 0.3
			hand_l_local = Vector3(0, -0.1, -0.4)
		_:
			# rifles / marksman
			var long := cls == Defs.WClass.MARKSMAN
			var bl := (0.62 if w.name == "Sniper rifle" else 0.42) if long else 0.32
			_box(weapon, Vector3(0.05, 0.07, 0.3), Vector3(0, 0.0, -0.05), steel if long else poly)   # receiver
			_box(weapon, Vector3(0.022, 0.012, 0.3), Vector3(0, 0.041, -0.1), dark)                   # top rail
			_cyl(weapon, 0.0095, bl, Vector3(0, 0.012, -0.2 - bl * 0.5), steel)                       # barrel
			_box(weapon, Vector3(0.056, 0.056, 0.22), Vector3(0, 0.005, -0.31), furn)                 # handguard
			_cyl(weapon, 0.014, 0.05, Vector3(0, 0.012, -0.22 - bl), dark)                            # muzzle device
			_box(weapon, Vector3(0.042, 0.085, 0.22), Vector3(0, -0.018, 0.2), furn)                  # stock
			_box(weapon, Vector3(0.045, 0.1, 0.02), Vector3(0, -0.02, 0.31), dark)                    # butt pad
			_box(weapon, Vector3(0.03, 0.095, 0.042), Vector3(0, -0.07, 0.04), poly, Vector3(-0.32, 0, 0))   # grip
			_box(weapon, Vector3(0.006, 0.03, 0.02), Vector3(0, -0.04, -0.0), steel)                  # trigger guard
			if long:
				_box(mag, Vector3(0.03, 0.09, 0.07), Vector3(0, -0.07, -0.09), dark)
				sight_y = _sight(sight, 0.047, -0.05, -0.2 - bl, dark)
				if Sights.get_def(sight).zoom > 2.0: ads_z = 0.24
			else:
				sight_y = _sight(sight, 0.047, -0.06, -0.43, dark)
				# curved mag (two segments)
				_box(mag, Vector3(0.028, 0.1, 0.065), Vector3(0, -0.075, -0.1), dark, Vector3(0.1, 0, 0))
				_box(mag, Vector3(0.028, 0.08, 0.062), Vector3(0, -0.155, -0.12), dark, Vector3(0.35, 0, 0))
			_box(weapon, Vector3(0.004, 0.022, 0.06), Vector3(0.026, 0.012, -0.04), dark)               # ejection port
			_box(weapon, Vector3(0.03, 0.03, 0.05), Vector3(0, -0.042, -0.1), poly)                    # mag well
			_box(weapon, Vector3(0.02, 0.012, 0.03), Vector3(0, 0.04, 0.085), steel)                   # charging handle
			for k in 6:
				_box(weapon, Vector3(0.058, 0.006, 0.012), Vector3(0, 0.034, -0.24 - k * 0.028), dark)  # handguard slots
			if not long:
				_box(weapon, Vector3(0.026, 0.08, 0.032), Vector3(0, -0.06, -0.34), poly, Vector3(0.12, 0, 0))   # vertical grip
				hand_l_local = Vector3(0, -0.085, -0.34)
			_box(bolt, Vector3(0.012, 0.015, 0.03), Vector3(0.03, 0.02, -0.02), steel)
			muzzle.position = Vector3(0, 0.012, -0.25 - bl)
	# arms
	var sl := vmat(sleeve, 0.9)
	var sl2 := vmat(sleeve.darkened(0.15), 0.9)
	var gl := vmat(glove, 0.7)
	for side in 2:
		var fore := _box(self, Vector3(0.075, 0.075, 1.0), Vector3.ZERO, sl)
		var upper := _box(self, Vector3(0.095, 0.095, 1.0), Vector3.ZERO, sl2)
		var hand := _box(self, Vector3(0.06, 0.06, 0.11), Vector3.ZERO, gl)
		var cuff := _box(self, Vector3(0.08, 0.08, 0.03), Vector3.ZERO, vmat(glove.lightened(0.15), 0.8))
		arm_parts.append([fore, upper, hand, cuff])
	# muzzle flash
	flash = Node3D.new()
	add_child(flash)
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var side_q := QuadMesh.new()
	side_q.size = Vector2(0.5, 1.0)
	side_q.center_offset = Vector3(0, 0.5, 0)
	var fm := _flash_mat(FX.I._tex.star if FX.I != null else null)
	var fm2 := _flash_mat(FX.I._tex.tongue if FX.I != null else null)
	_part(flash, q, Vector3.ZERO, fm, Vector3.ZERO, Vector3.ONE * 0.16)
	for k in 2:
		var t := _part(flash, side_q, Vector3.ZERO, fm2)
		t.basis = (Basis(Vector3(0, 0, 1), k * PI * 0.5) * Basis(Vector3(1, 0, 0), -PI * 0.5)).scaled(Vector3.ONE * 0.22)
	flash.visible = false
	# casings (world space)
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0045; cm.bottom_radius = 0.0045; cm.height = 0.045 if cls != Defs.WClass.PISTOL else 0.02
	cm.radial_segments = 6
	var brass := U.mat(Color(0.72, 0.55, 0.22), 0.3, 0.9)
	for i in 10:
		var c := MeshInstance3D.new()
		c.mesh = cm
		c.material_override = brass
		c.top_level = true
		c.visible = false
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(c)
		_casings.append([c, Vector3.ZERO, 0.0, Vector3.ZERO])
	_snd_marks.clear()
	lower_t = 1.0
	reload_t = -1.0
	inspect_t = -1.0

## Builds the chosen sight on a rail at height y; returns the height of the line of sight.
func _sight(id: String, y: float, z: float, front: float, m: Material) -> float:
	var red := vmat(Color(0.3, 0.0, 0.0), 0.1, 0.0, Color(1, 0.08, 0.04), 8.0)
	match id:
		"iron":
			for x in [-0.011, 0.011]: _box(weapon, Vector3(0.005, 0.026, 0.008), Vector3(x, y + 0.013, z + 0.10), m)
			_box(weapon, Vector3(0.027, 0.008, 0.008), Vector3(0, y + 0.004, z + 0.10), m)
			_box(weapon, Vector3(0.0045, 0.024, 0.006), Vector3(0, y + 0.010, front), m)
			_box(weapon, Vector3(0.003, 0.003, 0.002), Vector3(0, y + 0.0215, front + 0.004), vmat(Color(0.2, 0.5, 0.2), 0.3, 0.0, Color(0.4, 1.0, 0.3), 2.5))
			for x in [-0.013, 0.013]: _box(weapon, Vector3(0.004, 0.028, 0.008), Vector3(x, y + 0.012, front), m)
			return y + 0.022
		"holo":
			_box(weapon, Vector3(0.05, 0.014, 0.075), Vector3(0, y + 0.006, z), m)
			_box(weapon, Vector3(0.062, 0.005, 0.04), Vector3(0, y + 0.062, z - 0.01), m)
			for x in [-0.030, 0.030]: _box(weapon, Vector3(0.005, 0.052, 0.04), Vector3(x, y + 0.036, z - 0.01), m)
			for k in 20:
				var a := TAU * k / 20.0
				_box(weapon, Vector3(0.0012, 0.0028, 0.0006), Vector3(sin(a) * 0.0085, y + 0.036 + cos(a) * 0.0085, z - 0.025), red, Vector3(0, 0, -a + PI * 0.5))
			_box(weapon, Vector3(0.0016, 0.0016, 0.001), Vector3(0, y + 0.036, z - 0.025), red)
			return y + 0.036
		"x3", "x6", "x10":
			var big := 1.0 if id == "x3" else (1.15 if id == "x6" else 1.3)
			var len_ := 0.15 if id == "x3" else 0.27
			var sc := vmat(Color(0.06, 0.06, 0.065), 0.35, 0.6)
			_cyl(weapon, 0.017, len_, Vector3(0, y + 0.029, z - 0.02), sc)
			_cyl(weapon, 0.023 * big, 0.06, Vector3(0, y + 0.029, z - 0.02 - len_ * 0.5), sc)
			_cyl(weapon, 0.021, 0.04, Vector3(0, y + 0.029, z - 0.02 + len_ * 0.5), sc)
			_cyl(weapon, 0.010, 0.02, Vector3(0, y + 0.050, z - 0.02), sc, false)
			_cyl(weapon, 0.016, 0.002, Vector3(0, y + 0.029, z - 0.02 + len_ * 0.5 + 0.021), vmat(Color(0.05, 0.08, 0.12), 0.05, 0.0, Color(0.1, 0.25, 0.4), 0.6))
			for d in [-0.05, 0.05]: _box(weapon, Vector3(0.02, 0.022, 0.014), Vector3(0, y + 0.01, z - 0.02 + d), m)
			return y + 0.029
	_box(weapon, Vector3(0.04, 0.012, 0.03), Vector3(0, y, z), m)
	_box(weapon, Vector3(0.056, 0.004, 0.05), Vector3(0, y + 0.054, z), m)
	for x in [-0.027, 0.027]: _box(weapon, Vector3(0.004, 0.052, 0.05), Vector3(x, y + 0.029, z), m)
	_box(weapon, Vector3(0.0025, 0.0025, 0.001), Vector3(0, y + 0.029, z - 0.025), red)
	return y + 0.029

func _flash_mat(t: Texture2D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _flash_shader
	if t != null: m.set_shader_parameter("tex", t)
	_flash_mats.append(m)
	return m

# ------------------------------------------------------------------ events
func on_shot(recoil_up: float, recoil_side: float) -> void:
	# springs: the gun slams back, bounces a little and settles
	sp_pos.v.z = minf(sp_pos.v.z + 0.95 + recoil_up * 0.32, 2.6)
	sp_pos.v.y += randf_range(0.02, 0.12)
	sp_rot.v += Vector3(recoil_up * 58.0 + 22.0, randf_range(-1.0, 1.0) * recoil_side * 34.0, randf_range(-1.0, 1.0) * (34.0 + recoil_up * 16.0))
	sp_rot.v = sp_rot.v.clampf(-240.0, 240.0)
	_bolt_t = 1.0
	_heat = minf(_heat + 0.12, 1.0)
	_flash_t = 0.04
	if flash != null:
		flash.visible = true
		_flash_roll = randf() * TAU
		_flash_scale = randf_range(0.75, 1.25) * (1.5 if cls == Defs.WClass.MG else 1.0) * (0.6 if cls == Defs.WClass.PISTOL else 1.0)
	if not cls in [Defs.WClass.LAUNCHER, Defs.WClass.GL, Defs.WClass.FLAMER] and eject != null and not _casings.is_empty():
		var c: Array = _casings[_ci]
		_ci = (_ci + 1) % _casings.size()
		var m: MeshInstance3D = c[0]
		var gb := eject.global_basis
		m.global_position = eject.global_position
		m.global_basis = gb * Basis(Vector3.RIGHT, PI * 0.5)
		c[1] = gb.x * randf_range(2.2, 3.2) + gb.y * randf_range(1.2, 2.2) + gb.z * randf_range(0.0, 0.6)
		c[2] = 1.2
		c[3] = Vector3(randf_range(-20, 20), randf_range(-20, 20), randf_range(-20, 20))
		m.visible = true

func start_reload(duration: float) -> void:
	reload_t = 0.0
	reload_len = maxf(duration, 0.5)
	inspect_t = -1.0
	_snd_marks.clear()

func start_inspect() -> void:
	if reload_t >= 0.0: return
	inspect_t = 0.0

func lower(hold: float) -> void:
	lower_t = 1.0
	lower_hold = hold

# ------------------------------------------------------------------ per frame
## st: {ads, speed (m/s), sprint, mouse (Vector2), crouch, lean, cam_fov, grounded, stamina}
func tick(dt: float, st: Dictionary) -> void:
	if weapon == null: return
	fov_scale = tan(deg_to_rad(float(st.get("cam_fov", 75.0)) * 0.5)) / tan(deg_to_rad(VM_FOV * 0.5))
	for m in _mats.values(): m.set_shader_parameter("fov_scale", fov_scale)
	for m in _flash_mats: m.set_shader_parameter("fov_scale", fov_scale)
	var want_ads := 1.0 if st.get("ads", false) and reload_t < 0.0 and sprint_t < 0.5 else 0.0
	ads_t = move_toward(ads_t, want_ads, dt / maxf(float(st.get("ads_time", 0.22)), 0.05))
	sprint_t = move_toward(sprint_t, 1.0 if st.get("sprint", false) else 0.0, dt * 5.0)
	crouch_t = move_toward(crouch_t, float(st.get("crouch", 0.0)), dt * 4.0)
	lean = float(st.get("lean", 0.0))
	var spd: float = st.get("speed", 0.0)
	if st.get("grounded", true) and spd > 0.3:
		bob_phase += dt * (6.0 + spd * 1.3)
		bob_amt = move_toward(bob_amt, clampf(spd / 5.0, 0.0, 1.4), dt * 4.0)
	else:
		bob_amt = move_toward(bob_amt, 0.0, dt * 4.0)
	var md: Vector2 = st.get("mouse", Vector2.ZERO)
	lag = lag.lerp(Vector2(clampf(-md.x * 0.0009, -0.06, 0.06), clampf(-md.y * 0.0009, -0.05, 0.05)), clampf(dt * 12.0, 0.0, 1.0))
	var rp := sp_pos.step(dt)
	var rr := sp_rot.step(dt)
	kick = clampf(rp.z, -0.02, 0.12); kick_rot = clampf(rr.x, -4.0, 13.0); kick_side = rr.y; kick_roll = rr.z
	_heat = maxf(0.0, _heat - dt * 0.35)
	# jump and land: the gun floats up in the air and drops on landing
	var on_g: bool = st.get("grounded", true)
	if not on_g:
		_fall = float(st.get("vy", 0.0))
		sp_land.v.y += clampf(-_fall * 0.12, -0.5, 0.6) * dt * 6.0
	elif _air: sp_land.kick(Vector3(0, clampf(_fall * 0.14, -1.3, -0.25), 0))
	_air = not on_g
	var ld := sp_land.step(dt)
	if lower_hold > 0.0: lower_hold -= dt
	else: lower_t = move_toward(lower_t, 0.0, dt * 2.6)
	# --- base pose
	var a := ads_t * ads_t * (3.0 - 2.0 * ads_t)
	var ads_pos := Vector3(0, -sight_y, -ads_z)
	var pos := hip.lerp(ads_pos, a)
	var rot := Vector3.ZERO
	# idle breathing + bob
	var t := Time.get_ticks_msec() * 0.001
	var bm := (1.0 - a * 0.85)
	pos += Vector3(sin(bob_phase) * 0.012, -absf(cos(bob_phase)) * 0.012, 0) * bob_amt * bm
	pos.y += sin(t * 1.6) * 0.0016 * (1.0 - a * 0.7)
	rot.z += sin(bob_phase) * 0.02 * bob_amt * bm
	# mouse lag sway
	rot.y += lag.x * (1.0 - a * 0.6)
	rot.x += lag.y * (1.0 - a * 0.6)
	pos.x += lag.x * 0.05 * (1.0 - a)
	# sprint: cant and lower
	var sp := sprint_t * sprint_t
	pos += Vector3(0.05, -0.06, 0.04) * sp
	rot += Vector3(-0.35, 0.65, 0.25) * sp
	# crouch: tiny tilt
	rot.z += crouch_t * 0.04 * (1.0 - a)
	# lean
	rot.z += lean * 0.12
	# lowered (draw / throw / meds)
	var lw := lower_t * lower_t
	pos += Vector3(0.0, -0.22, 0.05) * lw
	rot.x -= 0.6 * lw
	# recoil
	pos.z += kick
	pos.y += kick * 0.15 + rp.y * 0.4 + ld.y * (1.0 - a * 0.6)
	rot.x += ld.y * 1.6 * (1.0 - a * 0.7)
	rot.x += deg_to_rad(kick_rot) * (0.6 if a > 0.5 else 1.0)
	rot.y += deg_to_rad(kick_side)
	rot.z += deg_to_rad(kick_roll) * (1.0 - a * 0.5)
	# reload
	var l_off := Vector3.ZERO
	var mag_off := Vector3.ZERO
	var mag_vis := true
	var bolt_off := 0.0
	if _bolt_t > 0.0:
		# every shot throws the bolt back; pump and bolt guns take their time
		var slow := cls == Defs.WClass.SHOTGUN or weapon_name == "Sniper rifle"
		_bolt_t = maxf(0.0, _bolt_t - dt / (0.45 if slow else 0.07))
		bolt_off = (0.10 if cls == Defs.WClass.SHOTGUN else 0.045) * sin(PI * clampf(_bolt_t * 1.25, 0.0, 1.0))
		if slow:
			rot.z += 0.10 * sin(PI * _bolt_t) * (1.0 - a * 0.5)
			l_off = Vector3(0, 0, bolt_off) if cls == Defs.WClass.SHOTGUN else Vector3.ZERO
	if reload_t >= 0.0:
		reload_t += dt / reload_len
		var r := reload_t
		var tilt := _bell(r, 0.05, 0.9)
		rot.z += 0.45 * tilt
		rot.x += 0.15 * tilt
		pos += Vector3(-0.03, -0.035, 0.03) * tilt
		if cls == Defs.WClass.LAUNCHER:
			if r < 0.45:
				mag_off = Vector3(0, -0.4, 0.3) * _ease(r / 0.45)
				l_off = Vector3(0, -0.25, 0.2) * _ease(r / 0.45)
			elif r < 0.8:
				var k := 1.0 - _ease((r - 0.45) / 0.35)
				mag_off = Vector3(0, -0.4, 0.3) * k
				l_off = Vector3(0, -0.25, 0.2) * k
			_mark("mag_out", r, 0.2)
			_mark("mag_in", r, 0.78)
		else:
			# mag out (0.15-0.35), away (0.35-0.55), in (0.55-0.68), bolt (0.75-0.88)
			var mag_world := Vector3(0, -0.12, -0.1)
			if r < 0.15:
				l_off = (mag_world - hand_l_local) * _ease(r / 0.15)
			elif r < 0.35:
				var k2 := _ease((r - 0.15) / 0.2)
				l_off = (mag_world - hand_l_local) + Vector3(0, -0.3, 0.1) * k2
				mag_off = Vector3(0, -0.3, 0.1) * k2
				mag_vis = k2 < 0.8
			elif r < 0.55:
				var k3 := _ease((r - 0.35) / 0.2)
				l_off = (mag_world - hand_l_local) + Vector3(0, -0.3, 0.1) * (1.0 - k3)
				mag_off = Vector3(0, -0.3, 0.1) * (1.0 - k3)
			elif r < 0.68:
				l_off = mag_world - hand_l_local
				if r < 0.6: mag_off.y = -0.02
			elif r < 0.75:
				l_off = (mag_world - hand_l_local) * (1.0 - _ease((r - 0.68) / 0.07))
			elif r < 0.9:
				var k4 := _bell(r, 0.75, 0.9)
				var bolt_pos := Vector3(0.05, 0.02, -0.02)
				l_off = (bolt_pos - hand_l_local) * k4
				bolt_off = 0.06 * _bell(r, 0.8, 0.88)
			_mark("mag_out", r, 0.17)
			_mark("mag_in", r, 0.6)
			if cls != Defs.WClass.PISTOL: _mark("bolt", r, 0.82)
		if reload_t >= 1.0: reload_t = -1.0
	elif inspect_t >= 0.0:
		inspect_t += dt / 2.6
		var b := _bell(inspect_t, 0.0, 1.0)
		rot += Vector3(0.25, -0.9, 0.55) * b
		pos += Vector3(-0.08, 0.05, 0.06) * b
		if inspect_t >= 1.0: inspect_t = -1.0
	weapon.position = pos
	weapon.rotation = rot
	if mag != null:
		mag.position = mag_off
		mag.visible = mag_vis
	if bolt != null: bolt.position = Vector3(0, 0, bolt_off)
	_update_arms(l_off)
	# muzzle flash follows the muzzle
	if _flash_t > 0.0:
		_flash_t -= dt
		flash.position = weapon.transform * muzzle.position
		flash.basis = (weapon.basis * Basis(Vector3(0, 0, 1), _flash_roll)).scaled(Vector3.ONE * _flash_scale)
		if _flash_t <= 0.0: flash.visible = false
	# casings
	for c in _casings:
		if c[2] > 0.0:
			c[2] -= dt
			var m: MeshInstance3D = c[0]
			c[1] += Vector3(0, -9.8, 0) * dt
			m.global_position += c[1] * dt
			var av: Vector3 = c[3]
			m.rotate(av.normalized() if av.length() > 0.01 else Vector3.UP, av.length() * dt * 0.1)
			if c[2] <= 0.0: m.visible = false

func _update_arms(l_off: Vector3) -> void:
	if arm_parts.size() < 2: return
	var hr := weapon.transform * hand_r_local
	var hl := weapon.transform * (hand_l_local) + weapon.basis * l_off
	var shoulders := [Vector3(0.3, -0.42, 0.12), Vector3(-0.3, -0.44, 0.02)]
	var hands := [hr, hl]
	for side in 2:
		var parts: Array = arm_parts[side]
		var h: Vector3 = hands[side]
		var sh: Vector3 = shoulders[side]
		var sgn := 1.0 if side == 0 else -1.0
		var elbow: Vector3 = h.lerp(sh, 0.55) + Vector3(0.05 * sgn, -0.1, 0.02)
		_seg(parts[0], h + (elbow - h).normalized() * 0.02, elbow, 0.075)
		_seg(parts[1], elbow, sh, 0.095)
		var hand: MeshInstance3D = parts[2]
		hand.position = h
		hand.basis = _look(elbow - h, Vector3(0.062, 0.058, 0.11))
		var cuff: MeshInstance3D = parts[3]
		cuff.position = h + (elbow - h).normalized() * 0.06
		cuff.basis = _look(elbow - h, Vector3(0.08, 0.08, 0.03))

## Basis whose local Z points along d, columns scaled by s (local scale).
func _look(d: Vector3, s := Vector3.ONE) -> Basis:
	var z := d.normalized()
	var ref := Vector3.UP if absf(z.y) < 0.95 else Vector3.RIGHT
	var x := ref.cross(z).normalized()
	return Basis(x * s.x, z.cross(x) * s.y, z * s.z)

func _seg(mi: MeshInstance3D, a: Vector3, b: Vector3, w: float) -> void:
	var L := maxf(a.distance_to(b), 0.01)
	mi.position = (a + b) * 0.5
	mi.basis = _look(b - a, Vector3(w, w, L))

func _mark(nm: String, r: float, at: float) -> void:
	if r >= at and not _snd_marks.has(nm):
		_snd_marks[nm] = true
		if FX.I != null: FX.I.sound2d_key(nm, 0.7)

static func _ease(x: float) -> float:
	var k := clampf(x, 0.0, 1.0)
	return k * k * (3.0 - 2.0 * k)

static func _bell(x: float, a: float, b: float) -> float:
	if x <= a or x >= b: return 0.0
	var k := (x - a) / (b - a)
	return sin(k * PI)
