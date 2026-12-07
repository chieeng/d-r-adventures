class_name WindSway
extends Node
## Makes its parent move in the sea breeze: palm trees and banana plants lean and their
## leaves shake, banderitas and sails flutter. Looks only (assets/materials/wind.gdshaderinc):
## nothing moves for the game, collisions and blocking stay where they were.
## Put it as a child of the model, set how tall the model is, and how much it moves.

const SHADER := preload("res://assets/materials/wind.gdshader")
const SHADER_TWO_SIDED := preload("res://assets/materials/wind_two_sided.gdshader")

@export var lever_axis := Vector3.UP  ## model space: along this the movement grows
@export var lever_start := 0.0        ## below this nothing moves (the foot of a trunk)
@export var lever_length := 3.0       ## at lever_start + this it moves the most
@export var lever_power := 2.0        ## 2: a trunk bends, 1: cloth swings evenly
@export var sway := 0.15              ## metres: the slow lean
@export var flutter := 0.04           ## metres: the quick shake
@export var speed := 1.2
@export var push_axis := Vector3.ZERO ## model space; zero = downwind
@export var only_named := ""          ## when set, only meshes whose name has this in it

## Shared materials, so every palm tree in a scene uses the same few (fewer draw calls).
static var _made := {}


func _ready() -> void:
	var model := get_parent()
	for node in model.find_children("*", "MeshInstance3D", true, false):
		if only_named.is_empty() or String(node.name).contains(only_named):
			_apply(node as MeshInstance3D)


func _apply(mesh_node: MeshInstance3D) -> void:
	if mesh_node.mesh == null:
		return
	if mesh_node.material_override:
		mesh_node.material_override = _windy(mesh_node.material_override)
		return
	for i in mesh_node.mesh.get_surface_count():
		var source := mesh_node.get_active_material(i)
		if source:
			mesh_node.set_surface_override_material(i, _windy(source))


func _windy(source: Material) -> Material:
	var standard := source as StandardMaterial3D
	if standard == null or standard.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return source  # a shader already, or see-through (blob shadows): leave it
	var key := [standard, lever_axis, lever_start, lever_length, lever_power, sway, flutter, speed, push_axis]
	var hash_key := hash(key)
	if _made.has(hash_key) and is_instance_valid(_made[hash_key]):
		return _made[hash_key]
	var mat := ShaderMaterial.new()
	mat.shader = SHADER_TWO_SIDED if standard.cull_mode == BaseMaterial3D.CULL_DISABLED else SHADER
	mat.set_shader_parameter("albedo", standard.albedo_color)
	mat.set_shader_parameter("roughness", standard.roughness)
	mat.set_shader_parameter("specular", standard.metallic_specular)
	mat.set_shader_parameter("use_vertex_colour", standard.vertex_color_use_as_albedo)
	mat.set_shader_parameter("lever_axis", lever_axis.normalized())
	mat.set_shader_parameter("lever_start", lever_start)
	mat.set_shader_parameter("lever_length", maxf(lever_length, 0.01))
	mat.set_shader_parameter("lever_power", lever_power)
	mat.set_shader_parameter("sway", sway)
	mat.set_shader_parameter("flutter", flutter)
	mat.set_shader_parameter("speed", speed)
	mat.set_shader_parameter("push_axis", push_axis)
	_made[hash_key] = mat
	return mat


## Adds a WindSway under `model` from code (flags and sails built in scripts).
static func add_to(model: Node, length: float, sway_m: float, flutter_m: float, axis := Vector3.UP,
		start := 0.0, power := 1.0, push := Vector3.ZERO) -> WindSway:
	var wind := WindSway.new()
	wind.name = "Wind"
	wind.lever_axis = axis
	wind.lever_start = start
	wind.lever_length = length
	wind.lever_power = power
	wind.sway = sway_m
	wind.flutter = flutter_m
	wind.push_axis = push
	model.add_child(wind)
	return wind
