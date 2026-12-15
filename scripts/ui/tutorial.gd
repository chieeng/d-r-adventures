class_name Tutorial
extends CanvasLayer
## "Paano Maglaro" [How to play]: a short step-through for a new player, in Filipino, one
## card at a time (Texts.TUTORIAL_STEPS). Each card has a title, a drawn picture, one or
## two short lines and big buttons: Laktawan (skip), Bumalik (back), Susunod (next) and,
## on the last card, Maglaro na! [Let's play!]. When a card is about a part of the screen
## that is showing (the joystick and TALON, the coins box, the lamps, the pause button),
## the rest of the screen dims and a gold ring and arrow point at it. The arrows draw
## over the card, and the card keeps ARROW_ROOM away from the part so they show whole.
## The line is read aloud when the phone has a Filipino voice (Speech); the speaker
## button reads it again.
##
## main.gd shows it on a player's first visit to the home island (not for TEST codes,
## which are for the team) and from the pause panel's Paano Maglaro. The game waits
## (get_tree().paused) while it is open, so the joystick and TALON take no touches.
## Closing it, by any button, remembers it in the profile (seen_hints "tutorial").
## The phone's back button and Esc work like Laktawan.

signal closed

const SEEN := "tutorial"     ## entry in profile.seen_hints once closed
const CARD_WIDTH := 640.0
const PICTURE := Vector2(592, 170)
const MARGIN := 24.0         ## from the screen edges and from a pointed-at part
const RING_PAD := 12.0       ## the gold ring is this far outside the part it points at
## The card keeps this far from a part it points at, so the arrow between them shows whole.
const ARROW_ROOM := 84.0
const ARROW_LENGTH := 60.0
const DIM := Color(0, 0, 0, 0.55)
const RING := Color(1.0, 0.82, 0.2)
const BUTTON_HEIGHT := 72.0
const SPEAKER_SIZE := 72.0
## What the picture shows on each card, in UiKit / HUD colours.
const SKY := Color(0.62, 0.85, 0.95)
const SEA := Color(0.2, 0.55, 0.8)
const SAND := Color(0.95, 0.85, 0.6)
const GRASS := Color(0.38, 0.68, 0.32)
const WOOD := Color(0.55, 0.38, 0.2)
const INK := Color(0.1, 0.2, 0.3)

## Name -> Callable that returns the part's rectangle on the screen, or an empty Rect2
## when it is not showing. main.gd fills it from the screen being shown.
var targets := {}
var step := 0

var shade: Control           ## full screen: dims the screen, takes every tap
var card: PanelContainer
var pointers: Control        ## over the card: the gold rings and arrows
var title_label: Label
var count_label: Label
var picture: Control
var text_label: Label
var skip_button: Button
var prev_button: Button
var next_button: Button
var speaker_button: Button
var _time := 0.0


## True when the tutorial should open by itself for `profile`: a player who has not
## closed it yet. Tester codes (TEST...) are for the team, so it never opens by itself
## for them (they can open it from the pause panel).
static func should_show(profile: Dictionary) -> bool:
	if profile.is_empty() or Profile.is_tester(profile):
		return false
	return not SEEN in profile.get("seen_hints", [])


static func mark_seen(profile: Dictionary) -> void:
	if profile.is_empty():
		return
	var seen: Array = profile.get("seen_hints", [])
	if not SEEN in seen:
		seen.append(SEEN)
	profile.seen_hints = seen


static func step_count() -> int:
	return Texts.TUTORIAL_STEPS.size()


func _ready() -> void:
	layer = 65  # over the HUD and over the pause button, so a tap there does nothing
	process_mode = Node.PROCESS_MODE_ALWAYS  # works while the game waits
	_build()
	show_step(0)


func _process(delta: float) -> void:
	_time += delta
	pointers.queue_redraw()  # the arrow bobs


func current() -> Dictionary:
	return Texts.TUTORIAL_STEPS[step]


func is_last() -> bool:
	return step == step_count() - 1


