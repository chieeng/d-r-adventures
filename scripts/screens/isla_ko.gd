class_name IslaKo
extends Control
## Isla Ko, opened from the hut (REQ-103, SDD 2.2): bituin total, the eight decorations
## (a picture card each, green once earned, grey until then), the four shirt colours, the
## child in the chosen shirt, the daily stamps and the catch journal. Bituin are never
## spent. A chosen shirt colour is saved and emitted so the home island can recolour the
## child.
## Decoration thresholds are read from the home island's Decorations node (metadata
## "bituin"), so the scene stays the one place they are set. The card pictures and the
## portrait are the game's own models, drawn once each in a small SubViewport.

signal closed
signal shirt_chosen(color: Color)

## Shirt colours and the bituin each needs (REQ-103: 0, 10, 30 and 60).
const SHIRTS := [
	{"bituin": 0, "color": Color(0.95, 0.75, 0.2)},
	{"bituin": 10, "color": Color(0.25, 0.55, 0.9)},
	{"bituin": 30, "color": Color(0.3, 0.7, 0.35)},
	{"bituin": 60, "color": Color(0.85, 0.32, 0.26)},
]
## Node name in home_island.tscn -> Filipino name (teacher check).
const DECORATION_NAMES := {
	"FlowerPots": "Mga paso ng bulaklak",  # [Flower pots]
	"VegetableGarden": "Gulayan",  # [Vegetable garden]
	"WaterPump": "Poso",  # [Water pump]
	"BananaTrees": "Puno ng saging",  # [Banana trees]
	"Hammock": "Duyan",  # [Hammock]
	"NetRack": "Patuyuan ng lambat",  # [Net drying rack] (GDD 9.1)
	"ChickenCoop": "Kulungan ng manok",  # [Chicken coop]
	"KuboUpgrade": "Bagong balkonahe at banderitas",  # [New porch and banderitas] (GDD 9.1)
}
## Node name -> the model drawn on its card.
const DECORATION_MODELS := {
	"FlowerPots": "res://assets/models/deco_flower_pots.glb",
	"VegetableGarden": "res://assets/models/deco_vegetable_garden.glb",
	"WaterPump": "res://assets/models/deco_water_pump.glb",
	"BananaTrees": "res://assets/models/deco_banana_trees.glb",
	"Hammock": "res://assets/models/deco_hammock.glb",
	"NetRack": "res://assets/models/deco_net_rack.glb",
	"ChickenCoop": "res://assets/models/deco_chicken_coop.glb",
	"KuboUpgrade": "res://assets/models/deco_kubo_upgrade.glb",
}
const PERSON := preload("res://scenes/world/props/person.tscn")

const BOX_COLOR := Color(1, 0.98, 0.92)
const BOX_RIM := Color(0.85, 0.72, 0.52)
const EARNED_COLOR := Color(0.86, 0.95, 0.76)
const EARNED_RIM := Color(0.5, 0.76, 0.4)
const LOCKED_CARD := Color(0.88, 0.87, 0.85)
const LOCKED_RIM := Color(0.68, 0.66, 0.63)
const GOLD := Color(1.0, 0.82, 0.2)
const SKY := Color(0.8, 0.9, 0.98)
const CHIP_COLOR := Color(0.99, 0.92, 0.78)
const CARD_WIDTH := 166.0  ## a decoration card; about six show at once
const STAMP_ROWS := 2.4  ## rows of stamp chips in view; the next row peeks in, so it slides

var _in_journal := false  ## the catch journal is showing (Balik goes back to the summary)
var decorations: Node  ## the home island's Decorations node

