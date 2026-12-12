class_name FishingScreen
extends Node3D
## Pampang in 3D (REQ-106, GDD §7.1, §8.3, §8.4), laid out like the old build's Pampang:
## the view is from the sea toward Isla Bukal, and the learner's child stands at the end
## of the dock facing the camera with a rod. Mang Tibo waves from the shore (he never
## fishes), a cat sits on the beach and gulls fly over (decoration only). Tap the water to cast (never scored): the hook
## flies to the spot tapped (left, middle in front of the dock, or right), a fish bites there carrying
## the word before the d/r word, and its tail shows that word's ending:
##   wide soft fan (fish_open)    -> ROLYO -> the r form   (vowel, w or y)
##   narrow hard spike (fish_shut) -> DAGIT -> the d form   (consonant)
##   spiny fan (fish_spiny)       -> DAGIT -> the d form   (-ra -ri -raw -ray, Island 4)
## Help (from the Trainer, capped at 2 here): 2 = lantern light, tail shape and glowing
## ending; 1 = plain fish, ending still glows; 0 = plain fish, no glow.
## The fish waits for a move: no timer, no lives, nothing is lost on a miss.
## It plays through the same Trainer calls as StationScreen (Store.make_trainer and
## Store.answer), so help, feedback, review, rewards, saving and the log all apply.
## Emits `finished(message)` like StationScreen, so main.gd treats both the same.
## Screen: the word on a wooden sign over the fish (Plank), the cast prompt and the
## feedback in a cream bubble at the bottom centre, ROLYO bottom-left and DAGIT
## bottom-right (MoveButton, icon and word, REQ-510), the rebuild's HUD on top.

signal finished(message: String)

const FISH_SCALE := 1.8
## Animation lengths in seconds; each step stays within 1-2 s so a rule decision
## comes every few seconds (GDD §5).
const CAST_TIME := 0.6
const BITE_TIME := 0.5
const LAND_TIME := 0.8
const CAMERA_AT := Vector3(0.0, 12.5, 30.0)
const CAMERA_LOOK := Vector3(0.0, 0.5, 15.0)
const SIGN_FONT := 42
## Where a tap can send the hook, on the water (y = 0): from the left edge of the view to
## the right (the fish's tail reaches right, so less room there), from the beach to just
## above the bottom of the screen. A tap on or beside the dock puts the hook in front of
## it, and the hook never lands under the ROLYO or DAGIT button.
const CAST_LEFT := -6.4
const CAST_RIGHT := 5.4
const CAST_NEAR := 16.2
const CAST_FAR := 20.5
const DOCK_HALF := 2.2   ## bite spots closer than this to the dock's middle go in front of it
const DOCK_FRONT := 20.3
const BUTTON_ROOM := Vector2(110, 50)  ## screen room kept between the fish and a move button
const HOOK_ARC := 2.5    ## how high the hook flies on the cast
const CHILD_HEIGHT := 1.9  ## the top of the child's head above its feet (the raised bubble sits above it)

enum State { READY, CASTING, BITING, LANDED }

var area_id := ""
var station_id := ""

var state := State.READY
var _trainer: Trainer
var _shown: Dictionary = {}
var _help_shown := 0  ## the help level the fish is shown at now
var _started_ms := 0
var _pass_message := ""
var _fish: Node3D
var _bobber: MeshInstance3D
var _line: MeshInstance3D
var _lantern: MeshInstance3D

var _clock := 0.0
var _bubble_box: VBoxContainer  ## holds the cream bubble; it moves up when a fish is under it

var _ui: Control
var _sign: Plank  ## the word before, on a wooden sign over the fish
var _stats: HudStats  ## the coins and lamps box (rewards fly to it)
var _sentence: RichTextLabel
var _feedback: Label
var _feedback_panel: PanelContainer
var _progress: Label
var _move_buttons: Dictionary = {}  ## form ("r" / "d") -> its MoveButton
var _next: Button
var _moves: Dictionary = {}  ## word -> its button, while a fish is biting

@onready var _camera: Camera3D = $Camera
@onready var _child: Node3D = $Child
@onready var _rod_pivot: Node3D = $Child/RodPivot
@onready var _bite_spot: Node3D = $BiteSpot
@onready var _tibo: Node3D = $MangTibo
@onready var _cat: Node3D = $Cat
@onready var _gulls: Array[Node] = $Gulls.get_children()



