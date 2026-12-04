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


func _ready() -> void:
	add_to_group("talk_spot")
