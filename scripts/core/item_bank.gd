class_name ItemBank
extends RefCounted
## Loads and checks a rule-tagged item file (REQ-110, SDD 6.2). Every item is checked
## for its required fields and against RuleEngine.decide; items with any error are left
## out and reported, so a typing error in the data cannot teach the wrong form.
##
## Item file (data/items_<pair>.json): a JSON array of items.
##   {
##     "id": "din_rin-c01",              unique in the whole game
##     "sentence": "Gutom ___ si Ben.",  exactly one blank "___"
##     "word_before": "Gutom",           the word just before the blank, as written
##     "pair": "din_rin",                a RuleEngine.PAIRS id
##     "context": "consonant",           vowel | consonant | wy | exception
##     "answer": "din",                  the standard form
##     "options": ["din", "rin", "daw"]  optional; only for the three-word station (Laot)
##   }
## Any other field (for example "note" or "validated_by") is kept and ignored.

const BLANK := "___"
const REQUIRED_FIELDS: Array[String] = ["id", "sentence", "word_before", "pair", "context", "answer"]


## Reads and checks one item file.
## Returns {items: Array[Dictionary] (valid only), errors: Array[String]}.
static func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"items": [], "errors": ["%s: file not found" % path]}
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"items": [], "errors": ["%s: JSON error on line %d: %s" % [
				path, json.get_error_line(), json.get_error_message()]]}
	if not json.data is Array:
		return {"items": [], "errors": ["%s: the file must be a JSON array of items" % path]}
	var result := check_items(json.data)
	for i in result.errors.size():
		result.errors[i] = "%s: %s" % [path, result.errors[i]]
	return result


## Checks a list of items (already parsed). `seen_ids` lets several files share one
## id check. Returns {items, errors} like load_file.
static func check_items(raw_items: Array, seen_ids: Dictionary = {}) -> Dictionary:
	var items: Array[Dictionary] = []
	var errors: Array[String] = []
	for i in raw_items.size():
		var item = raw_items[i]
		if not item is Dictionary:
			errors.append("item %d is not an object" % i)
			continue
		var problems := validate_item(item)
		var id := str(item.get("id", "#%d" % i))
		if seen_ids.has(id):
			problems.append("id used twice")
		if problems.is_empty():
			seen_ids[id] = true
			items.append(item)
		else:
			for problem in problems:
				errors.append("%s: %s" % [id, problem])
	return {"items": items, "errors": errors}


## Every problem with one item; an empty array means the item is valid.
static func validate_item(item: Dictionary) -> Array[String]:
	var problems: Array[String] = []
	for field in REQUIRED_FIELDS:
		if not item.has(field) or not item[field] is String or String(item[field]).strip_edges().is_empty():
			problems.append("missing field '%s'" % field)
	if not problems.is_empty():
		return problems

	var sentence: String = item.sentence
	var pair: String = item.pair
	if sentence.count(BLANK) != 1:
		problems.append("the sentence needs exactly one %s" % BLANK)
	elif RuleEngine.normalize(sentence.get_slice(BLANK, 0)) != RuleEngine.normalize(item.word_before):
		problems.append("word_before '%s' is not the word just before %s" % [item.word_before, BLANK])
	if not RuleEngine.PAIRS.has(pair):
		problems.append("unknown pair '%s'" % pair)
		return problems
	if not item.context in RuleEngine.CONTEXTS:
		problems.append("unknown context '%s'" % item.context)

	var decided := RuleEngine.decide(item.word_before, pair)
	if decided.context == RuleEngine.CONTEXT_UNKNOWN:
		problems.append("the rule engine cannot read word_before '%s'" % item.word_before)
		return problems
	if decided.context != item.context:
		problems.append("context is '%s' but the rule engine says '%s'" % [item.context, decided.context])
	if decided.answer != item.answer:
		problems.append("answer is '%s' but the rule engine says '%s'" % [item.answer, decided.answer])

	if item.has("options"):
		var options = item.options
		if not options is Array or options.size() < 2:
			problems.append("options must be a list of at least 2 words")
		elif not item.answer in options:
			problems.append("options must include the answer '%s'" % item.answer)
	return problems


## The words offered for an item: its own "options" if it has them (three-word
## station), otherwise the pair's two words, d form first.
static func options_for(item: Dictionary) -> Array[String]:
	var options: Array[String] = []
	if item.has("options"):
		for word in item.options:
			options.append(str(word))
		return options
	options.append(RuleEngine.word_for(item.pair, RuleEngine.FORM_D))
	options.append(RuleEngine.word_for(item.pair, RuleEngine.FORM_R))
	return options


## The sentence with the blank filled ("Gutom din si Ben.").
static func fill(item: Dictionary, word: String) -> String:
	return String(item.sentence).replace(BLANK, word)