func _ready() -> void:
	_camera.position = CAMERA_AT
	_camera.look_at(CAMERA_LOOK)
	_face_the_water()
	_child.hold_in_hands(_rod_pivot)  # the rod follows the arms (hold, cast, reel)
	_child.animation = "hold"
	if Store.is_signed_in():
		_child.shirt_color = IslaKo.SHIRTS[clampi(int(Store.current.shirt), 0, IslaKo.SHIRTS.size() - 1)].color
	_build_tackle()
	_build_ui()
	_trainer = Store.make_trainer(area_id, station_id)
	if _trainer == null:
		_say([Texts.STATION_LOCKED], UiKit.TITLE_COLOR)
		return
	_update_progress()
	_ready_to_cast()


func _process(delta: float) -> void:
	_clock += delta
	_draw_line()
	_fly_gulls()
	if _fish and _sign.visible:
		var at := _camera.unproject_position(_fish.global_position + Vector3(0, 0.8, 0))
		_sign.position = at - Vector2(_sign.size.x / 2, _sign.size.y + 30)
	_place_bubble()


## A tap on the water casts the hook to that spot. Taps on buttons (Balik, ROLYO, DAGIT,
## Susunod) never get here: the buttons take them first.
func _unhandled_input(event: InputEvent) -> void:
	if state != State.READY:
		return
	var click := event as InputEventMouseButton  # a touch arrives as a mouse click too
	if click and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().set_input_as_handled()
		cast_at(click.position)


# --- what the tests and the play-through call ---

## Casts the line (tap on the water). Never scored or logged. Returns false if not ready.
func cast() -> bool:
	if state != State.READY or _trainer == null:
		return false
	_shown = _trainer.next_round()
	if _shown.is_empty():
		_say([Texts.SAIL_NO_DOCK], UiKit.TITLE_COLOR)
		return false
	state = State.CASTING
	_say([], UiKit.TEXT_COLOR)
	_sentence.hide()
	_help_shown = int(_shown.help_level)
	_swing_rod()
	_fly_hook()
	Sfx.play(self, "cast")  # the line whooshes out
	var tween := create_tween()
	tween.tween_interval(CAST_TIME)
	tween.tween_callback(_bite)
	return true


## Casts the hook to the water under the screen point `tap` (kept in reach, see
## water_spot). Returns false if not ready.
func cast_at(tap: Vector2) -> bool:
	if state != State.READY or _trainer == null:
		return false
	_aim(water_spot(tap))
	return cast()


## The bite spot for a tap at screen point `tap`: where the tap meets the water, kept
## between CAST_LEFT..CAST_RIGHT and CAST_NEAR..CAST_FAR, in front of the dock and clear
## of the move buttons. A tap above the horizon keeps the current spot.
func water_spot(tap: Vector2) -> Vector3:
	var from := _camera.project_ray_origin(tap)
	var dir := _camera.project_ray_normal(tap)
	if dir.y >= -0.01:
		return _bite_spot.position
	var hit := from + dir * (-from.y / dir.y)
	var spot := Vector3(clampf(hit.x, CAST_LEFT, CAST_RIGHT), 0.0, clampf(hit.z, CAST_NEAR, CAST_FAR))
	if absf(spot.x) < DOCK_HALF and spot.z < DOCK_FRONT:
		spot.z = DOCK_FRONT  # the dock is in the middle: the hook goes in front of it
	while spot.z > CAST_NEAR and _under_a_button(spot):
		spot.z = maxf(spot.z - 0.2, CAST_NEAR)  # out from under ROLYO/DAGIT, toward the island
	return spot


## Answers as if the learner pressed the move for `word` (the r or d form).
func choose(word: String) -> Dictionary:
	if state != State.BITING and state != State.CASTING:
		return {}
	if state == State.CASTING:
		_bite()
	splash(0.85)  # the hook jerks the fish in the water (ROLYO / DAGIT)
	var result: Dictionary = Store.answer(_trainer, word, Time.get_ticks_msec() - _started_ms)
	_update_progress()
	_react(result)
	if result.correct:
		_land(result)
	else:
		_missed(result)
	return result