func show_step(index: int) -> void:
	step = clampi(index, 0, step_count() - 1)
	var data := current()
	title_label.text = data.title
	count_label.text = Texts.TUTORIAL_STEP % [step + 1, step_count()]
	text_label.text = data.text
	prev_button.visible = step > 0
	next_button.text = Texts.TUTORIAL_DONE if is_last() else Texts.TUTORIAL_NEXT
	skip_button.visible = not is_last()
	picture.queue_redraw()
	_place_card.call_deferred()
	read_aloud()


func next() -> void:
	if is_last():
		finish()
	else:
		show_step(step + 1)


func prev() -> void:
	show_step(step - 1)


## Reads the card's line with the phone's Filipino voice; false when there is none.
func read_aloud() -> bool:
	return Speech.say(current().text)


## Laktawan, Maglaro na!, the back button or Esc: closes and remembers it.
func finish() -> void:
	if Speech.has_voice():
		DisplayServer.tts_stop()
	var store := get_node_or_null("/root/Store")
	if store and store.is_signed_in():
		mark_seen(store.current)
		store.save()
	closed.emit()
	queue_free()


## The rectangles on the screen of the parts the current card points at (only those
## showing now).
func target_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for name: String in current().targets:
		if not targets.has(name):
			continue
		var rect: Rect2 = (targets[name] as Callable).call()
		if rect.has_area():
			rects.append(rect.grow(RING_PAD))
	return rects


## The phone's back button (main.gd passes it on) and Esc: like Laktawan.
func back_pressed() -> void:
	finish()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()  # the pause panel does not open under it
		back_pressed()


func _build() -> void:
	shade = Control.new()
	shade.name = "Shade"
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP  # no tap reaches the game behind
	shade.draw.connect(_draw_shade)
	add_child(shade)

	card = UiKit.panel()
	card.name = "Card"
	card.custom_minimum_size.x = CARD_WIDTH
	shade.add_child(card)
	# Drawn after the card, so an arrow is never hidden behind it.
	pointers = Control.new()
	pointers.name = "Pointers"
	pointers.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pointers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pointers.draw.connect(_draw_pointers)
	shade.add_child(pointers)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	card.add_child(rows)

	var top := HBoxContainer.new()
	rows.add_child(top)
	title_label = UiKit.title("")
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title_label)
	count_label = UiKit.label("", UiKit.TEXT_SMALL, UiKit.BORDER_COLOR)
	count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(count_label)

	picture = Control.new()
	picture.name = "Picture"
	picture.custom_minimum_size = PICTURE
	picture.draw.connect(_draw_picture)
	rows.add_child(picture)

	text_label = UiKit.label("", UiKit.TEXT_BODY, UiKit.TEXT_COLOR, true)
	text_label.custom_minimum_size.x = PICTURE.x
	text_label.custom_minimum_size.y = UiKit.TEXT_BODY * 2.6  # two lines, so the card keeps its size
	rows.add_child(text_label)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	rows.add_child(buttons)
	skip_button = _button(Texts.TUTORIAL_SKIP, UiKit.BACK_COLOR, 160)
	skip_button.name = "Skip"
	skip_button.pressed.connect(finish)
	buttons.add_child(skip_button)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(gap)
	speaker_button = Button.new()
	speaker_button.name = "ReadAloud"
	speaker_button.tooltip_text = "Pakinggan"  # [Listen]
	speaker_button.flat = true
	speaker_button.focus_mode = Control.FOCUS_NONE
	speaker_button.custom_minimum_size = Vector2(SPEAKER_SIZE, SPEAKER_SIZE)
	speaker_button.draw.connect(_draw_speaker)
	speaker_button.pressed.connect(func() -> void: read_aloud())
	speaker_button.visible = Speech.has_voice()  # only where the phone can read Filipino
	buttons.add_child(speaker_button)
	prev_button = _button(Texts.TUTORIAL_PREV, Color(0.25, 0.45, 0.65, 1), 150)
	prev_button.name = "Prev"
	prev_button.pressed.connect(prev)
	buttons.add_child(prev_button)
	next_button = _button(Texts.TUTORIAL_NEXT, UiKit.GO_COLOR, 170)
	next_button.name = "Next"
	next_button.pressed.connect(next)
	buttons.add_child(next_button)


