extends Node
## Research log (REQ-501, SDD 7.1). Autoload "AttemptLog". Appends one row per answer
## to attempts.csv and one row per sign-in to sessions.csv in user://logs. Time per
## answer is logged only, never shown. Tests set `logs_dir` and `exports_dir` to their
## own folders so test rows never mix with research data.
## Export (REQ-502, SDD 7.2): export_all packs attempts.csv, sessions.csv and summary.csv
## (Stats) into one ZIP in user://exports, with no network; copy_file copies it out.

const ATTEMPT_COLUMNS: Array[String] = [
	"learner_code", "grade", "timestamp", "session_id", "area", "station", "task",
	"item_id", "pair", "context", "is_review", "attempt_no", "first_attempt", "chosen",
	"answer", "correct", "help_level", "feedback_shown", "counted_for_gate",
	"num_options", "shown_form", "time_ms",
]
const SESSION_COLUMNS: Array[String] = ["learner_code", "grade", "session_id", "started_at", "session_number"]
const ATTEMPTS_FILE := "attempts.csv"
const SESSIONS_FILE := "sessions.csv"
const SUMMARY_FILE := "summary.csv"
const EXPORT_PREFIX := "dr-adventure-tala"

var logs_dir := "user://logs"
var exports_dir := "user://exports"
var session_id := ""


## Call at every sign-in, after the profile's session count went up. Returns the id.
func start_session(profile: Dictionary) -> String:
	session_id = "%s-%d" % [profile.code, int(Time.get_unix_time_from_system())]
	_append(SESSIONS_FILE, SESSION_COLUMNS, [
		profile.code, int(profile.grade), session_id, _now(), int(profile.sessions)])
	return session_id


## Call after every Trainer.submit with its result and the answer time in ms.
func log_attempt(profile: Dictionary, result: Dictionary, time_ms: int) -> void:
	var row: Array = []
	for column in ATTEMPT_COLUMNS:
		match column:
			"learner_code": row.append(profile.code)
			"grade": row.append(int(profile.grade))
			"timestamp": row.append(_now())
			"session_id": row.append(session_id)
			"time_ms": row.append(time_ms)
			_: row.append(result.get(column, ""))
	_append(ATTEMPTS_FILE, ATTEMPT_COLUMNS, row)


## Reads a log file as an Array of {column: value} (all values are Strings).
func read_csv(file_name: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var path := logs_dir.path_join(file_name)
	if not FileAccess.file_exists(path):
		return rows
	var file := FileAccess.open(path, FileAccess.READ)
	var header := file.get_csv_line()
	while not file.eof_reached():
		var line := file.get_csv_line()
		if line.size() != header.size():
			continue  # the empty last line
		var row := {}
		for i in header.size():
			row[header[i]] = line[i]
		rows.append(row)
	return rows


## Writes one ZIP with attempts.csv, sessions.csv and summary.csv into `exports_dir`.
## `profiles` is Store.profiles (for progress per island). Returns
## {ok, zip: full path, name: file name, attempts: number of answers}.
func export_all(profiles: Dictionary) -> Dictionary:
	var attempts := read_csv(ATTEMPTS_FILE)
	var sessions := read_csv(SESSIONS_FILE)
	var summary := Stats.to_csv(Stats.summarize(attempts, sessions, profiles))
	var stamp := Time.get_datetime_string_from_system(false, false).replace(":", "").replace("T", "-")
	var zip_name := "%s-%s.zip" % [EXPORT_PREFIX, stamp]
	var result := {"ok": false, "zip": exports_dir.path_join(zip_name), "name": zip_name, "attempts": attempts.size()}
	DirAccess.make_dir_recursive_absolute(exports_dir)
	var zip := ZIPPacker.new()
	if zip.open(result.zip) != OK:
		push_warning("AttemptLog: cannot write %s" % result.zip)
		return result
	var files := {
		ATTEMPTS_FILE: _log_bytes(ATTEMPTS_FILE, ATTEMPT_COLUMNS),
		SESSIONS_FILE: _log_bytes(SESSIONS_FILE, SESSION_COLUMNS),
		SUMMARY_FILE: summary.to_utf8_buffer(),
	}
	var ok := true
	for file_name in files:
		ok = ok and zip.start_file(file_name) == OK
		ok = ok and zip.write_file(files[file_name]) == OK
		ok = ok and zip.close_file() == OK
	ok = zip.close() == OK and ok
	result.ok = ok
	return result


## Copies a file (the export ZIP) to `to_path`, e.g. the place picked in the system
## save dialog. Returns true on success.
func copy_file(from_path: String, to_path: String) -> bool:
	var error := DirAccess.copy_absolute(ProjectSettings.globalize_path(from_path), to_path)
	if error != OK:
		push_warning("AttemptLog: cannot copy to %s (%s)" % [to_path, error_string(error)])
	return error == OK


## A log file's bytes as written, or just its header when nothing is logged yet.
func _log_bytes(file_name: String, columns: Array[String]) -> PackedByteArray:
	var path := logs_dir.path_join(file_name)
	if FileAccess.file_exists(path):
		return FileAccess.get_file_as_bytes(path)
	return (",".join(PackedStringArray(columns)) + "\n").to_utf8_buffer()


func _append(file_name: String, columns: Array[String], values: Array) -> void:
	DirAccess.make_dir_recursive_absolute(logs_dir)
	var path := logs_dir.path_join(file_name)
	var is_new := not FileAccess.file_exists(path)
	var file := FileAccess.open(path, FileAccess.READ_WRITE if not is_new else FileAccess.WRITE)
	if file == null:
		push_warning("AttemptLog: cannot write %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return
	file.seek_end()
	if is_new:
		file.store_csv_line(PackedStringArray(columns))
	var line := PackedStringArray()
	for value in values:
		line.append(_cell(value))
	file.store_csv_line(line)
	file.close()


static func _cell(value: Variant) -> String:
	if value is bool:
		return "true" if value else "false"
	return str(value)


static func _now() -> String:
	return Time.get_datetime_string_from_system(false, true)
