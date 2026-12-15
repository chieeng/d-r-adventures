class_name WalkInHouse
extends RefCounted
## A house the child can walk into (tools/blender/make_models.py, "houses to walk into").
## This goes beyond the proposal (the hut only opened Isla Ko, REQ-103): see the scope note
## in the QA report. The model brings two pictures and three unseen shapes:
##   <Name>         the shell: floor, posts, stairs, back and side walls, furniture
##   <Name>Lid      the roof and the front wall: hidden while the child is in the room, so
##                  the room is seen from the front like a doll's house
##   <Name>Solid    floors, stairs, walls, furniture: what the child stands on or bumps into
##   <Name>RoofCam  the roof and gables: only the camera's ray sees them
##   <Name>Room     the box that says where "inside" is
## The islands' ground is on physics layer 1. The houses' shapes go on layers of their own,
## so the child's ground check, the camera and the "stand it on the ground" check each see
## only what they should.

const GROUND := 1                              ## the islands and the dock
const ROOF := 2                                ## roofs and gables: the camera's ray only
const SOLID := 4                               ## house floors, stairs, walls and furniture
const WALK_MASK := GROUND | SOLID              ## what the child stands on
const CAMERA_MASK := GROUND | ROOF | SOLID     ## what the camera keeps in front of
const STAY := 0.15                             ## metres past the room's edge before "outside"
## A house that is only looked at is drawn in less detail sooner (its mesh's own simpler
## versions, made when the model is imported): nobody sees its furniture from the sea.
const SCENERY_LOD := 0.02

var model: Node3D
var lid: MeshInstance3D
var room := AABB()   ## the room, in the model's own space
var inside := false


## Sets up a house model the child can enter and returns its handle.
static func prepare(house_model: Node3D) -> WalkInHouse:
	var house := WalkInHouse.new()
	house.model = house_model
	for node in house_model.find_children("*", "StaticBody3D", true, false):
		var body := node as StaticBody3D
		var body_name := String(body.name)
		if body_name.ends_with("Room"):
			house.room = _box_of(body, house_model)
			body.collision_layer = 0   # only its size is used
		elif body_name.ends_with("RoofCam"):
			body.collision_layer = ROOF
		else:
			body.collision_layer = SOLID
		body.collision_mask = 0
	for node in house_model.find_children("*Lid", "MeshInstance3D", true, false):
		house.lid = node as MeshInstance3D
	return house


## A house that is only looked at (on a far island, beside the running road, behind the
## fishing dock): it keeps its pictures and loses its unseen shapes.
static func scenery(house_model: Node3D) -> void:
	for node in house_model.find_children("*", "StaticBody3D", true, false):
		node.get_parent().remove_child(node)
		node.queue_free()
	for node in house_model.find_children("*", "MeshInstance3D", true, false):
		(node as MeshInstance3D).lod_bias = SCENERY_LOD


## True when a point in the world is in this house's room.
func holds(point: Vector3) -> bool:
	if model == null or not model.is_inside_tree() or room.size == Vector3.ZERO:
		return false
	var box := room.grow(STAY) if inside else room
	return box.has_point(model.global_transform.affine_inverse() * point)


## Shows the room (lid off) or the whole house (lid on).
func set_inside(value: bool) -> void:
	inside = value
	if is_instance_valid(lid):
		lid.visible = not value


## The camera's turn for looking into the room from its front (the model's door faces +z).
func front_yaw() -> float:
	return model.global_rotation.y


## Call every frame with the child's place: takes each house's lid off or puts it back as
## the child goes in and out, and tells the camera. Returns the house the child is in.
static func track(houses: Array, point: Vector3, camera: FollowCamera) -> WalkInHouse:
	var now: WalkInHouse = null
	for house: WalkInHouse in houses:
		var is_in := house.holds(point)
		if is_in != house.inside:
			house.set_inside(is_in)
		if is_in:
			now = house
	if camera:
		camera.room_view = now.front_yaw() if now else null
	return now


## The box round a shape made by the model's importer, in the model's own space.
static func _box_of(body: Node3D, house_model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for node in body.find_children("*", "CollisionShape3D", true, false):
		var shape_node := node as CollisionShape3D
		var mesh_shape := shape_node.shape as ConcavePolygonShape3D
		if mesh_shape == null:
			continue
		var to_model := Transform3D.IDENTITY
		var walk: Node = shape_node
		while walk != null and walk != house_model:
			to_model = (walk as Node3D).transform * to_model
			walk = walk.get_parent()
		for vertex in mesh_shape.get_faces():
			var at: Vector3 = to_model * vertex
			if first:
				box = AABB(at, Vector3.ZERO)
				first = false
			else:
				box = box.expand(at)
	return box