## Leaves a landed fish and gets ready for the next cast (the Susunod button).
func next() -> void:
	if state != State.LANDED:
		return
	if not _pass_message.is_empty():
		finished.emit(_pass_message)
		return
	_ready_to_cast()


func answer_words() -> Array:
	return _moves.keys()


func current_round() -> Dictionary:
	return _shown


## The fish model shown now ("" when no fish is out).
func fish_shown() -> String:
	return String(_fish.get_meta("model", "")) if _fish else ""


func word_glows() -> bool:
	return _sign.visible and _sign.glow_count > 0


## The move buttons (ROLYO, DAGIT) by form, for the tests.
func move_buttons() -> Dictionary:
	return _move_buttons


# --- the steps of one fish ---

func _ready_to_cast() -> void:
	state = State.READY
	var child := _child as AnimatedModel
	if child:
		child.play(child.animation)  # back to holding the rod after the cheer
	_shown = {}
	_clear_fish()
	_clear_buttons()
	_sign.hide()
	_sentence.hide()
	_next.hide()
	_bobber.hide()
	_say([Texts.FISH_CAST], UiKit.TEXT_COLOR)


func _bite() -> void:
	if state != State.CASTING:
		return
	state = State.BITING
	_started_ms = Time.get_ticks_msec()
	_bobber.position = _bite_spot.position + Vector3(-1.2, 0.05, 0)
	splash(1.25, global_transform * _bobber.position)  # the hook drops into the water: a small, higher plip
	_bobber.show()
	_show_fish(_help_shown, true)
	_show_move_buttons()


## A splash in the water: the sound, and drops and foam rings on the water (WaterSplash)
## at `at` (a global point; the fish's bite spot when left out). `pitch` above 1 makes it
## smaller and lighter (the hook), below 1 bigger (the fish).
func splash(pitch := 1.0, at := Vector3.INF) -> void:
	Sfx.play(self, "splash", 0.05, pitch)
	if is_inside_tree():
		WaterSplash.make(self, _bite_spot.global_position if at == Vector3.INF else at, 1.0 / pitch)


func _missed(result: Dictionary) -> void:
	# Full help returns for the retry (GDD §8.4); the Trainer says how much.
	_help_shown = _trainer._retry_help()
	_show_fish(_help_shown, false)
	var feedback: Dictionary = result.feedback
	var lines: Array[String] = []
	for key in ["hint", "rule", "example"]:
		if not String(feedback[key]).is_empty():
			lines.append(feedback[key])
	_say(lines, UiKit.TITLE_COLOR)
	if feedback.move_button and _moves.has(_shown.answer):
		_wiggle(_moves[_shown.answer])


