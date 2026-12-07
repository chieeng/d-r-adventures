class_name IslandLooks
extends RefCounted
## How each island looks from far away: on the sea (SailScreen) and on the home island's
## horizon. Islands with a ground of their own (Isla Bukal: hill, spring and stream) show
## it with their palms and huts; the others show the home island's ground and one palm.
## Built at full size in the island's own frame (dock side east, as in the walkable hub);
## `sea_turn` says how far to turn it on the sea, where every dock points south.

const HOME_GROUND := preload("res://assets/models/island_tahanan.glb")  ## hill, rocky point, cove
const PLAIN_GROUND := preload("res://assets/models/island_home.glb")  ## islands still to come
const PALM := preload("res://scenes/world/props/palm_tree.tscn")
const HUT := preload("res://assets/models/hut.glb")
## Each island builds its own kind of house: a bahay kubo at home and on the islands
## still to come, a fisher's plank house on Isla Bukal, a tall stilt house on Isla Loro.
const HOUSES := {
	"din_rin": preload("res://assets/models/house_bukal.glb"),
	"daw_raw": preload("res://assets/models/house_loro.glb"),
}
## Grounds of their own, with their palms and huts (x, z in the island's frame).
const OWN := {
	"din_rin": {
		"ground": preload("res://assets/models/island_bukal.glb"),
		"palms": [Vector2(8, -10), Vector2(6, 8.5), Vector2(-13, -1), Vector2(-12.5, 6.5), Vector2(0.6, 11)],
		"huts": [Vector2(-8.5, 1.5), Vector2(-8, 8.5)],
	},
	"daw_raw": {  # Isla Loro: the big island with the jungle mountain, river and falls
		"ground": preload("res://assets/models/island_loro.glb"),
		"palms": [],
		"huts": [Vector2(-8.5, 1.5), Vector2(-8, 8.5)],
		# About 120 m across, for the messenger's long run: from far away it is drawn
		# smaller, centred, so it fits its place on the sea like the other islands.
		"far_size": 0.33,
		"far_centre": Vector2(-46, 0),
	},
}
## Each island's landmark tree (built into its ground model, tools/blender): where it stands
## (x, z) and how far round it the child is kept, as its trunk has no collision.
const LANDMARKS := {
	"": [Vector2(-6.0, -14.6), 1.4],
	"din_rin": [Vector2(-10.5, -9.0), 1.3],
	"daw_raw": [Vector2(-60.0, 22.0), 3.0],
}
const HOME_FAR_SIZE := 0.62
const HOME_FAR_CENTRE := Vector2(0, -15)  ## the middle of the home island with its highland
const FAR_SIZE := 1.0 / 0.6  ## palms and huts are drawn bigger so they read from far away


