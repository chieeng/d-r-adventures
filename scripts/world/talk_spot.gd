class_name TalkSpot
extends Marker3D
## A place or person that opens a talk when the child walks within `radius` (REQ-102).
## All lines are Filipino and still need the teacher check (GDD Open decision 10).

@export var talk_id := ""
@export var speaker := ""
@export_multiline var line := ""
@export var first_answer := ""
@export var second_answer := "Mamaya na"
@export var radius := 1.5
## How high the talk bubble (TalkPrompt) floats over the spot, or over `prompt_anchor`.
@export var prompt_height := 3.0

## A spot up in a house (the chest in the hut) is only reached from its own floor: someone
## standing on the ground under it is not "near".
@export var level_only := false

## The person or house the bubble floats over; null = the spot itself.
var prompt_anchor: Node3D


func _ready() -> void:
	add_to_group("talk_spot")


## Where the talk bubble points, in the world.
func prompt_point() -> Vector3:
	var base := prompt_anchor.global_position if is_instance_valid(prompt_anchor) else global_position
	return base + Vector3(0, prompt_height, 0)


## The bubble's word: "Usap", or "Buksan" / "Sakay" at the hut's chest and the dock.
func prompt_text() -> String:
	return Texts.TALK_PROMPTS.get(talk_id, Texts.TALK_PROMPT)


## Distance to `point` on the ground (height ignored, unless the spot is `level_only`).
func flat_distance(point: Vector3) -> float:
	if level_only and absf(global_position.y - point.y) > 0.5:
		return INF
	return Vector2(global_position.x - point.x, global_position.z - point.z).length()