var _body: VBoxContainer
var _scroll: ScrollContainer
var _panel: PanelContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.35)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	# Palm leaves peeking out from behind the card's corners (added first, so the card
	# covers their stems).
	var leaves := Control.new()
	leaves.name = "Leaves"
	leaves.mouse_filter = Control.MOUSE_FILTER_IGNORE
	leaves.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	leaves.draw.connect(_draw_leaves.bind(leaves))
	add_child(leaves)
	var rows := UiKit.panel_at(self, Rect2(0.07, 0.055, 0.86, 0.92))
	_panel = rows.get_parent()
	rows.add_theme_constant_override("separation", 8)
	_panel.resized.connect(leaves.queue_redraw)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	top.add_child(_title_plank())
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(gap)
	var journal := UiKit.button(Texts.ISLA_KO_JOURNAL, UiKit.GO_COLOR, 250)
	journal.name = "Journal"
	UiKit.add_icon(journal, "book")
	journal.pressed.connect(_show_journal)
	top.add_child(journal)
	# One Balik for the whole card: from the catch journal it goes back to the summary,
	# from the summary it closes Isla Ko.
	var back := UiKit.button(Texts.BACK, UiKit.BACK_COLOR, 160)
	back.name = "Back"
	UiKit.add_icon(back, "back")
	back.pressed.connect(func() -> void:
		if _in_journal:
			_show_summary()
		else:
			closed.emit())
	top.add_child(back)
	rows.add_child(top)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rows.add_child(_scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	_scroll.add_child(_body)
	_show_summary()


func _clear() -> void:
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()


func _show_summary() -> void:
	_clear()
	_in_journal = false
	var bituin: int = Store.bituin()
	var profile: Dictionary = Store.current

	var star_row := HBoxContainer.new()
	star_row.add_child(_bituin_pill(bituin))
	_body.add_child(star_row)

	# Mga Palamuti: one picture card per decoration, green once earned.
	var deco_box := _box("Decorations")
	var deco_rows: VBoxContainer = deco_box.get_child(0)
	deco_rows.add_child(_section_plank("gift", Texts.ISLA_KO_DECORATIONS))
	# About six cards fit; the row slides sideways for the rest (the next one peeks in).
	var slide := ScrollContainer.new()
	slide.name = "Slide"
	slide.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	slide.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	var cards := HBoxContainer.new()
	cards.name = "Cards"
	cards.add_theme_constant_override("separation", 8)
	for item in _decoration_list():
		cards.add_child(_decoration_card(item, bituin >= item.bituin))
	slide.add_child(cards)
	slide.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var slide_row := HBoxContainer.new()
	slide_row.add_theme_constant_override("separation", 8)
	slide_row.add_child(slide)
	slide_row.add_child(_slide_arrow(slide))
	deco_rows.add_child(slide_row)
	_body.add_child(deco_box)

	# Kulay ng damit | the child in that shirt | Mga Selyo.
	var bottom := HBoxContainer.new()
	bottom.name = "Bottom"
	bottom.add_theme_constant_override("separation", 12)
	_body.add_child(bottom)

	var shirt_box := _box("Shirts")
	var shirt_rows: VBoxContainer = shirt_box.get_child(0)
	shirt_rows.add_child(_section_plank("shirt", Texts.ISLA_KO_SHIRTS))
	var swatches := HBoxContainer.new()
	swatches.name = "Swatches"
	swatches.alignment = BoxContainer.ALIGNMENT_CENTER
	swatches.add_theme_constant_override("separation", 12)
	var worn := clampi(int(profile.shirt), 0, SHIRTS.size() - 1)
	for i in SHIRTS.size():
		swatches.add_child(_swatch(i, bituin >= int(SHIRTS[i].bituin), i == worn))
	shirt_rows.add_child(swatches)
	bottom.add_child(shirt_box)

	bottom.add_child(_portrait(SHIRTS[worn].color))

	var stamps: Array = profile.stamps
	var stamp_box := _box("Stamps")
	stamp_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var stamp_rows: VBoxContainer = stamp_box.get_child(0)
	stamp_rows.add_child(_section_plank("calendar", Texts.ISLA_KO_STAMPS, stamps.size()))
	if not stamps.is_empty():
		var chips_scroll := ScrollContainer.new()
		chips_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		chips_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		chips_scroll.custom_minimum_size.y = STAMP_ROWS * 53 - 8
		var chips := GridContainer.new()
		chips.name = "Chips"
		chips.columns = 2
		chips.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chips.add_theme_constant_override("h_separation", 8)
		chips.add_theme_constant_override("v_separation", 8)
		for day in stamps:
			chips.add_child(_stamp_chip(String(day)))
		chips_scroll.add_child(chips)
		stamp_rows.add_child(chips_scroll)
	bottom.add_child(stamp_box)


func _show_journal() -> void:
	_clear()
	_in_journal = true
	var box := _box("Journal")
	var lines: VBoxContainer = box.get_child(0)
	lines.add_child(_section_plank("book", Texts.ISLA_KO_JOURNAL))
	_body.add_child(box)
	var caught: Dictionary = Store.current.caught
	if caught.is_empty():
		lines.add_child(UiKit.label(Texts.JOURNAL_EMPTY, UiKit.FONT_SIZE, UiKit.TEXT_COLOR, true))
		return
	var by_id := {}
	for a: Dictionary in Store.areas:
		for item: Dictionary in Store.items_of(a.id):
			by_id[item.id] = item
	for id in caught:
		if by_id.has(id):
			var item: Dictionary = by_id[id]
			lines.add_child(UiKit.label("%s  (%d)" % [ItemBank.fill(item, item.answer), int(caught[id])], UiKit.TEXT_SMALL, UiKit.TEXT_COLOR, true))


func _choose_shirt(index: int) -> void:
	Store.current.shirt = index
	Store.notify_changed()
	shirt_chosen.emit(SHIRTS[index].color)
	_show_summary()


## [{node, name, bituin}] in threshold order, from the Decorations node.
func _decoration_list() -> Array:
	var list: Array = []
	if decorations:
		for child in decorations.get_children():
			if child.has_meta("bituin"):
				list.append({"node": String(child.name),
						"name": DECORATION_NAMES.get(String(child.name), String(child.name)),
						"bituin": int(child.get_meta("bituin"))})
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.bituin < b.bituin)
	return list


