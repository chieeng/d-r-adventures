class_name PalengkeScreen
extends FishingScreen
## Palengke in 3D (REQ-107, GDD §7.1): Aling Nena's market stall on Isla Bukal, the
## proofreading station. It is Loraine's Pampang scene (scenes/world/pampang.tscn, the
## FishingScreen script) with a stall and Aling Nena added in scenes/world/palengke.tscn;
## this script extends FishingScreen, so the fish, rod, line, bite, landing, word sign,
## ROLYO/DAGIT buttons, feedback bubble and HUD are hers and stay the same.
##
## One fish:
##   1. Aling Nena puts a fish on the stall. It already "says" a full written sentence
##      with one form in the blank (Trainer `shown_form`, logged with every answer).
##   2. SARIWA [fresh: keep it] answers with the shown form. Right: it goes in the tray.
##      Wrong: "Hindi pa sariwa!" and the hint; SARIWA goes away and IBALIK wiggles.
##   3. IBALIK [throw it back] is never scored: the fish goes back in the water and
##      bites the child's line again. From here it plays exactly like Pampang: the word
##      before on the sign, ROLYO (r form, vowel or w/y) or DAGIT (d form, consonant).
## Help is capped at 1 (StationTypes.REPAIR): always the plain fish, and only the
## ending of the word before glows. Passed at 8 of the last 10 counted first attempts
## (the Trainer decides). Every move is a large button with an icon and a word.

const CAMERA_AT_MARKET := Vector3(1.6, 11.5, 29.0)
const CAMERA_LOOK_MARKET := Vector3(1.6, 0.8, 13.8)
## Where the fish bites again after IBALIK: the water left of the dock, as in Pampang,
## so Aling Nena throws it back over the dock.
const BITE_AT := Vector3(-4.2, 0.0, 16.3)
const STALL_FISH_SCALE := 1.15
const THROW_TIME := 0.7
const THROW_HEIGHT := 3.0
const TRAY_TIME := 0.6

var _on_stall := false  ## true while the fish lies on the stall (SARIWA or IBALIK)
var _ashore := false    ## true while the fish is on the stall or in the tray, not on the line
var _keep: Button
var _throw: Button
var _throw_tween: Tween

@onready var _fish_spot: Node3D = $Stall/FishSpot
@onready var _tray_spot: Node3D = $Stall/TraySpot


func _ready() -> void:
	_tibo = $AlingNena  # FishingScreen's speaker hops when a line is said: here it is Aling Nena
	_bite_spot.position = BITE_AT
	_camera.position = CAMERA_AT_MARKET
	_camera.look_at(CAMERA_LOOK_MARKET)
	_face_the_water()
	_child.hold_in_hands(_rod_pivot)  # the rod follows the arms (hold, cast)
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


## No tap-to-cast here: Aling Nena hands the fish over, and IBALIK sends it back.
func _unhandled_input(_event: InputEvent) -> void:
	pass


# --- what the tests and the play-through call ---

## Pampang's cast is not used at the market.
func cast() -> bool:
	return false


## SARIWA: answers with the form shown on the fish. Returns the Trainer result, or {}
## when no fish is on the stall.
func keep() -> Dictionary:
	if not _on_stall or _shown.is_empty():
		return {}
	var result: Dictionary = Store.answer(_trainer, _shown.shown_form, Time.get_ticks_msec() - _started_ms)
	_update_progress()
	_react(result)
	if result.correct:
		_kept(result)
	else:
		_not_fresh(result)
	return result


