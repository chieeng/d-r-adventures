@tool
extends Node3D
## Home-island decorations unlocked by total bituin (REQ-103, GDD 9.1).
## Each child holds its threshold in metadata "bituin" and is shown when the
## player's bituin reaches it. Decorations are only shown, never tended (REQ-512),
## and bituin are never spent.
##
## In the game the total comes from the signed-in profile (Store.bituin()) and updates
## when the learner earns bituin. In the editor, or before anyone signs in,
## `preview_bituin` stands in so the island can be checked at every stage.

@export_range(0, 125) var preview_bituin: int = 125:
	set(value):
		preview_bituin = value
		if is_node_ready():
			show_for(_bituin())


func _ready() -> void:
	var store := _store()
	if store:
		store.rewards_changed.connect(func(_coins: int, _bituin_total: int) -> void:
			show_for(_bituin()))
		store.profile_changed.connect(func() -> void: show_for(_bituin()))
	show_for(_bituin())


## Shows every decoration whose threshold is at or below `bituin`.
func show_for(bituin: int) -> void:
	for child in get_children():
		if child is Node3D and child.has_meta("bituin"):
			child.visible = bituin >= int(child.get_meta("bituin"))
			# The porch has a deck and steps the child walks on: only while it is there.
			for body in child.find_children("*", "StaticBody3D", true, false):
				(body as StaticBody3D).collision_layer = WalkInHouse.SOLID if child.visible else 0
				(body as StaticBody3D).collision_mask = 0


## The real total when a learner is signed in, otherwise the preview value.
func _bituin() -> int:
	var store := _store()
	if store and store.is_signed_in():
		return store.bituin()
	return preview_bituin


## The Store autoload, or null in the editor (autoloads do not run there).
func _store() -> Node:
	if Engine.is_editor_hint() or not is_inside_tree():
		return null
	return get_node_or_null("/root/Store")
