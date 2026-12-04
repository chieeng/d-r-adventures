@tool
extends Node3D
## A person on the islands (the child, Mang Ambo, villagers).
## The body comes from tools/blender/make_models.py; only the shirt colour changes per person.

@export var shirt_color: Color = Color(0.85, 0.32, 0.26):
	set(value):
		shirt_color = value
		if is_node_ready():
			_apply_shirt()


func _ready() -> void:
	_apply_shirt()


func _apply_shirt() -> void:
	var shirt := find_child("Shirt", true, false) as MeshInstance3D
	if shirt == null:
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = shirt_color
	mat.vertex_color_use_as_albedo = true  # keeps the white-to-grey shading from the model
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	shirt.material_override = mat
