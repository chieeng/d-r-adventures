class_name PauseMenu
extends CanvasLayer
## The pause button and its panel, over every screen but the start screen (main.gd owns
## one). The round button at the top right (two bars), the phone's back button, or Esc
## on a computer opens the panel and stops the game (get_tree().paused), so the fish,
## the run, the boat and the timers all wait. The panel has three big buttons:
##   Ituloy             -> closes the panel, the game goes on where it stopped
##   Paano Maglaro      -> closes the panel and shows the tutorial again (main.gd)
##   Tunog: Bukas/Sarado -> sound on/off (Sfx.set_muted), remembered on this device
##   Bumalik sa Simula  -> saves the player (Store.save) and goes to the start screen
##                         (where a player is chosen; the game has no other menu)
## The back button again, or Esc, while the panel is open works like Ituloy.
## The screens' own Balik buttons are not touched: they still leave a station.

signal to_start  ## main.gd shows the start screen
signal how_to_play  ## main.gd shows the tutorial (Tutorial) again

const BUTTON_SIZE := 84.0     ## the round pause button, big enough for small fingers
const MARGIN := 16.0
const FILL := Color(0.55, 0.38, 0.2, 0.85)   ## UiKit.BORDER_COLOR, a little see-through
const RIM := Color(1, 1, 1, 0.85)
const BARS := Color(1, 1, 1, 1)
const PANEL_BUTTON := Vector2(420, 88)
const PANEL_FONT := UiKit.TEXT_BIG

var button: Button        ## the round pause button
var panel: Control        ## the dimmed screen with the panel (hidden until opened)
var resume_button: Button
var how_to_button: Button
var sound_button: Button
var start_button: Button


func _ready() -> void:
	layer = 60  # over the HUD (and Isla Ko's panel at 20)
	process_mode = Node.PROCESS_MODE_ALWAYS  # the panel works while the game is paused
	_add_button()
	_add_panel()


## True while the panel is open (and the game is paused).
func is_open() -> bool:
	return panel.visible


## Shows or hides the round button (hidden on the start screen). Hiding it also closes
## the panel.
func set_button_shown(shown: bool) -> void:
	button.visible = shown
	if not shown and is_open():
		close()


func open() -> void:
	if is_open() or not button.visible:
		return
	if Speech.has_voice():
		DisplayServer.tts_stop()
	_sync_sound()
	panel.show()
	button.hide()
	get_tree().paused = true
	resume_button.grab_focus()


func close() -> void:
	panel.hide()
	button.show()
	get_tree().paused = false


## The phone's back button: opens the panel, or closes it when it is open.
func back_pressed() -> void:
	if is_open():
		close()
	else:
		open()


func toggle_sound() -> void:
	Sfx.set_muted(not Sfx.is_muted())
	_sync_sound()


func show_how_to_play() -> void:
	close()
	how_to_play.emit()


func go_to_start() -> void:
	if Store.is_signed_in():
		Store.save()
	close()
	to_start.emit()


## Esc on a computer, like the phone's back button.
func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return
	if button.visible or is_open():
		back_pressed()
		get_viewport().set_input_as_handled()


func _add_button() -> void:
	button = Button.new()
	button.name = "PauseButton"
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE  # never takes the keyboard from the game
	button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	button.offset_left = -MARGIN - BUTTON_SIZE
	button.offset_right = -MARGIN
	button.offset_top = UiKit.TOP_ROW  # level with the coins box and Balik
	button.offset_bottom = UiKit.TOP_ROW + BUTTON_SIZE
	button.custom_minimum_size = Vector2(BUTTON_SIZE, BUTTON_SIZE)
	button.draw.connect(_draw_button)
	button.pressed.connect(func() -> void:
		Sfx.play(button, "tap")
		open())
	add_child(button)
	SafeArea.keep_inside(button)  # clear of a notch or rounded corner on the phone


## A brown circle with a white rim and the two white pause bars.
func _draw_button() -> void:
	var centre := Vector2(BUTTON_SIZE, BUTTON_SIZE) / 2.0
	var radius := BUTTON_SIZE / 2.0 - 3.0
	var fill := FILL.lightened(0.15) if button.is_hovered() else FILL
	button.draw_circle(centre, radius, fill)
	button.draw_arc(centre, radius, 0.0, TAU, 48, RIM, 4.0, true)
	var bar := Vector2(BUTTON_SIZE * 0.12, BUTTON_SIZE * 0.4)
	var gap := BUTTON_SIZE * 0.08
	button.draw_rect(Rect2(centre + Vector2(-gap - bar.x, -bar.y / 2.0), bar), BARS)
	button.draw_rect(Rect2(centre + Vector2(gap, -bar.y / 2.0), bar), BARS)


func _add_panel() -> void:
	panel = Control.new()
	panel.name = "PausePanel"
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP  # taps never reach the game behind
	panel.hide()
	add_child(panel)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(dim)

	var box := UiKit.panel()
	box.anchor_left = 0.5
	box.anchor_right = 0.5
	box.anchor_top = 0.5
	box.anchor_bottom = 0.5
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.add_child(box)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 18)
	box.add_child(rows)
	var title := UiKit.title(Texts.PAUSE_TITLE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(title)
	var saved := UiKit.label(Texts.PAUSE_SAVED, UiKit.TEXT_BODY)
	saved.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(saved)

	resume_button = _panel_button(Texts.PAUSE_RESUME, UiKit.GO_COLOR)
	resume_button.pressed.connect(close)
	rows.add_child(resume_button)
	how_to_button = _panel_button(Texts.PAUSE_HOW_TO, Color(0.75, 0.55, 0.15, 1))
	how_to_button.pressed.connect(show_how_to_play)
	rows.add_child(how_to_button)
	sound_button = _panel_button(Texts.PAUSE_SOUND_ON, Color(0.25, 0.45, 0.65, 1))
	sound_button.pressed.connect(toggle_sound)
	rows.add_child(sound_button)
	start_button = _panel_button(Texts.PAUSE_TO_START, UiKit.BACK_COLOR)
	start_button.pressed.connect(go_to_start)
	rows.add_child(start_button)


func _panel_button(text: String, color: Color) -> Button:
	var b := UiKit.button(text, color, PANEL_BUTTON.x)
	b.custom_minimum_size = PANEL_BUTTON
	b.add_theme_font_size_override("font_size", PANEL_FONT)
	return b


func _sync_sound() -> void:
	sound_button.text = Texts.PAUSE_SOUND_OFF if Sfx.is_muted() else Texts.PAUSE_SOUND_ON
