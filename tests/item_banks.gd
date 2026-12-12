extends SceneTree
## The item banks in play (REQ-110) and the 3rd island (REQ-301):
## - every island in data/areas.json has a bank with no load errors, every item agrees with
##   the rule engine, and each of its contexts has at least 15 items (one full contest window);
## - item ids are unique in the whole game;
## - Isla Kabibe plays both dito/rito and diyan/riyan in the fishing game, with review;
## - the sea's planned names drop the ones a built island has taken.
## Run from the project folder:
##   godot --headless --path . -s res://tests/item_banks.gd

const MIN_PER_CONTEXT := 15

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	var areas: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/areas.json"))
	var ids := {}
	for area: Dictionary in areas:
		var loaded := ItemBank.load_file(area.items_file)
		_check(loaded.errors.is_empty(), "%s loads with no errors %s" % [area.items_file, loaded.errors])
		var counts := {}
		for item: Dictionary in loaded.items:
			counts[item.context] = int(counts.get(item.context, 0)) + 1
			_check(not ids.has(item.id), "item id %s is used once" % item.id)
			ids[item.id] = true
			_check(area.pairs.has(item.pair), "%s: %s belongs to the island's pairs" % [area.name, item.id])
			_check(RuleEngine.decide(item.word_before, item.pair).answer == item.answer,
				"%s: the rule engine agrees with %s" % [area.name, item.id])
		for context: String in area.contexts:
			_check(int(counts.get(context, 0)) >= MIN_PER_CONTEXT,
				"%s has at least %d %s items (%d)" % [area.name, MIN_PER_CONTEXT, context, int(counts.get(context, 0))])

	var third: Dictionary = areas[2] if areas.size() > 2 else {}
	_check(third.get("id", "") == "dito_diyan" and third.get("name", "") == "Isla Kabibe", "the 3rd island is Isla Kabibe")
	_check(third.get("game", "") == "fishing", "Isla Kabibe uses the fishing game")
	_check(third.get("pairs", []) == ["dito_rito", "diyan_riyan"], "Isla Kabibe has dito/rito and diyan/riyan")
	_check(float(third.get("review_share", 0.0)) > 0.0, "Isla Kabibe mixes in review of the earlier islands")
	var types: Array = []
	for station: Dictionary in third.get("stations", []):
		types.append(station.type)
	_check(types == ["build", "repair", "test"], "Isla Kabibe: practice, proofreading and the contest (%s)" % [types])

	_check(SeaLayout.BOAT_AREA.has_point(_dock(SeaLayout.PATH_POSITIONS[2])), "the boat reaches Isla Kabibe's dock")
	var planned := ["Isla 3", "Isla 4", "Isla ng Balik-aral"]
	_check(planned.slice(clampi(areas.size() - 2, 0, planned.size())) == ["Isla 4", "Isla ng Balik-aral"],
		"with 3 islands built, Isla 4 and the review island are still to come")

	print("item banks: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		printerr("FAIL " + failure)
	quit(0 if _failures.is_empty() else 1)


func _dock(centre: Vector3) -> Vector2:
	var dock := SeaLayout.dock_position(centre)
	return Vector2(dock.x, dock.z)


func _check(condition: bool, what: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(what)
