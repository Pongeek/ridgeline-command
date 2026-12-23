class_name CombatLens
extends CanvasLayer
## Full-screen first-person lens pass, drawn over the 3D view and under the HUD.
## Aiming: soft blurred edges, colour fringing, vignette. Scope: a round glass lens with barrel distortion and an
## eye-relief shadow that drifts with sway and recoil. Also hurt / blast / low-health looks. Off in command view.

var rect: ColorRect
var mat: ShaderMaterial

const CODE := """
shader_type canvas_item;
uniform sampler2D scr : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float ads = 0.0;
uniform float scope = 0.0;
uniform float hurt = 0.0;
uniform float blast = 0.0;
uniform float low = 0.0;
uniform float pulse = 0.0;
uniform float suppress = 0.0;
uniform float splat = 0.0;
uniform float seed = 0.0;
uniform vec2 eye = vec2(0.0);
uniform float aspect = 1.777;

vec3 fringe(vec2 uv, vec2 d, float ca, float lod) {
	return vec3(textureLod(scr, uv + d * ca, lod).r, textureLod(scr, uv, lod).g, textureLod(scr, uv - d * ca, lod).b);
}
float h1(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1)) + seed) * 43758.5453); }
float drops(vec2 p, float n, float dens) {
	vec2 g = p * n;
	vec2 id = floor(g);
	float a = 0.0;
	for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
		vec2 c = id + vec2(float(x), float(y));
		if (h1(c) > dens) continue;
		vec2 o = c + 0.5 + (vec2(h1(c + 7.0), h1(c + 13.0)) - 0.5) * 0.7;
		vec2 q = g - o;
		if (q.y > 0.0) q.y *= mix(1.0, 0.45, 1.0 - splat);      // runs down as it fades
		float rr = 0.12 + 0.26 * h1(c + 3.0);
		float an = atan(q.y, q.x);
		float rag = rr * (0.84 + 0.11 * sin(an * 2.0 + h1(c) * 40.0) + 0.05 * sin(an * 3.0 + h1(c + 5.0) * 40.0));
		a = max(a, 1.0 - smoothstep(rag * 0.82, rag, length(q)));
	}
	return a;
}
void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
	float r = length(p);
	vec3 c;
	if (scope > 0.5) {
		float R = 0.44;
		float k = r / R;
		// glass: magnifies the middle a little and bends hard at the rim
		vec2 q = p * (1.0 - 0.10 * (1.0 - k * k) + 0.16 * pow(k, 6.0));
		vec2 suv = q / vec2(aspect, 1.0) + 0.5;
		vec2 dir = p / vec2(aspect, 1.0);
		c = fringe(suv, dir, 0.004 + 0.022 * pow(k, 4.0), smoothstep(0.72, 1.0, k) * 2.5);
		c *= mix(vec3(1.0), vec3(0.93, 1.02, 0.97), 0.7);
		// eye-relief shadow slides when the rifle moves
		float sh = length(p - eye) / R;
		c *= 1.0 - smoothstep(0.80, 1.04, sh);
		// faint coating reflection on the rim
		c += vec3(0.10, 0.16, 0.22) * smoothstep(0.88, 0.97, k) * (1.0 - smoothstep(0.97, 1.0, k)) * (0.5 - p.y);
		// outside: black housing, a hint of blurred world beyond
		vec3 o = textureLod(scr, uv, 5.0).rgb * 0.05 * smoothstep(1.12, 1.9, k);
		c = mix(c, o, smoothstep(0.992, 1.004, k));
	} else {
		float edge = smoothstep(0.22, 0.85, r);
		vec2 dir = uv - 0.5;
		vec2 suv = 0.5 + dir * (1.0 - ads * 0.03 * (1.0 - r));
		float ca = ads * 0.006 * edge + blast * 0.03 + hurt * 0.012 * edge + suppress * 0.006 * edge;
		c = fringe(suv, dir, ca, ads * edge * 2.6 + blast * 3.0 + suppress * edge * 1.6);
		c *= 1.0 - ads * 0.55 * smoothstep(0.3, 0.95, r);
	}
	float g = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, vec3(g) * vec3(1.06, 0.97, 0.95), low * 0.75 + blast * 0.4);
	c = mix(c, c * vec3(1.18, 1.08, 0.94) + 0.012, pulse);
	if (splat > 0.0 && scope < 0.5) {
		float a = max(drops(p, 5.0, 0.22), drops(p + 3.7, 13.0, 0.2)) * smoothstep(0.12, 0.62, r);
		c = mix(c, textureLod(scr, uv, 3.0).rgb * vec3(0.42, 0.02, 0.02) + vec3(0.05, 0.0, 0.0), a * min(splat * 1.6, 0.92));
	}
	COLOR = vec4(c, 1.0);
}
"""

func _init() -> void:
	layer = 0
	rect = ColorRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sh := Shader.new()
	sh.code = CODE
	mat = ShaderMaterial.new()
	mat.shader = sh
	rect.material = mat
	add_child(rect)
	visible = false

func update(p) -> void:
	var on: bool = p.active() and p.mode == "soldier" and not p.dead_cam
	var e: float = p.ads_t * p.ads_t * (3.0 - 2.0 * p.ads_t) if on else 0.0
	var need: bool = on and (e > 0.01 or p.hurt > 0.01 or p.blast_fx > 0.01 or p.low_hp > 0.01 or p.kill_pulse > 0.01 or p.suppress_fx > 0.02 or p.splat > 0.0)
	visible = need
	if not need: return
	var vs := rect.get_viewport_rect().size
	mat.set_shader_parameter("aspect", vs.x / maxf(vs.y, 1.0))
	mat.set_shader_parameter("ads", e * (1.0 if p.scoped else CoreSettings.lens))
	mat.set_shader_parameter("scope", 1.0 if p.scoped else 0.0)
	mat.set_shader_parameter("hurt", p.hurt)
	mat.set_shader_parameter("blast", p.blast_fx)
	mat.set_shader_parameter("low", p.low_hp)
	mat.set_shader_parameter("pulse", p.kill_pulse)
	mat.set_shader_parameter("suppress", p.suppress_fx)
	mat.set_shader_parameter("splat", p.splat)
	mat.set_shader_parameter("seed", p.splat_seed)
	mat.set_shader_parameter("eye", Vector2(p._kick.x + p._sway.x * 0.35, p._kick.y + p._sway.y * 0.35) * 0.05)
