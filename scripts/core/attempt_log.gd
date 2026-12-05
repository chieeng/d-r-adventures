extends RefCounted
## Appends every answer (first attempts and retries) to user://attempts.csv.
## Columns: time, item_id, context, answer, correct, first_attempt.

const PATH := "user://attempts.csv"
const HEADER: PackedStringArray = ["time", "item_id", "context", "answer", "correct", "first_attempt"]


static func append(item_id: String, context: String, answer: String, correct: bool,
		first_attempt: bool, path := PATH) -> void:
	var is_new := not FileAccess.file_exists(path)
	var file := FileAccess.open(path, FileAccess.WRITE if is_new else FileAccess.READ_WRITE)
	if file == null:
		push_error("AttemptLog: cannot open %s (%s)." % [path, error_string(FileAccess.get_open_error())])
		return
	if is_new:
		file.store_csv_line(HEADER)
	else:
		file.seek_end()
	file.store_csv_line(PackedStringArray([
		Time.get_datetime_string_from_system(false, true),
		item_id, context, answer, str(correct), str(first_attempt),
	]))