func _land(result: Dictionary) -> void:
	state = State.LANDED
	_clear_buttons()
	_sign.hide()
	_bobber.hide()
	_lantern.hide()
	_gesture(_cat, "happy")  # the cat is glad
	_gesture(_child, "reel", 0.0, "cheer")
	_bite_spot.get_node("FishShadow").hide()
	var sentence := ItemBank.fill(_shown.item, _shown.answer)
	_sentence.text = "[center]%s[/center]" % FishLook.sentence_bbcode(_shown.item, _shown.answer)
	_sentence.show()
	Speech.say(sentence)  # read aloud when the device has a Filipino voice (REQ-106)
	var lines: Array[String] = [Texts.PRACTICE_CAUGHT]
	if result.rewards.stamp:
		lines.append(Texts.STAMP_EARNED)
	if result.area_mastered:
		_pass_message = mastered_line()
		lines.append(_pass_message)
	elif result.station_passed:
		_pass_message = Texts.STATION_PASSED
		lines.append(_pass_message)
	_say(lines, UiKit.GO_COLOR)
	_next.show()
	if _fish:
		var hand := _child.global_position + Vector3(0.9, 1.0, 0.7)  # held up beside the child
		var tween := create_tween().set_parallel()
		tween.tween_property(_fish, "global_position", hand, LAND_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(_fish, "rotation_degrees:z", 70.0, LAND_TIME)
		AnimatedModel.start(_fish, "flop")


## Moves the bite spot (fish, shadow, lantern light and hook) to `spot` on the water,
## and the child turns so the rod reaches toward it.
func _aim(spot: Vector3) -> void:
	_bite_spot.position = spot
	_lantern.position = spot + Vector3(0, 0.03, 0)
	_face_the_water()


## True when a fish at bite spot `spot` would be under (or touching) ROLYO or DAGIT.
func _under_a_button(spot: Vector3) -> bool:
	var at := _camera.unproject_position(global_transform * spot)
	for b: Control in _move_buttons.values():
		if b.get_global_rect().grow_individual(BUTTON_ROOM.x, BUTTON_ROOM.y, BUTTON_ROOM.x, BUTTON_ROOM.y).has_point(at):
			return true
	return false


## The hook flies from the rod tip to the bite spot in an arc while the rod whips forward.
func _fly_hook() -> void:
	var from := _rod_pivot.global_transform * Vector3(0, 1.2, 1.4)
	var to := global_transform * (_bite_spot.position + Vector3(-1.2, 0.05, 0))
	_bobber.global_position = from
	_bobber.show()
	create_tween().tween_method(func(t: float) -> void:
		if state == State.CASTING:
			_bobber.global_position = from.lerp(to, t) + Vector3(0, sin(PI * t) * HOOK_ARC, 0), 0.0, 1.0, CAST_TIME)


# --- 3D pieces ---

func _build_tackle() -> void:
	_bobber = MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radial_segments = 16
	ball.rings = 8
	ball.radius = 0.14
	ball.height = 0.28
	_bobber.mesh = ball
	_bobber.material_override = _flat(Color(0.93, 0.27, 0.23))
	_bobber.hide()
	add_child(_bobber)
	_line = MeshInstance3D.new()
	_line.mesh = ImmediateMesh.new()
	_line.material_override = _flat(Color(0.95, 0.95, 0.92))
	_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_line)
	# Lantern light under the fish at full help: a soft yellow glow on the water.
	_lantern = MeshInstance3D.new()
	var disc := PlaneMesh.new()
	disc.size = Vector2(4.2, 3.0)
	_lantern.mesh = disc
	var glow := _bite_spot.get_node("FishShadow").material_override.duplicate() as StandardMaterial3D
	glow.albedo_color = Color(1.0, 0.85, 0.3, 0.9)
	glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_lantern.material_override = glow
	_lantern.position = _bite_spot.position + Vector3(0, 0.03, 0)
	_lantern.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lantern.hide()
	add_child(_lantern)


