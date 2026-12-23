class_name VoxGI
extends Node3D
## Voxel global illumination for the three villages. Godot bakes only plain meshes, so the houses' collision boxes and a
## patch of ground are turned into coloured stand-in meshes for the moment of the bake. Baked once per map.

static var bake_ms := 0

static func quant(c: Color) -> Color: return Color(snappedf(c.r, 0.12), snappedf(c.g, 0.12), snappedf(c.b, 0.12))

func build() -> void:
	var t0 := Time.get_ticks_msec()
	for p2 in World.POINTS:
		var c := World.ground2(p2)
		var parts := {}
		for b in World.I.buildings_near(c, 62.0): _house(b, parts)
		_ground(c, parts)
		var mesh := ArrayMesh.new()
		for col in parts:
			var a := []
			a.resize(Mesh.ARRAY_MAX)
			a[Mesh.ARRAY_VERTEX] = parts[col][0]
			a[Mesh.ARRAY_NORMAL] = parts[col][1]
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
			var m := StandardMaterial3D.new()
			m.albedo_color = col
			mesh.surface_set_material(mesh.get_surface_count() - 1, m)
		var root := Node3D.new()
		add_child(root)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		root.add_child(mi)
		var v := VoxelGI.new()
		v.subdiv = VoxelGI.SUBDIV_128
		v.size = Vector3(124, 44, 124)
		add_child(v)
		v.global_position = c + Vector3(0, 16, 0)
		v.bake(root)
		if v.data != null:
			v.data.dynamic_range = 3.0
			v.data.energy = 1.3
			v.data.bias = 1.5
			v.data.interior = false
			v.data.use_two_bounces = true
		root.free()
	bake_ms = Time.get_ticks_msec() - t0

const _N := [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
func _add(parts: Dictionary, col: Color, xf: Transform3D, h: Vector3) -> void:
	if not parts.has(col): parts[col] = [PackedVector3Array(), PackedVector3Array()]
	var vs: PackedVector3Array = parts[col][0]
	var ns: PackedVector3Array = parts[col][1]
	for n in _N:
		var u := Vector3(n.y, n.z, n.x)
		var w: Vector3 = n.cross(u)
		for q in [n + u + w, n - u + w, n - u - w, n + u + w, n - u - w, n + u - w]:
			vs.append(xf * (q * h))
			ns.append(xf.basis * n)
	parts[col][0] = vs
	parts[col][1] = ns

func _house(b: Building, parts: Dictionary) -> void:
	for id in b.boxes:
		var r: PackedInt32Array = b.boxes[id]
		var lo := Vector3(r[0], r[1], r[2]) * Building.S
		var hi := Vector3(r[3] + 1, r[4] + 1, r[5] + 1) * Building.S
		_add(parts, quant(b.col[b.idx((r[0] + r[3]) / 2, (r[1] + r[4]) / 2, (r[2] + r[5]) / 2)]), b.global_transform * Transform3D(Basis(), (lo + hi) * 0.5), (hi - lo) * 0.5)

func _ground(c: Vector3, parts: Dictionary) -> void:
	for x in range(-31, 31):
		for z in range(-31, 31):
			var p := Vector3(c.x + x * 2.0 + 1.0, 0, c.z + z * 2.0 + 1.0)
			p.y = World.height(p.x, p.z) - 1.5
			_add(parts, quant(World.I.col[clampi(int(p.z + World.HALF), 0, World.N) * (World.N + 1) + clampi(int(p.x + World.HALF), 0, World.N)]), Transform3D(Basis(), p), Vector3(1.0, 1.5, 1.0))
