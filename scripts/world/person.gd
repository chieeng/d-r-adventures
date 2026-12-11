@tool
extends AnimatedModel
## A person on the islands: the child, Mang Ambo, Mang Tibo, Aling Nena, the kapitan and the
## villagers all use this one body (tools/blender/make_characters.py). Each person picks
## colours and extras here; animations come from AnimatedModel (play / play_once):
##   idle, walk, run, wave, talk, hold, cast, reel, cheer, jump, duck, sit, oops

enum Hat { NONE, SALAKOT, BUNTAL, BANDANA }

@export var shirt_color: Color = Color(0.85, 0.32, 0.26):
	set(value):
		shirt_color = value
		_refresh()
@export var pants_color: Color = Color(0.27, 0.28, 0.34):
	set(value):
		pants_color = value
		_refresh()
@export var hair_color: Color = Color(0.13, 0.09, 0.07):
	set(value):
		hair_color = value
		_refresh()
@export var hat: Hat = Hat.NONE:
	set(value):
		hat = value
		_refresh()
@export var moustache := false:
	set(value):
		moustache = value
		_refresh()
@export var hair_bun := false:
	set(value):
		hair_bun = value
		_refresh()
@export var apron := false:
	set(value):
		apron = value
		_refresh()
@export var sash := false:
	set(value):
		sash = value
		_refresh()
@export var long_pants := false:
	set(value):
		long_pants = value
		_refresh()


func _ready() -> void:
	_refresh()
	super()


func _refresh() -> void:
	if not is_inside_tree():
		return
	_tint("Shirt", shirt_color)
	_tint("Pants", pants_color)
	_tint("Trousers", pants_color)
	_tint("Hair", hair_color)
	_tint("Bun", hair_color)
	_show("Trousers", long_pants)
	_show("Bun", hair_bun)
	_show("Moustache", moustache)
	_show("Apron", apron)
	_show("Sash", sash)
	_show("Salakot", hat == Hat.SALAKOT)
	_show("Buntal", hat == Hat.BUNTAL)
	_show("Bandana", hat == Hat.BANDANA)


## The white-to-grey shading of the piece stays; `colour` is multiplied over it.
func _tint(piece: String, colour: Color) -> void:
	var mesh := find_child(piece, true, false) as MeshInstance3D
	if mesh == null:
		return
	var mat := mesh.material_override as StandardMaterial3D
	if mat == null:
		mat = Toon.shade(StandardMaterial3D.new())
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mesh.material_override = mat
	mat.albedo_color = colour


func _show(piece: String, on: bool) -> void:
	var mesh := find_child(piece, true, false) as Node3D
	if mesh:
		mesh.visible = on


const FOREARM := 0.24  ## elbow to hand (make_characters.py: ELBOW_Z - 0.70)


## Where the hand on `side` ("l" or "r") is now, in world space ("" with no skeleton).
func hand_position(side := "r") -> Vector3:
	var skeleton := _skeleton()
	if skeleton == null:
		return global_position
	var pose := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("forearm_" + side))
	return pose * Vector3(0, FOREARM, 0)


## Puts `node` in the hands as they are in the `pose` animation (both hands, between them)
## and fixes it to the hand on `side`, so it follows the arm in every animation after
## (the rod in Pamimingwit: hold, cast, reel). The node's rotation is kept.
func hold_in_hands(node: Node3D, pose := "hold", side := "r") -> void:
	var skeleton := _skeleton()
	if skeleton == null or Engine.is_editor_hint():
		return
	if _player and _player.has_animation(pose):
		_player.play(pose, 0.0)
		_player.seek(0.0, true)
	var bone := skeleton.find_bone("forearm_" + side)
	var attach := BoneAttachment3D.new()
	attach.name = "Hand_" + side
	attach.bone_name = "forearm_" + side
	skeleton.add_child(attach)
	var at := node.global_transform
	at.origin = (hand_position("l") + hand_position("r")) / 2.0
	var bone_pose := skeleton.global_transform * skeleton.get_bone_global_pose(bone)
	node.reparent(attach, false)
	node.transform = bone_pose.affine_inverse() * at


func _skeleton() -> Skeleton3D:
	var found := find_children("*", "Skeleton3D", true, false)
	return found[0] as Skeleton3D if not found.is_empty() else null


## The front of the shirt at the chest, in the person's own space (make_characters.py:
## the shirt is a cone from 0.77 to 1.23 high, about 0.25 deep at this height).
const CHEST := Vector3(0, 1.0, 0.25)


## A spot on the front of the chest that moves with the spine in every animation (run,
## cheer, hold...). Things put in it (the contest medal) sit on the shirt, facing the way
## the person faces (+z). Made the first time it is asked for.
func chest_spot() -> Node3D:
	var spot := find_child("ChestSpot", true, false) as Node3D
	if spot:
		return spot
	spot = Node3D.new()
	spot.name = "ChestSpot"
	var skeleton := _skeleton()
	if skeleton == null or Engine.is_editor_hint():
		add_child(spot)
		spot.position = CHEST
		return spot
	var attach := BoneAttachment3D.new()
	attach.name = "Chest"
	attach.bone_name = "spine"
	skeleton.add_child(attach)
	attach.add_child(spot)
	# The skeleton's place in the person (it sits inside the imported model).
	var skeleton_in_person := Transform3D()
	var node: Node = skeleton
	while node != self and node is Node3D:
		skeleton_in_person = (node as Node3D).transform * skeleton_in_person
		node = node.get_parent()
	var bone_rest := skeleton.get_bone_global_rest(skeleton.find_bone("spine"))
	spot.transform = bone_rest.affine_inverse() * skeleton_in_person.affine_inverse() \
		* Transform3D(Basis(), CHEST)
	return spot
