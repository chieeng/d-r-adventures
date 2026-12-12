extends Node
## Learning path, item banks and learner profiles (SDD 2: Services). Autoload "Store".
## Loads data/areas.json and the item banks, keeps every profile in
## user://profiles.json, and saves after every answer and station event (REQ-508).
##
## Screens use it like this:
##   Store.sign_in("ANA-04", 4)                  # start screen (REQ-101)
##   var trainer := Store.make_trainer("din_rin", "pampang")
##   var shown := trainer.next_round()
##   var result := Store.answer(trainer, "rin", time_ms)   # checks, logs, saves
##   Store.bituin()                              # decorations, HUD

signal profile_changed  ## a learner signed in
signal rewards_changed(coins: int, bituin: int)  ## after a first-attempt correct answer
signal area_unlocked(area_id: String)

const AREAS_PATH := "res://data/areas.json"
const PROFILES_PATH := "user://profiles.json"

var areas_path := AREAS_PATH
var profiles_path := PROFILES_PATH  ## tests point this at their own file
var areas: Array = []               ## data/areas.json, in learning-path order
var profiles: Dictionary = {}       ## code -> profile
var last_code := ""
var current: Dictionary = {}        ## the signed-in profile; {} before sign-in
var attempt_log: Node               ## the AttemptLog autoload; tests may swap it

var _banks: Dictionary = {}         ## items_file -> valid items


func _ready() -> void:
	attempt_log = get_node_or_null("/root/AttemptLog")
	load_areas()
	load_profiles()


# --- learning path and items (REQ-105, REQ-110, REQ-204) ---

func load_areas() -> void:
	areas = []
	var data = _read_json(areas_path)
	if data is Array:
		areas = data
	else:
		push_warning("Store: %s must be a JSON array of islands" % areas_path)


func area(area_id: String) -> Dictionary:
	for a: Dictionary in areas:
		if a.id == area_id:
			return a
	return {}


## The island after `area_id` in the learning path, or "".
func next_area(area_id: String) -> String:
	for i in areas.size() - 1:
		if areas[i].id == area_id:
			return areas[i + 1].id
	return ""


## Valid items of one island's bank; problems are reported as warnings (REQ-110).
func items_of(area_id: String) -> Array:
	var a := area(area_id)
	var path: String = a.get("items_file", "")
	if path.is_empty():
		return []
	if not _banks.has(path):
		var loaded := ItemBank.load_file(path)
		for error in loaded.errors:
			push_warning("Item bank: " + error)
		_banks[path] = loaded.items
	return _banks[path]


## {items: this island's items, review: every earlier island's items} (REQ-204).
func items_for(area_id: String) -> Dictionary:
	var review: Array = []
	for a: Dictionary in areas:
		if a.id == area_id:
			break
		review.append_array(items_of(a.id))
	return {"items": items_of(area_id), "review": review}


# --- profiles (REQ-101, REQ-506, REQ-508) ---

func load_profiles() -> void:
	profiles = {}
	last_code = ""
	var data = _read_json(profiles_path) if FileAccess.file_exists(profiles_path) else null
	if data is Dictionary:
		profiles = data.get("profiles", {})
		last_code = data.get("last_code", "")
	for code in profiles:
		_fix_numbers(profiles[code])
		Profile.ensure_areas(profiles[code], areas)


## Codes saved on this device, for the start screen's buttons.
func saved_codes() -> Array[String]:
	var codes: Array[String] = []
	for code in profiles:
		codes.append(code)
	codes.sort()
	return codes


## Signs in with a new or saved code. Returns {ok, error, profile}; `error` is a
## Filipino line for the screen. Starts a logged session (sessions.csv) and saves.
func sign_in(typed_code: String, grade: int = 4) -> Dictionary:
	var code := Profile.clean_code(typed_code)
	if not Profile.is_valid_code(code):
		return {"ok": false, "error": Texts.CODE_TOO_SHORT, "profile": {}}
	if not profiles.has(code):
		profiles[code] = Profile.create(code, grade, areas)
	current = profiles[code]
	current.sessions = int(current.sessions) + 1
	last_code = code
	if attempt_log:
		attempt_log.start_session(current)
	save()
	profile_changed.emit()
	return {"ok": true, "error": "", "profile": current}


