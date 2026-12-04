@tool
extends Node3D
## Home-island decorations unlocked by total bituin (REQ-103, GDD 9.1).
## Each child holds its threshold in metadata "bituin" and is shown when the
## player's bituin reaches it. Decorations are only shown, never tended (REQ-512),
## and bituin are never spent.
##
## Until player profiles exist (REQ-101/115), `preview_bituin` stands in for the
## real total so the island can be checked at every stage.

@export_range(0, 125) var preview_bituin: int = 125:
	set(value):
		preview_bituin = value
		if is_node_ready():
			show_for(preview_bituin)


func _ready() -> void:
	show_for(preview_bituin)


## Shows every decoration whose threshold is at or below `bituin`.
func show_for(bituin: int) -> void:
	for child in get_children():
		if child is Node3D and child.has_meta("bituin"):
			child.visible = bituin >= int(child.get_meta("bituin"))
