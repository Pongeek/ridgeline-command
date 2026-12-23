class_name WorldWater
## OWNER: world agent. River + lake water surface at World.WATER_Y: a mesh covering only wet cells (4 m grid)
## with a shader: small waves, ripple normals, depth-based color, refraction of the riverbed, shore foam.

const WATER_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec3 shallow_tint = vec3(0.55, 0.78, 0.72);
uniform vec3 deep_col = vec3(0.035, 0.11, 0.12);
global uniform float rg_sand;
global uniform vec2 rg_wind;
global uniform float rg_wet;
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(wp.x * 0.25 + TIME * 1.2) * 0.035 + sin(wp.z * 0.31 - TIME * 0.9) * 0.035;
	VERTEX.y += (sin(wp.x * 0.4 + TIME * 2.6) + sin(wp.z * 0.33 + TIME * 2.1)) * 0.05 * length(rg_wind);
}
vec3 wave_n(vec2 p, float t, vec3 eye) {
	float dx = cos(p.x * 0.25 + t * 1.2) * 0.25 * 0.035;
	float dz = cos(p.y * 0.31 - t * 0.9) * 0.31 * 0.035;
	vec2 d1 = normalize(vec2(0.8, 0.6));
	vec2 d2 = normalize(vec2(-0.5, 0.86));
	vec2 d3 = normalize(vec2(0.2, -0.98));
	float f1 = dot(p, d1) * 1.7 + t * 2.1;
	float f2 = dot(p, d2) * 2.9 - t * 2.7;
	float f3 = dot(p, d3) * 5.3 + t * 3.4;
	float gale = 1.0 + length(rg_wind) * 1.4;
	vec2 g = d1 * cos(f1) * 0.05 + d2 * cos(f2) * 0.035 + d3 * cos(f3) * 0.02;
	g *= gale;
	vec2 rc = floor(p * 3.0); float rh = fract(sin(dot(rc, vec2(12.98, 78.23))) * 43758.5); float rt = fract(t * 0.9 + rh);
	vec2 rd = fract(p * 3.0) - 0.5; float rl = length(rd);
	g += rd / max(rl, 0.05) * sin((rl - rt * 0.5) * 50.0) * smoothstep(0.08, 0.0, abs(rl - rt * 0.5)) * 0.25 * (1.0 - rt) * rg_wet * clamp(1.0 - length(p - eye.xz) / 45.0, 0.0, 1.0);
	return normalize(vec3(-(dx + g.x), 1.0, -(dz + g.y)));
}
void fragment() {
	vec3 n = wave_n(wp.xz, TIME, CAMERA_POSITION_WORLD);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	float scene_z = -v.z / v.w;
	float thick = max(scene_z + VERTEX.z, 0.0);
	float k = 1.0 - exp(-thick * 0.6);
	vec2 off = n.xz * 0.03 * clamp(thick, 0.0, 1.0);
	vec3 refr = textureLod(screen_tex, SCREEN_UV + off, 0.0).rgb;
	float foam = (1.0 - smoothstep(0.0, 0.35, thick)) * (0.6 + 0.4 * sin(TIME * 2.0 + wp.x * 2.1 + wp.z * 1.3));
	ALBEDO = mix(mix(deep_col, vec3(0.13, 0.12, 0.07), rg_sand * 0.6) * k, vec3(0.9), foam * 0.45);
	EMISSION = refr * shallow_tint * (1.0 - k) * (1.0 - foam * 0.5);
	ROUGHNESS = 0.05;
	METALLIC = 0.0;
	SPECULAR = 0.65;
	ALPHA = 1.0;
}
"""

static func make(w: World) -> Node3D:
	var root := Node3D.new()
	root.name = "Water"
	w.add_child(root)
	var g := 4
	var n := World.N / g
	var verts := PackedVector3Array()
	var y := World.WATER_Y
	for jz in n:
		for jx in n:
			var x0 := jx * g; var z0 := jz * g
			var wet := false
			for c in [[0, 0], [g, 0], [0, g], [g, g], [g / 2, g / 2]]:
				var k: int = (z0 + c[1]) * (World.N + 1) + (x0 + c[0])
				if w.h[k] < y + 0.25: wet = true; break
			if not wet: continue
			var a := Vector3(x0 - World.HALF, y, z0 - World.HALF)
			var b := a + Vector3(g, 0, 0)
			var c2 := a + Vector3(0, 0, g)
			var d := a + Vector3(g, 0, g)
			verts.append_array([a, b, c2, b, d, c2])
	if verts.is_empty(): return root
	var nrm := PackedVector3Array()
	nrm.resize(verts.size())
	nrm.fill(Vector3.UP)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = nrm
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var sh := Shader.new()
	sh.code = WATER_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return root
