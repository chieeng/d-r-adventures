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
## Only the move is scored; changing lanes (swipe or the arrow keys) is for fun, and each
## coin on the road adds a coin to the learner's coins (Store.add_coins).
## Help (from the Trainer, capped at 2 here): 2 = clear air, the stream or log is seen
## and the ending glows; 1 = light mist, the ending glows; 0 = full mist, the sign only.
## About 30% of the sentences are din/rin review (data/areas.json "review_share"); the
## moves are the same, and the sentence shown after the gate has the right word.
## It plays through the same Trainer calls as StationScreen and FishingScreen
## (Store.make_trainer and Store.answer) and emits `finished(message)` like them.
## Screen: the word on a wooden sign over the gate (Plank), the bubble at the bottom
## centre, RAGASA bottom-left and DAPA bottom-right (MoveButton, icon and word, REQ-510).
## The run goes round the loop road of the big Isla Loro (RunRoute: village, coast, river
## bridge, the climb, the lookout at the top, the way down past the falls, and back). The
## game counts in a straight "track" (`track_z`, the child runs to -z from 0) and RunRoute
## puts each track point on the road, so the rules and the tests stay as they were.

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
const SIGN_SCALE := 2  ## the sign is drawn at twice its size, so it stays sharp up close
const SIGN_METRES := 0.0145  ## metres per sign pixel on the gate (84 px high -> 1.2 m)
const SIGN_MAX_WIDTH := 5.4  ## a long word's sign still fits between the gate's posts
const SIGN_WAIT := 1.0  ## the next sign shows this far past the point where the last gate leaves the view
const SENTENCE_FONT := 32  ## the news in the bottom bubble
const SENTENCE_WIDTH := 600.0
const SENTENCE_WORD_COLOUR := "#c62f28"  ## the d/r word: FishLook's red, darker on the cream bubble
const BEHIND_FREE := 12.0  ## pieces this far behind the child (past the camera) are freed
const COIN_REACH := 0.8
const COIN_SPIN := 3.0  ## turns of the coins, in radians a second
const NEWS_SHOWN_UNTIL := 12.0  ## the last sentence hides when the child is this near the next stop
const MIST_COLOUR := Color(0.88, 0.92, 0.94)
const SKY := Color(0.45, 0.75, 0.92)
const VILLAGER_SHIRTS := [Color(0.95, 0.75, 0.2), Color(0.3, 0.55, 0.85), Color(0.6, 0.35, 0.7), Color(0.9, 0.45, 0.6)]

enum State { RUNNING, WAITING, MOVING, STUMBLING, DONE }

var area_id := ""
var station_id := ""

var state := State.RUNNING
var track_z := 0.0  ## how far along the run the child is (negative ahead; see RunRoute)
var instant := false  ## tests: moves finish at once instead of playing
var lane := 1         ## 0 left, 1 middle, 2 right
var coins := 0        ## picked up this run (each adds a coin to the HUD; never scored)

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
var _lane_x := 0.0  ## the child's place across the road (moves to the lane's x)
var _obstacle_z := 0.0
var _route: RunRoute
var _camera_ready := false
var _move_anim := ""  ## the leap, duck or stumble playing now ("" = run / idle by state)
var _coins: Array[Node3D] = []
var _press_at := Vector2.ZERO
var _rng := RandomNumberGenerator.new()
var _track: Node3D   ## gates, obstacles and coins (freed once behind)
var _parrot: Node3D
var _mist_tween: Tween
var _sign_from_z := INF  ## the next gate's sign waits until the child is here (the last gate is behind the camera)
var _mist_level := 0.0  ## the help mist now (RunLook.mist)
var _mist_bank: Node3D  ## the mist over the stream or log, past the gate
var _mist_material: StandardMaterial3D

