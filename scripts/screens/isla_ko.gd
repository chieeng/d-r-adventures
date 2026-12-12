class_name IslaKo
extends Control
## Isla Ko, opened from the hut (REQ-103, SDD 2.2): bituin total, the eight decorations
## (earned, or how many bituin are still needed), the four shirt colours, the daily
## stamps and the catch journal. Bituin are never spent. A chosen shirt colour is
## saved and emitted so the home island can recolour the child.
## Decoration thresholds are read from the home island's Decorations node (metadata
## "bituin"), so the scene stays the one place they are set.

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

var _in_journal := false  ## the catch journal is showing (Balik goes back to the summary)
var decorations: Node  ## the home island's Decorations node

var _body: VBoxContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.35)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var rows := UiKit.centred_panel(self, Vector2(0.86, 0.9))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	top.add_child(UiKit.plank_title(Texts.ISLA_KO_TITLE))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(gap)
	var journal := UiKit.button(Texts.ISLA_KO_JOURNAL, UiKit.GO_COLOR, 200)
	journal.pressed.connect(_show_journal)
	top.add_child(journal)
	# One Balik for the whole card: from the catch journal it goes back to the summary,
	# from the summary it closes Isla Ko.
	var back := UiKit.button(Texts.BACK, UiKit.BACK_COLOR, 140)
	back.pressed.connect(func() -> void:
		if _in_journal:
			_show_summary()
		else:
			closed.emit())
	top.add_child(back)
	rows.add_child(top)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rows.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	scroll.add_child(_body)
	_show_summary()


func _clear() -> void:
	for child in _body.get_children():
		child.queue_free()


func _show_summary() -> void:
	_clear()
	_in_journal = false
	var bituin: int = Store.bituin()
	var profile: Dictionary = Store.current
	_body.add_child(UiKit.label(Texts.ISLA_KO_BITUIN % bituin, UiKit.TEXT_BIG, UiKit.TITLE_COLOR))

	_body.add_child(UiKit.label(Texts.ISLA_KO_DECORATIONS, UiKit.FONT_SIZE, UiKit.TITLE_COLOR))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	for item in _decoration_list():
		var earned: bool = bituin >= item.bituin
		var text: String = item.name
		if not earned:
			text += "  (" + Texts.ISLA_KO_NEEDS % (item.bituin - bituin) + ")"
		grid.add_child(UiKit.label(text, UiKit.TEXT_SMALL, UiKit.TEXT_COLOR if earned else Color(0.55, 0.5, 0.45)))
	_body.add_child(grid)

	_body.add_child(UiKit.label(Texts.ISLA_KO_SHIRTS, UiKit.FONT_SIZE, UiKit.TITLE_COLOR))
	var shirts := HBoxContainer.new()
	shirts.add_theme_constant_override("separation", 16)
	for i in SHIRTS.size():
		var shirt: Dictionary = SHIRTS[i]
		var open: bool = bituin >= shirt.bituin
		var label := Texts.SHIRT_WORN if int(profile.shirt) == i else ("" if open else Texts.BITUIN % shirt.bituin)
		var b := UiKit.button(label, shirt.color, 110)
		b.disabled = not open
		b.pressed.connect(_choose_shirt.bind(i))
		shirts.add_child(b)
	_body.add_child(shirts)

	var stamps: Array = profile.stamps
	_body.add_child(UiKit.label(Texts.ISLA_KO_STAMPS % stamps.size(), UiKit.FONT_SIZE, UiKit.TITLE_COLOR))
	if not stamps.is_empty():
		_body.add_child(UiKit.label(", ".join(PackedStringArray(stamps)), UiKit.TEXT_SMALL, UiKit.TEXT_COLOR, true))


func _show_journal() -> void:
	_clear()
	_in_journal = true
	var caught: Dictionary = Store.current.caught
	if caught.is_empty():
		_body.add_child(UiKit.label(Texts.JOURNAL_EMPTY, UiKit.FONT_SIZE, UiKit.TEXT_COLOR, true))
		return
	var by_id := {}
	for a: Dictionary in Store.areas:
		for item: Dictionary in Store.items_of(a.id):
			by_id[item.id] = item
	for id in caught:
		if by_id.has(id):
			var item: Dictionary = by_id[id]
			_body.add_child(UiKit.label("%s  (%d)" % [ItemBank.fill(item, item.answer), int(caught[id])], UiKit.TEXT_SMALL, UiKit.TEXT_COLOR, true))


func _choose_shirt(index: int) -> void:
	Store.current.shirt = index
	Store.notify_changed()
	shirt_chosen.emit(SHIRTS[index].color)
	_show_summary()


## [{name, bituin}] in threshold order, from the Decorations node.
func _decoration_list() -> Array:
	var list: Array = []
	if decorations:
		for child in decorations.get_children():
			if child.has_meta("bituin"):
				list.append({"name": DECORATION_NAMES.get(String(child.name), String(child.name)),
						"bituin": int(child.get_meta("bituin"))})
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.bituin < b.bituin)
	return list