# --- the pieces of the card ---


## A light inner box with a tan rim; its first child is a VBox for the rows.
func _box(box_name: String) -> PanelContainer:
	var box := PanelContainer.new()
	box.name = box_name
	box.add_theme_stylebox_override("panel", _flat(BOX_COLOR, BOX_RIM, 3, 16, 12))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	box.add_child(rows)
	return box


static func _flat(bg: Color, rim: Color, width: int, radius: int, margin: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = rim
	style.set_border_width_all(width)
	style.border_width_bottom = width + 2
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin
	style.content_margin_right = margin
	style.content_margin_top = margin * 0.75
	style.content_margin_bottom = margin * 0.75
	return style


## "Isla Ko" on a big wooden plank that rides over the card's top rim, with a gumamela
## flower at its left end.
func _title_plank() -> Control:
	var title := Control.new()
	title.name = "Title"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var px := 46
	var font := get_theme_default_font()
	var text_w := font.get_string_size(Texts.ISLA_KO_TITLE, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	title.custom_minimum_size = Vector2(text_w + 120, 64)
	title.draw.connect(func() -> void:
		var plank := Rect2(Vector2(26, -34), Vector2(text_w + 86, 84))
		var wood := StyleBoxFlat.new()
		wood.bg_color = Color(0.62, 0.36, 0.16)
		wood.border_color = UiKit.WOOD_DARK
		wood.set_border_width_all(4)
		wood.border_width_bottom = 9
		wood.set_corner_radius_all(16)
		wood.shadow_color = Color(0, 0, 0, 0.25)
		wood.shadow_size = 6
		wood.shadow_offset = Vector2(0, 4)
		title.draw_style_box(wood, plank)
		for k in 3:  # wood grain
			var y := plank.position.y + 18 + k * 20
			title.draw_line(Vector2(plank.position.x + 50, y), Vector2(plank.end.x - 14, y + 3), Color(0.5, 0.27, 0.1, 0.5), 2.0)
		var baseline := Vector2(plank.position.x + 50, plank.position.y + 40 + px * 0.36)
		title.draw_string_outline(font, baseline, Texts.ISLA_KO_TITLE, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 10, UiKit.WOOD_DARK)
		title.draw_string(font, baseline, Texts.ISLA_KO_TITLE, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(1, 0.97, 0.88))
		_draw_icon(title, "flower", Vector2(24, plank.get_center().y), 26.0))
	return title


## A dark wooden pill: a big star, "Bituin mo:" and the number in gold.
func _bituin_pill(bituin: int) -> Control:
	var pill := Control.new()
	pill.name = "BituinPill"
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var parts := Texts.ISLA_KO_BITUIN.split("%d")
	var words := parts[0].strip_edges()
	var number := str(bituin)
	var font := get_theme_default_font()
	var words_w := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.TEXT_BODY + 2).x
	var number_w := font.get_string_size(number, HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.TEXT_TITLE + 4).x
	pill.custom_minimum_size = Vector2(76 + words_w + 12 + number_w + 30, 54)
	pill.draw.connect(func() -> void:
		var body := Rect2(Vector2(22, 4), Vector2(pill.size.x - 22, 46))
		var wood := StyleBoxFlat.new()
		wood.bg_color = Color(0.5, 0.29, 0.13)
		wood.border_color = UiKit.WOOD_DARK
		wood.set_border_width_all(3)
		wood.border_width_bottom = 6
		wood.set_corner_radius_all(23)
		pill.draw_style_box(wood, body)
		_draw_icon(pill, "star", Vector2(30, 27), 27.0)
		var x := 70.0
		pill.draw_string(font, Vector2(x, 37), words, HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.TEXT_BODY + 2, Color(1, 0.97, 0.88))
		x += words_w + 12
		pill.draw_string_outline(font, Vector2(x, 40), number, HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.TEXT_TITLE + 4, 8, UiKit.WOOD_DARK)
		pill.draw_string(font, Vector2(x, 40), number, HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.TEXT_TITLE + 4, GOLD))
	return pill


## A small wooden plank with a picture and a section name; `count` >= 0 adds a gold
## number after the words (the text then has "%d" in it).
func _section_plank(icon: String, text: String, count := -1) -> Control:
	var row := HBoxContainer.new()
	row.name = "Section"
	var plank := PanelContainer.new()
	plank.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wood := StyleBoxFlat.new()
	wood.bg_color = Color(0.58, 0.34, 0.15)
	wood.border_color = UiKit.WOOD_DARK
	wood.set_border_width_all(3)
	wood.border_width_bottom = 5
	wood.set_corner_radius_all(12)
	wood.content_margin_left = 52
	wood.content_margin_right = 18
	wood.content_margin_top = 0
	wood.content_margin_bottom = 3
	plank.add_theme_stylebox_override("panel", wood)
	var words := HBoxContainer.new()
	words.add_theme_constant_override("separation", 8)
	var light := Color(1, 0.97, 0.88)
	if count >= 0:
		words.add_child(_outlined(text.split("%d")[0].strip_edges(), UiKit.TEXT_BODY, light))
		words.add_child(_outlined(str(count), UiKit.TEXT_BODY + 4, GOLD))
	else:
		words.add_child(_outlined(text, UiKit.TEXT_BODY, light))
	plank.add_child(words)
	plank.draw.connect(func() -> void: _draw_icon(plank, icon, Vector2(28, plank.size.y / 2.0 - 1), 17.0))
	row.add_child(plank)
	return row


static func _outlined(text: String, size: int, color: Color) -> Label:
	var l := UiKit.label(text, size, color)
	l.add_theme_color_override("font_outline_color", UiKit.WOOD_DARK)
	l.add_theme_constant_override("outline_size", 6)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


## A round blue arrow beside the cards: slides them to the end, then back to the start.
func _slide_arrow(slide: ScrollContainer) -> Button:
	var arrow := Button.new()
	arrow.name = "More"
	arrow.custom_minimum_size = Vector2(52, 52)
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UiKit.style_button(arrow, UiKit.ROUND_COLOR, 26)
	arrow.pressed.connect(func() -> void:
		Sfx.play(arrow, "tap")
		var bar := slide.get_h_scroll_bar()
		var to_end := slide.scroll_horizontal < int(bar.max_value - bar.page) - 4
		create_tween().tween_property(slide, "scroll_horizontal", int(bar.max_value) if to_end else 0, 0.35)\
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT))
	var art := Control.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.draw.connect(func() -> void:
		var bar := slide.get_h_scroll_bar()
		var back := slide.scroll_horizontal >= int(bar.max_value - bar.page) - 4 and bar.max_value > bar.page
		var c := Vector2(art.size.x / 2.0, art.size.y / 2.0 - 2.0)
		var s := -1.0 if back else 1.0
		art.draw_polyline(PackedVector2Array([c + Vector2(-6 * s, -11), c + Vector2(6 * s, 0), c + Vector2(-6 * s, 11)]),
				Color.WHITE, 6.0, true))
	slide.get_h_scroll_bar().value_changed.connect(func(_v: float) -> void: art.queue_redraw())
	arrow.add_child(art)
	return arrow