var _ui: Control
var _sign: Plank  ## drawn in _sign_view and shown on the gate as _sign_board
var _sign_view: SubViewport
var _sign_board: MeshInstance3D  ## the word sign, on the current gate's board (3D)
var _sign_shake := 0.0  ## sideways, on a miss
var _stats: HudStats  ## the coins and lamps box (rewards fly to it)
var _sentence: RichTextLabel
var _feedback: Label
var _feedback_panel: PanelContainer
var _progress: Label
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
	_route = RunRoute.load_default()
	if Store.is_signed_in():
		_child.shirt_color = IslaKo.SHIRTS[clampi(int(Store.current.shirt), 0, IslaKo.SHIRTS.size() - 1)].color
	_track = Node3D.new()
	_track.name = "Track"
	add_child(_track)
	_build_ground()
	_add_scenery()
	_make_mist_bank()
	_parrot = RunProps.parrot()
	add_child(_parrot)
	_build_ui()
	_place_child()
	_follow_camera(0.0)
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
		var left := track_z - stop
		var speed := RUN_SPEED * clampf(left / SLOW_ZONE, 0.3, 1.0)
		track_z = maxf(track_z - speed * delta, stop)
		if track_z <= stop + 0.01:
			state = State.WAITING  # jogs in place until a move is chosen
		if left < NEWS_SHOWN_UNTIL:
			_sentence.hide()  # the last gate's news gives way to the next sign
	_lane_x = move_toward(_lane_x, RunLook.lane_x(lane), LANE_SPEED * delta)
	if not _sign.visible and track_z <= _sign_from_z and not _shown.is_empty() \
			and (state == State.RUNNING or state == State.WAITING):
		_sign.show()  # the last gate is behind the camera now: the next word comes
		_show_move_buttons()  # with its moves; the answer time starts now
		_started_ms = Time.get_ticks_msec()
	_place_child()
	if _move_anim.is_empty():
		_child.play(_body_animation())
	_free_behind()
	_spin_coins(delta)
	_pick_coins()
	_fly_parrot()
	_drift_mist()
	_follow_camera(delta)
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
	# Only one word at a time: while the gate just passed is still in view, the next
	# gate's sign waits (it shows once that gate is behind the camera, _process).
	_sign_from_z = INF if _gate == null or instant else _gate_z - CAMERA_BEHIND.z - SIGN_WAIT
	_gate_z = track_z - GATE_AHEAD
	_gate = _make_gate(String(_shown.word_before).strip_edges())
	_put_on_road(_gate, _gate_z)
	_track.add_child(_gate)
	_hang_sign()
	_obstacle = RunProps.obstacle(obstacle_kind())
	_obstacle_z = _gate_z - RunProps.OBSTACLE_GAP
	_put_on_road(_obstacle, _obstacle_z, 0.0, true)
	_mist_bank.transform = _route.frame(_obstacle_z - 0.6)
	_obstacle.visible = RunLook.obstacle_seen(_help_shown)
	_track.add_child(_obstacle)
	_set_mist(_help_shown)
	_show_sign(_help_shown)
	_sign.visible = track_z <= _sign_from_z
	if _sign.visible:
		_show_move_buttons()
	_add_coins()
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
	_react(result)
	if result.correct:
		_pass_gate(result, form)
	else:
		_stumble(result, form)
	return result


## Moves the child to the place before the gate at once (the tests).
func arrive() -> void:
	if state == State.RUNNING:
		track_z = _gate_z + STOP_GAP
		state = State.WAITING


## One lane to the left (-1) or right (+1). For fun only. A whoosh plays when the child
## really moves (none at the edge of the road), a touch higher to the right.
func change_lane(step: int) -> void:
	var was := lane
	lane = clampi(lane + step, 0, RunLook.LANES.size() - 1)
	if lane != was:
		Sfx.play(self, "run_swipe", 0.05, 1.06 if step > 0 else 0.94)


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
	return _mist_level


func move_buttons() -> Dictionary:
	return _move_buttons


func child_z() -> float:
	return track_z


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
	_gate.get_node("Word").show()  # the gate keeps its word, painted, once passed
	var sentence := ItemBank.fill(_shown.item, _shown.answer)
	_sentence.text = "[center]%s[/center]" % ItemBank.fill(_shown.item, "[color=%s]%s[/color]" % [SENTENCE_WORD_COLOUR, _shown.answer])
	_sentence.show()
	Speech.say(sentence)  # read aloud when the device has a Filipino voice (REQ-106)
	_say(_pass_lines(result), UiKit.GO_COLOR)
	if result.area_mastered:
		_pass_message = _mastered_message()
	elif result.station_passed:
		_pass_message = Texts.STATION_PASSED
	var obstacle_z := _obstacle_z
	if instant:
		track_z = obstacle_z - 1.6 - (RUN_ON if not _pass_message.is_empty() else 0.0)
		_after_pass()
		return
	var tween := create_tween()
	tween.tween_property(self, "track_z", obstacle_z + 1.4, APPROACH_TIME)
	tween.tween_callback(_start_move.bind(form, MOVE_TIME))
	tween.tween_method(_do_move.bind(form, obstacle_z, true), 0.0, 1.0, MOVE_TIME)
	tween.tween_callback(_end_move)
	if not _pass_message.is_empty():  # runs on past the gate, so the camera sees the child
		tween.tween_property(self, "track_z", obstacle_z - 1.6 - RUN_ON, RUN_ON / RUN_SPEED)
	tween.tween_callback(_after_pass)


