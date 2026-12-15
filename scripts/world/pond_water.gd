class_name PondWater
extends RefCounted
## Gives the islands' ponds, tide pools and streams (the models' "Water" meshes) their
## moving ripples of light (assets/materials/pond.gdshader). Looks only.

const SHADER := preload("res://assets/materials/pond.gdshader")

static var _material: ShaderMaterial


## Every "Water" mesh under `root` gets the one shared rippling material.
static func apply(root: Node) -> void:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	for mesh: MeshInstance3D in root.find_children("Water*", "MeshInstance3D", true, false):
		mesh.material_override = _material