func _button(text: String, color: Color, width: float) -> Button:
	var b := UiKit.button(text, color, width)
	b.custom_minimum_size.y = BUTTON_HEIGHT
	b.focus_mode = Control.FOCUS_NONE
	return b


## Where the card stood on the last step: it stays there while that covers nothing, so
## Susunod does not jump around from step to step.
var _card_at: Variant = null


## Puts the card where it covers none of the parts it points at: where it was on the
## last step if it can, else the middle, else the top or bottom middle, else a side.
func _place_card() -> void:
	if not is_instance_valid(card):
		return
	card.size = card.get_combined_minimum_size()
	var view := shade.get_viewport_rect().size
	var room := SafeArea.insets(shade)
	var size := card.size
	var left := room.x + MARGIN
	var right := view.x - room.x - MARGIN - size.x
	var middle_x := (view.x - size.x) / 2.0
	var top := MARGIN
	var bottom := view.y - MARGIN - size.y
	var middle_y := (view.y - size.y) / 2.0
	var tries := [
		Vector2(middle_x, middle_y), Vector2(middle_x, top), Vector2(middle_x, bottom),
		Vector2(left, middle_y), Vector2(right, middle_y), Vector2(left, bottom),
		Vector2(right, bottom), Vector2(left, top), Vector2(right, top),
	]
	if _card_at != null:
		tries.push_front(_card_at)
	var rects := target_rects()
	var best: Vector2 = tries[0]
	var best_overlap := INF
	for at: Vector2 in tries:
		at = at.clamp(Vector2.ZERO, (view - size).max(Vector2.ZERO))
		var overlap := 0.0
		for rect in rects:
			overlap += Rect2(at, size).intersection(rect.grow(ARROW_ROOM)).get_area()
		if overlap < best_overlap - 0.5:
			best_overlap = overlap
			best = at
		if overlap == 0.0:
			break
	card.position = best
	_card_at = best
	pointers.queue_redraw()


## Dims the screen around the parts the card points at.
func _draw_shade() -> void:
	_draw_dim(Rect2(Vector2.ZERO, shade.get_viewport_rect().size), target_rects())


## The arrow at each part, from the card's side: [tip, ..., tail], on the screen.
func arrows() -> Array[PackedVector2Array]:
	var list: Array[PackedVector2Array] = []
	var bob := sin(_time * 4.0) * 6.0
	var card_centre := card.position + card.size / 2.0
	var card_rect := Rect2(card.position, card.size)
	var view := Rect2(Vector2.ZERO, shade.get_viewport_rect().size)
	for rect in target_rects():
		# From the card's side if the arrow fits there, else from above, below or a side
		# (where the card does not cover it).
		var ways: Array[Vector2] = [(rect.get_center() - card_centre).normalized(),
				Vector2.DOWN, Vector2.UP, Vector2.RIGHT, Vector2.LEFT]
		var arrow := PackedVector2Array()
		for to_part in ways:
			if to_part == Vector2.ZERO:
				continue
			arrow = _arrow(rect, to_part, bob)
			var tail := (arrow[3] + arrow[4]) / 2.0
			if not card_rect.grow(4.0).has_point(tail) and not card_rect.has_point(arrow[0]) \
					and view.has_point(tail) and view.has_point(arrow[0]):
				break
		list.append(arrow)
	return list


## An arrow ending just outside `rect`, coming in the direction `to_part`.
static func _arrow(rect: Rect2, to_part: Vector2, bob: float) -> PackedVector2Array:
	var tip := _edge_point(rect, -to_part) - to_part * (6.0 + bob)
	var side := to_part.orthogonal()
	var back := tip - to_part * (ARROW_LENGTH * 0.55)
	var tail := tip - to_part * ARROW_LENGTH
	return PackedVector2Array([tip, back + side * 24.0, back + side * 9.0,
			tail + side * 9.0, tail - side * 9.0, back - side * 9.0, back - side * 24.0])


