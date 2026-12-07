class_name RunningScreen
extends Node3D
## Takbo, Isla Loro's running game (REQ-106, GDD §7.2). Daw/raw mean "they say", so the
## learner's child is a messenger running along the island's path with news, and the loro
## (parrot) flies ahead. Gates stand across the path; each has a sign with the word before
## the d/r word. What lies past the gate depends on that word's ending (RunLook):
##   vowel, w or y -> a stream -> RAGASA (leap over) -> the r form (raw, rin)
##   consonant     -> a log at head height -> DAPA (duck under) -> the d form (daw, din)
## Nothing ends the run: a wrong move makes the child bump into the stream or log and step
## back, the mist lifts so the gate is seen, and the learner chooses again. There is no
## time pressure: the child slows and jogs in place before the gate until a move is chosen.
## Only the move is scored; changing lanes (swipe or the arrow keys) and coconuts are for fun.
## Help (from the Trainer, capped at 2 here): 2 = clear air, the stream or log is seen
## and the ending glows; 1 = light mist, the ending glows; 0 = full mist, the sign only.
## About 30% of the sentences are din/rin review (data/areas.json "review_share"); the
## moves are the same, and the sentence shown after the gate has the right word.
## It plays through the same Trainer calls as StationScreen and FishingScreen
## (Store.make_trainer and Store.answer) and emits `finished(message)` like them.
## Screen: the word on a wooden sign over the gate (Plank), the bubble at the bottom
## centre, RAGASA bottom-left and DAPA bottom-right (MoveButton, icon and word, REQ-510).

signal finished(message: String)

const RUN_SPEED := 7.0
const GATE_AHEAD := 30.0   ## a new gate stands this far in front of the child
const STOP_GAP := 4.5      ## the child waits this far before the gate
const SLOW_ZONE := 9.0     ## the child slows down over this distance before stopping
const LANE_SPEED := 7.0
const CAMERA_BEHIND := Vector3(0, 4.2, 7.5)
const CAMERA_LOOK := Vector3(0, -1.3, -10.0)  ## low, so the child stands above the talk panel
const APPROACH_TIME := 0.5
const MOVE_TIME := 0.8
const STEP_BACK_TIME := 0.7
const LEAP_HEIGHT := 1.4
const RUN_ON := 9.0  ## after a pass the child runs on this far before stopping
const SIGN_FONT := 42
const SCENERY_STEP := 7.0
const SCENERY_AHEAD := 110.0
const BEHIND_FREE := 25.0
const COCONUT_REACH := 0.8
const NEWS_SHOWN_UNTIL := 12.0  ## the last sentence hides when the child is this near the next stop
const MIST_COLOUR := Color(0.88, 0.92, 0.94)
const SKY := Color(0.45, 0.75, 0.92)
const VILLAGER_SHIRTS := [Color(0.95, 0.75, 0.2), Color(0.3, 0.55, 0.85), Color(0.6, 0.35, 0.7), Color(0.9, 0.45, 0.6)]

enum State { RUNNING, WAITING, MOVING, STUMBLING, DONE }

var area_id := ""
var station_id := ""

var state := State.RUNNING
var instant := false  ## tests: moves finish at once instead of playing
var lane := 1         ## 0 left, 1 middle, 2 right
var coconuts := 0     ## picked up this run (for fun; never saved or scored)

var _trainer: Trainer
var _shown: Dictionary = {}
var _help_shown := 0
var _started_ms := 0
var _pass_message := ""
var _gate: Node3D
var _obstacle: Node3D
var _gate_z := 0.0
var _clock := 0.0
var _jump := 0.0  ## height of a leap now
var _duck := 0.0  ## 0 standing .. 1 ducking
var _move_anim := ""  ## the leap, duck or stumble playing now ("" = run / idle by state)
var _scenery_until := 0.0
var _coconuts: Array[Node3D] = []
var _press_at := Vector2.ZERO
var _rng := RandomNumberGenerator.new()
var _track: Node3D   ## gates, obstacles, coconuts and scenery (freed once behind)
var _ground: Node3D  ## grass, path and sea; follows the child
var _parrot: Node3D
var _mist_tween: Tween

