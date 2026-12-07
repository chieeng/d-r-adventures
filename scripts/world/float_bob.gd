class_name FloatBob
extends Node
## Makes its parent float: it bobs up and down and rocks a little on the waves (a raft or
## bangka moored at a dock). Looks only: it always comes back to where it was put.

@export var height := 0.06   ## metres up and down
@export var rock := 0.04     ## radians of roll and pitch

var _time := randf() * 10.0
var _base_y := 0.0
var _base_rotation := Vector3.ZERO


func _ready() -> void:
	var body := get_parent() as Node3D
	if body:
		_base_y = body.position.y
		_base_rotation = body.rotation


func _process(delta: float) -> void:
	var body := get_parent() as Node3D
	if body == null:
		return
	_time += delta
	body.position.y = _base_y + sin(_time * 1.6) * height
	body.rotation.x = _base_rotation.x + sin(_time * 1.1 + 0.7) * rock * 0.7
	body.rotation.z = _base_rotation.z + sin(_time * 1.3) * rock