## A gold ring round each part and a bobbing arrow pointing at it, over the card.
func _draw_pointers() -> void:
	for rect in target_rects():
		var style := StyleBoxFlat.new()
		style.draw_center = false
		style.border_color = RING
		style.set_border_width_all(6)
		style.set_corner_radius_all(int(minf(rect.size.x, rect.size.y) / 2.0))
		style.anti_aliasing = true
		pointers.draw_style_box(style, rect)
	for arrow in arrows():
		pointers.draw_colored_polygon(arrow, RING)
		var rim := arrow.duplicate()
		rim.append(arrow[0])
		pointers.draw_polyline(rim, INK, 3.0, true)


## Fills `area` with DIM except the `holes` (the grid between every hole edge).
func _draw_dim(area: Rect2, holes: Array[Rect2]) -> void:
	if holes.is_empty():
		shade.draw_rect(area, DIM)
		return
	var xs := [area.position.x, area.end.x]
	var ys := [area.position.y, area.end.y]
	for hole in holes:
		xs.append_array([clampf(hole.position.x, area.position.x, area.end.x), clampf(hole.end.x, area.position.x, area.end.x)])
		ys.append_array([clampf(hole.position.y, area.position.y, area.end.y), clampf(hole.end.y, area.position.y, area.end.y)])
	xs.sort()
	ys.sort()
	for i in xs.size() - 1:
		for j in ys.size() - 1:
			var cell := Rect2(xs[i], ys[j], xs[i + 1] - xs[i], ys[j + 1] - ys[j])
			if not cell.has_area():
				continue
			var inside := false
			for hole in holes:
				if hole.has_point(cell.get_center()):
					inside = true
					break
			if not inside:
				shade.draw_rect(cell, DIM)


## Where a ray from the rectangle's centre in direction `dir` leaves it.
static func _edge_point(rect: Rect2, dir: Vector2) -> Vector2:
	var half := rect.size / 2.0
	var scale := INF
	if absf(dir.x) > 0.001:
		scale = minf(scale, half.x / absf(dir.x))
	if absf(dir.y) > 0.001:
		scale = minf(scale, half.y / absf(dir.y))
	return rect.get_center() + dir * scale


func _draw_speaker() -> void:
	var c := Vector2(SPEAKER_SIZE, SPEAKER_SIZE) / 2.0
	speaker_button.draw_circle(c, SPEAKER_SIZE / 2.0 - 2.0, Color(0.25, 0.45, 0.65, 1))
	var body := PackedVector2Array([c + Vector2(-18, -8), c + Vector2(-8, -8), c + Vector2(4, -18),
			c + Vector2(4, 18), c + Vector2(-8, 8), c + Vector2(-18, 8)])
	speaker_button.draw_colored_polygon(body, Color.WHITE)
	for r in [12.0, 20.0]:
		speaker_button.draw_arc(c + Vector2(4, 0), r, -0.8, 0.8, 12, Color.WHITE, 3.5, true)


# --- the pictures, one per card ---

func _draw_picture() -> void:
	var size := picture.size
	var back := StyleBoxFlat.new()
	back.bg_color = SKY
	back.set_corner_radius_all(14)
	picture.draw_style_box(back, Rect2(Vector2.ZERO, size))
	match String(current().id):
		"welcome":
			_pic_island(size)
		"walk":
			_pic_walk(size)
		"talk":
			_pic_talk(size)
		"sail":
			_pic_sail(size)
		"answer":
			_pic_answer(size)
		"help":
			_pic_help(size)
		"coins":
			_pic_coins(size)
		"lamps":
			_pic_lamps(size)
		"pause":
			_pic_pause(size)