## One decoration: its model's picture over its name, green once earned, grey before.
func _decoration_card(item: Dictionary, earned: bool) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = item.node
	card.custom_minimum_size = Vector2(CARD_WIDTH, 0)
	card.set_meta("earned", earned)
	var style := _flat(EARNED_COLOR if earned else LOCKED_CARD, EARNED_RIM if earned else LOCKED_RIM, 3, 14, 6)
	card.add_theme_stylebox_override("panel", style)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 2)
	card.add_child(rows)
	var picture := _model_picture(DECORATION_MODELS.get(item.node, ""), Vector2i(260, 160), false)
	picture.custom_minimum_size = Vector2(0, 80)
	if not earned:
		picture.modulate = Color(0.75, 0.75, 0.75, 0.55)
	rows.add_child(picture)
	var name_label := UiKit.label(item.name, UiKit.TEXT_SMALL, UiKit.TEXT_COLOR if earned else Color(0.45, 0.42, 0.38))
	name_label.name = "Name"
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.custom_minimum_size = Vector2(CARD_WIDTH - 12, 88)  # up to three lines; every card as tall
	name_label.add_theme_constant_override("line_spacing", -8)
	rows.add_child(name_label)
	return card


## One shirt colour: a big square swatch (a check on the one worn, a padlock while it
## still needs bituin) over its colour name.
func _swatch(index: int, open: bool, worn: bool) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	var color: Color = SHIRTS[index].color
	var b := UiKit.button("", color, 88)
	b.name = "Shirt%d" % index
	b.custom_minimum_size = Vector2(88, 72)
	b.disabled = not open
	b.set_meta("worn", worn)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var style := UiKit.game_style(color if open else color.lerp(UiKit.LOCKED_COLOR, 0.7), state, 16)
		if worn:
			style.border_color = UiKit.FOCUS_COLOR
			style.set_border_width_all(5)
			style.border_width_bottom = 8
			style.shadow_color = Color(1, 0.86, 0.3, 0.7)
			style.shadow_size = 6
		b.add_theme_stylebox_override(state, style)
	b.pressed.connect(_choose_shirt.bind(index))
	var art := Control.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.draw.connect(func() -> void:
		var c := Vector2(art.size.x / 2.0, art.size.y / 2.0 - 2.0)
		if worn:
			_draw_icon(art, "check", c, 20.0)
		elif not open:
			_draw_icon(art, "lock", c, 15.0))
	b.add_child(art)
	column.add_child(b)
	var caption := UiKit.label(Texts.SHIRT_NAMES[index], UiKit.TEXT_SMALL, UiKit.TEXT_COLOR)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(caption)
	return column


