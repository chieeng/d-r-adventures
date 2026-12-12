extends CanvasLayer
## On-screen controls for an island hub: hint line, joystick, TALON (jump) button, talk
## panel, the coins/bituin/lamps box at the top right (HudStats, added in code) and the
## talk bubble over the nearest person or place (TalkPrompt; the screen moves it).
## The jump button is off unless the screen turns it on (enable_jump): the sea uses this
## HUD too and has nothing to jump.

signal jump_pressed

const HINT_SIDE := 24.0
const HINT_GAP := 16.0  ## between the hint line and the coins box
const CORNER_LEFT := 16.0
const CORNER_GAP := 12.0
const TALK_SECOND := Color(0.56, 0.47, 0.42)  ## "Mamaya na": grey-brown, as in the mockup

@onready var joystick: Control = $Joystick
@onready var talk_panel: PanelContainer = $TalkPanel
@onready var _hint: Label = $Hint

var stats: HudStats
var jump_button: JumpButton
var talk_prompt: TalkPrompt
var _jump_enabled := false
var home_button: Button   ## top left: back to the start screen (saves, like the pause panel's)
var sound_button: Button  ## top left: all sound on/off (the pause panel's Tunog)
var _leaves: Control
## The coins box sits up in the top row, so the hint line keeps to its left (wrapping to
## two lines when it is long) instead of running under it. The sea fits its own hint
## line (sail_screen.gd) and turns this off.
var hint_follows_stats := true


func _ready() -> void:
	# The start screen's look: the cream card and the game buttons with a lip.
	_style_talk_panel()
	talk_prompt = TalkPrompt.new()
	talk_prompt.name = "TalkPrompt"
	add_child(talk_prompt)
	move_child(talk_prompt, 0)  # under the joystick, the talk panel and the coins box
	stats = HudStats.new()
	add_child(stats)
	talk_prompt.keep_clear = stats
	_add_corner()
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
	# The sea fits its own hint and keeps the top left for the island names.
	home_button.visible = hint_follows_stats and joystick.visible
	sound_button.visible = home_button.visible
	sound_button.get_node("Icon").queue_redraw()  # the pause panel can change the sound too
	joystick.set("blue", not hint_follows_stats)  # at sea: the blue joystick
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
	if home_button.visible:  # right of the home and sound buttons
		_hint.offset_left = room.x + CORNER_LEFT + (UiKit.CORNER_SIZE.x + CORNER_GAP) * 2.0 + HINT_GAP
	_hint.offset_right = maxf(right, _hint.offset_left + 200.0)
	_hint.offset_top = UiKit.TOP_ROW + room.y + 4.0


## The start screen's look in the top-left corner: round blue home and sound buttons;
## palm leaves in the bottom corners, under the joystick and TALON.
func _add_corner() -> void:
	_leaves = Control.new()
	_leaves.name = "Leaves"
	_leaves.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_leaves.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_leaves.draw.connect(func() -> void:
		var w := _leaves.size.x
		var h := _leaves.size.y
		UiKit.draw_frond(_leaves, Vector2(-30, h + 30), -0.45, 170.0, 0.25)
		UiKit.draw_frond(_leaves, Vector2(-30, h + 30), -1.1, 140.0, -0.2)
		UiKit.draw_frond(_leaves, Vector2(w + 30, h + 30), PI + 0.45, 170.0, -0.25)
		UiKit.draw_frond(_leaves, Vector2(w + 30, h + 30), PI + 1.1, 140.0, 0.2))
	add_child(_leaves)
	move_child(_leaves, 0)
	home_button = UiKit.corner_button("HomeButton", "home")
	home_button.pressed.connect(go_home)
	sound_button = UiKit.corner_button("SoundButton", "sound")
	sound_button.pressed.connect(func() -> void:
		Sfx.set_muted(not Sfx.is_muted())
		sound_button.get_node("Icon").queue_redraw())
	var x := CORNER_LEFT
	for b: Button in [home_button, sound_button]:
		b.offset_left = x
		b.offset_right = x + UiKit.CORNER_SIZE.x
		b.offset_top = UiKit.TOP_ROW
		b.offset_bottom = UiKit.TOP_ROW + UiKit.CORNER_SIZE.y
		add_child(b)
		SafeArea.keep_inside(b)
		x += UiKit.CORNER_SIZE.x + CORNER_GAP


## Home: opens the pause panel, which asks the real question (Ituloy or Bumalik sa
## Simula). The top-left corner is where a child's thumb rests, so one stray tap must
## never end the session.
func go_home() -> void:
	var node: Node = self
	while node and node.get("pause_menu") == null:
		node = node.get_parent()
	if node:
		node.get("pause_menu").open()


## The talk card like the mockup: a wide cream card, the speaker's name on an orange
## tab across its top-left edge, sparkles at its top-right corner, the line in big
## brown words and the two glossy answers at the right (green, then grey-brown).
func _style_talk_panel() -> void:
	talk_panel.add_theme_stylebox_override("panel", UiKit.card_style())
	UiKit.style_button(talk_panel.get_node("%FirstAnswer"), UiKit.GO_COLOR)
	UiKit.style_button(talk_panel.get_node("%SecondAnswer"), TALK_SECOND)
	var line: Label = talk_panel.get_node("%Line")
	line.add_theme_font_size_override("font_size", UiKit.TEXT_HINT)
	for answer in ["%FirstAnswer", "%SecondAnswer"]:
		(talk_panel.get_node(answer) as Button).add_theme_font_size_override("font_size", UiKit.TEXT_HINT)
	line.add_theme_color_override("font_color", Color(0.3, 0.18, 0.08))
	var speaker: Label = talk_panel.get_node("%Speaker")
	var rows := speaker.get_parent()
	var holder := Control.new()  # the tab hangs up over the card's top edge from here
	holder.name = "SpeakerTab"
	holder.custom_minimum_size.y = 12
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(holder)
	rows.move_child(holder, 0)
	speaker.reparent(holder, false)
	speaker.owner = self
	speaker.position = Vector2(-4, -50)
	speaker.add_theme_font_size_override("font_size", UiKit.TEXT_HINT)
	speaker.add_theme_color_override("font_color", Color.WHITE)
	speaker.add_theme_color_override("font_outline_color", Color(0.55, 0.25, 0.02))
	speaker.add_theme_constant_override("outline_size", 6)
	var tab := StyleBoxFlat.new()
	tab.bg_color = Color(0.96, 0.56, 0.12)
	tab.border_color = Color(0.72, 0.36, 0.04)
	tab.set_border_width_all(2)
	tab.border_width_bottom = 5
	tab.set_corner_radius_all(16)
	tab.content_margin_left = 30
	tab.content_margin_right = 30
	tab.content_margin_top = 2
	tab.content_margin_bottom = 6
	speaker.add_theme_stylebox_override("normal", tab)
	speaker.minimum_size_changed.connect(speaker.reset_size)  # the tab fits each name
	var sparkles := Control.new()
	sparkles.name = "Sparkles"
	sparkles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sparkles.draw.connect(func() -> void: UiKit.draw_sparkles(sparkles, Vector2(sparkles.size.x + 8, -4), 34.0))
	talk_panel.add_child(sparkles)
