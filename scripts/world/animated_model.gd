@tool
class_name AnimatedModel
extends Node3D
## Plays the animations made by tools/blender/make_characters.py (people, cat, gulls,
## parrot, fish). Put it on the root of a scene that holds one of those models, or call
## AnimatedModel.start() on a bare model loaded from a .glb.
##
## Most animations loop; the ones in ONCE play one time and then go back to `then`.

const ONCE := ["cast", "reel", "jump", "duck", "oops", "happy"]
const BLEND := 0.15

## The animation playing when the scene starts (e.g. "idle", "wave", "fly", "swim").
@export var animation := "idle":
	set(value):
		animation = value
		if is_node_ready() and not Engine.is_editor_hint():
			play(value)
## Speed of the starting animation (1 = as made).
@export var speed := 1.0

var _player: AnimationPlayer
var _then := ""
var _for_count := 0  ## so an older play_for never ends a newer one


func _ready() -> void:
	_player = find_animation_player(self)
	if _player == null or Engine.is_editor_hint():
		return
	set_loops(_player)
	_player.animation_finished.connect(_on_finished)
	play(animation, 0.0, speed)
	# People and birds in the same scene do not move in step.
	if _player.current_animation != "":
		_player.seek(randf() * _player.current_animation_length, true)


## Plays `anim` (looping or once). Unknown names are ignored, so a scene never breaks.
func play(anim: String, blend := BLEND, anim_speed := 1.0) -> void:
	if _player == null or not _player.has_animation(anim):
		return
	_then = ""
	if _player.current_animation == anim and _player.is_playing():
		_player.speed_scale = anim_speed
		return
	_player.speed_scale = anim_speed
	_player.play(anim, blend)


## Plays `anim` once, then `then` (by default the starting animation).
func play_once(anim: String, then := "", anim_speed := 1.0) -> void:
	if _player == null or not _player.has_animation(anim):
		return
	_player.speed_scale = anim_speed
	_player.play(anim, BLEND)
	_player.seek(0.0, true)
	_then = then if not then.is_empty() else animation


## Plays `anim` for `seconds` (a looping one like "talk" or "wave"), then `then` (by
## default the starting animation).
func play_for(anim: String, seconds: float, then := "") -> void:
	if _player == null or not _player.has_animation(anim) or not is_inside_tree():
		return
	play(anim)
	_for_count += 1
	var mine := _for_count
	var back := then if not then.is_empty() else animation
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		if mine == _for_count and current() == anim:
			play(back))


## Seconds `anim` lasts at speed 1 (0 if there is no such animation).
func length(anim: String) -> float:
	return _player.get_animation(anim).length if _player and _player.has_animation(anim) else 0.0


## The animation playing now ("" before the model is ready).
func current() -> String:
	return String(_player.current_animation) if _player else ""


func _on_finished(_anim: StringName) -> void:
	if not _then.is_empty():
		var next := _then
		_then = ""
		play(next)


## Starts `anim` on a model that has no AnimatedModel script (for example a fish loaded
## straight from its .glb).
static func start(model: Node, anim: String, anim_speed := 1.0) -> void:
	var player := find_animation_player(model)
	if player == null or not player.has_animation(anim):
		return
	set_loops(player)
	player.speed_scale = anim_speed
	player.play(anim, BLEND)


static func find_animation_player(root: Node) -> AnimationPlayer:
	return root.find_child("AnimationPlayer", true, false) as AnimationPlayer


## Every animation loops except those in ONCE.
static func set_loops(player: AnimationPlayer) -> void:
	for anim_name in player.get_animation_list():
		var anim := player.get_animation(anim_name)
		anim.loop_mode = Animation.LOOP_NONE if String(anim_name) in ONCE else Animation.LOOP_LINEAR