## The child, wearing the chosen shirt, in a round sky window with leaves below.
func _portrait(shirt: Color) -> Control:
	var frame := Control.new()
	frame.name = "Portrait"
	frame.custom_minimum_size = Vector2(190, 190)
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.draw.connect(func() -> void:
		var c := frame.size / 2.0
		frame.draw_circle(c, 92.0, Color(1, 1, 1))
		frame.draw_circle(c, 86.0, SKY))
	var view := _model_picture("person", Vector2i(360, 360), true, shirt)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_child(view)
	var front := Control.new()
	front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	front.draw.connect(func() -> void:
		var c := front.size / 2.0
		for side: float in [-1.0, 1.0]:  # leaves at the bottom corners
			for k in 2:
				UiKit.draw_frond(front, c + Vector2(side * 78, 94), -PI / 2.0 + side * (0.45 + k * 0.5), 58.0 - k * 10.0, side * 0.3)
		UiKit.draw_sparkles(front, c + Vector2(-78, -20), 26.0))
	frame.add_child(front)
	return frame


## One stamp day on a small cream chip with a calendar.
func _stamp_chip(day: String) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := _flat(CHIP_COLOR, BOX_RIM, 2, 10, 6)
	style.content_margin_left = 36
	style.content_margin_right = 4
	chip.add_theme_stylebox_override("panel", style)
	var words := UiKit.label(day, UiKit.TEXT_SMALL, UiKit.TITLE_COLOR.darkened(0.2))
	chip.add_child(words)
	chip.draw.connect(func() -> void: _draw_icon(chip, "calendar_ink", Vector2(20, chip.size.y / 2.0), 11.0))
	return chip