## The island's look at full size. Its meta "sea_turn" is its turn (degrees) on the sea.
static func make(area_id: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Island_" + (area_id if not area_id.is_empty() else "home")
	if OWN.has(area_id):
		var own: Dictionary = OWN[area_id]
		var body := Node3D.new()  # the ground, palms and huts, shrunk for a big island
		root.add_child(body)
		var size: float = own.get("far_size", 1.0)
		var centre: Vector2 = own.get("far_centre", Vector2.ZERO)
		body.scale = Vector3.ONE * size
		body.position = -Vector3(centre.x, 0, centre.y) * size
		var ground: Node3D = own.ground.instantiate()
		body.add_child(ground)
		cull_far_bamboo(ground)
		for at: Vector2 in own.palms:
			_add(body, PALM.instantiate(), at, 1.1, FAR_SIZE)
		for at: Vector2 in own.huts:
			_add(body, house(area_id).instantiate(), at, 1.25, 1.2 / sqrt(size))  # a little bigger on a shrunk island, not 3x
		root.set_meta("sea_turn", -90.0)  # its dock side (east) faces south on the sea
	elif area_id.is_empty():
		# The home island has grown a highland to the north: from far away it is drawn
		# smaller, round its new middle, so it keeps its place on the sea.
		var body := Node3D.new()
		root.add_child(body)
		body.scale = Vector3.ONE * HOME_FAR_SIZE
		body.position = -Vector3(HOME_FAR_CENTRE.x, 0, HOME_FAR_CENTRE.y) * HOME_FAR_SIZE
		body.add_child(HOME_GROUND.instantiate())
		_add(body, PALM.instantiate(), Vector2(3.3, -3.3), 1.3, FAR_SIZE)
		root.set_meta("sea_turn", 0.0)
	else:
		root.add_child(PLAIN_GROUND.instantiate())
		_add(root, PALM.instantiate(), Vector2(3.3, -3.3), 1.3, FAR_SIZE)
		root.set_meta("sea_turn", 0.0)
	return root


## The house model for an area's island ("" is the home island).
static func house(area_id: String) -> PackedScene:
	return HOUSES.get(area_id, HUT)


## How far the camera and the child keep from an area's house (it grows with the porch).
static func house_radius(area_id: String) -> float:
	return {"din_rin": 2.4, "daw_raw": 2.1}.get(area_id, 1.75)


## Bamboo clumps (Isla Loro) are in ground cells of their own (tools/blender BAMBOO_CELLS);
## each is drawn only near the camera, nearer on phones. On an island drawn far away (the
## sea, another island's horizon) they are never near, so they are not drawn at all.
const BAMBOO_REACH := 45.0  ## metres from the camera to a cell's middle where it is hidden


static func cull_far_bamboo(island: Node) -> void:
	var reach := BAMBOO_REACH * (0.7 if OS.has_feature("mobile") else 1.0)
	for mesh: MeshInstance3D in island.find_children("CanopyBamboo*", "MeshInstance3D", true, false):
		mesh.visibility_range_end = reach
		mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED  # fading would make them see-through (costly)


## A ring the child cannot walk into round the island's landmark tree (Player obstacles).
static func add_landmark_block(parent: Node3D, area_id: String) -> void:
	if not LANDMARKS.has(area_id):
		return
	var spot: Array = LANDMARKS[area_id]
	var block := Node3D.new()
	block.name = "LandmarkTree"
	block.position = Vector3(spot[0].x, 0, spot[0].y)
	block.set_meta("block_radius", spot[1])
	parent.add_child(block)


## Puts the other islands on the horizon of a walkable island standing at `here` on the
## sea map (SeaLayout), so the world looks the same from every island and from the sea.
## The sea shows islands at ISLAND_SCALE; on foot they are full size, so the distances grow
## to match, and the sea map's south (the docks' side) is the walkable island's east.
## `areas` is Store.areas; `skip` is the area standing at `here` ("" for the home island).
static func add_far(parent: Node3D, here: Vector3, areas: Array, skip: String) -> void:
	var holder := Node3D.new()
	holder.name = "FarIslands"
	parent.add_child(holder)
	var spots: Array = []  # [sea position, area id]
	if not skip.is_empty():
		spots.append([SeaLayout.HOME_POSITION, ""])
	for i in SeaLayout.PATH_POSITIONS.size():
		var id := String(areas[i].id) if i < areas.size() else "planned_%d" % i
		if id == skip and not skip.is_empty():
			continue
		spots.append([SeaLayout.PATH_POSITIONS[i], id])
	for spot: Array in spots:
		var offset: Vector3 = (spot[0] - here) / SailScreen.ISLAND_SCALE
		var island := make(spot[1])
		island.position = Vector3(offset.z, 0, -offset.x)
		island.rotation_degrees.y = float(island.get_meta("sea_turn")) + 90  # the sea's south is east here
		holder.add_child(island)


## Where an area's island is on the sea map, or the home island's place if it has none.
static func sea_position(area_id: String, areas: Array) -> Vector3:
	for i in mini(areas.size(), SeaLayout.PATH_POSITIONS.size()):
		if String(areas[i].id) == area_id:
			return SeaLayout.PATH_POSITIONS[i]
	return SeaLayout.HOME_POSITION


static func _add(root: Node3D, node: Node3D, at: Vector2, height: float, size: float) -> void:
	node.position = Vector3(at.x, height, at.y)
	node.scale = Vector3.ONE * size
	root.add_child(node)
