class_name ContestScreen
extends FishingScreen
## Paligsahan in 3D (REQ-108, REQ-114, GDD §7.1, §8.6): the kapitan's fishing contest
## on Isla Bukal, the island's mastery gate. It is Loraine's Pampang scene
## (scenes/world/pampang.tscn, the FishingScreen script) with banderitas, the kapitan
## and his medal table added in scenes/world/paligsahan.tscn; this script extends
## FishingScreen, so the cast, fish, rod, bite, landing, word sign, ROLYO/DAGIT
## buttons, feedback bubble and HUD are hers and play exactly as in Pampang.
##
## What is different from Pampang:
##   - No help (StationTypes.TEST caps it at 0): always the plain fish, no lantern and
##     no glow. After a first-attempt miss the Trainer brings the glow (medium help)
##     back for the next two sentences of that context (REQ-108).
##   - Every first attempt counts. The board at the top left (ContestBoard) has a lamp
##     per context (patinig, katinig, w/y) with the last 15 counted first attempts;
##     a lamp lights at 12 of 15 right.
##   - When all three lamps are lit the Trainer gives the island's medal and opens the
##     next island. The medal flies from the kapitan's table to the child, and the
##     kapitan sends the learner to Mang Ambo for the boat. A learner who already has
##     the medal wears it here and can keep fishing.
## Feedback after a miss is the same as Pampang (hint, rule, example, moving button).

const MEDAL_TIME := 1.1
const TURN_TIME := 0.4  ## the child turns from the water to the camera for the medal
const MEDAL_ON_CHILD := Vector3(0, 1.05, 0.2)  ## on the child's chest, in its local space
const SENTENCE_TOP := 300.0  ## the landed sentence sits below the lamp board

var _board: ContestBoard
var _medal: Node3D
var _welcomed := false
var _lit_before: Dictionary = {}  ## context -> true for lamps lit before this answer

@onready var _kapitan: Node3D = $Kapitan
@onready var _medal_spot: Node3D = $MedalTable/MedalSpot


func _ready() -> void:
	_tibo = _kapitan  # FishingScreen's speaker hops when a line is said: here it is the kapitan
	_medal = make_medal()
	add_child(_medal)
	super._ready()
	if _trainer and has_medal():
		_put_medal_on_child(false)
	else:
		_medal.global_position = _medal_spot.global_position


# --- what the tests and the play-through call ---

## True when the learner has this island's medal.
func has_medal() -> bool:
	return _trainer != null and bool(_trainer.profile.areas[area_id].mastered)


## The lamps as the board shows them: {context: {lit, fill, pips, line}}.
func lamps() -> Dictionary:
	return _board.shown()


## True when the medal hangs on the child.
func medal_on_child() -> bool:
	return _medal != null and _medal.get_parent() == _child


## Answers like FishingScreen.choose, and remembers which lamps were lit before.
func choose(word: String) -> Dictionary:
	if _trainer:
		_lit_before = {}
		var status := _trainer.gate_status()
		for context in status:
			if status[context].passed:
				_lit_before[context] = true
	return super.choose(word)


# --- the steps of one fish (overrides of FishingScreen) ---

## Pampang's "tap the water" line; the first time, the kapitan says the goal first.
func _ready_to_cast() -> void:
	super._ready_to_cast()
	if not _welcomed and _trainer:
		_welcomed = true
		_say(ContestLook.welcome_lines(has_medal()), UiKit.TEXT_COLOR)


## A landed fish as in Pampang, plus a line when a lamp lights and the medal when the
## last lamp lights.
func _land(result: Dictionary) -> void:
	super._land(result)
	var lines: Array[String] = [Texts.PRACTICE_CAUGHT]
	if result.rewards.stamp:
		lines.append(Texts.STAMP_EARNED)
	var status: Dictionary = result.gate_status
	for context in status:
		if status[context].passed and not _lit_before.has(context) and not result.area_mastered:
			lines.append(Texts.CONTEST_LAMP_JUST_LIT % Texts.LAMP_NAMES.get(context, context))
	if result.area_mastered:
		var island: String = Store.area(area_id).get("name", area_id)
		lines.append_array(ContestLook.medal_lines(island, Boat.has_boat(_trainer.profile)))
		lines.append(Texts.AREA_MASTERED)
		_award_medal()
	_say(lines, UiKit.GO_COLOR)


