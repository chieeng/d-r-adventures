class_name Trainer
extends RefCounted
## The learning core shared by every mini-game (SDD 2, Module 6). A screen asks for the
## next sentence, shows it with the help level given, and passes the learner's choice
## back. The Trainer decides help (REQ-111), staged feedback (REQ-112), spaced review
## (REQ-113), what counts and when a station or island is passed (REQ-114), and the
## coins, bituin and daily stamp (REQ-115). It changes the profile Dictionary in place;
## the caller saves it (Store.answer does this after every answer, REQ-508).
##
## Use:
##   var t := Trainer.new(profile, area, "pampang", items, review_items, next_area_id)
##   var shown := t.next_round()          # show shown.sentence with shown.help_level
##   var result := t.submit("rin")        # the word the learner's move stands for
##   if result.correct: t.next_round()    # else show result.feedback and let them retry

const FEEDBACK_NONE := ""
const FEEDBACK_EXPLAIN := "explain"  ## 1st miss: full help back + game-terms hint
const FEEDBACK_EXAMPLE := "example"  ## 2nd miss: rule in words and a worked example
const FEEDBACK_SHOW := "show"        ## 3rd+ miss: rule again; fishing moves the fitting button

const REVIEW_GAP_FIRST := 3   ## a first-attempt miss comes back after 3 other sentences
const REVIEW_GAP_SECOND := 8  ## then, if right on the first try, once more after 8
const RECENT_MEMORY := 8      ## a sentence in the last 8 is not repeated as a fresh item
const DAILY_GOAL := 12        ## bituin in one day for that day's stamp

var profile: Dictionary
var area_id: String
var station_id: String
var station_type: String
var game: String              ## "fishing" or "running": picks the hint wording
var contexts: Array           ## contexts the island's gate checks
var items: Array              ## this island's items
var review_items: Array       ## earlier islands' items (REQ-204)
var review_share: float       ## chance a fresh sentence comes from review_items
var next_area_id: String      ## opened when this island's contest is won ("" = none)
var today := ""               ## "YYYY-MM-DD"; set by tests, otherwise the system date
var rng := RandomNumberGenerator.new()

var current: Dictionary = {}  ## what next_round returned; {} before the first round
var _by_id: Dictionary = {}
var _attempt_no := 0
var _first_missed := false
var _last_was_due_review := false
var _test_help_left: Dictionary = {}  ## context -> items left with medium help (contest)


func _init(p_profile: Dictionary, area: Dictionary, p_station_id: String, p_items: Array,
		p_review_items: Array = [], p_next_area_id: String = "") -> void:
	profile = p_profile
	area_id = area.id
	station_id = p_station_id
	station_type = StationTypes.TEST
	for station: Dictionary in area.get("stations", []):
		if station.id == station_id:
			station_type = station.type
	game = area.get("game", Texts.GAME_FISHING)
	contexts = area.get("contexts", [RuleEngine.CONTEXT_VOWEL, RuleEngine.CONTEXT_CONSONANT, RuleEngine.CONTEXT_WY])
	review_share = float(area.get("review_share", 0.0))
	items = p_items
	review_items = p_review_items
	next_area_id = p_next_area_id
	for item: Dictionary in items:
		_by_id[item.id] = item
	for item: Dictionary in review_items:
		_by_id[item.id] = item
	rng.randomize()


## Picks the next sentence and how to show it. Returns:
##   item, item_id, sentence (with ___), word_before, pair, context, answer,
##   ending        letters to glow when help_level >= 1 ("m", "a", "w", "ra")
##   help_level    0, 1 or 2, already capped by the station
##   options       words offered, e.g. ["din", "rin"] or three words at Laot
##   shown_form    repair station only: the word written in the blank; "" otherwise
##   is_review     true for an earlier island's sentence (REQ-204)
##   spaced        true when this is a missed sentence coming back (REQ-113)
##   counts        true if a first attempt now would count for the station and gate
## Returns {} when the island has no items.
func next_round() -> Dictionary:
	var item := _pick_item()
	if item.is_empty():
		current = {}
		return current
	_attempt_no = 0
	_first_missed = false
	var decided := RuleEngine.decide(item.word_before, item.pair)
	var context: String = item.context
	var level := mini(int(Profile.help_state(profile, context).level), StationTypes.max_help(station_type))
	if StationTypes.is_test(station_type) and int(_test_help_left.get(context, 0)) > 0:
		level = maxi(level, HelpFader.LEVEL_MEDIUM)
		_test_help_left[context] = int(_test_help_left[context]) - 1
	var options := ItemBank.options_for(item)
	var shown_form := ""
	if station_type == StationTypes.REPAIR:
		# Half the time the written form is the standard one, half the time the other one.
		shown_form = item.answer if rng.randf() < 0.5 else decided.other
	current = {
		"item": item,
		"item_id": item.id,
		"sentence": item.sentence,
		"word_before": item.word_before,
		"pair": item.pair,
		"context": context,
		"answer": item.answer,
		"ending": decided.ending,
		"help_level": level,
		"options": options,
		"shown_form": shown_form,
		"is_review": not items.has(item),
		"spaced": _last_was_due_review,
		"counts": HelpFader.counts_for_gate(level),
	}
	_remember(item.id)
	return current


