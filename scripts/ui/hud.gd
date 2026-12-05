extends CanvasLayer
## On-screen controls for an island hub: hint line, joystick, talk panel, and the
## coins/bituin/lamps box at the top right (HudStats, added in code).

@onready var joystick: Control = $Joystick
@onready var talk_panel: PanelContainer = $TalkPanel
@onready var _hint: Label = $Hint

var stats: HudStats


func _ready() -> void:
	stats = HudStats.new()
	add_child(stats)


func show_hint(text: String) -> void:
	_hint.text = text
