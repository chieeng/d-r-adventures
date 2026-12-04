extends CanvasLayer
## On-screen controls for an island hub: hint line, joystick and talk panel.

@onready var joystick: Control = $Joystick
@onready var talk_panel: PanelContainer = $TalkPanel
@onready var _hint: Label = $Hint


func show_hint(text: String) -> void:
	_hint.text = text