## The board instead of Pampang's "Tama sa huling 10" line: the contest has no station
## window, only the island's lamps.
func _update_progress() -> void:
	_progress.hide()
	if _trainer == null:
		return
	var windows := {}
	for context: String in _trainer.contexts:
		windows[context] = Profile.context_window(_trainer.profile, area_id, context)
	_board.show_status(_trainer.gate_status(), windows)


# --- the medal ---

## A gold medal on a red ribbon, built in code (no texture, like the Blender models).
static func make_medal() -> Node3D:
	var medal := Node3D.new()
	medal.name = "Medal"
	var disc := MeshInstance3D.new()
	var coin := CylinderMesh.new()
	coin.top_radius = 0.26
	coin.bottom_radius = 0.26
	coin.height = 0.06
	coin.radial_segments = 20
	disc.mesh = coin
	disc.rotation_degrees.x = 90  # face the camera
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(1.0, 0.78, 0.2)
	gold.metallic = 0.6
	gold.roughness = 0.35
	gold.emission_enabled = true
	gold.emission = Color(0.5, 0.35, 0.0)
	disc.material_override = gold
	medal.add_child(disc)
	var star := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(0.22, 0.2, 0.08)
	star.mesh = prism
	star.position = Vector3(0, 0, 0.04)
	var light := StandardMaterial3D.new()
	light.albedo_color = Color(1.0, 0.93, 0.6)
	star.material_override = light
	medal.add_child(star)
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.82, 0.18, 0.2)
	for side in [-1.0, 1.0]:
		var ribbon := MeshInstance3D.new()
		var strip := BoxMesh.new()
		strip.size = Vector3(0.09, 0.5, 0.02)
		ribbon.mesh = strip
		ribbon.position = Vector3(0.1 * side, 0.4, -0.02)
		ribbon.rotation_degrees.z = -14.0 * side
		ribbon.material_override = red
		medal.add_child(ribbon)
	return medal


## The child turns from the water to face the camera; the medal flies from the table to
## the child's chest and spins once, ending with its face to the camera; the kapitan
## waves and the child cheers.
func _award_medal() -> void:
	_gesture(_kapitan, "wave", 2.0)
	var from := _medal.global_position
	var turn_from := _child.rotation.y
	var turn_to := _camera_yaw()
	var tween := create_tween()
	tween.tween_method(func(t: float) -> void:
		_child.rotation.y = lerp_angle(turn_from, turn_to, clampf(t * MEDAL_TIME / TURN_TIME, 0.0, 1.0))
		var to := _child.global_transform * MEDAL_ON_CHILD
		_medal.global_position = from.lerp(to, t) + Vector3(0, sin(PI * t) * 3.0, 0)
		_medal.global_basis = _child.global_basis * Basis(Vector3.UP, TAU * t), 0.0, 1.0, MEDAL_TIME) \
		.set_trans(Tween.TRANS_SINE)
	tween.tween_callback(_put_medal_on_child.bind(true))


## The child's turn (rotation.y) that faces the camera (the model faces +z).
func _camera_yaw() -> float:
	var to := _camera.global_position - _child.global_position
	return atan2(to.x, to.z)


## True when the child faces the camera (after the win), within a few degrees.
func child_faces_camera() -> bool:
	return absf(angle_difference(_child.rotation.y, _camera_yaw())) < 0.1


## Hangs the medal on the child (it then moves with the child).
func _put_medal_on_child(hop: bool) -> void:
	if _medal.get_parent() != _child:
		_medal.reparent(_child, false)
	_medal.position = MEDAL_ON_CHILD
	_medal.rotation = Vector3.ZERO
	_medal.scale = Vector3.ONE
	if hop:
		_child.rotation.y = _camera_yaw()
		_gesture(_child, "cheer", 2.5)


# --- 2D pieces ---

## Pampang's screen, plus the lamp board under the title. The landed fish's sentence
## moves down below the board.
func _build_ui() -> void:
	super._build_ui()
	_board = ContestBoard.new()
	_board.position = Vector2(16, 84)
	_ui.add_child(_board)
	_ui.move_child(_board, _sign.get_index())  # behind the word sign: the word always shows
	_sentence.offset_top = SENTENCE_TOP