## The feedback bundle for an answer (Juice): sound, sparkles and the coin flying to the
## HUD for a right one; a soft sound and a shake of the word sign for a miss.
func _react(result: Dictionary) -> void:
	if not is_inside_tree():
		return
	var at := _ui.get_viewport_rect().size / 2.0
	if _sign.visible and not _camera.is_position_behind(_sign_board.global_position):
		at = _camera.unproject_position(_sign_board.global_position)
	if result.correct:
		Juice.correct(_ui, at, _stats, result)
	else:
		Juice.miss(_ui, null)
		_shake_sign()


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
		track_z = stop
		_after_stumble()
		return
	var obstacle_z := _obstacle_z
	var tween := create_tween()
	tween.tween_property(self, "track_z", obstacle_z + 1.4, APPROACH_TIME)
	tween.tween_callback(_start_move.bind(form, MOVE_TIME * 0.6))
	tween.tween_method(_do_move.bind(form, obstacle_z, false), 0.0, 1.0, MOVE_TIME * 0.6)
	tween.tween_callback(_stumble_back)
	tween.tween_property(self, "track_z", stop, STEP_BACK_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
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


## The leap (r form) or the duck (d form) starts, timed to last `time` seconds, with its
## sound: a springy leap (run_jump) or a sliding drop to the ground (run_slide).
func _start_move(form: String, time: float) -> void:
	if form == RuleEngine.FORM_R:
		_move_anim = "jump"
		_child.play_once("jump", "run", 0.625 / time)  # the jump is 15 frames at 24 fps
		Sfx.play(self, "run_jump", 0.04)
	else:
		_move_anim = "duck"  # drops flat, crawls under the log, gets up (plays once)
		_child.play_once("duck", "run", _child.length("duck") / time)
		Sfx.play(self, "run_slide", 0.04)


## The leap or duck is over; after a leap over the stream the child lands with a thump.
func _end_move() -> void:
	if _move_anim == "jump":
		Sfx.play(self, "land", 0.06)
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
	track_z = lerpf(from, to, t)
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
	(_progress as ProgressRow).show_count(progress.correct, progress.needed, progress.passed)


# --- 3D pieces ---

func _build_ground() -> void:
	var ground := Node3D.new()
	ground.name = "Ground"
	add_child(ground)
	var island: Node3D = preload("res://assets/models/island_loro.glb").instantiate()
	ground.add_child(island)
	GrassField.grow(island, 7)
	IslandLooks.cull_far_bamboo(island)
	AmbientLife.add(self, _child, true)
	var sea := MeshInstance3D.new()
	var water := PlaneMesh.new()
	water.size = Vector2(700, 700)
	sea.mesh = water
	sea.material_override = load("res://assets/materials/sea.tres")
	sea.position = Vector3(-46, -0.1, 0)
	ground.add_child(sea)
	for hut: Vector3 in [Vector3(-10, 20, 1.5), Vector3(-9.5, 140, 8.5)]:  # x, turn, z: the hub's houses, a step back from the road
		var model: Node3D = IslandLooks.house("daw_raw").instantiate()
		model.position = Vector3(hut.x, 1.25, hut.z)
		model.rotation_degrees.y = hut.y
		ground.add_child(model)


## The road's scenery from the island's file (RunRoute spots): palms on the coast and
## villagers waiting for news in the village. Placed once; the island itself has the
## trees, the parrots, the river, the bridge, the lookout and the falls.
func _add_scenery() -> void:
	var holder := Node3D.new()
	holder.name = "Scenery"
	add_child(holder)
	for spot: Dictionary in _route.spots:
		var at := Vector3(spot.x, spot.y, spot.z)
		var piece: Node3D
		if spot.kind == "palm":
			piece = preload("res://scenes/world/props/palm_tree.tscn").instantiate()
			piece.rotation_degrees.y = _rng.randf_range(0, 360)
		elif spot.kind == "villager":
			piece = preload("res://scenes/world/props/person.tscn").instantiate()  # waiting for news
			piece.shirt_color = VILLAGER_SHIRTS[_rng.randi_range(0, VILLAGER_SHIRTS.size() - 1)]
			piece.animation = "wave" if _rng.randf() < 0.5 else "idle"
			piece.rotation_degrees.y = float(spot.face)
		else:
			continue
		piece.position = at
		holder.add_child(piece)


## Puts a gate, an obstacle or a coin on the road at a track z (`tilt`: lies along a
## slope, for the stream).
func _put_on_road(node: Node3D, at_z: float, side := 0.0, tilt := false) -> void:
	node.transform = _route.frame(at_z, side, 0.0, tilt)
	node.set_meta("track_z", at_z)


## Gates, obstacles and coins left behind the camera are freed.
func _free_behind() -> void:
	for node in _track.get_children():
		if float(node.get_meta("track_z", track_z)) > track_z + BEHIND_FREE:
			_coins.erase(node)
			node.queue_free()


## The child on the road: in its lane, up in a leap, facing along the road.
func _place_child() -> void:
	var place := _route.frame(track_z, _lane_x, _jump)
	place.basis = place.basis * Basis(Vector3.UP, PI)  # the model faces +z
	_child.transform = place


## Two or three coins on random lanes between the child and the gate.
func _add_coins() -> void:
	for i in _rng.randi_range(2, 3):
		var coin := RunProps.coin()
		var x := RunLook.lane_x(_rng.randi_range(0, 2))
		_put_on_road(coin, track_z - 8.0 - i * 6.0, x)
		coin.set_meta("lane_x", x)
		coin.get_node("Spin").rotation.y = _rng.randf() * TAU
		_track.add_child(coin)
		_coins.append(coin)


func _spin_coins(delta: float) -> void:
	for coin: Node3D in _coins:
		coin.get_node("Spin").rotate_y(COIN_SPIN * delta)


## A coin the child runs through jumps up, shrinks and chimes, flies to the HUD's coins
## and is added to the learner's coins (saved).
func _pick_coins() -> void:
	for coin: Node3D in _coins.duplicate():
		if absf(float(coin.get_meta("track_z")) - track_z) < COIN_REACH \
				and absf(float(coin.get_meta("lane_x")) - _lane_x) < COIN_REACH:
			_coins.erase(coin)
			coins += 1
			Sfx.play(self, "coin")
			var spin: Node3D = coin.get_node("Spin")
			if _camera and _ui and not _camera.is_position_behind(spin.global_position):
				Juice.fly_rewards(_ui, _camera.unproject_position(spin.global_position), _stats, 1, 0)
			Store.add_coins(1)
			var tween := coin.create_tween().set_parallel()
			tween.tween_property(spin, "position", spin.position + Vector3.UP * 1.8, 0.3)
			tween.tween_property(spin, "scale", Vector3.ONE * 0.1, 0.3)
			tween.tween_property(spin, "rotation:y", spin.rotation.y + TAU * 2, 0.3)
			tween.chain().tween_callback(coin.queue_free)


## The loro flies ahead of the child, bobbing (its own animation flaps the wings).
func _fly_parrot() -> void:
	# Off to the right of the road, so the gate's sign never hides it.
	var place := _route.frame(track_z - 5.0, _lane_x + 2.2 + sin(_clock * 0.9) * 0.8,
			3.0 + sin(_clock * 2.6) * 0.25 + _jump * 0.5)
	place.basis = place.basis * Basis(Vector3.UP, PI)  # the model faces +z
	_parrot.transform = place


## Behind and above the child, looking down the road ahead; eased, so the bends and the
## slopes turn the view smoothly.
func _follow_camera(delta: float) -> void:
	var from := _route.frame(track_z + 7.5, _lane_x * 0.5, 4.2).origin
	var to := _route.frame(track_z - 10.0, _lane_x * 0.5, -1.3).origin
	# On a sharp bend (the hairpins) the road ahead swings across: look nearer the child,
	# so the child stays in the middle of the view.
	var turn := _route.forward(track_z + 6.0).angle_to(_route.forward(track_z - 8.0))
	var near := _route.frame(track_z - 2.0, _lane_x, -0.4).origin
	to = to.lerp(near, clampf((turn - 0.5) / 1.6, 0.0, 0.8))
	if not _camera_ready or instant or delta <= 0.0:
		_camera.position = from
		_camera_ready = true
	else:
		_camera.position = _camera.position.lerp(from, 1.0 - exp(-8.0 * delta))
	_camera.look_at(to)


## Mist by help level: none at full help, light at medium, thick at none (the contest).
## The mist lies over the stream or log just past the gate (a bank of soft clouds), not
## over the whole island, so the road, the trees and the sea stay clear.
func _set_mist(help_level: int) -> void:
	_mist_level = RunLook.mist(help_level)
	var alpha := 0.0 if RunLook.mist(0) <= 0.0 else 0.97 * _mist_level / RunLook.mist(0)
	if _mist_tween:
		_mist_tween.kill()
	var colour := Color(MIST_COLOUR, alpha)
	if instant or not is_inside_tree():
		_mist_material.albedo_color = colour
		_mist_bank.visible = alpha > 0.0
		return
	_mist_bank.visible = true
	_mist_tween = create_tween()
	_mist_tween.tween_property(_mist_material, "albedo_color", colour, 0.6)
	if alpha <= 0.0:
		_mist_tween.tween_callback(func() -> void: _mist_bank.visible = false)


## A curtain of soft mist just past the gate: flat sheets that always face the camera,
## each a white glow that fades to nothing at its edges, drifting slowly. Together they
## hide the stream or log at low help; the rest of the island stays clear.
func _make_mist_bank() -> void:
	_mist_bank = Node3D.new()
	_mist_bank.name = "MistBank"
	add_child(_mist_bank)
	var glow := GradientTexture2D.new()
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5, 0.5)
	glow.fill_to = Vector2(1.0, 0.5)
	glow.width = 128
	glow.height = 128
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.45, Color(1, 1, 1, 0.75))
	glow.gradient = fade
	_mist_material = StandardMaterial3D.new()
	_mist_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mist_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mist_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_mist_material.albedo_texture = glow
	_mist_material.albedo_color = Color(MIST_COLOUR, 0.0)
	_mist_material.disable_receive_shadows = true
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for row in 3:
		for i in 4:
			var sheet := MeshInstance3D.new()
			var quad := QuadMesh.new()
			var size := rng.randf_range(4.5, 6.0)
			quad.size = Vector2(size * 1.3, size)
			sheet.mesh = quad
			sheet.material_override = _mist_material
			sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var at := Vector3(-4.5 + i * 3.0 + rng.randf_range(-0.5, 0.5), 1.4 + row * 0.5, -0.5 - row * 1.4)
			sheet.position = at
			sheet.set_meta("home", at)
			sheet.set_meta("phase", rng.randf_range(0.0, TAU))
			_mist_bank.add_child(sheet)
	_mist_bank.visible = false