var _ui: Control
var _sign: Plank
var _sentence: RichTextLabel
var _feedback: Label
var _feedback_panel: PanelContainer
var _progress: Label
var _coconut_label: Label
var _move_buttons: Dictionary = {}  ## form ("r" / "d") -> its MoveButton
var _moves: Dictionary = {}         ## word -> its button, while a gate waits for a move
var _next: Button

@onready var _camera: Camera3D = $Camera
@onready var _child: Node3D = $Child
@onready var _environment: Environment = $WorldEnvironment.environment


func _ready() -> void:
	_rng.randomize()
	_environment = _environment.duplicate()  # the mist changes per gate; keep the scene's copy as it is
	$WorldEnvironment.environment = _environment
	_child.rotation_degrees.y = 180  # the model faces +z; the path runs to -z
	if Store.is_signed_in():
		_child.shirt_color = IslaKo.SHIRTS[clampi(int(Store.current.shirt), 0, IslaKo.SHIRTS.size() - 1)].color
	_track = Node3D.new()
	_track.name = "Track"
	add_child(_track)
	_build_ground()
	_parrot = RunProps.parrot()
	add_child(_parrot)
	_build_ui()
	_scenery_until = _child.position.z + 10.0
	_add_scenery()
	_follow_camera()
	_trainer = Store.make_trainer(area_id, station_id)
	if _trainer == null:
		state = State.DONE
		_say([Texts.STATION_LOCKED], UiKit.TITLE_COLOR)
		return
	_update_progress()
	_say(_welcome_lines(), UiKit.TEXT_COLOR)
	start_gate()


func _process(delta: float) -> void:
	_clock += delta
	if state == State.RUNNING:
		var stop := _gate_z + STOP_GAP
		var left := _child.position.z - stop
		var speed := RUN_SPEED * clampf(left / SLOW_ZONE, 0.3, 1.0)
		_child.position.z = maxf(_child.position.z - speed * delta, stop)
		if _child.position.z <= stop + 0.01:
			state = State.WAITING  # jogs in place until a move is chosen
		if left < NEWS_SHOWN_UNTIL:
			_sentence.hide()  # the last gate's news gives way to the next sign
	_child.position.x = move_toward(_child.position.x, RunLook.lane_x(lane), LANE_SPEED * delta)
	_child.position.y = _jump
	if _move_anim.is_empty():
		_child.play(_body_animation())
	_ground.position.z = snappedf(_child.position.z, 20.0)
	_add_scenery()
	_pick_coconuts()
	_fly_parrot()
	_follow_camera()
	_place_sign()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_left"):
		change_lane(-1)
	elif event.is_action_pressed("ui_right"):
		change_lane(1)
	var click := event as InputEventMouseButton  # a touch arrives as a mouse click too
	if click and click.button_index == MOUSE_BUTTON_LEFT:
		if click.pressed:
			_press_at = click.position
		elif absf(click.position.x - _press_at.x) > 60.0:
			change_lane(1 if click.position.x > _press_at.x else -1)  # a swipe


# --- what the tests and the play-through call ---

## Puts up the next gate ahead with the next sentence. Returns false when there is none.
func start_gate() -> bool:
	if _trainer == null:
		return false
	_shown = _trainer.next_round()
	if _shown.is_empty():
		state = State.DONE
		_say([Texts.SAIL_NO_DOCK], UiKit.TITLE_COLOR)
		return false
	_help_shown = int(_shown.help_level)
	_gate_z = _child.position.z - GATE_AHEAD
	_gate = _make_gate(String(_shown.word_before).strip_edges())
	_gate.position.z = _gate_z
	_track.add_child(_gate)
	_obstacle = RunProps.obstacle(obstacle_kind())
	_obstacle.position.z = _gate_z - RunProps.OBSTACLE_GAP
	_obstacle.visible = RunLook.obstacle_seen(_help_shown)
	_track.add_child(_obstacle)
	_set_mist(_help_shown)
	_show_sign(_help_shown)
	_show_move_buttons()
	_add_coconuts()
	_started_ms = Time.get_ticks_msec()
	state = State.RUNNING
	return true