## Checks the learner's choice (the word their move or button stands for) for the
## current sentence. At the repair station, SARIWA [keep] means `chosen = shown_form`.
## Returns a Dictionary with every value AttemptLog needs, plus:
##   correct, first_attempt, attempt_no, help_level, counted_for_gate
##   feedback      {stage, hint, rule, example, move_button}; stage "" when correct
##   rewards       {coins, bituin, bituin_before, stamp}  (stamp true when today's is new)
##   station_passed, area_mastered, unlocked_area
##   station_progress, gate_status   for the progress bar and the lamps
func submit(chosen: String) -> Dictionary:
	assert(not current.is_empty(), "Trainer.submit called before next_round")
	_attempt_no += 1
	var item: Dictionary = current.item
	var context: String = current.context
	var first := _attempt_no == 1
	var correct: bool = chosen == item.answer
	var help_level: int = current.help_level if first else _retry_help()
	var counted := first and HelpFader.counts_for_gate(help_level)
	var result := {
		"area": area_id,
		"station": station_id,
		"task": station_type,
		"item_id": item.id,
		"pair": item.pair,
		"context": context,
		"is_review": current.is_review,
		"attempt_no": _attempt_no,
		"first_attempt": first,
		"chosen": chosen,
		"answer": item.answer,
		"correct": correct,
		"help_level": help_level,
		"feedback_shown": FEEDBACK_NONE,
		"counted_for_gate": counted,
		"num_options": current.options.size(),
		"shown_form": current.shown_form,
		"feedback": {"stage": FEEDBACK_NONE, "hint": "", "rule": "", "example": "", "move_button": false},
		"rewards": {"coins": 0, "bituin": 0, "bituin_before": int(profile.bituin), "stamp": false},
		"station_passed": false,
		"area_mastered": false,
		"unlocked_area": "",
	}

	if first:
		HelpFader.update(Profile.help_state(profile, context), correct)
		if not correct:
			_first_missed = true
			if StationTypes.is_test(station_type):
				_test_help_left[context] = StationTypes.TEST_HELP_ITEMS
		if counted:
			_count(correct, context, current.is_review)
		if correct:
			result.rewards = _reward(item.id)

	if correct:
		_complete(item.id)
		_check_passes(result)
	else:
		result.feedback = _feedback(item)
		result.feedback_shown = result.feedback.stage

	result.station_progress = station_progress()
	result.gate_status = gate_status()
	return result


## Practice station progress: {count, correct, size 10, needed 8, passed}.
func station_progress() -> Dictionary:
	var state := Profile.station_state(profile, area_id, station_id)
	return {
		"count": state.window.size(),
		"correct": Mastery.correct_count(state.window),
		"size": Mastery.STATION_WINDOW_SIZE,
		"needed": Mastery.STATION_PASS_COUNT,
		"passed": bool(state.passed),
	}


## One lamp per context: {context: {count, correct, size 15, needed 12, passed}}.
func gate_status() -> Dictionary:
	var status := {}
	for context: String in contexts:
		status[context] = Mastery.progress(Profile.context_window(profile, area_id, context))
	return status


## True when every context of the island passes the mastery gate.
func area_passed() -> bool:
	for context: String in contexts:
		if not Mastery.passes(Profile.context_window(profile, area_id, context)):
			return false
	return true


## A worked example: another sentence of the same pair and context, filled in.
func example_for(item: Dictionary) -> String:
	for other: Dictionary in items:
		if other.id != item.id and other.pair == item.pair and other.context == item.context:
			return ItemBank.fill(other, other.answer)
	return ""


# --- choosing sentences (REQ-113, REQ-204) ---

func _pick_item() -> Dictionary:
	var due := {} if _last_was_due_review else _due_review()
	if not due.is_empty():
		_last_was_due_review = true
		return due
	_last_was_due_review = false
	var pool := items
	if not review_items.is_empty() and rng.randf() < review_share:
		pool = review_items
	var fresh := _fresh_from(pool)
	if fresh.is_empty() and pool != items:
		fresh = _fresh_from(items)
	return fresh


## The waiting review item that has been due longest, if it belongs to this station's pool.
func _due_review() -> Dictionary:
	var best: Dictionary = {}
	var best_due := INF
	var counter := int(profile.counter)
	for entry: Dictionary in profile.review:
		if int(entry.due) <= counter and _by_id.has(entry.item_id) and int(entry.due) < best_due:
			best = _by_id[entry.item_id]
			best_due = int(entry.due)
	return best


