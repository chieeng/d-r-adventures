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
## Camera distance while it shows the new bangka (it is close behind the child otherwise).
const FOCUS_DISTANCE := 18.0
const CLOSE_DISTANCE := 8.0
## Where the fishing boat is tied up: beside the dock, a little further out than the
## raft so its outriggers clear the planks.
const BOAT_AT_DOCK := Vector3(17.6, 0, 6.4)
## How far left of the bangka the camera aims while Mang Ambo's panel is open.
const FOCUS_SHIFT := 6.0

var _open_spot: TalkSpot  ## the spot the child is standing at (talk open or set aside)
var _focus: Node3D        ## while set, the camera looks at this instead of the child
var _news: Control        ## Mang Ambo's "what is new" panel after the upgrade
var _walk_hint_showing := false
var _walked := 0.0
var _last_position := Vector3.ZERO

@onready var _player: Node3D = $Player
@onready var _camera: FollowCamera = $Camera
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
	_player.rotation.y = PI  # starts facing north, into the island, the camera behind
	_camera.target = _player
	_camera.snap_behind()


func _process(delta: float) -> void:
	# The bangka sits right of centre, clear of the panel on the left.
	if _focus:
		_camera.focus_point = _focus.global_position - _camera.global_basis.x * FOCUS_SHIFT
	else:
		_camera.focus_point = null
	if _walk_hint_showing:
		_learn_walking(delta)
	var spot := _nearest_spot()
	if spot != _open_spot:
		_open_spot = spot
		if spot:
			_hud.talk_panel.open(spot)
			_greet(spot)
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


## The raft at the dock, or the fishing boat once Mang Ambo has built it (REQ-201).
## `built_now` plays the moment of the upgrade: the raft goes and the boat pops up.
func show_vessel(has_boat: bool, built_now := false) -> void:
	var raft: Node3D = $Raft
	var boat := get_node_or_null("Bangka") as Node3D
	raft.visible = not has_boat
	if not has_boat:
		if boat:
			boat.queue_free()
		return
	if boat == null:
		boat = BoatModel.make()
		add_child(boat)
		boat.position = BOAT_AT_DOCK
		boat.rotation_degrees.y = 90  # bow out to sea, along the dock
	if built_now:
		boat.scale = Vector3.ONE * 0.05
		var tween := boat.create_tween()
		tween.tween_property(boat, "scale", Vector3.ONE, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Mang Ambo waves and talks when the child comes to him.
func _greet(spot: TalkSpot) -> void:
	var person := get_node_or_null("People/" + String(spot.name)) as AnimatedModel
	if person:
		person.play_for("wave", 1.6, "talk")
		get_tree().create_timer(4.0).timeout.connect(func() -> void:
			if person.current() == "talk":
				person.play(person.animation))


## Right after the upgrade: the camera swings to the new bangka at the dock and Mang
## Ambo's panel says what changed (faster, no more buoys, Isla Loro). "Sige po!" closes
## it and the camera goes back to the child. The child cannot walk while it is open.
func show_boat_news() -> void:
	var boat := get_node_or_null("Bangka") as Node3D
	if boat == null:
		return
	_focus = boat
	_camera.distance = FOCUS_DISTANCE
	_hud.talk_panel.close()
	_hud.joystick.visible = false
	_player.joystick_direction = Vector2.ZERO
	var layer := UiKit.overlay(self, 20)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_news = layer
	# On the left, so the bangka on the right side of the dock stays in view.
	var rows := UiKit.panel_at(layer, Rect2(0.03, 0.2, 0.44, 0.56))
	rows.add_child(UiKit.title(Texts.BOAT_NEWS_TITLE))
	rows.add_child(UiKit.label(Texts.BOAT_NEWS_FROM, 22, UiKit.TITLE_COLOR, true))
	for line: String in Texts.BOAT_NEWS:
		rows.add_child(UiKit.label("• " + line, 26, UiKit.TEXT_COLOR, true))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(spacer)
	var ok := UiKit.button(Texts.BOAT_NEWS_OK, UiKit.GO_COLOR, 220)
	ok.size_flags_horizontal = Control.SIZE_SHRINK_END
	ok.pressed.connect(close_boat_news)
	rows.add_child(ok)


## Closes Mang Ambo's panel; the camera goes back to the child.
func close_boat_news() -> void:
	if _news:
		_news.get_parent().queue_free()
		_news = null
	_focus = null
	_camera.distance = CLOSE_DISTANCE
	_hud.joystick.visible = true


## True while Mang Ambo's "what is new" panel is open (for the tests).
func boat_news_open() -> bool:
	return _news != null


## True when the camera is looking at the bangka (for the tests).
func camera_on_boat() -> bool:
	return _focus != null and _focus == get_node_or_null("Bangka")


## True when the fishing boat is shown at the dock (for the tests).
func has_boat_shown() -> bool:
	var boat := get_node_or_null("Bangka") as Node3D
	return boat != null and boat.visible and not $Raft.visible


## Recolours the child's shirt (Isla Ko).
func set_shirt(color: Color) -> void:
	_player.get_node("Body").shirt_color = color


## The island model has no collision of its own; the child's ground check needs it.
func _add_ground_collision(root: Node) -> void:
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mesh.create_trimesh_collision()