## Answers as if the learner pressed the move for `word` (the r or d form).
## Returns {} when no gate waits for a move.
func choose(word: String) -> Dictionary:
	if _shown.is_empty() or (state != State.RUNNING and state != State.WAITING):
		return {}
	var result: Dictionary = Store.answer(_trainer, word, Time.get_ticks_msec() - _started_ms)
	_update_progress()
	var form := RuleEngine.FORM_R if word == RuleEngine.word_for(_shown.pair, RuleEngine.FORM_R) else RuleEngine.FORM_D
	if result.correct:
		_pass_gate(result, form)
	else:
		_stumble(result, form)
	return result


## Moves the child to the place before the gate at once (the tests).
func arrive() -> void:
	if state == State.RUNNING:
		_child.position.z = _gate_z + STOP_GAP
		state = State.WAITING


## One lane to the left (-1) or right (+1). For fun only.
func change_lane(step: int) -> void:
	lane = clampi(lane + step, 0, RunLook.LANES.size() - 1)


## Leaves after a pass (the Susunod button).
func next() -> void:
	if state == State.DONE and not _pass_message.is_empty():
		finished.emit(_pass_message)


func current_round() -> Dictionary:
	return _shown


func answer_words() -> Array:
	return _moves.keys()


## "stream" or "log" for the gate now.
func obstacle_kind() -> String:
	return RunLook.obstacle_for(RunLook.form_of(_shown)) if not _shown.is_empty() else ""


func obstacle_shown() -> bool:
	return _obstacle != null and _obstacle.visible


func word_glows() -> bool:
	return _sign.visible and _sign.glow_count > 0


func mist() -> float:
	return _environment.fog_density if _environment.fog_enabled else 0.0


func move_buttons() -> Dictionary:
	return _move_buttons


func child_z() -> float:
	return _child.position.z


func gate_z() -> float:
	return _gate_z


# --- one gate ---

## Right move: the mist lifts, the child runs on and leaps over the stream or ducks
## under the log; the sentence is shown and read aloud, then the next gate comes.
func _pass_gate(result: Dictionary, form: String) -> void:
	state = State.MOVING
	_clear_buttons()
	_obstacle.show()
	_set_mist(HelpFader.LEVEL_FULL)
	_sign.hide()
	var sentence := ItemBank.fill(_shown.item, _shown.answer)
	_sentence.text = "[center]%s[/center]" % FishLook.sentence_bbcode(_shown.item, _shown.answer)
	_sentence.show()
	Speech.say(sentence)  # read aloud when the device has a Filipino voice (REQ-106)
	_say(_pass_lines(result), UiKit.GO_COLOR)
	if result.area_mastered:
		_pass_message = _mastered_message()
	elif result.station_passed:
		_pass_message = Texts.STATION_PASSED
	var obstacle_z := _obstacle.position.z
	if instant:
		_child.position.z = obstacle_z - 1.6 - (RUN_ON if not _pass_message.is_empty() else 0.0)
		_after_pass()
		return
	var tween := create_tween()
	tween.tween_property(_child, "position:z", obstacle_z + 1.4, APPROACH_TIME)
	tween.tween_callback(_start_move.bind(form, MOVE_TIME))
	tween.tween_method(_do_move.bind(form, obstacle_z, true), 0.0, 1.0, MOVE_TIME)
	tween.tween_callback(_end_move)
	if not _pass_message.is_empty():  # runs on past the gate, so the camera sees the child
		tween.tween_property(_child, "position:z", obstacle_z - 1.6 - RUN_ON, RUN_ON / RUN_SPEED)
	tween.tween_callback(_after_pass)


