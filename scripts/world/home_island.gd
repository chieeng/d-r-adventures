extends Node3D
## Isla Tahanan, the home island lobby (REQ-102). Joins the joystick to the child,
## keeps the camera following, and opens a talk when the child is near the hut,
## Mang Ambo or the dock. Emits talk_chosen when the learner picks the first answer.

signal talk_chosen(talk_id: String)

const HINT_WALK := "Gamitin ang joystick para maglakad."  # [Use the joystick to walk.]
## The walk hint is only for a new player: it shows on their first session until the
## child has walked this many seconds, then it is saved in the profile as seen.
const WALK_TO_LEARN := 1.5
const SEEN_WALK := "walk"  ## entry in profile.seen_hints
## Camera distance from the child along its view direction.
const CAMERA_DISTANCE := 18.0

var _open_spot: TalkSpot  ## the spot the child is standing at (talk open or set aside)
var _walk_hint_showing := false
var _walked := 0.0
var _last_position := Vector3.ZERO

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
	if _is_new_player():
		_hud.show_hint(HINT_WALK)
		_walk_hint_showing = true
	_last_position = _player.global_position
	_camera.global_position = _camera_target()


func _process(delta: float) -> void:
	_camera.global_position = _camera.global_position.lerp(_camera_target(), 1.0 - exp(-5.0 * delta))
	if _walk_hint_showing:
		_learn_walking(delta)
	var spot := _nearest_spot()
	if spot != _open_spot:
		_open_spot = spot
		if spot:
			_hud.talk_panel.open(spot)
		else:
			_hud.talk_panel.close()


## Shows a line in the hint bar (also used by main.gd for screens not built yet).
func show_hint(text: String) -> void:
	_walk_hint_showing = false
	_hud.show_hint(text)


## True for a learner on their first session who has not yet learned to walk.
func _is_new_player() -> bool:
	var store := get_node_or_null("/root/Store")
	if store == null or not store.is_signed_in():
		return true  # scene run on its own (F6): keep the hint
	var profile: Dictionary = store.current
	return int(profile.get("sessions", 0)) <= 1 and not SEEN_WALK in profile.get("seen_hints", [])


## Once the child has walked for WALK_TO_LEARN seconds, hides the hint for good.
func _learn_walking(delta: float) -> void:
	if _player.global_position.distance_to(_last_position) > 0.001:
		_walked += delta
	_last_position = _player.global_position
	if _walked < WALK_TO_LEARN:
		return
	_walk_hint_showing = false
	_hud.show_hint("")
	var store := get_node_or_null("/root/Store")
	if store and store.is_signed_in():
		var seen: Array = store.current.get("seen_hints", [])
		seen.append(SEEN_WALK)
		store.current.seen_hints = seen
		store.save()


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