## IBALIK: the fish goes back in the water and bites again (never scored). Then a move
## (choose, from FishingScreen) lands it. Returns false when no fish is on the stall.
func throw_back() -> bool:
	if not _on_stall or _fish == null:
		return false
	_on_stall = false
	_ashore = false
	state = State.CASTING
	_keep.hide()
	_throw.hide()
	_throw.rotation = 0.0
	_sentence.hide()
	_say([Texts.MARKET_THROWN], UiKit.TEXT_COLOR)
	_talk(_tibo)
	var from := _fish.global_position
	var to := _bite_spot.global_position + Vector3(0, -0.6, 0)
	_throw_tween = create_tween()
	_throw_tween.tween_method(_throw_step.bind(from, to), 0.0, 1.0, THROW_TIME)
	_throw_tween.tween_callback(splash.bind(0.75))  # the fish lands in the sea: a big splash
	_throw_tween.tween_callback(_swing_rod)
	_throw_tween.tween_interval(CAST_TIME)
	_throw_tween.tween_callback(_bite)
	return true


## One point of the throw: an arc from the stall into the water, turning over once.
func _throw_step(t: float, from: Vector3, to: Vector3) -> void:
	if _fish:
		_fish.global_position = from.lerp(to, t) + Vector3(0, sin(PI * t) * THROW_HEIGHT, 0)
		_fish.rotation_degrees.z = 360.0 * t


## True while the fish lies on the stall waiting for SARIWA or IBALIK.
func on_stall() -> bool:
	return _on_stall


## The SARIWA and IBALIK buttons, for the tests.
func market_buttons() -> Dictionary:
	return {MarketLook.KEEP: _keep, MarketLook.THROW: _throw}


# --- the steps of one fish (overrides of FishingScreen) ---

## A new fish on the stall, saying its sentence (FishingScreen calls this after Susunod).
func _ready_to_cast() -> void:
	state = State.READY
	_on_stall = false
	_ashore = false
	_clear_fish()
	_clear_buttons()
	_sign.hide()
	_sentence.hide()
	_next.hide()
	_bobber.hide()
	_keep.hide()
	_throw.hide()
	_shown = _trainer.next_round()
	if _shown.is_empty():
		_say([Texts.SAIL_NO_DOCK], UiKit.TITLE_COLOR)
		return
	_on_stall = true
	_ashore = true
	_help_shown = int(_shown.help_level)
	_started_ms = Time.get_ticks_msec()
	_put_fish_on_stall()
	_show_stall_sentence()
	_keep.show()
	_throw.show()
	_say([Texts.MARKET_ASK], UiKit.TEXT_COLOR)


## The fish comes up at the bite spot as in Pampang, after the throw.
func _bite() -> void:
	if state != State.CASTING:
		return
	if _throw_tween and _throw_tween.is_valid():
		_throw_tween.kill()  # a move pressed during the throw lands it at once
	if _fish:
		_fish.scale = Vector3.ONE * FISH_SCALE
		_fish.rotation_degrees = Vector3(0, 180, 0)
		_fish.position = _bite_spot.position + Vector3(0, -0.6, 0)
	super._bite()
	_say([Texts.MARKET_THROWN], UiKit.TEXT_COLOR)


func _put_fish_on_stall() -> void:
	var form := RuleEngine.FORM_R if _shown.answer == RuleEngine.word_for(_shown.pair, RuleEngine.FORM_R) else RuleEngine.FORM_D
	var model := FishLook.fish_model(_help_shown, form, _shown.context)
	_fish = (load(FishLook.FISH_DIR + model + ".glb") as PackedScene).instantiate()
	_fish.set_meta("model", model)
	_fish.scale = Vector3.ONE * STALL_FISH_SCALE
	_fish.rotation_degrees = Vector3(0, 180, 0)
	add_child(_fish)
	_fish.global_position = _fish_spot.global_position
	_talk(_tibo)


func _show_stall_sentence() -> void:
	_sentence.text = "[center]%s[/center]" % MarketLook.sentence_bbcode(_shown, FishLook.glows(_help_shown))
	_sentence.show()