func _after_pass() -> void:
	_jump = 0.0
	_duck = 0.0
	_move_anim = ""
	if not _pass_message.is_empty():
		state = State.DONE
		_next.show()
		return
	start_gate()


## Wrong move: the child tries it, bumps into the stream or log and steps back. The mist
## lifts at this gate so the stream or log is seen, the hint shows, and the moves return.
func _stumble(result: Dictionary, form: String) -> void:
	state = State.STUMBLING
	_clear_buttons()
	_obstacle.show()
	_help_shown = _trainer._retry_help()  # full help returns for the retry (GDD §8.4)
	_set_mist(HelpFader.LEVEL_FULL)
	_show_sign(_help_shown)
	var feedback: Dictionary = result.feedback
	var lines: Array[String] = []
	for key in ["hint", "rule", "example"]:
		if not String(feedback[key]).is_empty():
			lines.append(feedback[key])
	_say(lines, UiKit.TITLE_COLOR)
	var stop := _gate_z + STOP_GAP
	if instant:
		_child.position.z = stop
		_after_stumble()
		return
	var obstacle_z := _obstacle.position.z
	var tween := create_tween()
	tween.tween_property(_child, "position:z", obstacle_z + 1.4, APPROACH_TIME)
	tween.tween_callback(_start_move.bind(form, MOVE_TIME * 0.6))
	tween.tween_method(_do_move.bind(form, obstacle_z, false), 0.0, 1.0, MOVE_TIME * 0.6)
	tween.tween_callback(_stumble_back)
	tween.tween_property(_child, "position:z", stop, STEP_BACK_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_callback(_after_stumble)


func _after_stumble() -> void:
	_jump = 0.0
	_duck = 0.0
	_move_anim = ""
	state = State.WAITING
	_started_ms = Time.get_ticks_msec()
	_show_move_buttons()


## What the child's body does when no move is playing.
func _body_animation() -> String:
	match state:
		State.WAITING:
			return "idle"
		State.DONE:
			return "cheer" if not _pass_message.is_empty() else "idle"
	return "run"


## The leap (r form) or the duck (d form) starts, timed to last `time` seconds.
func _start_move(form: String, time: float) -> void:
	if form == RuleEngine.FORM_R:
		_move_anim = "jump"
		_child.play_once("jump", "run", 0.625 / time)  # the jump is 15 frames at 24 fps
	else:
		_move_anim = "duck"
		_child.play("duck", 0.1)


func _end_move() -> void:
	_move_anim = ""


## A wrong move: the child bumps and stumbles back.
func _stumble_back() -> void:
	_jump = 0.0
	_duck = 0.0
	_move_anim = "oops"
	_child.play_once("oops", "idle", 0.75 / STEP_BACK_TIME)  # oops is 18 frames at 24 fps


## One step of a leap (r form) or a duck (d form). `through`: the move fits, so the child
## gets past the obstacle; otherwise the child only reaches its edge and bumps.
func _do_move(t: float, form: String, obstacle_z: float, through: bool) -> void:
	var from := obstacle_z + 1.4
	var to := obstacle_z - 1.6 if through else obstacle_z + 0.6
	_child.position.z = lerpf(from, to, t)
	if form == RuleEngine.FORM_R:
		_jump = sin(PI * t) * (LEAP_HEIGHT if through else 0.6)
	else:
		_duck = clampf(sin(PI * t) * 1.8, 0.0, 1.0)


# --- what the subclass (the contest) changes ---

func _welcome_lines() -> Array[String]:
	return [Texts.RUN_START, Texts.RUN_LANES]


func _pass_lines(result: Dictionary) -> Array[String]:
	var lines: Array[String] = [Texts.RUN_PASSED]
	if result.rewards.stamp:
		lines.append(Texts.STAMP_EARNED)
	if result.area_mastered:
		lines.append(_mastered_message())
	elif result.station_passed:
		lines.append(Texts.STATION_PASSED)
	return lines


func _mastered_message() -> String:
	return Texts.AREA_MASTERED if not Store.next_area(area_id).is_empty() else Texts.AREA_MASTERED_LAST


func _make_gate(word: String) -> Node3D:
	return RunProps.gate(word)


func _update_progress() -> void:
	var progress := _trainer.station_progress()
	_progress.text = Texts.HUB_PASSED if progress.passed else Texts.PRACTICE_PROGRESS % progress.correct


# --- 3D pieces ---

func _build_ground() -> void:
	_ground = Node3D.new()
	_ground.name = "Ground"
	add_child(_ground)
	var grass := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(34, 260)
	grass.mesh = plane
	grass.material_override = RunProps.flat(Color(0.45, 0.72, 0.36))
	grass.position = Vector3(-4, 0, -90)
	_ground.add_child(grass)
	var path := MeshInstance3D.new()
	var strip := PlaneMesh.new()
	strip.size = Vector2(RunProps.PATH_HALF * 2, 260)
	path.mesh = strip
	path.material_override = RunProps.flat(Color(0.9, 0.8, 0.58))
	path.position = Vector3(0, 0.01, -90)
	_ground.add_child(path)
	var beach := MeshInstance3D.new()
	var sand := PlaneMesh.new()
	sand.size = Vector2(5, 260)
	beach.mesh = sand
	beach.material_override = RunProps.flat(Color(0.95, 0.88, 0.66))
	beach.position = Vector3(14.5, -0.02, -90)
	_ground.add_child(beach)
	var sea := MeshInstance3D.new()
	var water := PlaneMesh.new()
	water.size = Vector2(200, 260)
	sea.mesh = water
	sea.material_override = load("res://assets/materials/sea.tres")
	sea.position = Vector3(115, -0.1, -90)
	_ground.add_child(sea)


## Palms, rocks, huts and villagers on both sides of the path, ahead of the child.
func _add_scenery() -> void:
	var until := _child.position.z - SCENERY_AHEAD
	while _scenery_until > until:
		_scenery_until -= SCENERY_STEP
		var z := _scenery_until
		_add_side_piece(Vector3(-_rng.randf_range(5.5, 9.0), 0, z), _rng.randi_range(0, 9))
		_add_side_piece(Vector3(_rng.randf_range(5.0, 11.5), 0, z + SCENERY_STEP / 2), _rng.randi_range(0, 6))
	for node in _track.get_children():
		if (node as Node3D).position.z > _child.position.z + BEHIND_FREE:
			_coconuts.erase(node)
			node.queue_free()


func _add_side_piece(at: Vector3, roll: int) -> void:
	var piece: Node3D
	if roll <= 4:
		piece = preload("res://scenes/world/props/palm_tree.tscn").instantiate()
		piece.rotation_degrees.y = _rng.randf_range(0, 360)
	elif roll == 5:
		piece = preload("res://assets/models/rock.glb").instantiate()
		piece.scale = Vector3.ONE * _rng.randf_range(0.8, 1.4)
	elif roll == 6:
		piece = preload("res://scenes/world/props/person.tscn").instantiate()  # a villager waiting for news
		piece.shirt_color = VILLAGER_SHIRTS[_rng.randi_range(0, VILLAGER_SHIRTS.size() - 1)]
		piece.animation = "wave" if _rng.randf() < 0.5 else "idle"
		piece.rotation_degrees.y = 90 if at.x < 0 else -90  # faces the path
		at.x = signf(at.x) * 4.4
	elif roll == 7:
		piece = preload("res://assets/models/hut.glb").instantiate()
		at.x = -12.0
		piece.rotation_degrees.y = 90
	else:
		return
	piece.position = at
	_track.add_child(piece)


## Two or three coconuts on random lanes between the child and the gate (for fun).
func _add_coconuts() -> void:
	for i in _rng.randi_range(2, 3):
		var nut := RunProps.coconut()
		nut.position = Vector3(RunLook.lane_x(_rng.randi_range(0, 2)), 0, _child.position.z - 8.0 - i * 6.0)
		_track.add_child(nut)
		_coconuts.append(nut)


func _pick_coconuts() -> void:
	for nut: Node3D in _coconuts.duplicate():
		if absf(nut.position.z - _child.position.z) < COCONUT_REACH and absf(nut.position.x - _child.position.x) < COCONUT_REACH:
			_coconuts.erase(nut)
			coconuts += 1
			_coconut_label.text = Texts.RUN_COCONUTS % coconuts
			var tween := nut.create_tween()
			tween.tween_property(nut, "position:y", 1.8, 0.25)
			tween.parallel().tween_property(nut, "scale", Vector3.ONE * 0.1, 0.25)
			tween.tween_callback(nut.queue_free)


## The loro flies ahead of the child, bobbing (its own animation flaps the wings).
func _fly_parrot() -> void:
	# Off to the right of the path, so the gate's sign never hides it.
	_parrot.position = _child.position + Vector3(2.2 + sin(_clock * 0.9) * 0.8, 3.0 + sin(_clock * 2.6) * 0.25 - _jump * 0.5, -5.0)
	_parrot.rotation_degrees.y = 180


func _follow_camera() -> void:
	var at := Vector3(_child.position.x * 0.5, 0, _child.position.z)
	_camera.position = at + CAMERA_BEHIND
	_camera.look_at(at + CAMERA_LOOK)


## Mist by help level: none at full help, light at medium, thick at none (the contest).
func _set_mist(help_level: int) -> void:
	var density := RunLook.mist(help_level)
	if _mist_tween:
		_mist_tween.kill()
	_environment.fog_enabled = true
	_environment.fog_light_color = MIST_COLOUR
	if instant or not is_inside_tree():
		_environment.fog_density = density
		_environment.background_color = SKY.lerp(MIST_COLOUR, density / RunLook.mist(0))
		return
	_mist_tween = create_tween().set_parallel()
	_mist_tween.tween_property(_environment, "fog_density", density, 0.6)
	_mist_tween.tween_property(_environment, "background_color", SKY.lerp(MIST_COLOUR, density / RunLook.mist(0)), 0.6)


# --- 2D pieces ---

func _show_sign(help_level: int) -> void:
	var word := String(_shown.word_before).strip_edges()
	_sign.text = word
	_sign.glow_count = String(_shown.ending).length() if RunLook.glows(help_level) else 0
	_sign.size = Plank.measure(_ui.get_theme_default_font(), word, SIGN_FONT, 140.0)
	_sign.refresh()
	_sign.show()


func _place_sign() -> void:
	if _gate == null or not _sign.visible:
		return
	var spot := _gate.global_position + RunProps.SIGN_AT
	if _camera.is_position_behind(spot):
		return
	var at := _camera.unproject_position(spot)
	_sign.position = at - _sign.size / 2


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_ui)
	var stats := HudStats.new()
	stats.area_id = area_id
	_ui.add_child(stats)

	var top := HBoxContainer.new()
	top.position = Vector2(16, 16)
	top.add_theme_constant_override("separation", 16)
	var back := UiKit.button(Texts.BACK, UiKit.BACK_COLOR, 140)
	back.pressed.connect(func() -> void: finished.emit(_pass_message))
	top.add_child(back)
	var title := _outlined(IslandScreen.STATION_NAMES.get(station_id, station_id), 34, 8)
	top.add_child(title)
	_ui.add_child(top)
	_progress = _outlined("", 22, 6)
	_progress.position = Vector2(20, 92)
	_ui.add_child(_progress)
	_coconut_label = _outlined("", 22, 6)
	_coconut_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_coconut_label.offset_left = -220
	_coconut_label.offset_right = -20
	_coconut_label.offset_top = 178  # under the HUD lamps
	_coconut_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ui.add_child(_coconut_label)

	# The word before, on a wooden sign over the gate (help: the ending glows).
	_sign = Plank.new()
	_sign.font_size = SIGN_FONT
	_sign.hide()
	_ui.add_child(_sign)

	# The sentence once the child is past the gate (the news), near the top.
	_sentence = RichTextLabel.new()
	_sentence.bbcode_enabled = true
	_sentence.fit_content = true
	_sentence.scroll_active = false
	_sentence.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sentence.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_sentence.offset_left = -520
	_sentence.offset_right = 520
	_sentence.offset_top = _sentence_top()
	_sentence.add_theme_font_size_override("normal_font_size", 38)
	_sentence.add_theme_color_override("default_color", Color.WHITE)
	_sentence.add_theme_color_override("font_outline_color", Color(0.1, 0.2, 0.3))
	_sentence.add_theme_constant_override("outline_size", 12)
	_sentence.hide()
	_ui.add_child(_sentence)

	# The bubble at the bottom centre, between the two moves.
	var bottom := VBoxContainer.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -320
	bottom.offset_bottom = -14
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(bottom)
	_feedback_panel = UiKit.panel()
	_feedback_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feedback_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_feedback_panel.custom_minimum_size = Vector2(620, 0)
	_feedback = UiKit.label("", 24, UiKit.TEXT_COLOR, true)
	_feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_feedback_panel.add_child(_feedback)
	_feedback_panel.hide()
	bottom.add_child(_feedback_panel)

	# The two moves: RAGASA bottom-left, DAPA bottom-right (the same place every time).
	for form in [RuleEngine.FORM_R, RuleEngine.FORM_D]:
		var b := MoveButton.for_move(Texts.GAME_RUNNING, form)
		var left: bool = form == RuleEngine.FORM_R
		b.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT if left else Control.PRESET_BOTTOM_RIGHT)
		b.grow_horizontal = Control.GROW_DIRECTION_END if left else Control.GROW_DIRECTION_BEGIN
		b.grow_vertical = Control.GROW_DIRECTION_BEGIN
		b.offset_left = 18.0 if left else -18.0 - MoveButton.SIZE.x
		b.offset_right = 18.0 + MoveButton.SIZE.x if left else -18.0
		b.offset_top = -14 - MoveButton.SIZE.y
		b.offset_bottom = -14
		b.pressed.connect(_on_move.bind(form))
		b.hide()
		_ui.add_child(b)
		_move_buttons[form] = b

	# Susunod, where DAPA was, once the station is passed.
	_next = UiKit.button(Texts.PRACTICE_NEXT, UiKit.GO_COLOR, 220)
	_next.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_next.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_next.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_next.offset_right = -18
	_next.offset_bottom = -30
	_next.pressed.connect(next)
	_next.hide()
	_ui.add_child(_next)


func _sentence_top() -> float:
	return 200.0  # below the HUD lamps


func _outlined(text: String, size: int, outline: int) -> Label:
	var l := UiKit.label(text, size, Color.WHITE)
	l.add_theme_color_override("font_outline_color", Color(0.1, 0.2, 0.3))
	l.add_theme_constant_override("outline_size", outline)
	return l


## RAGASA gives the r form, DAPA the d form (Texts.MOVES); the words come from the pair,
## so a din/rin review sentence is answered with the same two moves.
func _show_move_buttons() -> void:
	_moves.clear()
	for form: String in _move_buttons:
		_moves[RuleEngine.word_for(_shown.pair, form)] = _move_buttons[form]
		_move_buttons[form].show()


func _on_move(form: String) -> void:
	choose(RuleEngine.word_for(_shown.pair, form))


func _clear_buttons() -> void:
	_moves.clear()
	for b: Button in _move_buttons.values():
		b.hide()


func _say(lines: Array[String], colour: Color) -> void:
	_feedback.text = "\n".join(lines)
	_feedback.add_theme_color_override("font_color", colour)
	_feedback_panel.visible = not lines.is_empty()
