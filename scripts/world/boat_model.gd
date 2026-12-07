class_name BoatModel
extends RefCounted
## The fishing boat Mang Ambo builds from the raft (REQ-201, GDD §6.4): a small
## Filipino bangka with a painted hull, two bamboo outriggers (katig) on cross-poles
## and a sail. Built in code from flat-shaded low-poly pieces with plain colours (no
## textures, GDD §12), so it needs no Blender export. The bow points to +z, the way
## the sea's vessel faces when it moves. Origin at the water line.

const HULL_WHITE := Color(0.95, 0.94, 0.89)
const HULL_BLUE := Color(0.2, 0.45, 0.75)
const TRIM_RED := Color(0.84, 0.22, 0.2)
const INSIDE := Color(0.62, 0.45, 0.28)
const BAMBOO := Color(0.78, 0.7, 0.38)
const WOOD := Color(0.5, 0.34, 0.2)
const SAIL := Color(0.98, 0.84, 0.32)
const SAIL_STRIPE := Color(0.86, 0.3, 0.26)

const LENGTH := 5.0       ## bow to stern
const HALF_WIDTH := 0.62  ## widest half-width of the hull at the gunwale
const GUNWALE := 0.5      ## height of the hull's rim above the water
const KEEL := -0.25       ## bottom of the hull
const FLOOR := 0.08       ## where the child stands inside the hull
const OUTRIGGER_X := 2.1  ## the katig run this far out on each side
const SAIL_TURN := 50.0   ## degrees the sail is turned out from the hull's line
## Where the child stands, behind the mast so the sail does not hide them.
const CHILD_AT := Vector3(0, FLOOR, -0.9)

## Hull sections from stern (-z) to bow (+z): [z, half-width at the rim, rim height].
const SECTIONS := [
	[-2.4, 0.14, 0.62],
	[-1.7, 0.5, 0.52],
	[-0.6, 0.62, 0.5],
	[0.6, 0.62, 0.5],
	[1.7, 0.46, 0.55],
	[2.6, 0.05, 0.85],
]


static func make() -> Node3D:
	var boat := Node3D.new()
	boat.name = "Bangka"
	boat.add_child(_hull())
	# Red trim along both rims, and a blue band low on the hull (built into the hull mesh).
	# Two cross-poles (batangan) carry the outriggers (katig).
	for z in [-1.1, 1.0]:
		boat.add_child(_rod(Vector3(-OUTRIGGER_X - 0.1, GUNWALE + 0.05, z), Vector3(OUTRIGGER_X + 0.1, GUNWALE + 0.05, z), 0.06, WOOD))
		for side in [-1.0, 1.0]:  # a short strut down to each katig
			boat.add_child(_rod(Vector3(OUTRIGGER_X * side, GUNWALE + 0.05, z), Vector3(OUTRIGGER_X * side, 0.08, z), 0.04, WOOD))
	for side in [-1.0, 1.0]:
		boat.add_child(_rod(Vector3(OUTRIGGER_X * side, 0.05, -2.0), Vector3(OUTRIGGER_X * side, 0.05, 2.1), 0.11, BAMBOO))
	# Mast and a triangular sail with a red stripe, turned out to one side as if it
	# caught the wind, so it shows both from the sea's camera behind the boat and from
	# the side at the home dock.
	var rig := Node3D.new()
	rig.name = "Rig"
	rig.position = Vector3(0, 0, 0.45)
	rig.rotation_degrees.y = SAIL_TURN
	boat.add_child(rig)
	rig.add_child(_rod(Vector3(0, FLOOR, 0), Vector3(0, 3.6, 0), 0.06, WOOD))
	rig.add_child(_sail([Vector3(0, 3.5, 0.05), Vector3(0, 0.95, 0.05), Vector3(0, 0.95, -2.2)], SAIL))
	rig.add_child(_sail([Vector3(0.01, 1.55, 0.05), Vector3(0.01, 1.2, 0.05), Vector3(0.01, 1.2, -1.77), Vector3(0.01, 1.55, -1.43)], SAIL_STRIPE))
	# The sail fills and flutters in the breeze, more towards its free corner.
	var wind := WindSway.add_to(rig, 2.25, 0.16, 0.035, Vector3(0, 0, -1), -0.05, 1.0, Vector3(1, 0, 0))
	wind.only_named = "Sail"
	wind.speed = 1.6
	return boat