func _text_at(centre: Vector2, text: String, font_size: int, color: Color, outline := 0) -> void:
	var font := picture.get_theme_default_font()
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var at := centre + Vector2(-width / 2.0, font_size * 0.35)
	if outline > 0:
		picture.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, outline, INK)
	picture.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _sea(size: Vector2, from_y: float) -> void:
	var water := StyleBoxFlat.new()
	water.bg_color = SEA
	water.corner_radius_bottom_left = 14
	water.corner_radius_bottom_right = 14
	picture.draw_style_box(water, Rect2(0, from_y, size.x, size.y - from_y))
	for i in 6:
		var x := 40.0 + i * 95.0
		picture.draw_arc(Vector2(x, from_y + 24.0 + (i % 2) * 18.0), 12.0, PI * 1.15, PI * 1.85, 8,
				Color(1, 1, 1, 0.6), 3.0, true)


## Grass along the bottom of the picture.
func _ground(size: Vector2, from_y: float) -> void:
	var grass := StyleBoxFlat.new()
	grass.bg_color = GRASS
	grass.corner_radius_bottom_left = 14
	grass.corner_radius_bottom_right = 14
	picture.draw_style_box(grass, Rect2(0, from_y, size.x, size.y - from_y))


func _island(centre: Vector2, width: float) -> void:
	_ellipse(centre + Vector2(0, 6), Vector2(width / 2.0 + 10.0, 20.0), SAND)
	_ellipse(centre, Vector2(width / 2.0, 16.0), GRASS)