func is_signed_in() -> bool:
	return not current.is_empty()


## Writes every profile to profiles.json through a temporary file, so a crash while
## writing never leaves a half-written save. Returns true on success.
func save() -> bool:
	var data := {"version": Profile.VERSION, "last_code": last_code, "profiles": profiles}
	var temp_path := profiles_path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		push_warning("Store: cannot write %s (%s)" % [temp_path, error_string(FileAccess.get_open_error())])
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	var error := DirAccess.rename_absolute(temp_path, profiles_path)
	if error != OK:
		push_warning("Store: cannot replace %s (%s)" % [profiles_path, error_string(error)])
		return false
	return true


# --- what the HUD and the islands read ---

## Lifetime bituin of the signed-in learner (0 before sign-in). Decorations use this.
func bituin() -> int:
	return int(current.get("bituin", 0))


func coins() -> int:
	return int(current.get("coins", 0))


## Isla Bukal is open from the start; each next island opens with the medal of the one
## before it (IslandLock). TEST codes and the debug setting open them all.
func is_area_open(area_id: String) -> bool:
	return IslandLock.is_open(current, area_id)


## Stations open in order: the first one, or any whose previous station is passed.
func is_station_open(area_id: String, station_id: String) -> bool:
	if not is_area_open(area_id):
		return false
	if Profile.is_tester(current):
		return true
	var stations: Array = area(area_id).get("stations", [])
	for i in stations.size():
		if stations[i].id == station_id:
			return i == 0 or Profile.station_state(current, area_id, stations[i - 1].id).passed
	return false


## Contest lamps of one island: {context: {count, correct, size, needed, passed}}.
func gate_status(area_id: String) -> Dictionary:
	var status := {}
	if not is_area_open(area_id):
		return status
	for context: String in area(area_id).get("contexts", []):
		status[context] = Mastery.progress(Profile.context_window(current, area_id, context))
	return status


## The island the learner is working on: the first open island without its medal
## (or the last open one when every open island is won). "" before sign-in.
func target_area() -> String:
	var last := ""
	for a: Dictionary in areas:
		if is_area_open(a.id):
			last = a.id
			if not current.areas[a.id].mastered:
				return a.id
	return last


## Adds coins picked up in a game (the coins on Isla Loro's road), saves and tells the HUD.
## Nothing before sign-in.
func add_coins(amount: int) -> void:
	if not is_signed_in() or amount <= 0:
		return
	current.coins = coins() + amount
	notify_changed()


## Signals the HUD after a change made outside Store.answer (boat, shirt).
func notify_changed() -> void:
	save()
	rewards_changed.emit(coins(), bituin())


# --- playing a station ---

## A Trainer for one station of the signed-in learner, or null if it is not open.
func make_trainer(area_id: String, station_id: String) -> Trainer:
	if not is_station_open(area_id, station_id):
		return null
	var found := items_for(area_id)
	current.last_area = area_id
	return Trainer.new(current, area(area_id), station_id, found.items, found.review, next_area(area_id))


## Checks an answer, logs it (REQ-501), saves (REQ-508) and tells the HUD.
## `time_ms` is how long the learner took; it is logged only, never shown.
func answer(trainer: Trainer, chosen: String, time_ms: int = 0) -> Dictionary:
	var result := trainer.submit(chosen)
	if attempt_log:
		attempt_log.log_attempt(current, result, time_ms)
	save()
	if result.rewards.bituin > 0:
		rewards_changed.emit(coins(), bituin())
	if not result.unlocked_area.is_empty():
		area_unlocked.emit(result.unlocked_area)
	return result


# --- helpers ---

func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		push_warning("Store: %s not found" % path)
		return null
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		push_warning("Store: %s line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return null
	return json.data


## JSON gives every number back as a float; turn the counters back into ints.
static func _fix_numbers(profile: Dictionary) -> void:
	for key in ["grade", "sessions", "coins", "bituin", "shirt", "counter"]:
		if profile.has(key):
			profile[key] = int(profile[key])
	if profile.has("today"):
		profile.today.stars = int(profile.today.get("stars", 0))
	for entry: Dictionary in profile.get("review", []):
		entry.due = int(entry.due)
		entry.stage = int(entry.stage)
