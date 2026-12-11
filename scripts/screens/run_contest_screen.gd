class_name RunContestScreen
extends RunningScreen
## Isla Loro's Paligsahan (REQ-108, REQ-114, GDD §7.2, §8.6): the messengers' race in
## full mist, the island's mastery gate. It is Takbo (RunningScreen) with:
##   - No help (StationTypes.TEST caps it at 0): thick mist, only the sign is seen and
##     nothing glows. After a first-attempt miss the Trainer brings the glow (medium
##     help, light mist) back for the next two sentences of that context (REQ-108).
##   - Every first attempt counts. The board at the top left (ContestBoard, the same as
##     Isla Bukal's) has a lamp per context with the last 15 counted first attempts;
##     a lamp lights at 12 of 15 right.
##   - Banderitas on every gate.
##   - When all three lamps are lit the Trainer gives the island's medal. Past the gate
##     the child turns round to face the camera and the loro brings the medal down onto
##     the child's chest, so the learner sees its face. A learner who already has it
##     wears it and can keep running.
## Feedback after a miss is the same as Takbo (hint, then the rule; the child steps back).

const MEDAL_TIME := 1.1
const TURN_TIME := 0.5  ## the child turns round to the camera before the medal comes
## On the child's chest, in its local space (the model faces +z, like Isla Bukal's).
const MEDAL_ON_CHILD := Vector3(0, 1.05, 0.2)

var _board: ContestBoard
var _medal: Node3D
var _lit_before: Dictionary = {}  ## context -> true for lamps lit before this answer
var _medal_due := false  ## the medal is won: it comes once the child is past the gate
var _facing := 0.0  ## 0 = the child faces along the road, 1 = turned round to the camera


func _ready() -> void:
	_medal = ContestScreen.make_medal()
	_medal.hide()
	add_child(_medal)
	super._ready()
	if has_medal():
		_put_medal_on_child()


## True when the learner has this island's medal.
func has_medal() -> bool:
	return _trainer != null and bool(_trainer.profile.areas[area_id].mastered)


## The lamps as the board shows them: {context: {lit, fill, pips, line}}.
func lamps() -> Dictionary:
	return _board.shown()


func medal_on_child() -> bool:
	return _medal != null and _medal.visible and _medal.get_parent() == _child


## True when the child has turned round to the camera (after the win).
func child_faces_camera() -> bool:
	return _facing >= 1.0


func choose(word: String) -> Dictionary:
	if _trainer:
		_lit_before = {}
		var status := _trainer.gate_status()
		for context in status:
			if status[context].passed:
				_lit_before[context] = true
	return super.choose(word)


# --- overrides of RunningScreen ---

func _welcome_lines() -> Array[String]:
	if has_medal():
		return [Texts.RUN_CONTEST_ALREADY_WON]
	return [Texts.RUN_CONTEST_WELCOME]


func _pass_lines(result: Dictionary) -> Array[String]:
	var lines: Array[String] = [Texts.RUN_PASSED]
	if result.rewards.stamp:
		lines.append(Texts.STAMP_EARNED)
	var status: Dictionary = result.gate_status
	for context in status:
		if status[context].passed and not _lit_before.has(context) and not result.area_mastered:
			lines.append(Texts.CONTEST_LAMP_JUST_LIT % Texts.LAMP_NAMES.get(context, context))
	if result.area_mastered:
		var island: String = Store.area(area_id).get("name", area_id)
		lines.append_array(ContestLook.medal_lines(island, Boat.has_boat(_trainer.profile)))
		lines.append(_mastered_message())
		_medal_due = true  # given in _after_pass, once the child is past the gate
	return lines


## Past the gate after the win: the child turns round to the camera and gets the medal.
func _after_pass() -> void:
	super._after_pass()
	if _medal_due:
		_medal_due = false
		_award_medal()


## The child on the road, turned round to the camera by `_facing` after the win.
func _place_child() -> void:
	super._place_child()
	if _facing > 0.0:
		_child.rotate_object_local(Vector3.UP, PI * smoothstep(0.0, 1.0, _facing))


func _make_gate(word: String) -> Node3D:
	var gate := super._make_gate(word)
	gate.add_child(_banderitas())
	return gate


## The board instead of Takbo's "Tama sa huling 10" line.
func _update_progress() -> void:
	_progress.hide()
	if _trainer == null:
		return
	var windows := {}
	for context: String in _trainer.contexts:
		windows[context] = Profile.context_window(_trainer.profile, area_id, context)
	_board.show_status(_trainer.gate_status(), windows)


func _build_ui() -> void:
	super._build_ui()
	_board = ContestBoard.new()
	_board.position = Vector2(16, 84)
	_ui.add_child(_board)
	_ui.move_child(_board, _sign.get_index())  # behind the word sign: the word always shows


func _sentence_top() -> float:
	return 300.0  # below the lamp board


# --- the medal ---

## The child turns round to face the camera, then the loro brings the medal down onto
## the child's chest, its face to the camera.
func _award_medal() -> void:
	if instant or not is_inside_tree():
		_facing = 1.0
		_place_child()
		_put_medal_on_child()
		return
	var tween := create_tween()
	tween.tween_property(self, "_facing", 1.0, TURN_TIME).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(func() -> void:
		_medal.show()
		_medal.global_position = _parrot.global_position)
	tween.tween_method(func(t: float) -> void:
		var to := _child.global_transform * MEDAL_ON_CHILD
		_medal.global_position = _parrot.global_position.lerp(to, t)
		_medal.global_basis = _child.global_basis * Basis(Vector3.UP, TAU * t), 0.0, 1.0, MEDAL_TIME) \
		.set_trans(Tween.TRANS_SINE)
	tween.tween_callback(_put_medal_on_child)


## Hangs the medal on the child's chest, its face the way the child faces.
func _put_medal_on_child() -> void:
	if _medal.get_parent() != _child:
		_medal.reparent(_child, false)
	_medal.show()
	_medal.position = MEDAL_ON_CHILD
	_medal.rotation = Vector3.ZERO
	_medal.scale = Vector3.ONE


## A string of small triangle flags across the top of a gate.
static func _banderitas() -> Node3D:
	var string := Node3D.new()
	string.name = "Banderitas"
	var colours := [Color(0.86, 0.3, 0.26), Color(0.98, 0.8, 0.25), Color(0.25, 0.5, 0.85), Color(0.95, 0.95, 0.9)]
	var count := 11
	for i in count:
		var x := lerpf(-RunProps.PATH_HALF, RunProps.PATH_HALF, float(i) / (count - 1))
		if absf(x) < 1.5:
			continue  # the sign board hangs there
		var flag := MeshInstance3D.new()
		var prism := PrismMesh.new()
		prism.size = Vector3(0.45, 0.5, 0.03)
		flag.mesh = prism
		var mat := RunProps.flat(colours[i % colours.size()])
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		flag.material_override = mat
		flag.position = Vector3(x, RunProps.GATE_HEIGHT - 0.45, 0.02)
		flag.rotation_degrees.z = 180  # point down
		string.add_child(flag)
	var wind := WindSway.add_to(string, 0.5, 0.08, 0.05, Vector3.UP, -0.25, 1.0)  # the tips flutter
	wind.speed = 2.2
	return string