func _ellipse(centre: Vector2, radius: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for i in 32:
		var a := TAU * i / 32.0
		points.append(centre + Vector2(cos(a) * radius.x, sin(a) * radius.y))
	picture.draw_colored_polygon(points, color)


func _hut(base: Vector2) -> void:
	picture.draw_rect(Rect2(base + Vector2(-28, -40), Vector2(56, 40)), Color(0.8, 0.6, 0.35))
	picture.draw_rect(Rect2(base + Vector2(-9, -24), Vector2(18, 24)), WOOD)
	picture.draw_colored_polygon(PackedVector2Array([base + Vector2(-38, -38), base + Vector2(0, -70),
			base + Vector2(38, -38)]), Color(0.75, 0.55, 0.25))


## The chest (baul) in the bahay kubo, with its star: it opens Isla Ko.
func _chest(base: Vector2) -> void:
	picture.draw_rect(Rect2(base + Vector2(-30, -34), Vector2(60, 34)), WOOD)
	picture.draw_rect(Rect2(base + Vector2(-33, -44), Vector2(66, 12)), Color(0.8, 0.6, 0.35))
	var points := PackedVector2Array()
	for i in 10:
		var angle := -PI / 2 + i * PI / 5
		points.append(base + Vector2(0, -17) + Vector2(cos(angle), sin(angle)) * (11.0 if i % 2 == 0 else 4.6))
	picture.draw_colored_polygon(points, Color(0.99, 0.82, 0.22))


func _palm(base: Vector2) -> void:
	picture.draw_line(base, base + Vector2(6, -60), WOOD, 7.0, true)
	var top := base + Vector2(6, -60)
	for a in [-2.6, -2.0, -1.1, -0.5]:
		picture.draw_line(top, top + Vector2.from_angle(a) * 34.0, Color(0.2, 0.55, 0.25), 8.0, true)


func _child(base: Vector2) -> void:
	picture.draw_rect(Rect2(base + Vector2(-9, -30), Vector2(18, 26)), Color(0.9, 0.3, 0.3))  # shirt
	picture.draw_circle(base + Vector2(0, -40), 11.0, Color(0.85, 0.65, 0.45))
	picture.draw_line(base + Vector2(-5, -4), base + Vector2(-6, 6), INK, 5.0)
	picture.draw_line(base + Vector2(5, -4), base + Vector2(6, 6), INK, 5.0)


func _pic_island(size: Vector2) -> void:
	picture.draw_circle(Vector2(size.x - 70, 46), 26.0, Color(1.0, 0.85, 0.3))
	_sea(size, size.y * 0.62)
	_island(Vector2(size.x / 2.0, size.y * 0.66), 360.0)
	_hut(Vector2(size.x / 2.0 - 90, size.y * 0.66))
	_palm(Vector2(size.x / 2.0 + 120, size.y * 0.68))
	_child(Vector2(size.x / 2.0 + 20, size.y * 0.72))


func _pic_walk(size: Vector2) -> void:
	_ground(size, size.y - 40.0)
	# The joystick, the knob pushed up and right.
	var c := Vector2(110, size.y / 2.0)
	picture.draw_circle(c, 62.0, Color(0.05, 0.15, 0.25, 0.45))
	picture.draw_arc(c, 62.0, 0.0, TAU, 48, INK, 6.0, true)
	picture.draw_arc(c, 58.0, 0.0, TAU, 48, Color(1, 1, 1, 0.8), 2.0, true)
	var knob := c + Vector2(22, -22)
	picture.draw_circle(knob, 28.0, INK)
	picture.draw_circle(knob, 24.0, Color(1, 1, 1, 0.95))
	# The child walks, with a dotted path.
	for i in 5:
		picture.draw_circle(Vector2(220 + i * 22, size.y / 2.0 + 30 - i * 8), 4.0, Color(1, 1, 1, 0.9))
	_child(Vector2(size.x / 2.0 + 40, size.y / 2.0 + 18))
	# TALON.
	var t := Vector2(size.x - 100, size.y / 2.0)
	picture.draw_circle(t, 62.0, Color(0.2, 0.55, 0.35, 0.95))
	picture.draw_arc(t, 62.0, 0.0, TAU, 48, Color(1, 1, 1, 0.8), 4.0, true)
	_text_at(t, Texts.JUMP_BUTTON, 28, Color.WHITE, 6)


func _bubble(centre: Vector2, text: String) -> void:
	var font := picture.get_theme_default_font()
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x + 56.0
	var box := Rect2(centre - Vector2(width / 2.0, 30), Vector2(width, 56))
	var style := StyleBoxFlat.new()
	style.bg_color = TalkPrompt.FILL
	style.border_color = INK
	style.set_border_width_all(3)
	style.set_corner_radius_all(26)
	picture.draw_colored_polygon(PackedVector2Array([centre + Vector2(-12, 24), centre + Vector2(12, 24),
			centre + Vector2(0, 44)]), INK)
	picture.draw_style_box(style, box)
	picture.draw_circle(box.position + Vector2(24, 28), 8.0, TalkPrompt.DOT)
	_text_at(box.get_center() + Vector2(12, 0), text, 30, TalkPrompt.INK)


func _pic_talk(size: Vector2) -> void:
	_ground(size, size.y - 32.0)
	var xs := [size.x * 0.18, size.x * 0.5, size.x * 0.82]
	var words := [Texts.TALK_PROMPT, Texts.TALK_PROMPTS.hut, Texts.TALK_PROMPTS.dock]
	_child(Vector2(xs[0], size.y - 18))
	_chest(Vector2(xs[1], size.y - 14))
	# The dock: planks into the water.
	picture.draw_rect(Rect2(xs[2] - 50, size.y - 30, 100, 16), WOOD)
	picture.draw_rect(Rect2(xs[2] - 40, size.y - 14, 8, 14), WOOD)
	picture.draw_rect(Rect2(xs[2] + 32, size.y - 14, 8, 14), WOOD)
	for i in 3:
		_bubble(Vector2(xs[i], 50), words[i])


func _raft(centre: Vector2) -> void:
	for i in 4:
		picture.draw_rect(Rect2(centre + Vector2(-44 + i * 22, -10), Vector2(20, 20)), WOOD)
	picture.draw_line(centre + Vector2(0, -10), centre + Vector2(0, -60), WOOD, 4.0)
	picture.draw_colored_polygon(PackedVector2Array([centre + Vector2(3, -58), centre + Vector2(40, -20),
			centre + Vector2(3, -16)]), Color(0.98, 0.96, 0.9))


func _pic_sail(size: Vector2) -> void:
	_sea(size, size.y * 0.45)
	_island(Vector2(90, size.y * 0.55), 150.0)
	_hut(Vector2(70, size.y * 0.55))
	_island(Vector2(size.x - 90, size.y * 0.5), 150.0)
	_palm(Vector2(size.x - 80, size.y * 0.52))
	for i in 9:
		picture.draw_circle(Vector2(180 + i * 30, size.y * 0.78 - sin(i / 8.0 * PI) * 30.0), 4.0, Color(1, 1, 1, 0.9))
	_raft(Vector2(size.x / 2.0, size.y * 0.8))


func _move_button(rect: Rect2, word: String, form: String) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = MoveButton.COLOURS[form]
	style.set_corner_radius_all(16)
	style.border_color = MoveButton.INK
	style.set_border_width_all(3)
	picture.draw_style_box(style, rect)
	_text_at(rect.get_center() + Vector2(0, -16), word, 26, Color.WHITE, 6)
	_text_at(rect.get_center() + Vector2(0, 20), form, 28, Color.WHITE, 6)


func _pic_answer(size: Vector2) -> void:
	var paper := StyleBoxFlat.new()
	paper.bg_color = UiKit.PANEL_COLOR
	paper.border_color = UiKit.BORDER_COLOR
	paper.set_border_width_all(3)
	paper.set_corner_radius_all(12)
	picture.draw_style_box(paper, Rect2(40, 12, size.x - 80, 56))
	_text_at(Vector2(size.x / 2.0, 40), Texts.TUTORIAL_SAMPLE, 30, UiKit.TEXT_COLOR)
	var moves: Dictionary = Texts.MOVES[Texts.GAME_FISHING]
	_move_button(Rect2(size.x / 2.0 - 200, 82, 180, 80), moves.r, "r")
	_move_button(Rect2(size.x / 2.0 + 20, 82, 180, 80), moves.d, "d")


func _fish(centre: Vector2, color: Color) -> void:
	_ellipse(centre, Vector2(40, 20), color)
	picture.draw_colored_polygon(PackedVector2Array([centre + Vector2(34, 0), centre + Vector2(62, -18),
			centre + Vector2(62, 18)]), color)
	picture.draw_circle(centre + Vector2(-22, -4), 4.0, INK)


func _pic_help(size: Vector2) -> void:
	_sea(size, size.y * 0.5)
	_fish(Vector2(120, size.y * 0.75), Color(0.95, 0.6, 0.25))
	for i in 3:
		picture.draw_line(Vector2(195 + i * 12, size.y * 0.66 + i * 10), Vector2(225 + i * 12, size.y * 0.66 + i * 10),
				Color(1, 1, 1, 0.8), 3.0)
	# The help bubble with a little light bulb.
	var box := Rect2(size.x * 0.42, 22, size.x * 0.52, 70)
	var style := StyleBoxFlat.new()
	style.bg_color = UiKit.PANEL_COLOR
	style.border_color = UiKit.BORDER_COLOR
	style.set_border_width_all(3)
	style.set_corner_radius_all(16)
	picture.draw_style_box(style, box)
	var bulb := box.position + Vector2(36, 32)
	picture.draw_circle(bulb, 15.0, Color(1.0, 0.85, 0.2))
	picture.draw_rect(Rect2(bulb + Vector2(-7, 13), Vector2(14, 9)), Color(0.5, 0.5, 0.5))
	_text_at(box.get_center() + Vector2(24, 0), Texts.TUTORIAL_HELP_SAMPLE, 26, UiKit.TEXT_COLOR)


func _pic_coins(size: Vector2) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.05, 0.15, 0.25, 0.85)
	box.set_corner_radius_all(16)
	picture.draw_style_box(box, Rect2(size.x / 2.0 - 230, 22, 460, 126))
	var kinds := ["coin", "star", "today"]
	var numbers := ["+1", "+1", "1/12"]
	for i in 3:
		var x := size.x / 2.0 - 150 + i * 150
		HudStats.draw_icon(picture, kinds[i], Vector2(x - 26, 60), 20.0)
		var font := picture.get_theme_default_font()
		picture.draw_string(font, Vector2(x + 2, 72), numbers[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 32, Color.WHITE)
		_text_at(Vector2(x, 116), Texts.HUD_NAMES[kinds[i]], 24, Color.WHITE)


func _pic_lamps(size: Vector2) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.05, 0.15, 0.25, 0.85)
	box.set_corner_radius_all(16)
	picture.draw_style_box(box, Rect2(30, 22, 330, 126))
	var lamps := [[12, true, "vowel"], [5, false, "consonant"], [0, false, "wy"]]  # the HUD's order
	for i in 3:
		var c := Vector2(90 + i * 105, 70)
		HudStats.draw_lamp(picture, c, 26.0, lamps[i][0], 12, lamps[i][1])
		_text_at(c + Vector2(0, 52), Texts.LAMP_NAMES[lamps[i][2]], 20, Color.WHITE)
	# An arrow to the medal.
	picture.draw_colored_polygon(PackedVector2Array([Vector2(410, 64), Vector2(440, 85), Vector2(410, 106)]), RING)
	picture.draw_rect(Rect2(372, 77, 40, 16), RING)
	var medal := Vector2(size.x - 80, 96)
	picture.draw_colored_polygon(PackedVector2Array([medal + Vector2(-26, -70), medal + Vector2(-6, -70),
			medal + Vector2(6, -30), medal + Vector2(-10, -26)]), Color(0.2, 0.45, 0.8))
	picture.draw_colored_polygon(PackedVector2Array([medal + Vector2(26, -70), medal + Vector2(6, -70),
			medal + Vector2(-6, -30), medal + Vector2(10, -26)]), Color(0.85, 0.25, 0.25))
	picture.draw_circle(medal, 38.0, INK)
	picture.draw_circle(medal, 34.0, Color(1.0, 0.8, 0.2))
	HudStats.draw_icon(picture, "star", medal, 18.0)


