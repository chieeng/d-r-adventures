class_name AmbientLife
extends Node3D
## Small life around the child, for the eye only: specks of light floating in the sun,
## a few butterflies, and (where there are trees) leaves drifting down. It follows
## `target` so there is always some near the camera; the particles stay where they are
## in the world as it moves. Phones get fewer (see AMOUNT_SCALE).

const BUTTERFLY_SHADER := preload("res://assets/materials/butterfly.gdshader")
const BUTTERFLY_COLOURS := [Color(1.0, 0.85, 0.2), Color(1.0, 1.0, 0.95), Color(0.98, 0.55, 0.2),
		Color(0.55, 0.75, 1.0)]

var target: Node3D


## Adds the life to `parent`, following `follow`. `leaves`: drifting leaves too.
static func add(parent: Node3D, follow: Node3D, leaves := false) -> AmbientLife:
	var life := AmbientLife.new()
	life.name = "AmbientLife"
	life.target = follow
	parent.add_child(life)
	var few := 0.5 if OS.has_feature("mobile") else 1.0
	life.add_child(_motes(int(28 * few)))
	life.add_child(_butterflies(int(6 * few)))
	if leaves:
		life.add_child(_leaves(int(14 * few)))
	return life


func _process(_delta: float) -> void:
	if is_instance_valid(target):
		global_position = target.global_position


static func _base(amount: int, lifetime: float, box: Vector3) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = maxi(amount, 1)
	p.lifetime = lifetime
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = box
	p.preprocess = lifetime
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


## Specks of warm light that float up slowly and fade in and out.
static func _motes(amount: int) -> CPUParticles3D:
	var p := _base(amount, 7.0, Vector3(9, 2.5, 9))
	p.name = "Motes"
	p.position.y = 2.0
	var quad := QuadMesh.new()
	quad.size = Vector2(0.06, 0.06)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1.4, 1.3, 0.9)  # a little over white so the glow picks it up
	quad.material = mat
	p.mesh = quad
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 0.05
	p.initial_velocity_max = 0.2
	p.gravity = Vector3(0.08, 0.04, 0.06)
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.3, Color(1, 1, 1, 0.9))
	fade.add_point(0.7, Color(1, 1, 1, 0.9))
	p.color_ramp = fade
	return p


static func _butterflies(amount: int) -> CPUParticles3D:
	var p := _base(amount, 9.0, Vector3(8, 0.8, 8))
	p.name = "Butterflies"
	p.position.y = 1.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.0, 1.0]:
		st.add_vertex(Vector3(0, 0, -0.03))
		st.add_vertex(Vector3(side * 0.12, 0, -0.07))
		st.add_vertex(Vector3(side * 0.09, 0, 0.07))
	var mat := ShaderMaterial.new()
	mat.shader = BUTTERFLY_SHADER
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	p.mesh = mesh
	p.direction = Vector3(1, 0.3, 0)
	p.spread = 180.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.1
	p.gravity = Vector3(0, 0.03, 0)
	p.tangential_accel_min = -0.8
	p.tangential_accel_max = 0.8
	p.particle_flag_align_y = false
	var colours := Gradient.new()
	colours.offsets = PackedFloat32Array([0.0, 0.33, 0.66, 1.0])
	colours.colors = PackedColorArray(BUTTERFLY_COLOURS)
	colours.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	p.color_initial_ramp = colours
	var fade := Curve.new()
	fade.add_point(Vector2(0, 0))
	fade.add_point(Vector2(0.1, 1))
	fade.add_point(Vector2(0.9, 1))
	fade.add_point(Vector2(1, 0))
	p.scale_amount_curve = fade
	return p


## Leaves that come down slowly, turning, from above the child.
static func _leaves(amount: int) -> CPUParticles3D:
	var p := _base(amount, 8.0, Vector3(10, 1, 10))
	p.name = "Leaves"
	p.position.y = 7.0
	var quad := QuadMesh.new()
	quad.size = Vector2(0.12, 0.07)
	var mat := StandardMaterial3D.new()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	Toon.shade(mat)
	quad.material = mat
	p.mesh = quad
	p.direction = Vector3(0.6, -1, 0.4)
	p.spread = 40.0
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.6
	p.gravity = Vector3(0.1, -0.25, 0.08)
	p.damping_min = 0.2
	p.damping_max = 0.4
	p.angular_velocity_min = -120.0
	p.angular_velocity_max = 120.0
	p.particle_flag_rotate_y = true
	var colours := Gradient.new()
	colours.set_color(0, Color(0.35, 0.62, 0.22))
	colours.set_color(1, Color(0.80, 0.70, 0.28))
	p.color_initial_ramp = colours
	var fade := Curve.new()
	fade.add_point(Vector2(0, 0))
	fade.add_point(Vector2(0.1, 1))
	fade.add_point(Vector2(0.85, 1))
	fade.add_point(Vector2(1, 0))
	p.scale_amount_curve = fade
	return p
