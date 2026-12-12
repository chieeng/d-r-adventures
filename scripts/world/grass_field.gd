class_name GrassField
extends RefCounted
## Swaying grass clumps and a few wild flowers on an island's green ground. Looks only:
## nothing here collides or changes the game. The clumps are placed on the island model's
## own triangles where they are green and flat (not sand, paths, rock or water), tinted
## with the ground's colour under them, and kept in square cells that are only drawn near
## the camera. Phones get fewer clumps and a shorter reach (see PHONE).

const GRASS_SHADER := preload("res://assets/materials/grass.gdshader")
const CELL := 16.0             ## metres per cell (fewer cells = fewer draw calls)
const FLOWER_SHARE := 0.05     ## flowers per grass clump
const FLOWER_COLOURS := [Color(1.0, 0.86, 0.25), Color(1.0, 0.97, 0.92), Color(0.95, 0.55, 0.70),
		Color(0.70, 0.62, 0.95)]


## Two bands round the camera: a dense one close by and a lighter one of bigger clumps
## further out (both sink away at their edge). Phones get less of both (PHONE).
const PHONE := 0.45
const NEAR_DENSITY := 3.6   ## clumps per square metre (open ground reads calmer than a carpet)
const FAR_DENSITY := 0.9
const NEAR_REACH := 11.0    ## metres
const FAR_REACH := 24.0


static func scale() -> float:
	return PHONE if OS.has_feature("mobile") else 1.0


## Grows grass on every ground mesh under `ground` (skips water and treetops). `skip`
## is a list of [Vector2 centre, radius] in the ground's own frame where none should grow.
static func grow(ground: Node3D, seed_value := 1, skip: Array = []) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Grass"
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var q := scale()
	var near_reach := NEAR_REACH * (0.75 if q < 1.0 else 1.0)
	var far_reach := FAR_REACH * (0.7 if q < 1.0 else 1.0)
	var bands := [  # density, reach, mesh, fades in from
		[NEAR_DENSITY * q, near_reach, _clump_mesh(false, 1.0)],
		[FAR_DENSITY * q, far_reach, _clump_mesh(false, 1.6)],
	]
	var flowers := _clump_mesh(true, 1.0)
	for band in 2:
		var cells := {}  # Vector2i -> [grass list, flower list]
		for mesh_node: MeshInstance3D in ground.find_children("*", "MeshInstance3D", true, false):
			var mesh_name := String(mesh_node.name)
			if mesh_name.contains("Water") or mesh_name.contains("Canopy") or mesh_name.contains("Foam"):
				continue
			var to_ground := Transform3D.IDENTITY  # the mesh's place in the ground's frame
			var node: Node = mesh_node
			while node != ground and node is Node3D:
				to_ground = (node as Node3D).transform * to_ground
				node = node.get_parent()
			for s in mesh_node.mesh.get_surface_count():
				_scatter(mesh_node.mesh.surface_get_arrays(s), to_ground, bands[band][0], rng, cells, skip,
						band == 0)
		var reach: float = bands[band][1]
		var mat := ShaderMaterial.new()
		mat.shader = GRASS_SHADER
		mat.set_shader_parameter("fade_start", reach * 0.6)
		mat.set_shader_parameter("fade_end", reach)
		var flower_mat := mat.duplicate()
		flower_mat.set_shader_parameter("flower", true)
		for key: Vector2i in cells:
			for kind in 2:
				var list: Array = cells[key][kind]
				if list.is_empty():
					continue
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.use_custom_data = true
				mm.mesh = flowers if kind == 1 else bands[band][2]
				mm.instance_count = list.size()
				for i in list.size():
					mm.set_instance_transform(i, list[i][0])
					mm.set_instance_custom_data(i, list[i][1])
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				mmi.material_override = flower_mat if kind == 1 else mat
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mmi.visibility_range_end = reach + CELL * 0.75
				holder.add_child(mmi)
	ground.add_child(holder)
	return holder