## The mist sheets drift a little from side to side and breathe up and down.
func _drift_mist() -> void:
	if not _mist_bank.visible:
		return
	for sheet: Node3D in _mist_bank.get_children():
		var home: Vector3 = sheet.get_meta("home")
		var phase: float = sheet.get_meta("phase")
		sheet.position = home + Vector3(sin(_clock * 0.35 + phase) * 0.6, sin(_clock * 0.5 + phase * 1.3) * 0.15, 0)


# --- 2D pieces ---

func _show_sign(help_level: int) -> void:
	var word := String(_shown.word_before).strip_edges()
	_sign.text = word
	_sign.glow_count = String(_shown.ending).length() if RunLook.glows(help_level) else 0
	_sign.size = Plank.measure(_ui.get_theme_default_font(), word, SIGN_FONT, 140.0)
	_sign.refresh()
	_sign.show()
	_sign_view.size = Vector2i(_sign.size * SIGN_SCALE)
	var metres := minf(SIGN_METRES, SIGN_MAX_WIDTH / _sign.size.x)
	(_sign_board.mesh as QuadMesh).size = _sign.size * metres


## The word sign is part of the gate: it sits on the gate's board, in front of the
## painted word, and moves only as the gate does (it never slides on the screen).
func _hang_sign() -> void:
	_gate.get_node("Word").hide()  # the sign shows the word (and its glow)
	_place_sign()


