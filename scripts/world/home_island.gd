extends Node3D
## Isla Tahanan, the home island lobby (REQ-102). Joins the joystick to the child,
## keeps the camera following, and opens a talk when the child is near the hut,
## Mang Ambo or the dock. Emits talk_chosen when the learner picks the first answer.

signal talk_chosen(talk_id: String)

const HINT_WALK := "Gamitin ang joystick para maglakad."  # [Use the joystick to walk.]
## Camera distance from the child along its view direction.
const CAMERA_DISTANCE := 18.0

var _open_spot: TalkSpot  ## the spot the child is standing at (talk open or set aside)

@onready var _player: Node3D = $Player
@onready var _camera: Camera3D = $Camera
@onready var _hud: CanvasLayer = $HUD


func _ready() -> void:
	_add_ground_collision($Ground/Island)
	_add_ground_collision($Dock)
	for node in find_children("*", "Node3D", true, false):
		if node.has_meta("block_radius"):
			_player.obstacles.append(node)
	_player.camera = _camera
	_hud.joystick.changed.connect(func(direction: Vector2) -> void:
		_player.joystick_direction = direction)
	_hud.talk_panel.answered.connect(_on_answered)
	_hud.show_hint(HINT_WALK)
	_camera.global_position = _camera_target()


func _process(delta: float) -> void:
	_camera.global_position = _camera.global_position.lerp(_camera_target(), 1.0 - exp(-5.0 * delta))
	var spot := _nearest_spot()
	if spot != _open_spot:
		_open_spot = spot
		if spot:
			_hud.talk_panel.open(spot)
		else:
			_hud.talk_panel.close()


## Shows a line in the hint bar (also used by main.gd for screens not built yet).
func show_hint(text: String) -> void:
	_hud.show_hint(text)


func _camera_target() -> Vector3:
	return _player.global_position + _camera.global_basis.z * CAMERA_DISTANCE


func _nearest_spot() -> TalkSpot:
	var best: TalkSpot
	var best_distance := INF
	for spot: TalkSpot in get_tree().get_nodes_in_group("talk_spot"):
		var offset := spot.global_position - _player.global_position
		var distance := Vector2(offset.x, offset.z).length()
		if distance < spot.radius and distance < best_distance:
			best = spot
			best_distance = distance
	return best


func _on_answered(talk_id: String, chose_first: bool) -> void:
	# "Mamaya na": the panel stays closed until the child walks away and back.
	if chose_first:
		talk_chosen.emit(talk_id)


## Changes what a talk spot says (main.gd uses it for Mang Ambo's boat offer).
func set_talk(talk_id: String, line: String, first_answer: String) -> void:
	for spot: TalkSpot in get_tree().get_nodes_in_group("talk_spot"):
		if spot.talk_id == talk_id and is_ancestor_of(spot):
			spot.line = line
			spot.first_answer = first_answer
			if spot == _open_spot:
				_hud.talk_panel.open(spot)


## Recolours the child's shirt (Isla Ko).
func set_shirt(color: Color) -> void:
	_player.get_node("Body").shirt_color = color


## The island model has no collision of its own; the child's ground check needs it.
func _add_ground_collision(root: Node) -> void:
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mesh.create_trimesh_collision()