func _flat(colour: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	return Toon.shade(mat)


## The fish for this help level at the bite spot. `rise` plays the bite (the fish comes up).
func _show_fish(help_level: int, rise: bool) -> void:
	var form := RuleEngine.FORM_R if _shown.answer == RuleEngine.word_for(_shown.pair, RuleEngine.FORM_R) else RuleEngine.FORM_D
	var model := FishLook.fish_model(help_level, form, _shown.context)
	if fish_shown() != model:
		var old_position := _fish.position if _fish else Vector3.ZERO
		_clear_fish()
		_fish = (load(FishLook.FISH_DIR + model + ".glb") as PackedScene).instantiate()
		_fish.set_meta("model", model)
		_fish.scale = Vector3.ONE * FISH_SCALE
		_fish.rotation_degrees = Vector3(0, 180, 0)  # side on to the camera, tail to the right
		add_child(_fish)
		AnimatedModel.start(_fish, "swim")
		_fish.position = old_position if not rise else _bite_spot.position + Vector3(0, -0.6, 0)
	if rise:
		create_tween().tween_property(_fish, "position", _bite_spot.position + Vector3(0, 0.1, 0), BITE_TIME) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_lantern.visible = help_level >= HelpFader.LEVEL_FULL
	_bite_spot.get_node("FishShadow").show()
	var word := String(_shown.word_before).strip_edges()
	_sign.text = word
	_sign.glow_count = String(_shown.ending).length() if FishLook.glows(help_level) else 0
	_sign.size = Plank.measure(_ui.get_theme_default_font(), word, SIGN_FONT, 140.0)
	_sign.refresh()
	_sign.show()


func _clear_fish() -> void:
	if _fish:
		_fish.queue_free()
		_fish = null
	_lantern.hide()
	_bite_spot.get_node("FishShadow").hide()


## The child casts: the rod (in the hands) goes back over the shoulder and whips forward.
func _swing_rod() -> void:
	var child := _child as AnimatedModel
	if child:
		child.play_once("cast", "hold", maxf(child.length("cast"), 0.01) / CAST_TIME)


## The fishing line from the rod tip to the bobber (or hanging down when not cast).
func _draw_line() -> void:
	var mesh := _line.mesh as ImmediateMesh
	mesh.clear_surfaces()
	var tip := _rod_pivot.global_transform * Vector3(0, 1.2, 1.4)
	var end := _bobber.global_position if _bobber.visible else tip + Vector3(0, -0.8, 0)
	if state == State.LANDED and _fish:
		end = _fish.global_position
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	mesh.surface_add_vertex(tip)
	mesh.surface_add_vertex(end)
	mesh.surface_end()


# --- 2D pieces ---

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
	_progress = ProgressRow.new()  # 8 fish that fill, not "Tama sa huling 10: 5/8"
	_progress.position = Vector2(20, 96)
	_ui.add_child(_progress)
	SafeArea.keep_inside(_progress)

	# The word before, on a wooden sign over the fish (help: the ending glows).
	_sign = Plank.new()
	_sign.font_size = SIGN_FONT
	_sign.hide()
	_ui.add_child(_sign)

	# The landed fish's sentence, near the top.
	_sentence = RichTextLabel.new()
	_sentence.bbcode_enabled = true
	_sentence.fit_content = true
	_sentence.scroll_active = false
	_sentence.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sentence.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_sentence.offset_left = -520
	_sentence.offset_right = 520
	_sentence.offset_top = 200  # below the HUD lamps
	_sentence.add_theme_font_size_override("normal_font_size", 40)
	_sentence.add_theme_color_override("default_color", Color.WHITE)
	_sentence.add_theme_color_override("font_outline_color", Color(0.1, 0.2, 0.3))
	_sentence.add_theme_constant_override("outline_size", 12)
	_sentence.hide()
	_ui.add_child(_sentence)

	# The cream bubble at the bottom centre, between the two moves: the cast prompt,
	# hints, the rule and the example. It grows upward for longer feedback.
	var bottom := VBoxContainer.new()  # keeps the bubble at the bottom, as tall as its text
	_bubble_box = bottom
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
	_feedback = UiKit.label("", UiKit.TEXT_BODY, UiKit.TEXT_COLOR, true)
	_feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_feedback_panel.add_child(_feedback)
	_feedback_panel.hide()
	bottom.add_child(_feedback_panel)

	# The two moves: ROLYO bottom-left, DAGIT bottom-right (the same place every time).
	for form in [RuleEngine.FORM_R, RuleEngine.FORM_D]:
		var b := MoveButton.for_move(Texts.GAME_FISHING, form)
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

	# Susunod, where DAGIT was, once the fish is landed.
	_next = UiKit.button(Texts.PRACTICE_NEXT, UiKit.GO_COLOR, 220)
	_next.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_next.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_next.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_next.offset_right = -18
	_next.offset_bottom = -30
	_next.pressed.connect(next)
	_next.hide()
	_ui.add_child(_next)


## The cream bubble sits at the bottom centre, unless a fish in the water would be under
## it (a cast to the middle, in front of the dock): then it goes up above the child's
## head, so the fish's tail, its word and the child all stay in sight, and moves right
## if a panel there (the contest lamp board) would cover it.
func _place_bubble() -> void:
	if _bubble_box == null:
		return
	var bottom := -14.0
	var shift := 0.0
	if _fish and state == State.BITING and _feedback_panel.visible:
		var view := get_viewport().get_visible_rect().size
		var at := _camera.unproject_position(_fish.global_position)
		var panel := _feedback_panel.get_global_rect()
		var width := panel.size.x
		var left := (view.x - width) / 2.0
		var fish_half := 120.0  # about half a fish, on screen
		if at.y + 40.0 > view.y + bottom - panel.size.y and at.x + fish_half > left and at.x - fish_half < left + width:
			var head := _camera.unproject_position(_child.global_position + Vector3(0, CHILD_HEIGHT, 0))
			bottom = minf(head.y, _sign.position.y if _sign.visible else head.y) - 8.0 - view.y
			var raised := Rect2(left, view.y + bottom - panel.size.y, width, panel.size.y)
			for board in _ui.get_children():
				if board is ContestBoard and board.visible and board.get_global_rect().intersects(raised):
					shift = minf(board.get_global_rect().end.x + 10.0 - left, view.x - 14.0 - width - left)
	_bubble_box.offset_bottom = bottom
	_bubble_box.offset_top = bottom - 306.0
	_bubble_box.offset_left = shift
	_bubble_box.offset_right = shift


## ROLYO gives the r form, DAGIT the d form (Texts.MOVES); the words come from the pair.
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
		b.rotation = 0.0


## Shows lines in the bubble; no lines hides it. Mang Tibo talks as if he says them.
func _say(lines: Array[String], colour: Color) -> void:
	_feedback.text = "\n".join(lines)
	_feedback.add_theme_color_override("font_color", colour)
	_feedback_panel.visible = not lines.is_empty()
	if not lines.is_empty() and is_node_ready():
		_talk(_tibo)


## The feedback bundle for an answer (Juice): sound, sparkles and the coin flying to the
## HUD for a right one; a soft sound and a shake of the word for a miss.
func _react(result: Dictionary) -> void:
	if not is_inside_tree():
		return
	var board := _miss_board()
	var at := board.get_global_rect().get_center() if board and board.visible else _ui.get_viewport_rect().size / 2.0
	if result.correct:
		Juice.correct(_ui, at, _stats, result)
	else:
		Juice.miss(_ui, board)


## What shakes on a miss (and where the sparkles start): the word sign over the fish.
func _miss_board() -> Control:
	return _sign


func _update_progress() -> void:
	var progress := _trainer.station_progress()
	(_progress as ProgressRow).show_count(progress.correct, progress.needed, progress.passed)


func _wiggle(button: Control) -> void:
	button.pivot_offset = button.size / 2
	var tween := create_tween().set_loops(3)
	tween.tween_property(button, "rotation", 0.12, 0.08)
	tween.tween_property(button, "rotation", -0.12, 0.08)
	tween.tween_property(button, "rotation", 0.0, 0.08)


# --- life on the shore (decoration only: no taps, no rewards) ---

## Two gulls circle over the island, facing the way they fly and leaning into the turn.
func _fly_gulls() -> void:
	for i in _gulls.size():
		var gull: Node3D = _gulls[i]
		var angle := _clock * (0.32 + i * 0.09) + i * PI
		var radius := 5.5 + i * 2.0
		gull.position = Vector3(cos(angle) * radius, 6.5 + i * 0.8 + sin(_clock * 1.3 + i) * 0.3, sin(angle) * radius * 0.5 + 10.0)
		var heading := Vector2(-sin(angle), cos(angle) * 0.5)  # the way the gull is going (x, z)
		gull.rotation = Vector3(0, atan2(heading.x, heading.y), -0.3)


## The child turns side-on to the camera, facing the bite spot, so the rod reaches out over
## the water.
func _face_the_water() -> void:
	var to := _bite_spot.global_position - _child.global_position
	_child.rotation.y = atan2(to.x, to.z)  # the model faces +z


## The speaker talks for a moment (the lines in the bubble).
func _talk(speaker: Node3D) -> void:
	_gesture(speaker, "talk", 2.2)


## `anim` on a person or animal: once (cast, reel, jump, oops, happy), or for `seconds` when
## it loops (talk, wave, cheer); then `then` or what it did before.
func _gesture(node: Node3D, anim: String, seconds := 0.0, then := "") -> void:
	var model := node as AnimatedModel
	if model == null:
		return
	if seconds > 0.0:
		model.play_for(anim, seconds, then)
	else:
		model.play_once(anim, then)


## What the contest win says: the next island is open, or just the win on the last
## island built so far (as RunningScreen does).
func mastered_line() -> String:
	return Texts.AREA_MASTERED if not Store.next_area(area_id).is_empty() else Texts.AREA_MASTERED_LAST