## A random item not shown in the last 8 and not waiting in the review queue; if every
## item is recent (a small bank), the one shown longest ago.
func _fresh_from(pool: Array) -> Dictionary:
	if pool.is_empty():
		return {}
	var waiting := {}
	for entry: Dictionary in profile.review:
		waiting[entry.item_id] = true
	var candidates: Array = []
	for item: Dictionary in pool:
		if not item.id in profile.recent and not waiting.has(item.id):
			candidates.append(item)
	if candidates.is_empty():
		for item: Dictionary in pool:
			if not item.id in profile.recent:
				candidates.append(item)
	if not candidates.is_empty():
		return candidates[rng.randi_range(0, candidates.size() - 1)]
	for id in profile.recent:  # oldest first
		for item: Dictionary in pool:
			if item.id == id and (current.is_empty() or item.id != current.item_id):
				return item
	return pool[0]


func _remember(item_id: String) -> void:
	profile.recent.erase(item_id)
	profile.recent.append(item_id)
	while profile.recent.size() > RECENT_MEMORY:
		profile.recent.pop_front()


## Called when the current sentence is finished (answered correctly).
func _complete(item_id: String) -> void:
	profile.counter = int(profile.counter) + 1
	var counter := int(profile.counter)
	var entry := _review_entry(item_id)
	if _first_missed:
		if entry.is_empty():
			profile.review.append({"item_id": item_id, "due": counter + REVIEW_GAP_FIRST, "stage": 1})
		else:
			entry.due = counter + REVIEW_GAP_FIRST
			entry.stage = 1
	elif not entry.is_empty() and current.spaced:
		if int(entry.stage) == 1:
			entry.due = counter + REVIEW_GAP_SECOND
			entry.stage = 2
		else:
			profile.review.erase(entry)


func _review_entry(item_id: String) -> Dictionary:
	for entry: Dictionary in profile.review:
		if entry.item_id == item_id:
			return entry
	return {}


# --- counting and passing (REQ-114) ---

func _count(correct: bool, context: String, is_review: bool) -> void:
	if not StationTypes.is_test(station_type):
		var state := Profile.station_state(profile, area_id, station_id)
		Mastery.push(state.window, correct, Mastery.STATION_WINDOW_SIZE)
	# Earlier-island sentences do not fill this island's gate, so the gate shows mastery
	# of this island's own pair (SDD open issue on shared windows).
	if not is_review and context in contexts:
		Mastery.push(Profile.context_window(profile, area_id, context), correct, Mastery.WINDOW_SIZE)


func _check_passes(result: Dictionary) -> void:
	var state := Profile.station_state(profile, area_id, station_id)
	if StationTypes.is_test(station_type):
		var area_state: Dictionary = profile.areas[area_id]
		if not area_state.mastered and area_passed():
			area_state.mastered = true
			state.passed = true
			result.station_passed = true
			result.area_mastered = true
			if not next_area_id.is_empty() and profile.areas.has(next_area_id):
				if not profile.areas[next_area_id].unlocked:
					profile.areas[next_area_id].unlocked = true
					result.unlocked_area = next_area_id
	elif not state.passed and Mastery.station_passes(state.window):
		state.passed = true
		result.station_passed = true


## Help shown on a retry: full help comes back, capped by the station, but the contest
## still shows medium help (the retry never counts anyway).
func _retry_help() -> int:
	return maxi(StationTypes.max_help(station_type), HelpFader.LEVEL_MEDIUM)


# --- feedback (REQ-112) ---

func _feedback(item: Dictionary) -> Dictionary:
	var decided := RuleEngine.decide(item.word_before, item.pair)
	var feedback := {"stage": FEEDBACK_EXPLAIN, "hint": "", "rule": "", "example": "", "move_button": false}
	if _attempt_no == 1:
		feedback.hint = Texts.hint(game, decided.context, decided.ending)
		return feedback
	feedback.stage = FEEDBACK_EXAMPLE if _attempt_no == 2 else FEEDBACK_SHOW
	feedback.rule = Texts.rule(item.word_before, decided.context, decided.ending, decided.answer)
	# A worked example after the second miss in every game (Design Brief Must 5).
	var example := example_for(item)
	if not example.is_empty():
		feedback.example = Texts.example(example)
	if game == Texts.GAME_FISHING:
		feedback.move_button = _attempt_no >= 3
	return feedback


# --- rewards (REQ-115) ---

func _reward(item_id: String) -> Dictionary:
	var date := today if not today.is_empty() else Time.get_date_string_from_system()
	var before := int(profile.bituin)
	profile.coins = int(profile.coins) + 1
	profile.bituin = before + 1
	if profile.today.get("date", "") != date:
		profile.today = {"date": date, "stars": 0}
	profile.today.stars = int(profile.today.stars) + 1
	profile.caught[item_id] = int(profile.caught.get(item_id, 0)) + 1
	var stamp := false
	if int(profile.today.stars) == DAILY_GOAL and not date in profile.stamps:
		profile.stamps.append(date)
		stamp = true
	return {"coins": 1, "bituin": 1, "bituin_before": before, "stamp": stamp}