func _place_sign() -> void:
	_sign_board.visible = _sign.visible and is_instance_valid(_gate)
	if _sign_board.visible:
		_sign_board.global_transform = _gate.global_transform \
				* Transform3D(Basis(), sign_spot() + Vector3(_sign_shake, 0, 0))


## Where the word sign sits on the gate, in the gate's own space: hanging just under
## the top bar, in front of the gate's own board.
func sign_spot() -> Vector3:
	var high := (_sign_board.mesh as QuadMesh).size.y
	return Vector3(0, RunProps.GATE_HEIGHT - 0.22 - high / 2.0, 0.08)


## A miss: the sign on the gate shakes from side to side.
func _shake_sign() -> void:
	if not _sign.visible or not is_inside_tree():
		return
	var tween := create_tween()
	for x in [0.12, -0.1, 0.07, -0.04, 0.0]:
		tween.tween_property(self, "_sign_shake", x, 0.05)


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
	_stats = stats

	var top := HBoxContainer.new()
	top.position = Vector2(16, UiKit.TOP_ROW)  # level with the coins box and pause
	top.add_theme_constant_override("separation", 16)
	var back := UiKit.button(Texts.BACK, UiKit.BACK_COLOR, 140)
	back.pressed.connect(func() -> void: finished.emit(_pass_message))
	top.add_child(back)
	top.add_child(UiKit.plank_title(Texts.STATION_TITLES.get(station_id, IslandScreen.STATION_NAMES.get(station_id, station_id))))
	_ui.add_child(top)
	SafeArea.keep_inside(top)  # Balik and the title clear of a notch on the phone
	var row := ProgressRow.new()  # 8 stars that fill, not "Tama sa huling 10: 5/8"
	row.kind = "star"
	_progress = row
	_progress.position = Vector2(20, 96)
	_ui.add_child(_progress)
	SafeArea.keep_inside(_progress)

	# The word before, on a wooden sign over the gate (help: the ending glows).
	_sign = Plank.new()
	_sign.font_size = SIGN_FONT
	_sign.hide()
	_sign_view = SubViewport.new()
	_sign_view.transparent_bg = true
	_sign_view.disable_3d = true
	_sign_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_sign_view.add_child(_sign)
	add_child(_sign_view)
	_sign_view.canvas_transform = Transform2D().scaled(Vector2.ONE * SIGN_SCALE)  # once in the tree
	_sign_board = MeshInstance3D.new()
	_sign_board.name = "WordSign"
	_sign_board.mesh = QuadMesh.new()
	var face := StandardMaterial3D.new()
	face.albedo_texture = _sign_view.get_texture()
	face.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	face.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	face.disable_fog = true  # the word reads through the mist
	_sign_board.material_override = face
	_sign_board.hide()
	add_child(_sign_board)

	# The bubble at the bottom centre, between the two moves. Past a gate it shows the
	# sentence (the news, its d/r word in red) above the feedback lines.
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
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 6)
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feedback_panel.add_child(lines)
	_sentence = RichTextLabel.new()
	_sentence.bbcode_enabled = true
	_sentence.fit_content = true
	_sentence.scroll_active = false
	_sentence.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sentence.custom_minimum_size = Vector2(SENTENCE_WIDTH, 0)
	_sentence.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sentence.add_theme_font_size_override("normal_font_size", SENTENCE_FONT)
	_sentence.add_theme_color_override("default_color", UiKit.TEXT_COLOR)
	_sentence.hide()
	lines.add_child(_sentence)
	_feedback = UiKit.label("", UiKit.TEXT_BODY, UiKit.TEXT_COLOR, true)
	_feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lines.add_child(_feedback)
	_sentence.visibility_changed.connect(_fit_panel)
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
		SafeArea.keep_inside(b)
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
	_fit_panel()


## The bottom bubble shows while it has the news sentence or feedback lines, and shrinks
## back to its lines when the sentence goes.
func _fit_panel() -> void:
	_feedback.visible = not _feedback.text.is_empty()
	_feedback_panel.visible = _sentence.visible or _feedback.visible
	_feedback_panel.reset_size()
