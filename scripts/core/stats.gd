class_name Stats
extends RefCounted
## Research summary for the export (REQ-502, SDD 7.2). No drawing code, so it is
## unit-tested headless (REQ-515). Input rows come from AttemptLog.read_csv, so every
## value is a String ("true"/"false" for booleans).
##
## summary.csv has one row per learner and metric (DB-502):
##   learner_code, metric, key, n, n_correct, accuracy, passed
## Metrics:
##   sessions_played            key ""            n = sign-ins in sessions.csv
##   first_attempt_by_pair      key pair          first attempts and how many were right
##   first_attempt_by_context   key context       (vowel, consonant, wy, exception)
##   first_attempt_by_task      key station type  (build, run, choose, repair, test)
##   last15_by_context_all      key context       the last 15 first attempts, any help
##   last15_by_context_gate     key area/context  the last 15 counted first attempts of the
##                                                island's own sentences: the game's gate window
##   area_progress              key area id       n = stations, n_correct = stations passed,
##                                                passed = the island's medal (from profiles)
## `passed` on the last-15 rows uses the game's own rule (Mastery: 12 of a full 15).

const COLUMNS: Array[String] = ["learner_code", "metric", "key", "n", "n_correct", "accuracy", "passed"]

const SESSIONS_PLAYED := "sessions_played"
const BY_PAIR := "first_attempt_by_pair"
const BY_CONTEXT := "first_attempt_by_context"
const BY_TASK := "first_attempt_by_task"
const LAST15_ALL := "last15_by_context_all"
const LAST15_GATE := "last15_by_context_gate"
const AREA_PROGRESS := "area_progress"


## Summary rows for every learner found in the logs or the profiles, sorted by code.
## `profiles` is Store.profiles (code -> profile); it may be empty.
static func summarize(attempts: Array, sessions: Array, profiles: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for code in _codes(attempts, sessions, profiles):
		var firsts := _first_attempts(attempts, code)
		rows.append(_row(code, SESSIONS_PLAYED, "", _count_sessions(sessions, code)))
		for metric_field in [[BY_PAIR, "pair"], [BY_CONTEXT, "context"], [BY_TASK, "task"]]:
			rows.append_array(_accuracy_rows(code, metric_field[0], firsts, metric_field[1]))
		rows.append_array(_last15_rows(code, LAST15_ALL, _windows(firsts, false)))
		rows.append_array(_last15_rows(code, LAST15_GATE, _windows(firsts, true)))
		if profiles.has(code):
			rows.append_array(_area_rows(code, profiles[code]))
	return rows


## summary.csv as text: a header line, then one line per row.
static func to_csv(rows: Array) -> String:
	var lines := PackedStringArray([_csv_line(COLUMNS)])
	for row: Dictionary in rows:
		var cells: Array = []
		for column in COLUMNS:
			cells.append(row.get(column, ""))
		lines.append(_csv_line(cells))
	return "\n".join(lines) + "\n"


# --- pieces ---

static func _codes(attempts: Array, sessions: Array, profiles: Dictionary) -> Array[String]:
	var found := {}
	for row: Dictionary in attempts + sessions:
		found[String(row.get("learner_code", ""))] = true
	for code in profiles:
		found[String(code)] = true
	found.erase("")
	var codes: Array[String] = []
	for code in found:
		codes.append(code)
	codes.sort()
	return codes


static func _count_sessions(sessions: Array, code: String) -> int:
	var total := 0
	for row: Dictionary in sessions:
		if row.get("learner_code", "") == code:
			total += 1
	return total


## The learner's first attempts in log order (oldest first).
static func _first_attempts(attempts: Array, code: String) -> Array[Dictionary]:
	var firsts: Array[Dictionary] = []
	for row: Dictionary in attempts:
		if row.get("learner_code", "") == code and _is_true(row.get("first_attempt", "")):
			firsts.append(row)
	return firsts


## First-attempt accuracy grouped by one column, keys sorted.
static func _accuracy_rows(code: String, metric: String, firsts: Array[Dictionary], field: String) -> Array[Dictionary]:
	var groups := {}
	for row in firsts:
		var key := String(row.get(field, ""))
		if not groups.has(key):
			groups[key] = []
		groups[key].append(1 if _is_true(row.get("correct", "")) else 0)
	var rows: Array[Dictionary] = []
	var keys := groups.keys()
	keys.sort()
	for key in keys:
		var results: Array = groups[key]
		rows.append(_row(code, metric, key, results.size(), Mastery.correct_count(results), ""))
	return rows


## Last-15 windows by key. `gate_only` keeps the game's gate rule: counted first
## attempts of the island's own sentences (no review), one window per island and
## context. Otherwise every first attempt, one window per context.
static func _windows(firsts: Array[Dictionary], gate_only: bool) -> Dictionary:
	var windows := {}
	for row in firsts:
		var key := String(row.get("context", ""))
		if gate_only:
			if not _is_true(row.get("counted_for_gate", "")) or _is_true(row.get("is_review", "")):
				continue
			key = "%s/%s" % [row.get("area", ""), key]
		if not windows.has(key):
			windows[key] = []
		Mastery.push(windows[key], _is_true(row.get("correct", "")), Mastery.WINDOW_SIZE)
	return windows


static func _last15_rows(code: String, metric: String, windows: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var keys := windows.keys()
	keys.sort()
	for key in keys:
		var window: Array = windows[key]
		rows.append(_row(code, metric, key, window.size(), Mastery.correct_count(window), Mastery.passes(window)))
	return rows


static func _area_rows(code: String, profile: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var areas: Dictionary = profile.get("areas", {})
	for area_id in areas:
		var state: Dictionary = areas[area_id]
		var stations: Dictionary = state.get("stations", {})
		var passed := 0
		for station_id in stations:
			if stations[station_id].get("passed", false):
				passed += 1
		rows.append(_row(code, AREA_PROGRESS, area_id, stations.size(), passed, bool(state.get("mastered", false))))
	return rows


## One summary row. `n_correct` -1 means none (sessions_played); `passed` "" means not
## applicable. Accuracy has three decimals and is empty when n is 0.
static func _row(code: String, metric: String, key: String, n: int, n_correct: int = -1, passed: Variant = "") -> Dictionary:
	var row := {
		"learner_code": code, "metric": metric, "key": key, "n": str(n),
		"n_correct": "", "accuracy": "", "passed": "",
	}
	if n_correct >= 0:
		row.n_correct = str(n_correct)
		if n > 0:
			row.accuracy = "%.3f" % (float(n_correct) / n)
	if passed is bool:
		row.passed = "true" if passed else "false"
	return row


static func _is_true(value: Variant) -> bool:
	return str(value).to_lower() == "true"


## One CSV line; cells with a comma, quote or line break are quoted.
static func _csv_line(cells: Array) -> String:
	var out := PackedStringArray()
	for cell in cells:
		var text := str(cell)
		if text.contains(",") or text.contains("\"") or text.contains("\n"):
			text = "\"%s\"" % text.replace("\"", "\"\"")
		out.append(text)
	return ",".join(out)
