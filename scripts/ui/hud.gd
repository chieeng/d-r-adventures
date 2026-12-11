extends CanvasLayer
## On-screen controls for an island hub: hint line, joystick, TALON (jump) button, talk
## panel, the coins/bituin/lamps box at the top right (HudStats, added in code) and the
## talk bubble over the nearest person or place (TalkPrompt; the screen moves it).
## The jump button is off unless the screen turns it on (enable_jump): the sea uses this
## HUD too and has nothing to jump.

signal jump_pressed

const HINT_SIDE := 24.0
const HINT_GAP := 16.0  ## between the hint line and the coins box

@onready var joystick: Control = $Joystick
@onready var talk_panel: PanelContainer = $TalkPanel
@onready var _hint: Label = $Hint

var stats: HudStats
var jump_button: JumpButton
var talk_prompt: TalkPrompt
var _jump_enabled := false
## The coins box sits up in the top row, so the hint line keeps to its left (wrapping to
## two lines when it is long) instead of running under it. The sea fits its own hint
## line (sail_screen.gd) and turns this off.
var hint_follows_stats := true


func _ready() -> void:
	talk_prompt = TalkPrompt.new()
	talk_prompt.name = "TalkPrompt"
	add_child(talk_prompt)
	move_child(talk_prompt, 0)  # under the joystick, the talk panel and the coins box
	stats = HudStats.new()
	add_child(stats)
	talk_prompt.keep_clear = stats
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
	fit_hint()  # the coins box grows with the numbers


## The talk panel covers the bottom right, and a station or Mang Ambo's news hides the
## joystick: the jump button goes away with them.
func _sync_jump() -> void:
	if jump_button:
		jump_button.visible = _jump_enabled and joystick.visible and not talk_panel.visible


func show_hint(text: String) -> void:
	_hint.text = text
	fit_hint()


func fit_hint() -> void:
	if not hint_follows_stats or not is_inside_tree():
		return
	var view := _hint.get_viewport_rect().size
	var room := SafeArea.insets(_hint)
	var right := view.x - room.x - HINT_SIDE
	if stats and stats.visible:
		right = stats.content_rect().position.x - HINT_GAP
	_hint.anchor_left = 0.0
	_hint.anchor_right = 0.0
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.max_lines_visible = 2
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_hint.offset_left = room.x + HINT_SIDE
	_hint.offset_right = maxf(right, _hint.offset_left + 200.0)
	_hint.offset_top = UiKit.TOP_ROW + room.y + 4.0
