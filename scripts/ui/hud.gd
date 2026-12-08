extends CanvasLayer
## On-screen controls for an island hub: hint line, joystick, TALON (jump) button, talk
## panel, and the coins/bituin/lamps box at the top right (HudStats, added in code).
## The jump button is off unless the screen turns it on (enable_jump): the sea uses this
## HUD too and has nothing to jump.

signal jump_pressed

@onready var joystick: Control = $Joystick
@onready var talk_panel: PanelContainer = $TalkPanel
@onready var _hint: Label = $Hint

var stats: HudStats
var jump_button: JumpButton
var _jump_enabled := false


func _ready() -> void:
	stats = HudStats.new()
	add_child(stats)
	jump_button = JumpButton.new()
	jump_button.name = "JumpButton"
	jump_button.visible = false
	jump_button.pressed.connect(jump_pressed.emit)
	add_child(jump_button)


## Shows the jump button whenever the joystick shows and no talk is open.
func enable_jump() -> void:
	_jump_enabled = true
	_sync_jump()


func _process(_delta: float) -> void:
	_sync_jump()


## The talk panel covers the bottom right, and a station or Mang Ambo's news hides the
## joystick: the jump button goes away with them.
func _sync_jump() -> void:
	if jump_button:
		jump_button.visible = _jump_enabled and joystick.visible and not talk_panel.visible


func show_hint(text: String) -> void:
	_hint.text = text