## A picture of a model, drawn once in its own small world: a decoration (`path`, seen
## from the front and a little above) or, for "person", the child from the waist up in
## `shirt`.
func _model_picture(path: String, pixels: Vector2i, person: bool, shirt := Color.WHITE) -> TextureRect:
	var picture := TextureRect.new()
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var model: Node3D
	if person:
		model = PERSON.instantiate()
		model.shirt_color = shirt
	elif ResourceLoader.exists(path):
		model = (load(path) as PackedScene).instantiate()
	if model == null:
		return picture
	var view := SubViewport.new()
	view.size = pixels
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	# Decorations hold still, so one drawing is enough; the child keeps breathing.
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if person else SubViewport.UPDATE_ONCE
	picture.add_child(view)
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.55
	world.environment = env
	view.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50), deg_to_rad(30), 0)
	sun.light_energy = 1.1
	view.add_child(sun)
	view.add_child(model)
	for shadow in model.find_children("BlobShadow*", "", true, false):
		shadow.queue_free()
	var camera := Camera3D.new()
	camera.fov = 30
	view.add_child(camera)
	var box := _bounds(model)
	if person:
		if model.has_method("play"):
			model.play("idle")
		# Head and shoulders: the top 45% of the body, seen straight on.
		var top := box.end.y
		var height := box.size.y * 0.5
		var centre := Vector3(box.get_center().x, top - height * 0.48, box.get_center().z)
		camera.look_at_from_position(centre + Vector3(0, height * 0.1, height / (2.0 * tan(deg_to_rad(15))) * 1.05), centre)
	else:
		# Seen from the front, 25 degrees above; the camera's view just holds the model.
		var tilt := deg_to_rad(25)
		var tall := box.size.y * cos(tilt) + box.size.z * sin(tilt)
		var wide := box.size.x / (float(pixels.x) / pixels.y)
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = maxf(tall, wide) * 1.08
		var dir := Vector3(0, sin(tilt), cos(tilt))
		camera.look_at_from_position(box.get_center() + dir * (box.size.length() + 5.0), box.get_center())
	picture.texture = view.get_texture()
	return picture


