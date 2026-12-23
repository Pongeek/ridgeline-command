class_name World
extends Node3D
## OWNER: world agent. The battlefield "Ridgeline Valley": 800 m heightmap (1 m cells) with a river that splits
## around an island town (Old Town), two stone bridges to the island, a steel bridge in the west, a ford in the
## east, a lake, villages (Millbrook, Orchard Hill), farms, forests, two bases. Chunked vertex-colored terrain
## mesh + per-chunk HeightMapShape3D collision (both updated locally by craters).
## Layout/placement lives in WorldLayout (world_layout.gd), props in WorldProps, water in WorldWater.

const N := 800            # cells per side, 1 m each
const HALF := 400.0
const CH := 80            # cells per chunk (render + collision tile)
const NC := N / CH
const WATER_Y := 2.0
const POINT_NAMES := ["Millbrook", "Old Town", "Orchard Hill"]
static var POINTS: Array[Vector2] = [Vector2(-232, 42), Vector2(0, 0), Vector2(232, -42)]
static var BASES: Array[Vector2] = [Vector2(0, -322), Vector2(0, 322)]
static var I: World

const LAKE := Vector2(-250, -172)
const LAKE_R := 58.0
const FORD_X := 150.0
const DECK_Y := WATER_Y + 3.2

var h := PackedFloat32Array()        # (N+1)^2 heights
var col := PackedColorArray()        # (N+1)^2 colors
var surf := PackedByteArray()        # (N+1)^2 ground kind (SURF_*)
var rd := PackedFloat32Array()       # distance to nearest road centerline (capped)
var ry := PackedFloat32Array()       # road target height
enum { G_GRASS, G_DIRT, G_FIELD, G_ROCK, G_SAND, G_PAVED, G_WATER, G_FOREST, G_BASE, G_BUILT }

var n_lo := FastNoiseLite.new()
var n_mid := FastNoiseLite.new()
var n_hi := FastNoiseLite.new()
var n_col := FastNoiseLite.new()
var n_forest := FastNoiseLite.new()

var chunks := {}                     # Vector2i -> MeshInstance3D
var chunk_arr := {}                  # Vector2i -> [verts, normals, colors]
var tiles := {}                      # Vector2i -> HeightMapShape3D
var tile_data := {}                  # Vector2i -> PackedFloat32Array
var _idx_shared := PackedInt32Array()
var terrain_body: StaticBody3D
var dirty_chunks := {}
var dirty_tiles := {}
var dirty_buildings := {}            # Building -> true (support checks pending)

var buildings: Array = []            # every Building (houses, bridges, walls, cars ...)
var bridges: Array = []              # Building (is_bridge)
var trees: Array = []                # TreeProp
var tree_grid := {}                  # Vector2i(16 m cell) -> Array[TreeProp]
var crossings: Array = []            # {a: Vector3, b: Vector3, bridge: Building or null, ok: bool}
var debris: WorldDebris
var props: WorldProps
var water: Node3D
var build_ms := 0

# layout data filled by WorldLayout.plan()
var roads: Array = []                # Array of PackedVector2Array
var zones: Array = []                # flatten zones {c, hx, hz, yaw, margin, y, circle}
var fields: Array = []               # {c, hx, hz, yaw, kind}
var paved: Array = []                # {c, hx, hz, yaw, kind}
var specs: Array = []                # structure specs (see WorldLayout)
var hills: Array = []                # [Vector2 c, amp, radius]