## The hull: a flat-shaded shell through SECTIONS, white above and blue below a line,
## a red rim, and a brown inside with a floor.
static func _hull() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []  # per section: [rim left, waist left, keel, waist right, rim right]
	for s: Array in SECTIONS:
		var z: float = s[0]
		var w: float = s[1]
		var top: float = s[2]
		rings.append([
			Vector3(-w, top, z), Vector3(-w * 0.8, 0.12, z), Vector3(0, KEEL * (w / HALF_WIDTH * 0.7 + 0.3), z),
			Vector3(w * 0.8, 0.12, z), Vector3(w, top, z),
		])
	for i in rings.size() - 1:
		var a: Array = rings[i]
		var b: Array = rings[i + 1]
		for k in 4:
			var colour := HULL_WHITE if k == 0 or k == 3 else HULL_BLUE
			# Outside, facing out.
			_quad(st, a[k], b[k], b[k + 1], a[k + 1], colour)
			# Inside (slightly in), facing in, brown.
			_quad(st, a[k + 1] * Vector3(0.92, 1, 1) + Vector3(0, 0.01, 0), b[k + 1] * Vector3(0.92, 1, 1) + Vector3(0, 0.01, 0),
				b[k] * Vector3(0.92, 1, 1) + Vector3(0, 0.01, 0), a[k] * Vector3(0.92, 1, 1) + Vector3(0, 0.01, 0), INSIDE)
		# Red rim strip along the top of each side.
		for side in [0, 4]:
			var lift := Vector3(0, 0.07, 0)
			var out := Vector3(-0.03 if side == 0 else 0.03, 0, 0)
			if side == 0:
				_quad(st, a[0] + out, a[0] + out + lift, b[0] + out + lift, b[0] + out, TRIM_RED)
			else:
				_quad(st, a[4] + out, b[4] + out, b[4] + out + lift, a[4] + out + lift, TRIM_RED)
	# A floor inside the hull, where the child stands.
	var f := 0.42
	_quad(st, Vector3(-f, FLOOR, -1.6), Vector3(-f, FLOOR, 1.5), Vector3(f, FLOOR, 1.5), Vector3(f, FLOOR, -1.6), INSIDE.darkened(0.1))
	st.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.name = "Hull"
	mesh.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	Toon.shade(mat)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.material_override = mat
	return mesh


## Two triangles a-b-c, a-c-d, each with its own vertices so the shading stays flat.
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, colour: Color) -> void:
	for p in [a, b, c, a, c, d]:
		st.set_color(colour)
		st.add_vertex(p)


## A round pole from `from` to `to`.
static func _rod(from: Vector3, to: Vector3, radius: float, colour: Color) -> MeshInstance3D:
	var rod := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.radial_segments = 8
	cylinder.rings = 1
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = from.distance_to(to)
	cylinder.radial_segments = 7
	cylinder.rings = 1
	rod.mesh = cylinder
	rod.material_override = _flat(colour)
	var up := (to - from).normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	rod.transform = Transform3D(Basis(side, up, side.cross(up)), (from + to) / 2.0)
	return rod


## A flat, two-sided cloth through the given points (a triangle or a quad).
static func _sail(points: Array, colour: Color) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1, points.size() - 1):
		for p in [points[0], points[i], points[i + 1]]:
			st.set_color(colour)
			st.add_vertex(p)
	st.generate_normals()
	var cloth := MeshInstance3D.new()
	cloth.name = "Sail"
	cloth.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	Toon.shade(mat)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloth.material_override = mat
	return cloth


static func _flat(colour: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	Toon.shade(mat)
	return mat