## The model's size, from all its meshes.
static func _bounds(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if not mesh.visible or mesh.mesh == null or mesh.name.begins_with("BlobShadow"):
			continue
		var local := _transform_to(model, mesh) * mesh.get_aabb()
		box = local if first else box.merge(local)
		first = false
	return box


## A node's transform relative to `root` (works before either is in the tree).
static func _transform_to(root: Node3D, node: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


## Leaves at the card's four corners, behind it.
func _draw_leaves(canvas: Control) -> void:
	if _panel == null:
		return
	var r := _panel.get_rect()
	var corners := [
		[r.position + Vector2(18, 26), [-2.6, -2.0, -1.5]],
		[Vector2(r.end.x - 18, r.position.y + 26), [-0.55, -1.0, 0.0]],
		[Vector2(r.position.x + 18, r.end.y - 20), [2.6, 2.1, 3.0]],
		[r.end - Vector2(18, 20), [0.5, 1.0, 0.05]],
	]
	for corner: Array in corners:
		for angle: float in corner[1]:
			UiKit.draw_frond(canvas, corner[0], angle, 70.0, 0.15)


## Isla Ko's own small pictures: flower, star, gift, shirt, calendar, check, lock; any
## other kind is one of UiKit's button pictures.
func _draw_icon(canvas: CanvasItem, kind: String, c: Vector2, r: float) -> void:
	var white := Color.WHITE
	var ink := UiKit.WOOD_DARK
	match kind:
		"flower":  # a red gumamela with a yellow middle
			for k in 5:
				var dir := Vector2.from_angle(-PI / 2.0 + k * TAU / 5.0)
				canvas.draw_circle(c + dir * r * 0.55, r * 0.5, Color(0.86, 0.2, 0.25))
			for k in 5:
				var dir := Vector2.from_angle(-PI / 2.0 + k * TAU / 5.0)
				canvas.draw_circle(c + dir * r * 0.5, r * 0.36, Color(0.95, 0.35, 0.38))
			canvas.draw_circle(c, r * 0.28, Color(0.75, 0.12, 0.2))
			canvas.draw_line(c, c + Vector2(r * 0.35, -r * 0.45), GOLD, 3.0)
			canvas.draw_circle(c + Vector2(r * 0.38, -r * 0.48), r * 0.1, GOLD)
		"star":
			var points := PackedVector2Array()
			for k in 10:
				var reach := r if k % 2 == 0 else r * 0.48
				points.append(c + Vector2.from_angle(-PI / 2.0 + k * PI / 5.0) * reach)
			var rim := PackedVector2Array(points)
			rim.append(points[0])
			canvas.draw_colored_polygon(points, GOLD)
			canvas.draw_polyline(rim, Color(0.7, 0.42, 0.05), 3.0, true)
			canvas.draw_circle(c + Vector2(-r * 0.2, -r * 0.2), r * 0.12, Color(1, 1, 0.85))
		"gift":
			var box := Rect2(c + Vector2(-r * 0.85, -r * 0.35), Vector2(r * 1.7, r * 1.25))
			canvas.draw_rect(box, Color(0.9, 0.3, 0.3))
			canvas.draw_rect(Rect2(c + Vector2(-r, -r * 0.7), Vector2(r * 2, r * 0.45)), Color(0.95, 0.4, 0.38))
			canvas.draw_rect(Rect2(c + Vector2(-r * 0.15, -r * 0.7), Vector2(r * 0.3, r * 1.6)), GOLD)
			canvas.draw_circle(c + Vector2(-r * 0.32, -r * 0.85), r * 0.22, GOLD)
			canvas.draw_circle(c + Vector2(r * 0.32, -r * 0.85), r * 0.22, GOLD)
		"shirt":
			var blue := Color(0.45, 0.7, 0.95)
			canvas.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.4, -r * 0.8), c + Vector2(-r, -r * 0.45),
					c + Vector2(-r * 0.75, r * 0.0), c + Vector2(-r * 0.5, -r * 0.15), c + Vector2(-r * 0.5, r * 0.85),
					c + Vector2(r * 0.5, r * 0.85), c + Vector2(r * 0.5, -r * 0.15), c + Vector2(r * 0.75, 0),
					c + Vector2(r, -r * 0.45), c + Vector2(r * 0.4, -r * 0.8)]), blue)
			canvas.draw_arc(c + Vector2(0, -r * 0.8), r * 0.3, 0, PI, 8, Color(0.25, 0.45, 0.75), 3.0)
		"calendar", "calendar_ink":
			var body := Color.WHITE if kind == "calendar" else Color(1, 0.98, 0.94)
			var top := Color(0.85, 0.25, 0.22) if kind == "calendar" else Color(0.6, 0.35, 0.15)
			canvas.draw_rect(Rect2(c + Vector2(-r, -r * 0.75), Vector2(r * 2, r * 1.75)), body)
			canvas.draw_rect(Rect2(c + Vector2(-r, -r * 0.75), Vector2(r * 2, r * 0.55)), top)
			canvas.draw_rect(Rect2(c + Vector2(-r, -r * 0.75), Vector2(r * 2, r * 1.75)), top, false, 2.0)
			for row in 2:
				for col in 3:
					canvas.draw_rect(Rect2(c + Vector2(-r * 0.7 + col * r * 0.55, r * 0.0 + row * r * 0.45), Vector2(r * 0.3, r * 0.28)), top)
			canvas.draw_line(c + Vector2(-r * 0.5, -r), c + Vector2(-r * 0.5, -r * 0.5), ink, 3.0)
			canvas.draw_line(c + Vector2(r * 0.5, -r), c + Vector2(r * 0.5, -r * 0.5), ink, 3.0)
		"check":
			var tick := PackedVector2Array([c + Vector2(-r * 0.75, 0), c + Vector2(-r * 0.2, r * 0.55), c + Vector2(r * 0.8, -r * 0.6)])
			canvas.draw_polyline(tick, Color(0.55, 0.38, 0.05, 0.6), r * 0.5, true)
			canvas.draw_polyline(tick, white, r * 0.36, true)
		"lock":
			canvas.draw_arc(c + Vector2(0, -r * 0.25), r * 0.55, PI, TAU, 12, white, r * 0.25)
			canvas.draw_rect(Rect2(c + Vector2(-r * 0.85, -r * 0.25), Vector2(r * 1.7, r * 1.3)), white)
			canvas.draw_circle(c + Vector2(0, r * 0.3), r * 0.2, Color(0.5, 0.5, 0.5))
		_:  # the button pictures (book, ...)
			UiKit.draw_picture(canvas, kind, c, r)