static var _terrain_mat: ShaderMaterial
const TERRAIN_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
global uniform float rg_snow;
global uniform float rg_wet;
global uniform float rg_sand;
varying vec3 wp;
varying vec3 wn;
float vn2(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f); vec4 h = fract(sin(vec4(dot(i, vec2(127.1, 311.7)), dot(i + vec2(1.0, 0.0), vec2(127.1, 311.7)), dot(i + vec2(0.0, 1.0), vec2(127.1, 311.7)), dot(i + vec2(1.0, 1.0), vec2(127.1, 311.7)))) * 43758.5453); return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y); }
float h3(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
void vertex() { wn = normalize(mat3(MODEL_MATRIX) * NORMAL); wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float n = h3(floor(wp * 5.0));
	float n2 = h3(floor(wp * 1.25) + 17.0);
	vec3 c = COLOR.rgb * (0.88 + 0.16 * n + 0.07 * n2);
	float p1 = vn2(wp.xz * 0.16) * 0.65 + vn2(wp.xz * 0.55) * 0.35;
	float flat_k = smoothstep(0.93, 0.995, wn.y);
	float puddle = rg_wet * flat_k * smoothstep(0.60, 0.66, p1 + 0.06 * rg_wet);
	c *= 1.0 - 0.35 * rg_wet - 0.25 * puddle;
	// desert: grass turns to rippled sand, roads and paving get a dusting
	if (rg_sand > 0.0) {
		float green = smoothstep(-0.03, 0.05, COLOR.g - max(COLOR.r, COLOR.b));
		float rip = 0.5 + 0.5 * sin(wp.x * 1.1 + wp.z * 2.3 + vn2(wp.xz * 0.12) * 14.0);
		vec3 sand = mix(vec3(0.40, 0.235, 0.105), vec3(0.54, 0.345, 0.165), p1) * (0.93 + 0.09 * n) * (0.94 + 0.08 * rip);
		c = mix(c, sand, rg_sand * max(green, 0.30 + 0.45 * smoothstep(0.45, 0.7, p1)));
	}
	// snow lies on flat ground, thins on slopes, road and drifts show through in patches
	float cover = rg_snow * smoothstep(0.62, 0.88, wn.y) * (0.62 + 0.75 * p1);
	cover = smoothstep(0.30, 0.55, cover + 0.10 * (n - 0.5));
	c = mix(c, vec3(0.84, 0.87, 0.92) * (0.94 + 0.06 * n), cover);
	ALBEDO = c;
	ROUGHNESS = mix(mix(0.96 - n * 0.06, 0.6, rg_wet * 0.6), 0.04, puddle);
	SPECULAR = mix(0.5, 0.75, puddle);
}
"""

func _init() -> void:
	I = self

# ================================================================ static queries
static func height(x: float, z: float) -> float:
	var w := I
	if w == null or w.h.is_empty(): return 0.0
	var fx := clampf(x + HALF, 0.0, N - 0.001)
	var fz := clampf(z + HALF, 0.0, N - 0.001)
	var ix := int(fx); var iz := int(fz)
	var tx := fx - ix; var tz := fz - iz
	var s := N + 1
	var k := iz * s + ix
	var a := w.h[k]; var b := w.h[k + 1]
	var c := w.h[k + s]; var d := w.h[k + s + 1]
	# same triangle split as the render mesh / heightmap (a-b-c, b-d-c)
	if tx + tz <= 1.0: return a + (b - a) * tx + (c - a) * tz
	return d + (c - d) * (1.0 - tx) + (b - d) * (1.0 - tz)

static func normal_at(x: float, z: float) -> Vector3:
	var e := 1.0
	return Vector3(height(x - e, z) - height(x + e, z), 2.0 * e, height(x, z - e) - height(x, z + e)).normalized()

static func ground(x: float, z: float) -> Vector3: return Vector3(x, height(x, z), z)
static func ground2(p: Vector2) -> Vector3: return Vector3(p.x, height(p.x, p.y), p.y)

## Highest walkable surface (terrain, roofs, floors, bridges) at x,z via a down ray. Falls back to terrain.
static func surface_y(x: float, z: float, from_y := 160.0) -> float:
	var gy := height(x, z)
	if U.space == null: return gy
	var ex: Array = []
	var from := Vector3(x, from_y, z)
	var to := Vector3(x, gy - 1.0, z)
	for i in 4:
		var r := U.ray(from, to, U.L_WORLD, ex)
		if r.is_empty(): return gy
		if r.collider is TreeProp:
			ex.append(r.collider.get_rid())
			continue
		return maxf(r.position.y, gy)
	return gy

static func is_water(x: float, z: float) -> bool: return height(x, z) < WATER_Y - 0.05
## Water depth at x,z (0 on dry land). Tanks can ford < 1.1 m.
static func water_depth(x: float, z: float) -> float: return maxf(WATER_Y - height(x, z), 0.0)
static func is_deep(x: float, z: float) -> bool: return height(x, z) < WATER_Y - 1.1

## Helipad center of a team's base (flat, clear).
## Same spot core's base layout uses for the helipad structure (right * 19 - forward * 30).
static func helipad(team: int) -> Vector3:
	var b: Vector2 = BASES[clampi(team, 0, 1)]
	var f := (-b).normalized() if b.length() > 1.0 else Vector2(0, 1)
	var right := Vector2(-f.y, f.x)
	var p := b + right * 19.0 - f * 30.0
	return ground(p.x, p.y)

# river geometry (shared by generation and routing)
static func river_z(x: float) -> float:
	var s := smoothstep(55.0, 150.0, absf(x))
	return (22.0 * sin(x * 0.009) + 6.0 * sin(x * 0.023)) * s
static func river_off(x: float) -> float: return 47.0 * exp(-pow(x / 90.0, 2.0))
static func river_w(x: float) -> float: return lerpf(11.0, 9.0, clampf(river_off(x) / 20.0, 0.0, 1.0))
static func river_d(x: float, z: float) -> float:
	var zr := river_z(x)
	var o := river_off(x)
	return minf(absf(z - zr - o), absf(z - zr + o))
static func river_profile(d: float, w: float, x: float) -> float:
	var depth := lerpf(2.9, 0.55, exp(-pow((x - FORD_X) / 13.0, 2.0)))
	var t := d / w
	return WATER_Y - depth * (1.0 - t * t) + 0.6 * t * t * t * t

## -1 south bank, 0 island, 1 north bank
static func side_of(x: float, z: float) -> int:
	var zr := river_z(x)
	var o := river_off(x)
	if o > river_w(x) + 2.0:
		if z > zr + o: return 1
		if z < zr - o: return -1
		return 0
	return 1 if z > zr else -1

# ================================================================ build
func build() -> void:
	var t0 := Time.get_ticks_msec()
	n_lo.seed = 4242; n_lo.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; n_lo.frequency = 0.0032
	n_lo.fractal_type = FastNoiseLite.FRACTAL_NONE
	n_mid.seed = 777; n_mid.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; n_mid.frequency = 0.011
	n_mid.fractal_type = FastNoiseLite.FRACTAL_NONE
	n_hi.seed = 99; n_hi.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; n_hi.frequency = 0.05
	n_hi.fractal_type = FastNoiseLite.FRACTAL_NONE
	n_col.seed = 31; n_col.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; n_col.frequency = 0.03
	n_col.fractal_type = FastNoiseLite.FRACTAL_NONE
	n_forest.seed = 1234; n_forest.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; n_forest.frequency = 0.009
	n_forest.fractal_type = FastNoiseLite.FRACTAL_FBM; n_forest.fractal_octaves = 2
	TreeProp.reset_static()
	debris = WorldDebris.new(); debris.name = "Debris"; add_child(debris)
	props = WorldProps.new(); props.name = "Props"; add_child(props)
	WorldLayout.plan(self)
	var t := Time.get_ticks_msec()
	_gen_heights()
	var t_h0 := Time.get_ticks_msec() - t
	_apply_zones(zones)
	var t_h1 := Time.get_ticks_msec() - t
	_stamp_roads()
	var t_h2 := Time.get_ticks_msec() - t
	var foot := WorldLayout.footprints(self)
	_apply_zones(foot)
	_final_carve()
	var t_h := Time.get_ticks_msec() - t
	print("  heights: noise/river %d, zones %d, roads %d, total %d ms" % [t_h0, t_h1, t_h2, t_h])
	t = Time.get_ticks_msec()
	_gen_colors()
	WorldLayout.paint(self)
	var t_c := Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	_make_chunks()
	_make_occluder()
	_make_collision()
	var t_m := Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	WorldLayout.spawn(self)
	var t_b := Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	WorldLayout.vegetation(self)
	props.finish()
	TreeProp.build_render(self)
	water = WorldWater.make(self)
	var t_v := Time.get_ticks_msec() - t
	build_ms = Time.get_ticks_msec() - t0
	var blocks := 0
	for b in buildings: blocks += (b as Building).total_cells
	print("World built in %d ms (heights %d, colors %d, mesh+col %d, structures %d, veg/props %d) - %d structures, %d blocks, %d trees" % [build_ms, t_h, t_c, t_m, t_b, t_v, buildings.size(), blocks, trees.size()])

# ---------------------------------------------------------------- heights
func _gen_heights() -> void:
	var s := N + 1
	h.resize(s * s)
	rd.resize(s * s); rd.fill(99.0)
	ry.resize(s * s)
	surf.resize(s * s); surf.fill(G_GRASS)
	# pass 1: noise
	for iz in s:
		var z := iz - HALF
		var row := iz * s
		for ix in s:
			var x := ix - HALF
			h[row + ix] = 9.0 + n_lo.get_noise_2d(x, z) * 10.0 + n_mid.get_noise_2d(x, z) * 3.0
	# pass 2: hills (bbox only)
	for hl in hills:
		var c: Vector2 = hl[0]
		var amp: float = hl[1]
		var r2: float = hl[2] * hl[2]
		var rr := int(hl[2] * 2.4)
		for iz in range(maxi(int(c.y + HALF) - rr, 0), mini(int(c.y + HALF) + rr, N) + 1):
			var dz := iz - HALF - c.y
			for ix in range(maxi(int(c.x + HALF) - rr, 0), mini(int(c.x + HALF) + rr, N) + 1):
				var dx := ix - HALF - c.x
				h[iz * s + ix] += amp * exp(-(dx * dx + dz * dz) / r2)
	# pass 3: river valley, banks, channel and the mountain rim (per-column river data precomputed)
	var czr := PackedFloat32Array(); czr.resize(s)
	var coff := PackedFloat32Array(); coff.resize(s)
	var cw := PackedFloat32Array(); cw.resize(s)
	for ix in s:
		var x := ix - HALF
		czr[ix] = river_z(x); coff[ix] = river_off(x); cw[ix] = river_w(x)
	for iz in s:
		var z := iz - HALF
		var row := iz * s
		var ez := absf(z)
		for ix in s:
			var x := ix - HALF
			var k := row + ix
			var v := h[k]
			var zr := czr[ix]
			var o := coff[ix]
			var w := cw[ix]
			var d := minf(absf(z - zr - o), absf(z - zr + o))
			if d < 160.0: v = lerpf(v, WATER_Y + 3.2, exp(-(d * d) / 4900.0) * 0.72)
			var e := maxf(absf(x), ez)
			if e > 330.0:
				var q := (e - 330.0) / 70.0
				var ridge := 0.55 + 0.9 * absf(n_mid.get_noise_2d(x * 0.6, z * 0.6))
				v += q * q * 52.0 * ridge * (1.0 - exp(-(d * d) / 900.0))
			if d < w: v = river_profile(d, w, x)
			elif d < w + 22.0: v = lerpf(WATER_Y + 0.6, v, smoothstep(w, w + 22.0, d))
			h[k] = v
	# pass 4: lake (bbox)
	for iz in range(int(LAKE.y + HALF) - 100, int(LAKE.y + HALF) + 101):
		for ix in range(int(LAKE.x + HALF) - 100, int(LAKE.x + HALF) + 101):
			var lx := ix - HALF - LAKE.x; var lz := iz - HALF - LAKE.y
			var ld2 := lx * lx + lz * lz
			if ld2 >= 10000.0: continue
			var lr := LAKE_R + n_mid.get_noise_2d(lx * 0.9, lz * 0.9) * 12.0
			var dl := sqrt(ld2) / lr
			var k := iz * s + ix
			if dl < 1.0: h[k] = WATER_Y - 3.6 * (1.0 - dl * dl) + 0.6 * dl * dl * dl * dl
			elif dl < 1.5: h[k] = lerpf(WATER_Y + 0.6, h[k], smoothstep(1.0, 1.5, dl))

## Flatten zones: {c: Vector2, hx, hz, yaw, margin, y (NAN = average of the core), circle}
func _apply_zones(list: Array) -> void:
	var s := N + 1
	for zn in list:
		var c: Vector2 = zn.c
		var hx: float = zn.hx
		var hz: float = zn.hz
		var m: float = zn.margin
		var yaw: float = zn.get("yaw", 0.0)
		var circle: bool = zn.get("circle", false)
		var ty: float = zn.get("y", NAN)
		if is_nan(ty):
			var sum := 0.0
			var cnt := 0
			for p in [Vector2.ZERO, Vector2(hx, hz) * 0.6, Vector2(-hx, hz) * 0.6, Vector2(hx, -hz) * 0.6, Vector2(-hx, -hz) * 0.6]:
				var q: Vector2 = c + (p as Vector2).rotated(-yaw)
				sum += _hraw(q.x, q.y); cnt += 1
			ty = sum / cnt
			zn.y = ty
		var rr := maxf(hx, hz) * 1.42 + m
		var ca := cos(yaw); var sa := sin(yaw)
		var strength: float = zn.get("strength", 1.0)
		for iz in range(maxi(int(c.y - rr + HALF), 0), mini(int(c.y + rr + HALF) + 1, N + 1)):
			for ix in range(maxi(int(c.x - rr + HALF), 0), mini(int(c.x + rr + HALF) + 1, N + 1)):
				var dx := ix - HALF - c.x; var dz := iz - HALF - c.y
				var dist := 0.0
				if circle:
					dist = maxf(sqrt(dx * dx + dz * dz) - hx, 0.0)
				else:
					var lx := absf(dx * ca - dz * sa) - hx
					var lz := absf(dx * sa + dz * ca) - hz
					dist = Vector2(maxf(lx, 0.0), maxf(lz, 0.0)).length()
				if dist >= m: continue
				var wgt := (1.0 - smoothstep(0.0, m, dist)) * strength
				var k := iz * s + ix
				h[k] = lerpf(h[k], ty, wgt)

func _hraw(x: float, z: float) -> float:
	var ix := clampi(int(round(x + HALF)), 0, N)
	var iz := clampi(int(round(z + HALF)), 0, N)
	return h[iz * (N + 1) + ix]

func _stamp_roads() -> void:
	var s := N + 1
	var R := 7
	for road in roads:
		var pl: PackedVector2Array = road
		# sample the polyline every 1.5 m
		var pts := PackedVector2Array()
		for i in pl.size() - 1:
			var a := pl[i]; var b := pl[i + 1]
			var n := maxi(int(a.distance_to(b) / 1.5), 1)
			for t in n: pts.append(a.lerp(b, float(t) / n))
		pts.append(pl[pl.size() - 1])
		var ys := PackedFloat32Array()
		ys.resize(pts.size())
		for i in pts.size(): ys[i] = _hraw(pts[i].x, pts[i].y)
		# smooth the road profile along its length
		var sm := PackedFloat32Array()
		sm.resize(pts.size())
		for i in pts.size():
			var acc := 0.0
			var cnt := 0
			for j in range(maxi(i - 6, 0), mini(i + 7, pts.size())):
				acc += ys[j]; cnt += 1
			sm[i] = acc / cnt
		for i in pts.size():
			var p := pts[i]
			if sm[i] < WATER_Y + 0.8: continue
			var cx := int(round(p.x + HALF)); var cz := int(round(p.y + HALF))
			for iz in range(maxi(cz - R, 0), mini(cz + R, N) + 1):
				for ix in range(maxi(cx - R, 0), mini(cx + R, N) + 1):
					var dx := ix - HALF - p.x; var dz := iz - HALF - p.y
					var d := sqrt(dx * dx + dz * dz)
					var k := iz * s + ix
					if d < rd[k]:
						rd[k] = d
						ry[k] = sm[i]
	for k in h.size():
		var d := rd[k]
		if d < 7.0:
			var wgt := 1.0 - smoothstep(2.6, 7.0, d)
			h[k] = lerpf(h[k], ry[k] - 0.08, wgt * 0.95)

## Make sure river channels and the lake stay water after all flattening.
func _final_carve() -> void:
	var s := N + 1
	for ix in s:
		var x := ix - HALF
		var zr := river_z(x)
		var o := river_off(x)
		var w := river_w(x)
		var lo := int(floor(zr - o - w - 1.0 + HALF))
		var hi := int(ceil(zr + o + w + 1.0 + HALF))
		for iz in range(maxi(lo, 0), mini(hi, N) + 1):
			var z := iz - HALF
			var d := minf(absf(z - zr - o), absf(z - zr + o))
			if d < w:
				var k := iz * s + ix
				var p := river_profile(d, w, x)
				# bridge embankments may push the edge a little; never fill the middle
				if d < w * 0.8 or h[k] < WATER_Y + 1.0: h[k] = minf(h[k], p)
	for iz in range(int(LAKE.y - 80 + HALF), int(LAKE.y + 80 + HALF)):
		for ix in range(int(LAKE.x - 80 + HALF), int(LAKE.x + 80 + HALF)):
			var lx := ix - HALF - LAKE.x; var lz := iz - HALF - LAKE.y
			var lr := LAKE_R + n_mid.get_noise_2d(lx * 0.9, lz * 0.9) * 12.0
			var dl := sqrt(lx * lx + lz * lz) / lr
			if dl < 0.9:
				var k := iz * s + ix
				h[k] = minf(h[k], WATER_Y - 3.6 * (1.0 - dl * dl) + 0.6 * dl * dl * dl * dl)

# ---------------------------------------------------------------- colors
func _gen_colors() -> void:
	var s := N + 1
	col.resize(s * s)
	var grass := Color(0.33, 0.45, 0.19)
	var grass2 := Color(0.46, 0.52, 0.23)
	var dry := Color(0.60, 0.55, 0.33)
	var forest := Color(0.24, 0.30, 0.15)
	var rock := Color(0.47, 0.45, 0.42)
	var rock2 := Color(0.56, 0.53, 0.48)
	var sand := Color(0.62, 0.56, 0.42)
	var mud := Color(0.33, 0.29, 0.22)
	var bed := Color(0.30, 0.31, 0.22)
	var dirt := Color(0.48, 0.38, 0.26)
	var rut := Color(0.36, 0.28, 0.20)
	for iz in s:
		var z := iz - HALF
		var row := iz * s
		for ix in s:
			var x := ix - HALF
			var k := row + ix
			var hg := h[k]
			var l := h[k - 1] if ix > 0 else hg
			var r := h[k + 1] if ix < N else hg
			var dn := h[k - s] if iz > 0 else hg
			var up := h[k + s] if iz < N else hg
			var slope := Vector2(l - r, dn - up).length() * 0.5
			var nk := n_col.get_noise_2d(x, z) * 0.5 + 0.5
			var c := grass.lerp(grass2, nk)
			c = c.lerp(dry, clampf((hg - 20.0) / 22.0, 0.0, 0.55))
			var fo := n_forest.get_noise_2d(x, z)
			var g := G_GRASS
			if fo > 0.18:
				c = c.lerp(forest, clampf((fo - 0.18) * 4.0, 0.0, 0.85))
				if fo > 0.25: g = G_FOREST
			if slope > 0.45:
				c = c.lerp(rock.lerp(rock2, nk), clampf((slope - 0.45) * 2.5, 0.0, 1.0))
				if slope > 0.7: g = G_ROCK
			if hg < WATER_Y + 0.9:
				var t := clampf((WATER_Y + 0.9 - hg) / 0.9, 0.0, 1.0)
				c = c.lerp(sand if nk > 0.5 else mud, t * 0.9)
				g = G_SAND
			if hg < WATER_Y:
				c = bed.lerp(mud, nk * 0.5)
				g = G_WATER
			var d := rd[k]
			if d < 4.2 and hg >= WATER_Y:
				var t2 := 1.0 - smoothstep(2.4, 4.2, d)
				var rc := dirt.lerp(rut, 0.75) if absf(d - 1.15) < 0.38 else dirt
				c = c.lerp(rc.lerp(dry, nk * 0.25), t2 * 0.92)
				if d < 3.0: g = G_DIRT
			var j := float(((ix * 73856093) ^ (iz * 19349663)) & 255) / 255.0 * 0.045 - 0.0225
			col[k] = Color(c.r + j, c.g + j, c.b + j * 0.6)
			surf[k] = g

## Recolor a rotated rect / circle region with a callback-free style. kind: "paved", "field_*", "base", "plaza", "yard"
func paint_rect(c: Vector2, hx: float, hz: float, yaw: float, kind: String, margin := 1.5) -> void:
	var s := N + 1
	var rr := maxf(hx, hz) * 1.42 + margin
	var ca := cos(yaw); var sa := sin(yaw)
	var r := RandomNumberGenerator.new()
	r.seed = int(c.x * 31.0 + c.y * 17.0)
	for iz in range(maxi(int(c.y - rr + HALF), 0), mini(int(c.y + rr + HALF) + 1, N + 1)):
		for ix in range(maxi(int(c.x - rr + HALF), 0), mini(int(c.x + rr + HALF) + 1, N + 1)):
			var dx := ix - HALF - c.x; var dz := iz - HALF - c.y
			var u := dx * ca - dz * sa
			var v := dx * sa + dz * ca
			var ox := absf(u) - hx; var oz := absf(v) - hz
			var dist := Vector2(maxf(ox, 0.0), maxf(oz, 0.0)).length()
			if dist > margin: continue
			var k := iz * s + ix
			if h[k] < WATER_Y: continue
			var wgt := 1.0 - smoothstep(0.0, margin, dist)
			var j := r.randf_range(-0.035, 0.035)
			var c2 := col[k]
			var g := surf[k]
			match kind:
				"paved":
					var cb := Color(0.52, 0.50, 0.47) if (int(floor(u)) + int(floor(v))) % 2 == 0 else Color(0.46, 0.44, 0.42)
					c2 = cb; g = G_PAVED
				"plaza":
					var ring := int(floor(sqrt(u * u + v * v) / 1.5)) % 2
					c2 = Color(0.60, 0.55, 0.48) if ring == 0 else Color(0.52, 0.47, 0.41); g = G_PAVED
				"base":
					c2 = Color(0.50, 0.46, 0.38).lerp(Color(0.44, 0.42, 0.36), r.randf()); g = G_BASE
				"concrete":
					c2 = Color(0.58, 0.58, 0.56) if (int(floor(u / 3.0)) + int(floor(v / 3.0))) % 2 == 0 else Color(0.54, 0.54, 0.52); g = G_BASE
				"yard":
					c2 = c2.lerp(Color(0.47, 0.40, 0.29), 0.7); g = G_DIRT
				"field_wheat":
					var row := int(floor(u / 1.4)) % 2
					c2 = Color(0.76, 0.64, 0.32) if row == 0 else Color(0.68, 0.56, 0.27); g = G_FIELD
				"field_plowed":
					var row2 := int(floor(u / 1.2)) % 2
					c2 = Color(0.38, 0.27, 0.18) if row2 == 0 else Color(0.31, 0.22, 0.15); g = G_FIELD
				"field_green":
					var row3 := int(floor(u / 1.4)) % 2
					c2 = Color(0.36, 0.52, 0.19) if row3 == 0 else Color(0.28, 0.40, 0.16); g = G_FIELD
				"field_sun":
					var row4 := int(floor(u / 1.4)) % 2
					c2 = Color(0.86, 0.70, 0.16) if row4 == 0 else Color(0.32, 0.42, 0.16); g = G_FIELD
				"field_lavender":
					var row5 := int(floor(u / 1.4)) % 2
					c2 = Color(0.52, 0.44, 0.68) if row5 == 0 else Color(0.30, 0.38, 0.22); g = G_FIELD
				"orchard":
					c2 = c2.lerp(Color(0.40, 0.50, 0.22), 0.5); g = G_GRASS
			col[k] = col[k].lerp(Color(c2.r + j, c2.g + j, c2.b + j), wgt)
			if wgt > 0.5: surf[k] = g

# ---------------------------------------------------------------- terrain mesh
static func terrain_material() -> ShaderMaterial:
	if _terrain_mat == null:
		var sh := Shader.new()
		sh.code = TERRAIN_SHADER
		_terrain_mat = ShaderMaterial.new()
		_terrain_mat.shader = sh
	return _terrain_mat

## Occlusion culling: a coarse copy of the ground that never rises above the real one, so hills hide what is behind them.
func _make_occluder() -> void:
	var st := 10
	var m := 2 * int(HALF) / st + 1
	var v := PackedVector3Array(); v.resize(m * m)
	for z in m:
		for x in m:
			var lo := 1e9
			for dz in range(-st, st + 1, 2):
				for dx in range(-st, st + 1, 2): lo = minf(lo, height(x * st - HALF + dx, z * st - HALF + dz))
			v[z * m + x] = Vector3(x * st - HALF, lo - 2.5, z * st - HALF)
	var ix := PackedInt32Array()
	for z in m - 1:
		for x in m - 1:
			var a := z * m + x
			ix.append_array([a, a + 1, a + m, a + 1, a + m + 1, a + m])
	var o := ArrayOccluder3D.new()
	o.set_arrays(v, ix)
	var oi := OccluderInstance3D.new()
	oi.occluder = o
	oi.name = "HillOccluder"
	add_child(oi)

func _make_chunks() -> void:
	var n := CH + 1
	_idx_shared.resize(CH * CH * 6)
	var t := 0
	for j in CH:
		for i in CH:
			var a := j * n + i
			_idx_shared[t] = a; _idx_shared[t + 1] = a + 1; _idx_shared[t + 2] = a + n
			_idx_shared[t + 3] = a + 1; _idx_shared[t + 4] = a + n + 1; _idx_shared[t + 5] = a + n
			t += 6
	for cz in NC:
		for cx in NC:
			var key := Vector2i(cx, cz)
			var mi := MeshInstance3D.new()
			mi.material_override = terrain_material()
			add_child(mi)
			chunks[key] = mi
			_fill_chunk(key)
			_upload_chunk(key)

func _fill_chunk(c: Vector2i) -> void:
	var s := N + 1
	var n := CH + 1
	var v := PackedVector3Array(); v.resize(n * n)
	var nr := PackedVector3Array(); nr.resize(n * n)
	var cl := PackedColorArray(); cl.resize(n * n)
	var x0 := c.x * CH; var z0 := c.y * CH
	for j in n:
		var iz := z0 + j
		for i in n:
			var ix := x0 + i
			var k := iz * s + ix
			var q := j * n + i
			v[q] = Vector3(ix - HALF, h[k], iz - HALF)
			var l := h[k - 1] if ix > 0 else h[k]
			var r := h[k + 1] if ix < N else h[k]
			var dn := h[k - s] if iz > 0 else h[k]
			var up := h[k + s] if iz < N else h[k]
			nr[q] = Vector3(l - r, 2.0, dn - up).normalized()
			cl[q] = col[k]
	chunk_arr[c] = [v, nr, cl]

func _upload_chunk(c: Vector2i) -> void:
	var a: Array = chunk_arr[c]
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = a[0]
	arr[Mesh.ARRAY_NORMAL] = a[1]
	arr[Mesh.ARRAY_COLOR] = a[2]
	arr[Mesh.ARRAY_INDEX] = _idx_shared
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	(chunks[c] as MeshInstance3D).mesh = m

## Refresh a cell range of the cached chunk arrays (after craters).
func _patch_chunks(ix0: int, iz0: int, ix1: int, iz1: int) -> void:
	var s := N + 1
	var n := CH + 1
	for cz in range(iz0 / CH - 1, iz1 / CH + 1):
		for cx in range(ix0 / CH - 1, ix1 / CH + 1):
			if cx < 0 or cz < 0 or cx >= NC or cz >= NC: continue
			var key := Vector2i(cx, cz)
			var x0 := cx * CH; var z0 := cz * CH
			var lo_x := maxi(ix0, x0); var hi_x := mini(ix1, x0 + CH)
			var lo_z := maxi(iz0, z0); var hi_z := mini(iz1, z0 + CH)
			if lo_x > hi_x or lo_z > hi_z: continue
			var a: Array = chunk_arr[key]
			var v: PackedVector3Array = a[0]
			var nr: PackedVector3Array = a[1]
			var cl: PackedColorArray = a[2]
			for iz in range(lo_z, hi_z + 1):
				for ix in range(lo_x, hi_x + 1):
					var k := iz * s + ix
					var q := (iz - z0) * n + (ix - x0)
					v[q] = Vector3(ix - HALF, h[k], iz - HALF)
					var l := h[k - 1] if ix > 0 else h[k]
					var r := h[k + 1] if ix < N else h[k]
					var dn := h[k - s] if iz > 0 else h[k]
					var up := h[k + s] if iz < N else h[k]
					nr[q] = Vector3(l - r, 2.0, dn - up).normalized()
					cl[q] = col[k]
			chunk_arr[key] = [v, nr, cl]
			dirty_chunks[key] = true
			# collision tile
			var td: PackedFloat32Array = tile_data[key]
			for iz in range(lo_z, hi_z + 1):
				for ix in range(lo_x, hi_x + 1):
					td[(iz - z0) * n + (ix - x0)] = h[iz * s + ix]
			tile_data[key] = td
			dirty_tiles[key] = true

func _make_collision() -> void:
	terrain_body = StaticBody3D.new()
	terrain_body.name = "Terrain"
	terrain_body.collision_layer = U.L_WORLD
	terrain_body.collision_mask = 0
	terrain_body.set_meta("terrain", true)
	terrain_body.set_meta("surface", "dirt")
	add_child(terrain_body)
	var s := N + 1
	var n := CH + 1
	for cz in NC:
		for cx in NC:
			var key := Vector2i(cx, cz)
			var td := PackedFloat32Array()
			for j in n:
				var start := (cz * CH + j) * s + cx * CH
				td.append_array(h.slice(start, start + n))
			var sh := HeightMapShape3D.new()
			sh.map_width = n
			sh.map_depth = n
			sh.map_data = td
			var cs := CollisionShape3D.new()
			cs.shape = sh
			cs.position = Vector3(cx * CH + CH * 0.5 - HALF, 0.0, cz * CH + CH * 0.5 - HALF)
			terrain_body.add_child(cs)
			tiles[key] = sh
			tile_data[key] = td

func _physics_process(dt: float) -> void:
	if not dirty_tiles.is_empty():
		for key in dirty_tiles: (tiles[key] as HeightMapShape3D).map_data = tile_data[key]
		dirty_tiles.clear()
	if not dirty_buildings.is_empty():
		var done: Array = []
		var budget := 3
		for b in dirty_buildings:
			if not is_instance_valid(b): done.append(b); continue
			if budget <= 0: break
			if (b as Building).tick_support(dt):
				done.append(b)
				budget -= 1
		for b in done: dirty_buildings.erase(b)

func _process(_dt: float) -> void:
	if not dirty_chunks.is_empty():
		for key in dirty_chunks: _upload_chunk(key)
		dirty_chunks.clear()

## Blast a crater into the ground: lowers terrain, raises a rim, scorches colors. Updates mesh + collision.
var _h0 := PackedFloat32Array()  # ground before the battle: holes stop 5 m below it
func crater(at: Vector3, radius: float, depth: float) -> void:
	radius = clampf(radius, 0.5, 12.0)
	if _h0.is_empty(): _h0 = h.duplicate()
	radius = maxf(radius, 1.3)          # smaller than the ground grid would leave no hole
	var s := N + 1
	var cx := int(round(at.x + HALF)); var cz := int(round(at.z + HALF))
	var r := int(ceil(radius * 1.5)) + 1
	var ix0 := maxi(cx - r, 1); var ix1 := mini(cx + r, N - 1)
	var iz0 := maxi(cz - r, 1); var iz1 := mini(cz + r, N - 1)
	if ix0 > ix1 or iz0 > iz1: return
	for iz in range(iz0, iz1 + 1):
		for ix in range(ix0, ix1 + 1):
			var d := Vector2(ix - HALF - at.x, iz - HALF - at.z).length()
			var k := iz * s + ix
			if d < radius:
				var t := 1.0 - d / radius
				# steep walls, flat floor, broken by clods
				h[k] = minf(h[k], maxf(h[k] - depth * minf(t * 1.9, 1.0) * randf_range(0.88, 1.08), _h0[k] - 5.0))
				col[k] = col[k].lerp(Color(0.13, 0.11, 0.09), 0.55 * t + 0.25)
				surf[k] = G_DIRT
			elif d < radius * 1.5:
				var t2 := 1.0 - (d - radius) / (radius * 0.5)
				h[k] += depth * 0.2 * t2 * randf_range(0.5, 1.4)
				col[k] = col[k].lerp(Color(0.31, 0.25, 0.18), 0.4 * t2)
	_patch_chunks(ix0 - 1, iz0 - 1, ix1 + 1, iz1 + 1)
	if props != null: props.ground_changed(at, radius * 1.5)
	for b in buildings_near(at, radius + 1.0): (b as Building).undermine(at, radius)

# ================================================================ structure queries
## Flat roofs a heli can land on (world positions on the roof surface).
func roof_spots() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for b in buildings:
		if not is_instance_valid(b): continue
		for p in (b as Building).world_roofs(): out.append(p)
	return out

## Garrison positions inside buildings: Array of {pos, building, dir (outward), door}.
func building_spots() -> Array:
	var out: Array = []
	for b in buildings:
		if not is_instance_valid(b): continue
		out.append_array((b as Building).world_spots())
	return out

## The building whose rooms contain p, or null.
func building_at(p: Vector3):
	if _bgrid_n != buildings.size(): _fill_bgrid()
	var near = _bgrid.get(Vector2i(floori(p.x / 16.0), floori(p.z / 16.0)))
	if near == null: return null
	for b in near:
		if not is_instance_valid(b): continue
		var bb := b as Building
		if bb.center_w.distance_squared_to(p) < bb.radius_w * bb.radius_w and bb.contains_point(p): return bb
	return null

var _bgrid := {}                 # 16 m square -> buildings that reach into it
var _bgrid_n := -1
func _fill_bgrid() -> void:
	_bgrid.clear()
	_bgrid_n = buildings.size()
	for b in buildings:
		if not is_instance_valid(b): continue
		var c: Vector3 = b.center_w
		var r: float = b.radius_w
		for x in range(floori((c.x - r) / 16.0), floori((c.x + r) / 16.0) + 1):
			for z in range(floori((c.z - r) / 16.0), floori((c.z + r) / 16.0) + 1):
				var k := Vector2i(x, z)
				if not _bgrid.has(k): _bgrid[k] = []
				_bgrid[k].append(b)

## Route that uses doors, room gaps and stairs when either end is indoors. x = waypoints, second = how many are outdoors.
## Crossings from route(), A* corners between them. `cross` (if given) collects the indices that end a bridge or ford run.
func route_astar(from: Vector3, to: Vector3, vehicle := false, cross = null) -> PackedVector3Array:
	var raw := route(from, to, vehicle)
	if Paths.I == null or not Paths.I.ready_:
		if cross != null:
			for i in range(1, raw.size() - 1, 2): cross[i] = true
		return raw
	var out := PackedVector3Array()
	var cur := from
	for i in raw.size():
		if i % 2 == 1 and i < raw.size() - 1:
			out.append(raw[i])
			if cross != null: cross[out.size() - 1] = true
		else: out.append_array(Paths.I.leg(cur, raw[i], vehicle))
		cur = raw[i]
	return out

func route_full(from: Vector3, to: Vector3) -> PackedVector3Array:
	var a = building_at(from)
	var b = building_at(to)
	if a == null and b == null: return route_astar(from, to)
	if a == b: return a.route_inside(from, to)
	var out := PackedVector3Array()
	var cur := from
	if a != null:
		out = a.route_out(from, to)
		if not out.is_empty(): cur = out[out.size() - 1]
	if b == null or b.door_in.size() != b.doors.size() or b.doors.is_empty():
		out.append_array(route_astar(cur, to))
		return out
	var ins: PackedVector3Array = b.route_inside(cur, to)
	var leg := route_astar(cur, ins[0])
	leg.remove_at(leg.size() - 1)
	out.append_array(leg)
	out.append_array(ins)
	return out

## Buildings whose bounding sphere touches the sphere (pos, r).
func buildings_near(pos: Vector3, r: float) -> Array:
	var out: Array = []
	for b in buildings:
		if not is_instance_valid(b): continue
		var bb := b as Building
		if bb.center_w.distance_to(pos) < r + bb.radius_w: out.append(bb)
	return out

## Tanks call this every physics frame with a point in front of the hull: flattens fences, cars, sandbags,
## low walls, small props and knocks over trees.
func crush(pos: Vector3, radius: float, from := Vector3.INF) -> void:
	if from == Vector3.INF: from = pos
	if props != null: props.crush(pos, radius)
	for b in buildings_near(pos, radius):
		var bb := b as Building
		if bb.crushable: bb.blast(pos + Vector3(0, 0.4, 0), radius, 400.0)
	for t in trees_near(pos, radius + 0.5):
		(t as TreeProp).knock(from, 260.0)

func trees_near(pos: Vector3, r: float) -> Array:
	var out: Array = []
	if tree_grid.is_empty():
		for t in trees:
			if is_instance_valid(t):
				var key := Vector2i(int(floor(t.global_position.x / 16.0)), int(floor(t.global_position.z / 16.0)))
				if not tree_grid.has(key): tree_grid[key] = []
				tree_grid[key].append(t)
	for gz in range(int(floor((pos.z - r) / 16.0)), int(floor((pos.z + r) / 16.0)) + 1):
		for gx in range(int(floor((pos.x - r) / 16.0)), int(floor((pos.x + r) / 16.0)) + 1):
			var key := Vector2i(gx, gz)
			if not tree_grid.has(key): continue
			for t in tree_grid[key]:
				if is_instance_valid(t) and not t.knocked and U.flat(t.global_position - pos).length() < r + t.trunk_r: out.append(t)
	return out

# ================================================================ river routing
func bridge_changed(_b: Building) -> void:
	for cr in crossings:
		if cr.bridge != null and is_instance_valid(cr.bridge):
			cr.ok = _bridge_intact(cr.bridge)

func _bridge_intact(b: Building) -> bool:
	if b.deck_line.is_empty(): return true
	var a: Vector3 = b.global_transform * (b.deck_line[0] as Vector3)
	var e: Vector3 = b.global_transform * (b.deck_line[1] as Vector3)
	var n := int(a.distance_to(e) / 1.5)
	for i in range(1, n):
		var p := a.lerp(e, float(i) / n)
		var hit := U.ray(p + Vector3(0, 1.5, 0), p - Vector3(0, 1.5, 0), U.L_WORLD) if U.space != null else {"ok": true}
		if hit.is_empty(): return false
	return true

## Waypoints from `from` to `to` that avoid deep water (uses intact bridges, the island and the ford).
## Returns the final point too. Straight line when no river is in the way.
func route(from: Vector3, to: Vector3, vehicle := false) -> PackedVector3Array:
	var out := PackedVector3Array()
	var sa := side_of(from.x, from.z)
	var sb := side_of(to.x, to.z)
	if sa == sb:
		out.append(to)
		return out
	# graph over sides: crossings connect two sides
	var best_cost := INF
	var best: Array = []
	var options: Array = []
	for cr in crossings:
		if not cr.ok: continue
		if vehicle and cr.get("foot_only", false): continue
		options.append(cr)
	for c1 in options:
		var p1 := _cross_dir(c1, sa)
		if p1.is_empty(): continue
		if p1[2] == sb:
			var cost := from.distance_to(p1[0]) + (p1[0] as Vector3).distance_to(p1[1]) + (p1[1] as Vector3).distance_to(to)
			if cost < best_cost: best_cost = cost; best = [p1[0], p1[1]]
		else:
			for c2 in options:
				if c2 == c1: continue
				var p2 := _cross_dir(c2, p1[2])
				if p2.is_empty() or p2[2] != sb: continue
				var cost2 := from.distance_to(p1[0]) + (p1[0] as Vector3).distance_to(p1[1]) + (p1[1] as Vector3).distance_to(p2[0]) + (p2[0] as Vector3).distance_to(p2[1]) + (p2[1] as Vector3).distance_to(to)
				if cost2 < best_cost: best_cost = cost2; best = [p1[0], p1[1], p2[0], p2[1]]
	for p in best: out.append(p)
	out.append(to)
	return out

func _cross_dir(cr: Dictionary, from_side: int) -> Array:
	if cr.sa == from_side: return [cr.a, cr.b, cr.sb]
	if cr.sb == from_side: return [cr.b, cr.a, cr.sa]
	return []