static func _scatter(arrays: Array, to_ground: Transform3D, per_m2: float, rng: RandomNumberGenerator,
		cells: Dictionary, skip: Array, with_flowers: bool) -> void:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colours = arrays[Mesh.ARRAY_COLOR]
	var indices = arrays[Mesh.ARRAY_INDEX]
	if colours == null or (colours as PackedColorArray).is_empty():
		return
	var count: int = indices.size() if indices != null and indices.size() > 0 else verts.size()
	for t in range(0, count - 2, 3):
		var i0: int = indices[t] if indices != null and indices.size() > 0 else t
		var i1: int = indices[t + 1] if indices != null and indices.size() > 0 else t + 1
		var i2: int = indices[t + 2] if indices != null and indices.size() > 0 else t + 2
		var c: Color = (colours[i0] + colours[i1] + colours[i2]) / 3.0
		if not (c.g > c.r + 0.06 and c.g > c.b + 0.08):
			continue  # sand, paths, rock, soil, water: no grass
		var a := to_ground * verts[i0]
		var b := to_ground * verts[i1]
		var d := to_ground * verts[i2]
		var normal := (b - a).cross(d - a)
		var area := normal.length() * 0.5
		if area < 0.0001 or absf(normal.normalized().y) < 0.82:
			continue  # steep: cliffs and banks stay bare
		var want := area * per_m2
		var n := int(want) + (1 if rng.randf() < want - int(want) else 0)
		for k in n:
			var u := rng.randf()
			var v := rng.randf()
			if u + v > 1.0:
				u = 1.0 - u
				v = 1.0 - v
			var at := a + (b - a) * u + (d - a) * v
			var blocked := false
			for spot: Array in skip:
				if Vector2(at.x, at.z).distance_to(spot[0]) < float(spot[1]):
					blocked = true
					break
			if blocked:
				continue
			var is_flower := with_flowers and rng.randf() < FLOWER_SHARE
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.85, 1.2))
			var data: Color
			if is_flower:
				data = FLOWER_COLOURS[rng.randi() % FLOWER_COLOURS.size()]
				data.a = rng.randf_range(0.8, 1.1)
			else:
				# The greenest corner: a triangle on the path's edge must not give brown blades.
				var ground_c: Color = colours[i0]
				for corner: Color in [colours[i1], colours[i2]]:
					if corner.g - corner.r > ground_c.g - ground_c.r:
						ground_c = corner
				data = Color(ground_c.r, ground_c.g, ground_c.b, rng.randf_range(0.75, 1.25))
			var key := Vector2i(floori(at.x / CELL), floori(at.z / CELL))
			if not cells.has(key):
				cells[key] = [[], []]
			cells[key][1 if is_flower else 0].append([Transform3D(basis, at), data])


## A clump of thin blades (one triangle each, so a big field stays light), leaning out
## from the middle, or three stems with a four-petal flower each. `size` makes the far
## band's clumps wider and taller so fewer of them fill the view.
## Vertex colour .r and UV.y: 0 at the root, 1 at the tip; UV.x (and colour .g): 1 on petals.
static func _clump_mesh(flower: bool, size: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7 if flower else 3
	var blades := 3 if flower else 12
	for i in blades:
		var angle := TAU * i / blades + rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(angle), 0, sin(angle)) * rng.randf_range(0.02, 0.26) * size
		var face := Vector3(-sin(angle + 1.3), 0, cos(angle + 1.3))
		var tall := rng.randf_range(0.2, 0.38) * size * (1.2 if flower else 1.0)
		var width := (0.012 if flower else 0.032) * size
		var lean := (out.normalized() * 0.35 + Vector3(rng.randf_range(-0.15, 0.15), 0, rng.randf_range(-0.15, 0.15))) * tall
		var tip := out + lean + Vector3(0, tall, 0)
		_tri(st, out - face * width, out + face * width, tip, [0.0, 0.0, 1.0], 0.0)
		if flower:
			var s := 0.07
			var up := tip + Vector3(0, 0.01, 0)
			var c := up + Vector3(0, 0.035, 0)
			var petals := [up + Vector3(s, 0.02, 0), up + Vector3(0, 0.02, s), up + Vector3(-s, 0.02, 0),
					up + Vector3(0, 0.02, -s)]
			for k in 4:
				_tri(st, c, petals[k], petals[(k + 1) % 4], [1.0, 1.0, 1.0], 1.0)
	st.generate_normals()
	return st.commit()


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, tips: Array, petal: float) -> void:
	var points := [a, b, c]
	for k in 3:
		st.set_color(Color(tips[k], petal, 0.0, 1.0))
		st.set_uv(Vector2(petal, tips[k]))  # COLOR.g does not survive on every renderer; UV does
		st.add_vertex(points[k])