func _pic_pause(size: Vector2) -> void:
	var c := Vector2(110, size.y / 2.0)
	picture.draw_circle(c, 46.0, PauseMenu.FILL)
	picture.draw_arc(c, 46.0, 0.0, TAU, 48, PauseMenu.RIM, 4.0, true)
	picture.draw_rect(Rect2(c + Vector2(-14, -18), Vector2(10, 36)), Color.WHITE)
	picture.draw_rect(Rect2(c + Vector2(4, -18), Vector2(10, 36)), Color.WHITE)
	picture.draw_colored_polygon(PackedVector2Array([Vector2(180, size.y / 2.0 - 16), Vector2(214, size.y / 2.0),
			Vector2(180, size.y / 2.0 + 16)]), RING)
	# The pause panel with its buttons.
	var panel := StyleBoxFlat.new()
	panel.bg_color = UiKit.PANEL_COLOR
	panel.border_color = UiKit.BORDER_COLOR
	panel.set_border_width_all(3)
	panel.set_corner_radius_all(12)
	var area := Rect2(240, 10, size.x - 270, size.y - 20)
	picture.draw_style_box(panel, area)
	var rows := [[Texts.PAUSE_RESUME, UiKit.GO_COLOR], [Texts.PAUSE_HOW_TO, Color(0.75, 0.55, 0.15, 1)],
			[Texts.PAUSE_TO_START, UiKit.BACK_COLOR]]
	for i in rows.size():
		var r := Rect2(area.position.x + 30, area.position.y + 12 + i * 44, area.size.x - 60, 36)
		var b := StyleBoxFlat.new()
		b.bg_color = rows[i][1]
		b.set_corner_radius_all(10)
		if i == 1:
			b.border_color = INK
			b.set_border_width_all(3)
		picture.draw_style_box(b, r)
		_text_at(r.get_center(), rows[i][0], 22, Color.WHITE, 4 if i == 1 else 0)
