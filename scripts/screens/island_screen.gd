class_name IslandScreen
extends Control
## Island hub placeholder (REQ-105). Lists the island's stations from data/areas.json
## in order: open (play next), passed, or locked with "Tapusin muna ang naunang lugar."
## Shows the island's contest lamps. Emits `station_chosen` or `to_sea`.
## Stubbed: villagers on a 3D island replace this list later; this screen keeps the
## learning path playable until then.

signal station_chosen(station_id: String)
signal to_sea

## Display names of the stations (teacher check).
const STATION_NAMES := {
	"pampang": "Pampang (pangingisda)",  # [Shore (fishing)]
	"palengke": "Palengke (pagsusuri)",  # [Market (proofreading)]
	"paligsahan": "Paligsahan",  # [Contest]
	"takbo": "Takbo (pagtakbo)",  # [Running]
	"laot": "Laot",  # [Open sea]
}

var area_id := ""

var _message: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color(0.55, 0.78, 0.6)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var stats := HudStats.new()
	stats.area_id = area_id
	add_child(stats)
	var area: Dictionary = Store.area(area_id)
	var rows := UiKit.panel_at(self, Rect2(0.03, 0.06, 0.6, 0.88))
	rows.add_child(UiKit.title(area.get("name", area_id)))
	var station_list: Array = area.get("stations", [])
	for station: Dictionary in station_list:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 16)
		var open: bool = Store.is_station_open(area_id, station.id)
		var passed: bool = Profile.station_state(Store.current, area_id, station.id).passed
		var b := UiKit.button(STATION_NAMES.get(station.id, station.id),
				UiKit.GO_COLOR if open else UiKit.LOCKED_COLOR, 380)
		b.pressed.connect(_choose.bind(station.id, open))
		line.add_child(b)
		var state := Texts.HUB_PASSED if passed else ("" if open else Texts.HUB_LOCKED)
		line.add_child(UiKit.label(state, 22))
		rows.add_child(line)
	for soon: String in StationTypes.COMING_SOON.get(area_id, []):  # greyed out, "Malapit na"
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 16)
		var b := UiKit.button(STATION_NAMES.get(soon, soon), UiKit.LOCKED_COLOR, 380)
		b.pressed.connect(func() -> void: _message.text = Texts.LAOT_SOON)
		line.add_child(b)
		line.add_child(UiKit.label(Texts.HUB_SOON, 22))
		rows.add_child(line)
	_message = UiKit.label("", 22, Color(0.7, 0.25, 0.15), true)
	rows.add_child(_message)
	var back := UiKit.button(Texts.HUB_TO_SEA, UiKit.BACK_COLOR, 260)
	back.pressed.connect(func() -> void: to_sea.emit())
	rows.add_child(back)


func show_message(text: String) -> void:
	_message.text = text


func _choose(station_id: String, open: bool) -> void:
	if not open:
		_message.text = Texts.STATION_LOCKED
		return
	station_chosen.emit(station_id)
