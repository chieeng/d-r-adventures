extends Node3D
## A coconut palm (scenes/world/props/palm_tree.tscn). Its model has four trunk shapes
## (PalmA-D, tools/blender build_palm); one is shown, picked by where the palm stands, so a
## row of palms is never four of the same tree, and each palm looks the same every visit.


func _ready() -> void:
	var at := global_position
	var pick := absi(hash(Vector2i(roundi(at.x * 10.0), roundi(at.z * 10.0)))) % 4
	var shapes := ["PalmA", "PalmB", "PalmC", "PalmD"]
	for mesh: MeshInstance3D in $Model.find_children("Palm*", "MeshInstance3D", true, false):
		if not String(mesh.name).begins_with(shapes[pick]):
			mesh.queue_free()  # not drawn and not kept
