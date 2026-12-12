class_name Profile
extends RefCounted
## One learner's saved progress (REQ-101, REQ-506, SDD 1.1). A profile is a plain
## Dictionary so it saves straight to JSON. It holds only the learner code, the grade
## and progress: no name, photo, birthday, location, contact or device id (RA 10173).
##
## profiles.json:
##   {"version": 1, "last_code": "ANA-04", "profiles": {"ANA-04": <profile>, ...}}
## <profile>:
##   code          "ANA-04"   2-10 of A-Z 0-9 -, upper case; the only identifier
##   grade         4
##   sessions      sign-ins so far
##   coins         spendable (boat); +1 per first-attempt correct answer (REQ-115)
##   bituin        lifetime first-attempt correct answers; never spent; decorations read it
##   today         {date: "2026-12-05", stars: 7}; 12 in one day gives that day's stamp
##   stamps        ["2026-12-05", ...]
##   caught        {item_id: times caught on the first try}  (catch journal)
##   boat          false until Mang Ambo builds the boat (REQ-201)
##   shirt         chosen shirt colour index (Isla Ko)
##   last_area     area id where the learner stopped ("" = home island)
##   help          {context: {level, streak}}           shared by all islands (REQ-111)
##   review        [{item_id, due, stage}]              spaced review queue (REQ-113)
##   recent        [item_id, ...]                       last 8 shown
##   counter       sentences completed so far
##   areas         {area_id: {unlocked, mastered, windows: {context: [0/1 x15]},
##                            stations: {station_id: {passed, window: [0/1 x10]}}}}

const VERSION := 1
const CODE_MIN := 2
const CODE_MAX := 10
const TESTER_PREFIX := "TEST"  ## codes starting with TEST open everything (testers only)


## Upper case, keeps only A-Z, 0-9 and "-", cut to 10 characters.
## Letters with marks become the plain letter (Ñ is common in Filipino names), so
## "Niño" is NINO and not NIO; spaces and other signs are dropped.
const PLAIN_LETTERS := {"Ñ": "N", "Á": "A", "À": "A", "Â": "A", "É": "E", "È": "E", "Ê": "E",
		"Í": "I", "Ì": "I", "Î": "I", "Ó": "O", "Ò": "O", "Ô": "O", "Ú": "U", "Ù": "U", "Û": "U", "Ü": "U"}


static func clean_code(text: String) -> String:
	var code := ""
	for ch in text.strip_edges().to_upper():
		ch = PLAIN_LETTERS.get(ch, ch)
		if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "-":
			code += ch
	return code.substr(0, CODE_MAX)


static func is_valid_code(code: String) -> bool:
	return code.length() >= CODE_MIN and code.length() <= CODE_MAX and code == clean_code(code)


static func is_tester(profile: Dictionary) -> bool:
	return String(profile.get("code", "")).begins_with(TESTER_PREFIX)


## A new profile with every island in `areas` (the parsed data/areas.json).
static func create(code: String, grade: int, areas: Array) -> Dictionary:
	var profile := {
		"code": code,
		"grade": grade,
		"sessions": 0,
		"coins": 0,
		"bituin": 0,
		"today": {"date": "", "stars": 0},
		"stamps": [],
		"caught": {},
		"boat": false,
		"shirt": 0,
		"last_area": "",
		"help": {},
		"review": [],
		"recent": [],
		"counter": 0,
		"areas": {},
	}
	ensure_areas(profile, areas)
	if is_tester(profile):
		profile.boat = true
		for area_id in profile.areas:
			profile.areas[area_id].unlocked = true
	return profile


## Adds any missing field or island to a profile from an older save, so new islands
## added to areas.json appear without losing progress. The first island is always open.
static func ensure_areas(profile: Dictionary, areas: Array) -> void:
	var blank := {
		"sessions": 0, "coins": 0, "bituin": 0, "today": {"date": "", "stars": 0},
		"stamps": [], "caught": {}, "boat": false, "shirt": 0, "last_area": "",
		"help": {}, "review": [], "recent": [], "counter": 0, "areas": {},
	}
	for key in blank:
		if not profile.has(key):
			profile[key] = blank[key].duplicate(true) if blank[key] is Dictionary or blank[key] is Array else blank[key]
	for i in areas.size():
		var area: Dictionary = areas[i]
		var saved: Dictionary = profile.areas.get(area.id, {})
		if not saved.has("unlocked"):
			saved.unlocked = i == 0
		if not saved.has("mastered"):
			saved.mastered = false
		if not saved.has("windows"):
			saved.windows = {}
		if not saved.has("stations"):
			saved.stations = {}
		for station: Dictionary in area.get("stations", []):
			if not saved.stations.has(station.id):
				saved.stations[station.id] = {"passed": false, "window": []}
		profile.areas[area.id] = saved
	if not areas.is_empty():
		profile.areas[areas[0].id].unlocked = true


## Help state for a context, created at full help the first time.
static func help_state(profile: Dictionary, context: String) -> Dictionary:
	if not profile.help.has(context):
		profile.help[context] = HelpFader.new_state()
	return profile.help[context]


## The counted-first-attempt window of a context on one island (15 long).
static func context_window(profile: Dictionary, area_id: String, context: String) -> Array:
	var windows: Dictionary = profile.areas[area_id].windows
	if not windows.has(context):
		windows[context] = []
	return windows[context]


static func station_state(profile: Dictionary, area_id: String, station_id: String) -> Dictionary:
	var stations: Dictionary = profile.areas[area_id].stations
	if not stations.has(station_id):
		stations[station_id] = {"passed": false, "window": []}
	return stations[station_id]