## SARIWA was right: the fish goes in the tray and the whole sentence is read aloud.
func _kept(result: Dictionary) -> void:
	state = State.LANDED
	_on_stall = false
	_keep.hide()
	_throw.hide()
	_gesture(_cat, "happy")
	var sentence := ItemBank.fill(_shown.item, _shown.answer)
	_sentence.text = "[center]%s[/center]" % FishLook.sentence_bbcode(_shown.item, _shown.answer)
	_sentence.show()
	Speech.say(sentence)  # read aloud when the device has a Filipino voice (REQ-106)
	_say(_pass_lines(Texts.MARKET_FRESH, result), UiKit.GO_COLOR)
	_next.show()
	if _fish:
		var tween := create_tween().set_parallel()
		tween.tween_property(_fish, "global_position", _tray_spot.global_position, TRAY_TIME) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(_fish, "scale", Vector3.ONE * STALL_FISH_SCALE * 0.7, TRAY_TIME)


## SARIWA was wrong: the shown form is not the standard one. Only IBALIK is left.
func _not_fresh(result: Dictionary) -> void:
	_help_shown = _trainer._retry_help()
	_show_stall_sentence()
	var feedback: Dictionary = result.feedback
	var lines: Array[String] = [Texts.PRACTICE_NOT_FRESH]
	for key in ["hint", "rule", "example"]:
		if not String(feedback[key]).is_empty():
			lines.append(feedback[key])
	_say(lines, UiKit.TITLE_COLOR)
	_keep.hide()
	_wiggle(_throw)


## At the stall the sentence is the thing being checked: it shakes on a miss.
func _miss_board() -> Control:
	return _sentence if _sentence.visible else _sign


## The line hangs from the rod while the fish is on the stall or in the tray; otherwise
## FishingScreen draws it to the bobber or the landed fish.
func _draw_line() -> void:
	if not _ashore:
		super._draw_line()
		return
	var mesh := _line.mesh as ImmediateMesh
	mesh.clear_surfaces()
	var tip := _rod_pivot.global_transform * Vector3(0, 1.2, 1.4)
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	mesh.surface_add_vertex(tip)
	mesh.surface_add_vertex(tip + Vector3(0, -0.8, 0))
	mesh.surface_end()


## The first line plus the stamp and pass lines; sets the pass message like _land does.
func _pass_lines(first: String, result: Dictionary) -> Array[String]:
	var lines: Array[String] = [first]
	if result.rewards.stamp:
		lines.append(Texts.STAMP_EARNED)
	if result.area_mastered:
		_pass_message = Texts.AREA_MASTERED
		lines.append(_pass_message)
	elif result.station_passed:
		_pass_message = Texts.STATION_PASSED
		lines.append(_pass_message)
	return lines


# --- 2D pieces ---

## Pampang's screen, plus SARIWA bottom-left and IBALIK bottom-right (where ROLYO and
## DAGIT come up after the throw), and the sentence above the stall.
func _build_ui() -> void:
	super._build_ui()
	# The sentence goes above the stall, clear of the HUD lamps at the top right.
	_sentence.offset_top = 190  # below the progress line and the HUD lamps
	_sentence.offset_left = -620
	_sentence.offset_right = 370
	_keep = MarketLook.button(MarketLook.KEEP)
	_throw = MarketLook.button(MarketLook.THROW)
	for b: Button in [_keep, _throw]:
		var left := b == _keep
		b.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT if left else Control.PRESET_BOTTOM_RIGHT)
		b.grow_horizontal = Control.GROW_DIRECTION_END if left else Control.GROW_DIRECTION_BEGIN
		b.grow_vertical = Control.GROW_DIRECTION_BEGIN
		b.offset_left = 18.0 if left else -18.0 - MoveButton.SIZE.x
		b.offset_right = 18.0 + MoveButton.SIZE.x if left else -18.0
		b.offset_top = -14 - MoveButton.SIZE.y
		b.offset_bottom = -14
		b.hide()
		_ui.add_child(b)
	_keep.pressed.connect(func() -> void: keep())
	_throw.pressed.connect(func() -> void: throw_back())
