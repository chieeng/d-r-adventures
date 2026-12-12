extends SceneTree
## Headless checks for the learning core. Run from the project folder:
##   godot --headless --path . -s res://tests/run_tests.gd
## Exits with code 0 when every check passes, 1 otherwise. Writes only to
## user://test_* files, never to the learners' profiles.json or research logs.

const TEST_PROFILES := "user://test_profiles.json"
const TEST_LOGS := "user://test_logs"

var _checks := 0
var _failures: Array[String] = []
var _test := ""


func _initialize() -> void:
	for method in get_method_list():
		var name: String = method.name
		if name.begins_with("test_"):
			_test = name
			call(name)
	print("%d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		printerr("FAIL " + failure)
	quit(0 if _failures.is_empty() else 1)


func check(condition: bool, what: String) -> void:
	_checks += 1
	if not condition:
		_failures.append("%s: %s" % [_test, what])


func check_eq(actual: Variant, expected: Variant, what: String) -> void:
	check(actual == expected, "%s (got %s, expected %s)" % [what, actual, expected])


# --- helpers ---

func _areas() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/areas.json"))


func _bank(pair: String) -> Array:
	return ItemBank.load_file("res://data/items_%s.json" % pair).items


func _trainer(station_id: String, profile: Dictionary = {}, area_index: int = 0) -> Trainer:
	var areas := _areas()
	if profile.is_empty():
		profile = Profile.create("ANA-04", 4, areas)
	var area: Dictionary = areas[area_index]
	var review: Array = _bank("din_rin") if area_index == 1 else []
	var next_id: String = areas[area_index + 1].id if area_index + 1 < areas.size() else ""
	var trainer := Trainer.new(profile, area, station_id, _bank(area.id), review, next_id)
	trainer.rng.seed = 7
	trainer.today = "2026-12-05"
	return trainer


## Answers `count` sentences right (or wrong then right) on the first attempt.
func _play(trainer: Trainer, count: int, correct := true) -> Dictionary:
	var result := {}
	for i in count:
		var shown := trainer.next_round()
		if correct:
			result = trainer.submit(shown.answer)
		else:
			trainer.submit(_other(shown))
			result = trainer.submit(shown.answer)
	return result


func _other(shown: Dictionary) -> String:
	for word in shown.options:
		if word != shown.answer:
			return word
	return ""


func _set_help(profile: Dictionary, level: int) -> void:
	for context in ["vowel", "consonant", "wy", "exception"]:
		profile.help[context] = {"level": level, "streak": 0}


# --- RuleEngine (REQ-109) ---

func test_vowels() -> void:
	for word in ["Masaya", "ako", "bumili", "libro", "bunso"]:
		var d := RuleEngine.decide(word, "din_rin")
		check_eq(d.context, "vowel", word)
		check_eq(d.answer, "rin", word)
		check_eq(d.other, "din", word)


func test_consonants() -> void:
	for word in ["Gutom", "malinis", "kumain", "masipag", "uulan", "aklat"]:
		var d := RuleEngine.decide(word, "din_rin")
		check_eq(d.context, "consonant", word)
		check_eq(d.answer, "din", word)


func test_semivowels() -> void:
	for word in ["ikaw", "Sumayaw", "matibay", "tunay"]:
		var d := RuleEngine.decide(word, "daw_raw")
		check_eq(d.context, "wy", word)
		check_eq(d.answer, "raw", word)


func test_exceptions() -> void:
	var cases := {"pera": "ra", "mura": "ra", "pari": "ri", "maaraw": "raw", "araw": "raw", "saray": "ray"}
	for word in cases:
		var d := RuleEngine.decide(word, "din_rin")
		check_eq(d.context, "exception", word)
		check_eq(d.answer, "din", word)
		check_eq(d.ending, cases[word], word + " ending")


func test_ro_and_re_are_not_exceptions() -> void:
	check_eq(RuleEngine.decide("libro", "din_rin").answer, "rin", "libro")
	check_eq(RuleEngine.decide("sore", "din_rin").answer, "rin", "sore")
	check_eq(RuleEngine.decide("puro", "doon_roon").answer, "roon", "puro")


func test_all_pairs() -> void:
	var expected := {
		"din_rin": ["rin", "din"], "daw_raw": ["raw", "daw"], "dito_rito": ["rito", "dito"],
		"diyan_riyan": ["riyan", "diyan"], "doon_roon": ["roon", "doon"],
	}
	for pair in expected:
		check_eq(RuleEngine.decide("bata", pair).answer, expected[pair][0], pair + " after vowel")
		check_eq(RuleEngine.decide("bahay", pair).answer, expected[pair][0], pair + " after y")
		check_eq(RuleEngine.decide("aklat", pair).answer, expected[pair][1], pair + " after consonant")
		check_eq(RuleEngine.decide("pera", pair).answer, expected[pair][1], pair + " after -ra")
	check_eq(RuleEngine.decide("bata", "xyz").answer, "", "unknown pair")


func test_cleaning_of_input() -> void:
	check_eq(RuleEngine.normalize("  Gutom, "), "gutom", "comma and spaces")
	check_eq(RuleEngine.normalize("si Ána"), "ana", "last word and accent")
	check_eq(RuleEngine.normalize("\"Talaga!\""), "talaga", "quotes and !")
	check_eq(RuleEngine.normalize("PUNÔ"), "puno", "upper case and circumflex")
	check_eq(RuleEngine.decide("...", "din_rin").context, "unknown", "punctuation only")
	check_eq(RuleEngine.decide("", "din_rin").context, "unknown", "empty")
	check_eq(RuleEngine.decide("123", "din_rin").answer, "", "digits only")


# --- ItemBank (REQ-110) ---

func test_item_bank_files() -> void:
	for pair in ["din_rin", "daw_raw"]:
		var loaded := ItemBank.load_file("res://data/items_%s.json" % pair)
		check_eq(loaded.errors.size(), 0, pair + " errors: %s" % [loaded.errors])
		check(loaded.items.size() >= 12, pair + " has items")
		var per_context := {}
		for item: Dictionary in loaded.items:
			per_context[item.context] = per_context.get(item.context, 0) + 1
		for context in ["vowel", "consonant", "wy"]:
			check(per_context.get(context, 0) >= 4, "%s has %s items" % [pair, context])


func test_item_bank_catches_errors() -> void:
	var good := {"id": "x1", "sentence": "Gutom ___ si Ben.", "word_before": "Gutom",
			"pair": "din_rin", "context": "consonant", "answer": "din"}
	check(ItemBank.validate_item(good).is_empty(), "good item passes")
	var bad := [
		_with(good, "answer", "rin"),
		_with(good, "context", "vowel"),
		_with(good, "sentence", "Gutom din si Ben."),
		_with(good, "sentence", "Gutom ___ si ___."),
		_with(good, "word_before", "Busog"),
		_with(good, "pair", "din_raw"),
		_with(good, "options", ["rin", "daw"]),
		_without(good, "answer"),
	]
	for item: Dictionary in bad:
		check(not ItemBank.validate_item(item).is_empty(), "bad item caught: %s" % [item])
	var checked := ItemBank.check_items([good, _with(_with(good, "id", "x2"), "answer", "rin"), good], {})
	check_eq(checked.items.size(), 1, "only the good item kept, once")
	check_eq(checked.errors.size(), 2, "wrong answer and duplicate id reported")
	check_eq(ItemBank.fill(good, "din"), "Gutom din si Ben.", "fill")
	check_eq(ItemBank.options_for(good), ["din", "rin"] as Array[String], "two options")


func _with(item: Dictionary, key: String, value: Variant) -> Dictionary:
	var copy := item.duplicate(true)
	copy[key] = value
	return copy


func _without(item: Dictionary, key: String) -> Dictionary:
	var copy := item.duplicate(true)
	copy.erase(key)
	return copy


# --- HelpFader and Mastery (REQ-111, REQ-114) ---

func test_help_fading() -> void:
	var state := HelpFader.new_state()
	for i in 3:
		HelpFader.update(state, true)
	check_eq(state.level, 1, "3 right: medium")
	for i in 3:
		HelpFader.update(state, true)
	check_eq(state.level, 0, "6 right: none")
	HelpFader.update(state, true)
	check_eq(state.level, 0, "never below 0")
	HelpFader.update(state, false)
	check_eq(state.level, 2, "a miss: full again")
	check(not HelpFader.counts_for_gate(2), "full help does not count")
	check(HelpFader.counts_for_gate(1) and HelpFader.counts_for_gate(0), "medium and none count")


func test_mastery_window() -> void:
	var window := []
	for i in 14:
		Mastery.push(window, true)
	check(not Mastery.passes(window), "14 is not a full window")
	Mastery.push(window, false)
	check(Mastery.passes(window), "14 of 15")
	Mastery.push(window, false)
	Mastery.push(window, false)
	check_eq(window.size(), 15, "window stays at 15")
	check(Mastery.passes(window), "12 of 15 passes")
	Mastery.push(window, false)
	check(not Mastery.passes(window), "11 of 15 fails")
	check_eq(Mastery.needed(), 12, "needs 12")
	var station := [1, 1, 1, 1, 1, 1, 1, 1, 0, 0]
	check(Mastery.station_passes(station), "8 of 10")
	check(not Mastery.station_passes([1, 1, 1, 1, 1, 1, 1, 1, 0]), "9 answers is not enough")


# --- Trainer (REQ-111 to REQ-115) ---

func test_full_help_not_counted() -> void:
	var trainer := _trainer("pampang")
	var shown := trainer.next_round()
	check_eq(shown.help_level, 2, "new learner starts at full help")
	var result := trainer.submit(shown.answer)
	check(not result.counted_for_gate, "full help not counted")
	check(result.first_attempt, "first attempt")
	check_eq(trainer.station_progress().count, 0, "station window empty")
	check_eq(result.rewards.bituin, 1, "still earns a bituin")


func test_help_fades_per_context_and_station_cap() -> void:
	var profile := Profile.create("ANA-04", 4, _areas())
	_set_help(profile, 2)
	var palengke := _trainer("palengke", profile)
	check_eq(palengke.next_round().help_level, 1, "repair station caps help at 1")
	var contest := _trainer("paligsahan", profile)
	check_eq(contest.next_round().help_level, 0, "contest shows no help")


func test_feedback_stages() -> void:
	var trainer := _trainer("pampang")
	var shown := trainer.next_round()
	var wrong := _other(shown)
	var r1 := trainer.submit(wrong)
	check(not r1.correct, "miss")
	check_eq(r1.feedback.stage, Trainer.FEEDBACK_EXPLAIN, "1st miss stage")
	check(not r1.feedback.hint.is_empty() and r1.feedback.rule.is_empty(), "1st miss: hint only")
	check(r1.feedback.hint.contains("'%s'" % shown.ending), "hint names the ending")
	var r2 := trainer.submit(wrong)
	check_eq(r2.feedback.stage, Trainer.FEEDBACK_EXAMPLE, "2nd miss stage")
	check(r2.feedback.rule.contains("mas wasto ang '%s'" % shown.answer), "rule names the answer")
	check(r2.feedback.example.begins_with("Halimbawa:"), "fishing gives a worked example")
	check(not r2.feedback.move_button, "button stays on the 2nd miss")
	var r3 := trainer.submit(wrong)
	check_eq(r3.feedback.stage, Trainer.FEEDBACK_SHOW, "3rd miss stage")
	check(r3.feedback.move_button, "fitting button moves on the 3rd miss")
	check(not r3.first_attempt and not r3.counted_for_gate, "retries never count")
	var r4 := trainer.submit(shown.answer)
	check(r4.correct and r4.rewards.bituin == 0, "a retry gives no bituin")
	for r in [r1, r2, r3, r4]:
		check(not str(r.feedback).to_lower().contains("mali"), "never says mali")


func test_running_has_example_but_no_moving_button() -> void:
	var areas := _areas()
	var profile := Profile.create("ANA-04", 4, areas)
	var trainer := _trainer("takbo", profile, 1)
	var shown := trainer.next_round()
	trainer.submit(_other(shown))
	var r2 := trainer.submit(_other(shown))
	check(not r2.feedback.rule.is_empty(), "running gives the rule in words")
	check(r2.feedback.example.begins_with("Halimbawa:"), "running gives a worked example too (Must 5)")
	check(not trainer.submit(_other(shown)).feedback.move_button, "running moves no button")


func test_spaced_review() -> void:
	var trainer := _trainer("pampang")
	var first := trainer.next_round()
	trainer.submit(_other(first))
	trainer.submit(first.answer)
	var order: Array = []
	for i in 4:
		var shown := trainer.next_round()
		order.append(shown.item_id)
		trainer.submit(shown.answer)
	check(not first.item_id in order.slice(0, 3), "not back before 3 others")
	check_eq(order[3], first.item_id, "back after 3 others")
	order.clear()
	for i in 9:
		var shown := trainer.next_round()
		order.append(shown.item_id)
		trainer.submit(shown.answer)
	check(not first.item_id in order.slice(0, 8), "second gap is 8")
	check_eq(order[8], first.item_id, "back once more after 8")
	check(trainer.profile.review.is_empty(), "done after the second review")


func test_review_never_twice_in_a_row() -> void:
	var trainer := _trainer("pampang")
	var missed: Array = []
	for i in 3:  # three misses, all due at the same time
		var shown := trainer.next_round()
		missed.append(shown.item_id)
		trainer.submit(_other(shown))
		trainer.submit(shown.answer)
	var last_spaced := false
	for i in 12:
		var shown := trainer.next_round()
		check(not (last_spaced and shown.spaced), "two review items in a row at round %d" % i)
		last_spaced = shown.spaced
		trainer.submit(shown.answer)


func test_no_repeat_within_eight() -> void:
	var trainer := _trainer("pampang")
	var seen: Array = []
	for i in 16:
		var shown := trainer.next_round()
		check(not shown.item_id in seen.slice(maxi(0, seen.size() - 8)), "repeat within 8 at round %d" % i)
		seen.append(shown.item_id)
		trainer.submit(shown.answer)


func test_station_passes_at_8_of_10() -> void:
	var profile := Profile.create("ANA-04", 4, _areas())
	_set_help(profile, 1)
	var trainer := _trainer("pampang", profile)
	var result := _play(trainer, 7)
	check(not result.station_passed, "7 answers do not pass")
	for i in 2:
		var shown := trainer.next_round()
		result = trainer.submit(_other(shown))
		trainer.submit(shown.answer)
	_set_help(profile, 1)  # the misses brought full help back; keep the last answer counted
	result = _play(trainer, 1)
	check_eq(trainer.station_progress().correct, 8, "8 of 10 correct")
	check(result.station_passed, "8 of 10 passes")
	check(profile.areas.din_rin.stations.pampang.passed, "saved as passed")


func test_gate_and_unlock() -> void:
	var profile := Profile.create("ANA-04", 4, _areas())
	_set_help(profile, 0)
	var trainer := _trainer("paligsahan", profile)
	check(not profile.areas.daw_raw.unlocked, "Isla Loro starts locked")
	var result := {}
	var rounds := 0
	while not trainer.area_passed() and rounds < 200:
		result = _play(trainer, 1)
		rounds += 1
	check(trainer.area_passed(), "gate passes")
	check(result.area_mastered, "medal given")
	check_eq(result.unlocked_area, "daw_raw", "next island unlocked")
	check(profile.areas.daw_raw.unlocked and profile.areas.din_rin.mastered, "saved")
	for context in ["vowel", "consonant", "wy"]:
		check(result.gate_status[context].passed, context + " lamp lit")
	check(rounds >= 45, "needs 15 counted per context (took %d)" % rounds)


func test_gate_needs_every_context() -> void:
	var profile := Profile.create("ANA-04", 4, _areas())
	for i in 15:
		Mastery.push(Profile.context_window(profile, "din_rin", "vowel"), true)
		Mastery.push(Profile.context_window(profile, "din_rin", "consonant"), true)
		Mastery.push(Profile.context_window(profile, "din_rin", "wy"), i >= 4)  # 11 of 15
	var trainer := _trainer("paligsahan", profile)
	check(not trainer.area_passed(), "11 of 15 in w/y blocks the island")
	check(trainer.gate_status().vowel.passed and not trainer.gate_status().wy.passed, "lamps")


func test_contest_miss_gives_medium_help_for_two() -> void:
	var profile := Profile.create("ANA-04", 4, _areas())
	_set_help(profile, 0)
	var trainer := _trainer("paligsahan", profile)
	var shown := trainer.next_round()
	var context: String = shown.context
	trainer.submit(_other(shown))
	trainer.submit(shown.answer)
	profile.help[context] = {"level": 0, "streak": 0}  # look only at the contest rule
	var levels: Array = []
	for i in 30:
		var next := trainer.next_round()
		if next.context == context:
			levels.append(next.help_level)
		trainer.submit(next.answer)
	check_eq(levels.slice(0, 3), [1, 1, 0], "medium help for the next two of that context")


func test_coins_bituin_and_daily_stamp() -> void:
	var profile := Profile.create("ANA-04", 4, _areas())
	var trainer := _trainer("pampang", profile)
	var result := _play(trainer, 11)
	check_eq(profile.coins, 11, "coins")
	check_eq(profile.bituin, 11, "bituin")
	check(not result.rewards.stamp, "no stamp at 11")
	result = _play(trainer, 1)
	check(result.rewards.stamp, "stamp at 12")
	check_eq(profile.stamps, ["2026-12-05"], "stamp saved")
	_play(trainer, 3)
	check_eq(profile.stamps.size(), 1, "one stamp a day")
	_play(trainer, 2, false)
	check_eq(profile.bituin, 15, "retried answers give nothing")
	trainer.today = "2026-12-06"
	_play(trainer, 1)
	check_eq(profile.today, {"date": "2026-12-06", "stars": 1}, "new day starts at 0")
	var journal_total := 0
	for id in profile.caught:
		journal_total += profile.caught[id]
	check_eq(journal_total, 16, "catch journal has every first-try sentence")


func test_repair_station_shown_form() -> void:
	var trainer := _trainer("palengke")
	var standard := 0
	for i in 20:
		var shown := trainer.next_round()
		check(shown.shown_form in shown.options, "shown form is a pair word")
		if shown.shown_form == shown.answer:
			standard += 1
		trainer.submit(shown.answer)
	check(standard > 3 and standard < 17, "both forms are shown (%d standard)" % standard)


func test_review_of_earlier_islands() -> void:
	var areas := _areas()
	var profile := Profile.create("ANA-04", 4, areas)
	_set_help(profile, 0)
	var trainer := _trainer("takbo", profile, 1)
	var review := 0
	for i in 100:
		var shown := trainer.next_round()
		if shown.is_review:
			review += 1
			check_eq(shown.pair, "din_rin", "review is from Isla Bukal")
		trainer.submit(shown.answer)
	check(review >= 15 and review <= 45, "about 30%% review (%d of 100)" % review)
	var counted := 0
	for context in ["vowel", "consonant", "wy"]:
		counted += Profile.context_window(profile, "daw_raw", context).size()
	check(counted <= 45, "review sentences do not fill Isla Loro's gate")


# --- Profile and Store (REQ-101, REQ-115, REQ-501, REQ-508) ---

func test_profile_code() -> void:
	check_eq(Profile.clean_code(" ana-04 "), "ANA-04", "upper case")
	check_eq(Profile.clean_code("a.n a!"), "ANA", "other characters removed")
	check_eq(Profile.clean_code("ABCDEFGHIJKL"), "ABCDEFGHIJ", "cut to 10")
	check_eq(Profile.clean_code("Niño"), "NINO", "Ñ becomes N, not dropped")
	check_eq(Profile.clean_code("José"), "JOSE", "accented letters become plain letters")
	check(not Profile.is_valid_code("A"), "1 character is too short")
	check(Profile.is_valid_code("AB"), "2 characters")
	var tester := Profile.create("TEST-1", 4, _areas())
	check(tester.boat and tester.areas.daw_raw.unlocked, "tester opens everything")


func test_old_save_files() -> void:
	var old := {"code": "OLD-1", "grade": 4, "bituin": 9, "areas": {"din_rin": {"unlocked": true}}}
	Profile.ensure_areas(old, _areas())
	check_eq(old.bituin, 9, "progress kept")
	check(old.areas.has("daw_raw") and not old.areas.daw_raw.unlocked, "new island added, locked")
	check(old.areas.din_rin.stations.has("paligsahan"), "stations added")
	check_eq(old.coins, 0, "missing counters added")


func test_store_save_load_and_log() -> void:
	DirAccess.remove_absolute(TEST_PROFILES)
	for file_name in ["attempts.csv", "sessions.csv"]:
		DirAccess.remove_absolute(TEST_LOGS.path_join(file_name))
	var log: Node = load("res://scripts/autoload/attempt_log.gd").new()
	log.logs_dir = TEST_LOGS
	var store: Node = load("res://scripts/autoload/store.gd").new()
	store.profiles_path = TEST_PROFILES
	store.attempt_log = log
	store.load_areas()
	store.load_profiles()
	check_eq(store.bituin(), 0, "0 bituin before sign-in")
	check(not store.sign_in("a", 4).ok, "short code refused")
	check(store.sign_in("ana-04", 4).ok, "sign in")
	check(store.is_station_open("din_rin", "pampang"), "first station open")
	check(not store.is_station_open("din_rin", "palengke"), "second station locked")
	check(store.make_trainer("daw_raw", "takbo") == null, "locked island gives no trainer")
	var trainer: Trainer = store.make_trainer("din_rin", "pampang")
	trainer.today = "2026-12-05"
	for i in 5:
		var shown := trainer.next_round()
		store.answer(trainer, shown.answer, 1500)
	var shown := trainer.next_round()
	store.answer(trainer, _other(shown), 900)
	store.answer(trainer, shown.answer, 700)
	check_eq(store.bituin(), 5, "5 bituin")

	var reloaded: Node = load("res://scripts/autoload/store.gd").new()
	reloaded.profiles_path = TEST_PROFILES
	reloaded.load_areas()
	reloaded.load_profiles()
	check_eq(reloaded.saved_codes(), ["ANA-04"] as Array[String], "saved code listed")
	check_eq(reloaded.last_code, "ANA-04", "last code")
	var profile: Dictionary = reloaded.profiles["ANA-04"]
	check_eq(profile.bituin, 5, "bituin saved after every answer")
	check(profile.bituin is int, "numbers come back as int")
	check_eq(profile.coins, 5, "coins saved")
	check_eq(profile.review.size(), 1, "review queue saved")
	check(not FileAccess.file_exists(TEST_PROFILES + ".tmp"), "no temp file left")

	var attempts: Array[Dictionary] = log.read_csv("attempts.csv")
	check_eq(attempts.size(), 7, "one row per answer")
	check_eq(attempts[0].size(), 22, "22 columns")
	check_eq(attempts[5].feedback_shown, "explain", "feedback logged")
	check_eq(attempts[6].first_attempt, "false", "retry logged")
	check_eq(attempts[0].time_ms, "1500", "time logged")
	var sessions: Array[Dictionary] = log.read_csv("sessions.csv")
	check_eq(sessions.size(), 1, "one session row")
	check_eq(sessions[0].session_number, "1", "first session")
	for node in [log, store, reloaded]:
		node.free()


# --- Boat (REQ-201) ---

func test_coins_and_boat() -> void:
	var profile := Profile.create("ANA-04", 4, _areas())
	profile.coins = 49
	check_eq(Boat.coins_missing(profile), 1, "1 coin missing")
	check(not Boat.can_upgrade(profile), "not enough coins")
	profile.coins = 60
	check(not Boat.can_upgrade(profile), "medal needed")
	check(not Boat.can_reach(profile, 1), "raft cannot reach Isla Loro")
	profile.areas.din_rin.mastered = true
	check(Boat.upgrade(profile), "boat built")
	check_eq(profile.coins, 10, "50 coins taken")
	check(Boat.has_boat(profile) and Boat.can_reach(profile, 1), "boat reaches Isla Loro")
	check(not Boat.upgrade(profile), "only one boat")
	check_eq(profile.coins, 10, "no second charge")


func test_boat_medal_setting_can_be_switched_off() -> void:
	check(Boat.require_medal(), "the medal is needed by default (project.godot)")
	var profile := Profile.create("ANA-04", 4, _areas())
	profile.coins = 50
	check(not Boat.can_upgrade(profile), "50 coins alone are not enough")
	ProjectSettings.set_setting(Boat.REQUIRE_MEDAL_SETTING, false)
	check(not Boat.require_medal(), "the setting switches the medal rule off")
	check(Boat.can_upgrade(profile), "with the rule off, 50 coins build the boat")
	profile.coins = 49
	check(not Boat.can_upgrade(profile), "the coins are still needed")
	ProjectSettings.set_setting(Boat.REQUIRE_MEDAL_SETTING, true)
	check(Boat.require_medal(), "switched back on")


func test_boat_news_lines() -> void:
	check_eq(Texts.BOAT_NEWS.size(), 3, "three changes: faster, no buoys, Isla Loro")
	for line: String in Texts.BOAT_NEWS + [Texts.BOAT_NEWS_TITLE, Texts.BOAT_NEWS_FROM, Texts.BOAT_DONE]:
		var words := line.replace("!", " ").replace(".", " ").replace(":", " ").split(" ", false)
		check(not "mali" in Array(words).map(func(w: String) -> String: return w.to_lower()), "boat line never says mali")
		check(line.length() <= 60, "short enough for Grade 4 (%s)" % line)
		for i in range(1, words.size()):
			for pair: String in RuleEngine.PAIRS:
				if RuleEngine.is_pair_word(words[i].to_lower(), pair):
					check_eq(words[i].to_lower(), RuleEngine.decide(words[i - 1], pair).answer, "'%s %s' follows the rule" % [words[i - 1], words[i]])


func test_boat_is_faster_and_has_no_buoys() -> void:
	check(Boat.BOAT_SPEED > Boat.RAFT_SPEED, "the boat is faster than the raft")
	check(not SeaLayout.buoy_positions(false).is_empty(), "the raft has its buoys")
	check(SeaLayout.buoy_positions(true).is_empty(), "the buoys are gone with the boat")
	var loro := SeaLayout.dock_position(SeaLayout.PATH_POSITIONS[1])
	check(SeaLayout.area(true).has_point(Vector2(loro.x, loro.z)), "the boat reaches the Isla Loro dock")
	var boat := BoatModel.make()
	var meshes := boat.find_children("*", "MeshInstance3D", true, false)
	check(meshes.size() >= 8, "the boat has a hull, outriggers, cross-poles, mast and sail (%d parts)" % meshes.size())
	check(boat.get_node_or_null("Hull") != null and boat.get_node_or_null("Rig/Sail") != null, "hull and sail are there")
	var box := AABB()
	for mesh: MeshInstance3D in meshes:
		if mesh.get_parent() == boat:  # the hull and outriggers, not the turned sail
			box = box.merge(mesh.transform * mesh.get_aabb())
	check(box.size.z > 4.0 and box.size.x > 4.0, "a long hull with outriggers on both sides (%s)" % box.size)
	check(box.size.z > box.size.x * 0.9, "the bow points forward (+z), the way the vessel sails")
	check(BoatModel.CHILD_AT.y < BoatModel.GUNWALE, "the child stands inside the hull")
	boat.free()


# --- Research summary and export (REQ-502) ---

## One attempts.csv row as AttemptLog.read_csv gives it (every value a String).
func _attempt(code: String, area: String, task: String, pair: String, context: String,
		correct: bool, first := true, counted := true, review := false) -> Dictionary:
	return {
		"learner_code": code, "area": area, "task": task, "pair": pair, "context": context,
		"correct": str(correct).to_lower(), "first_attempt": str(first).to_lower(),
		"counted_for_gate": str(counted).to_lower(), "is_review": str(review).to_lower(),
	}


func _summary_row(rows: Array, code: String, metric: String, key: String) -> Dictionary:
	for row: Dictionary in rows:
		if row.learner_code == code and row.metric == metric and row.key == key:
			return row
	return {}


func test_stats_summary() -> void:
	var attempts: Array = []
	# ANA-04 on Isla Bukal: 15 counted vowel first attempts, 12 right (passes 12 of 15).
	for i in 15:
		attempts.append(_attempt("ANA-04", "din_rin", "build", "din_rin", "vowel", i >= 3))
	# A retry (not a first attempt) is never counted.
	attempts.append(_attempt("ANA-04", "din_rin", "build", "din_rin", "vowel", true, false, false))
	# Consonant: 2 first attempts, 1 right, one of them at full help (not counted for the gate).
	attempts.append(_attempt("ANA-04", "din_rin", "repair", "din_rin", "consonant", true, true, false))
	attempts.append(_attempt("ANA-04", "din_rin", "repair", "din_rin", "consonant", false))
	# Isla Loro: a review sentence of din/rin and one daw/raw sentence.
	attempts.append(_attempt("ANA-04", "daw_raw", "run", "din_rin", "vowel", true, true, true, true))
	attempts.append(_attempt("ANA-04", "daw_raw", "run", "daw_raw", "wy", true))
	attempts.append(_attempt("BEN-05", "din_rin", "build", "din_rin", "vowel", false))
	var sessions: Array = [
		{"learner_code": "ANA-04"}, {"learner_code": "ANA-04"}, {"learner_code": "BEN-05"}]
	var profile := Profile.create("ANA-04", 4, _areas())
	profile.areas.din_rin.mastered = true
	profile.areas.din_rin.stations.pampang.passed = true
	profile.areas.din_rin.stations.palengke.passed = true
	var rows := Stats.summarize(attempts, sessions, {"ANA-04": profile, "CARL-6": Profile.create("CARL-6", 6, _areas())})

	check_eq(rows[0].learner_code, "ANA-04", "learners sorted by code")
	check(not _summary_row(rows, "CARL-6", Stats.SESSIONS_PLAYED, "").is_empty(), "learner with a profile but no answers is listed")
	check_eq(_summary_row(rows, "ANA-04", Stats.SESSIONS_PLAYED, "").n, "2", "sessions played")
	check_eq(_summary_row(rows, "BEN-05", Stats.SESSIONS_PLAYED, "").n, "1", "sessions of another learner")

	var by_pair := _summary_row(rows, "ANA-04", Stats.BY_PAIR, "din_rin")
	check_eq([by_pair.n, by_pair.n_correct, by_pair.accuracy], ["18", "14", "0.778"], "first attempts per pair (retry left out)")
	var by_context := _summary_row(rows, "ANA-04", Stats.BY_CONTEXT, "vowel")
	check_eq([by_context.n, by_context.n_correct], ["16", "13"], "first attempts per context")
	var by_task := _summary_row(rows, "ANA-04", Stats.BY_TASK, "repair")
	check_eq([by_task.n, by_task.n_correct, by_task.accuracy], ["2", "1", "0.500"], "first attempts per station type")
	check_eq(_summary_row(rows, "ANA-04", Stats.BY_TASK, "run").n, "2", "running station counted")

	var all_vowel := _summary_row(rows, "ANA-04", Stats.LAST15_ALL, "vowel")
	check_eq([all_vowel.n, all_vowel.n_correct, all_vowel.passed], ["15", "13", "true"], "last 15 of all first attempts (review included)")
	var gate_vowel := _summary_row(rows, "ANA-04", Stats.LAST15_GATE, "din_rin/vowel")
	check_eq([gate_vowel.n, gate_vowel.n_correct, gate_vowel.passed], ["15", "12", "true"], "gate window: 12 of 15 passes")
	check(_summary_row(rows, "ANA-04", Stats.LAST15_GATE, "daw_raw/vowel").is_empty(), "review sentence not in the gate window")
	var gate_consonant := _summary_row(rows, "ANA-04", Stats.LAST15_GATE, "din_rin/consonant")
	check_eq([gate_consonant.n, gate_consonant.n_correct, gate_consonant.passed], ["1", "0", "false"], "full-help answer not counted; short window does not pass")
	check_eq(_summary_row(rows, "ANA-04", Stats.LAST15_ALL, "consonant").n, "2", "all first attempts include full help")

	var bukal := _summary_row(rows, "ANA-04", Stats.AREA_PROGRESS, "din_rin")
	check_eq([bukal.n, bukal.n_correct, bukal.passed], ["3", "2", "true"], "progress on Isla Bukal")
	check_eq(_summary_row(rows, "ANA-04", Stats.AREA_PROGRESS, "daw_raw").passed, "false", "Isla Loro not won")
	check(_summary_row(rows, "BEN-05", Stats.AREA_PROGRESS, "din_rin").is_empty(), "no progress rows without a profile")

	var csv := Stats.to_csv(rows)
	check(csv.begins_with("learner_code,metric,key,n,n_correct,accuracy,passed\n"), "summary.csv header")
	check_eq(csv.count("\n"), rows.size() + 1, "one line per row")
	check_eq(Stats._csv_line(["a,b", "say \"hi\""]), "\"a,b\",\"say \"\"hi\"\"\"", "CSV quoting")
	check(Stats.summarize([], [], {}).is_empty(), "nothing logged, nothing summarised")


func test_export_zip() -> void:
	var logs := "user://test_export_logs"
	var exports := "user://test_exports"
	for dir_path in [logs, exports]:
		DirAccess.make_dir_recursive_absolute(dir_path)
		for file_name in DirAccess.get_files_at(dir_path):
			DirAccess.remove_absolute(dir_path.path_join(file_name))
	var log: Node = load("res://scripts/autoload/attempt_log.gd").new()
	log.logs_dir = logs
	log.exports_dir = exports

	var empty: Dictionary = log.export_all({})
	check(empty.ok, "export works before anything is logged")
	check_eq(empty.attempts, 0, "no answers yet")

	var profile := Profile.create("ANA-04", 4, _areas())
	profile.sessions = 1
	log.start_session(profile)
	var trainer := _trainer("pampang", profile)
	for i in 3:
		var shown := trainer.next_round()
		log.log_attempt(profile, trainer.submit(shown.answer), 1200)
	var result: Dictionary = log.export_all({"ANA-04": profile})
	check(result.ok, "export ok")
	check_eq(result.attempts, 3, "number of answers for the message")
	check(result.zip.begins_with(exports), "ZIP written to the exports folder")
	check(result.name.ends_with(".zip"), "ZIP file name")

	var zip := ZIPReader.new()
	check_eq(zip.open(result.zip), OK, "ZIP opens")
	var files := Array(zip.get_files())
	files.sort()
	check_eq(files, ["attempts.csv", "sessions.csv", "summary.csv"], "three CSV files in the ZIP")
	var attempts_text := zip.read_file("attempts.csv").get_string_from_utf8()
	check_eq(attempts_text.strip_edges().split("\n").size(), 4, "header and 3 answers")
	var summary_text := zip.read_file("summary.csv").get_string_from_utf8()
	check(summary_text.contains("ANA-04,first_attempt_by_pair,din_rin,3,3,1.000,"), "summary inside the ZIP")
	check(summary_text.contains("ANA-04,sessions_played,,1,,,"), "sessions inside the summary")
	zip.close()

	var copy_path := OS.get_user_data_dir().path_join("test_exports/copied.zip")
	check(log.copy_file(result.zip, copy_path), "copy to the chosen place")
	check(FileAccess.file_exists(copy_path), "copy exists")
	check(not FileAccess.file_exists("user://logs/attempts.csv") or not FileAccess.get_file_as_string("user://logs/attempts.csv").contains(log.session_id),
		"test answers never reach the research log")
	log.free()



# --- Read-aloud (REQ-106) ---

func test_speech_voice_choice() -> void:
	var english := {"id": "en-voice", "language": "en_US"}
	var filipino := {"id": "fil-voice", "language": "fil_PH"}
	var tagalog := {"id": "tl-voice", "language": "tl"}
	check_eq(Speech.pick_voice([]), "", "no voices, no Filipino voice")
	check_eq(Speech.pick_voice([english]), "", "an English voice is never used")
	check_eq(Speech.pick_voice([english, filipino]), "fil-voice", "Filipino voice found")
	check_eq(Speech.pick_voice([tagalog, filipino]), "tl-voice", "Tagalog voice found (first match)")
	check_eq(Speech.pick_voice([{"id": "x", "language": "FIL-PH"}]), "x", "language code is case-insensitive")
	check_eq(Speech.pick_voice([{"id": "fin", "language": "fi_FI"}, {"id": "til", "language": "tlh"}]), "",
		"Finnish and other look-alike codes are not Filipino")


func test_speech_silent_when_headless() -> void:
	check(not Speech.is_supported(), "headless runs never speak")
	check(not Speech.has_voice(), "no voice when headless")
	check(not Speech.say("Masaya rin ang mga bata sa pista."), "say() does nothing without a voice")
	check(not Speech.say("   "), "an empty sentence is never spoken")
	check(bool(ProjectSettings.get_setting("audio/general/text_to_speech", false)), "text-to-speech is on in project settings")


# --- Pampang 3D fishing (REQ-106) ---

func test_fishing_fish_by_help_level() -> void:
	var r := RuleEngine.FORM_R
	var d := RuleEngine.FORM_D
	check_eq(FishLook.fish_model(2, r, "vowel"), "fish_open", "full help, r form: soft fan tail")
	check_eq(FishLook.fish_model(2, r, "wy"), "fish_open", "full help, w/y: soft fan tail")
	check_eq(FishLook.fish_model(2, d, "consonant"), "fish_shut", "full help, d form: hard spike tail")
	check_eq(FishLook.fish_model(2, d, "exception"), "fish_spiny", "full help, exception: spiny tail")
	check_eq(FishLook.fish_model(1, r, "vowel"), "fish_plain", "medium help: plain fish")
	check_eq(FishLook.fish_model(1, d, "consonant"), "fish_plain", "medium help hides the spike too")
	check_eq(FishLook.fish_model(0, d, "exception"), "fish_plain", "no help: plain fish")
	check(FishLook.glows(2) and FishLook.glows(1), "ending glows at help 2 and 1")
	check(not FishLook.glows(0), "no glow at help 0")
	for model in ["fish_open", "fish_shut", "fish_plain", "fish_spiny"]:
		check(ResourceLoader.exists(FishLook.FISH_DIR + model + ".glb"), model + " model exists")


func test_fishing_texts() -> void:
	check_eq(FishLook.word_bbcode("Masipag", "g", true), "Masipa[color=%s]g[/color]" % FishLook.GLOW, "ending glows")
	check_eq(FishLook.word_bbcode("Masipag", "g", false), "Masipag", "no glow without help")
	check_eq(FishLook.word_bbcode("Ako", "x", true), "Ako", "no glow when the ending does not match")
	var item := {"sentence": "Masipag ___ si Lito sa bukid."}
	check_eq(FishLook.sentence_bbcode(item, "din"),
		"Masipag [color=%s]din[/color] si Lito sa bukid." % FishLook.WORD_COLOUR, "d/r word in colour")
	check(not Texts.FISH_CAST.is_empty(), "cast prompt text")
	for form in [RuleEngine.FORM_R, RuleEngine.FORM_D]:
		check(Texts.MOVES[Texts.GAME_FISHING].has(form), "fishing move for the %s form" % form)


func test_fishing_routes_pampang_only() -> void:
	var areas := _areas()
	var bukal: Dictionary = areas[0]
	var loro: Dictionary = areas[1]
	check(FishLook.handles(bukal, "pampang"), "Pampang opens the 3D fishing scene")
	check(not FishLook.handles(bukal, "palengke"), "Palengke stays on the 2D screen")
	check(not FishLook.handles(bukal, "paligsahan"), "Paligsahan is not Pampang (it has its own scene)")
	check(not FishLook.handles(loro, "takbo"), "running is not fishing")
	check(not FishLook.handles(bukal, "nowhere"), "unknown station")


func test_move_buttons_have_icon_and_word() -> void:
	# REQ-510: a large button per move with an icon and its move word.
	for form in [RuleEngine.FORM_R, RuleEngine.FORM_D]:
		var b := MoveButton.for_move(Texts.GAME_FISHING, form)
		check_eq(b.text, Texts.MOVES[Texts.GAME_FISHING][form], "%s button shows its move word" % form)
		check(b.icon != null, "%s button has its icon" % form)
		check(b.custom_minimum_size.x >= 200 and b.custom_minimum_size.y >= 120, "%s button is a large tap target" % form)
		b.free()
	check(MoveButton.COLOURS[RuleEngine.FORM_R] != MoveButton.COLOURS[RuleEngine.FORM_D], "each move keeps its own colour")


# --- Palengke: Aling Nena's market stall, proofreading (REQ-107) ---

## One Palengke fish as the learner plays it: SARIWA when the form on the fish is the
## standard one, else IBALIK and then the right move. `keep_wrong` presses SARIWA on a
## wrong fish first. Returns the result of the answer that landed the fish.
func _market_fish(trainer: Trainer, keep_wrong := false) -> Dictionary:
	var shown := trainer.next_round()
	if MarketLook.keep_is_right(shown):
		return trainer.submit(shown.shown_form)  # SARIWA
	if keep_wrong:
		trainer.submit(shown.shown_form)  # SARIWA on a fish that is not fresh
	return trainer.submit(shown.answer)  # IBALIK, then ROLYO or DAGIT


func test_palengke_routes_repair_only() -> void:
	var areas := _areas()
	var bukal: Dictionary = areas[0]
	check(MarketLook.handles(bukal, "palengke"), "Palengke opens Aling Nena's stall")
	check(not MarketLook.handles(bukal, "pampang"), "Pampang is not the market")
	check(not MarketLook.handles(bukal, "paligsahan"), "the contest is not the market")
	check(not MarketLook.handles(areas[1], "takbo"), "running is not the market")
	check(not MarketLook.handles(bukal, "nowhere"), "unknown station")
	for station: Dictionary in bukal.stations:
		check(not (MarketLook.handles(bukal, station.id) and FishLook.handles(bukal, station.id)),
			"%s opens one scene only" % station.id)


func test_palengke_sentence_on_the_fish() -> void:
	var shown := {"sentence": "Malakas ___ ang ulan.", "word_before": "Malakas", "ending": "s", "shown_form": "rin"}
	var form := "[color=%s][u]rin[/u][/color]" % MarketLook.SHOWN_COLOUR
	check_eq(MarketLook.sentence_bbcode(shown, true),
		"Malaka[color=%s]s[/color] %s ang ulan." % [FishLook.GLOW, form], "ending glows, shown form marked")
	check_eq(MarketLook.sentence_bbcode(shown, false), "Malakas %s ang ulan." % form, "no glow at help 0")
	var inside := {"sentence": "Si Ana ___ ang kumanta.", "word_before": "Ana", "ending": "a", "shown_form": "din"}
	check(MarketLook.sentence_bbcode(inside, true).begins_with("Si An[color="), "word before mid-sentence glows")
	var odd := {"sentence": "Ako ___ ay aalis.", "word_before": "Ikaw", "ending": "w", "shown_form": "rin"}
	check(MarketLook.sentence_bbcode(odd, true).begins_with("Ako [color=%s]" % MarketLook.SHOWN_COLOUR),
		"no glow when the word before is not before the blank")


func test_palengke_keep_and_throw_back() -> void:
	var trainer := _trainer("palengke")
	var kept := 0
	var thrown := 0
	for i in 30:
		var shown := trainer.next_round()
		check(int(shown.help_level) <= 1, "help is capped at 1")
		var form := RuleEngine.FORM_R if shown.answer == RuleEngine.word_for(shown.pair, RuleEngine.FORM_R) else RuleEngine.FORM_D
		check_eq(FishLook.fish_model(shown.help_level, form, shown.context), FishLook.FISH_PLAIN, "always the plain fish")
		var result := trainer.submit(shown.shown_form)  # SARIWA
		check_eq(result.chosen, shown.shown_form, "SARIWA answers with the shown form")
		check_eq(result.shown_form, shown.shown_form, "the shown form is logged")
		check_eq(result.task, StationTypes.REPAIR, "logged as the repair task")
		check_eq(result.correct, MarketLook.keep_is_right(shown), "SARIWA is right only on a fresh fish")
		if result.correct:
			kept += 1
			check(result.counted_for_gate, "a first-try SARIWA at help <= 1 counts")
			continue
		thrown += 1
		check(not result.feedback.hint.is_empty(), "a wrong SARIWA gives the hint")
		var landed := trainer.submit(shown.answer)  # IBALIK, then the move
		check(landed.correct and not landed.first_attempt, "IBALIK then the right move lands it")
		check(not landed.counted_for_gate, "the retry does not count")
		check(int(landed.help_level) <= 1, "the retry help stays at 1 or less")
	check(kept > 3 and thrown > 3, "both fresh and not-fresh fish came (%d, %d)" % [kept, thrown])


func test_palengke_throw_back_then_move_counts() -> void:
	var trainer := _trainer("palengke")
	for i in 20:
		var shown := trainer.next_round()
		# IBALIK on any fish, then the move: the move is the first answer and counts.
		var result := trainer.submit(shown.answer)
		check(result.correct and result.first_attempt and result.counted_for_gate, "IBALIK then the right move counts")
		check_eq(result.shown_form, shown.shown_form, "the shown form is logged after IBALIK too")
		var other := trainer.next_round()
		var wrong: String = RuleEngine.decide(other.word_before, other.pair).other
		var missed := trainer.submit(wrong)
		check(not missed.correct and not missed.feedback.hint.is_empty(), "a wrong move after IBALIK gives the hint")
		trainer.submit(other.answer)


func test_palengke_passes_at_8_of_10() -> void:
	var profile := Profile.create("ANA-04", 4, _areas())
	var trainer := _trainer("palengke", profile)
	var result := {}
	for i in 7:
		result = _market_fish(trainer)
	check(not result.station_passed, "7 fish do not pass")
	var misses := 0
	while misses < 2:
		var shown := trainer.next_round()
		var wrong: String = shown.shown_form if not MarketLook.keep_is_right(shown) else RuleEngine.decide(shown.word_before, shown.pair).other
		result = trainer.submit(wrong)
		trainer.submit(shown.answer)
		misses += 1
	check(not result.station_passed, "misses do not pass")
	result = _market_fish(trainer)
	check_eq(trainer.station_progress().count, 10, "10 counted first attempts")
	check_eq(trainer.station_progress().correct, 8, "8 of 10 correct")
	check(result.station_passed, "8 of 10 passes Palengke")
	check(profile.areas.din_rin.stations.palengke.passed, "saved as passed")
	# Three SARIWA presses on fish that are not fresh: 7 of 10, not passed.
	var again := _trainer("palengke", Profile.create("BEN-04", 4, _areas()))
	var wrong_keeps := 0
	while again.station_progress().count < 10:
		var shown := again.next_round()
		if wrong_keeps < 3 and not MarketLook.keep_is_right(shown):
			again.submit(shown.shown_form)
			wrong_keeps += 1
		again.submit(shown.answer)
	check_eq(again.station_progress().correct, 7, "a not-fresh SARIWA counts as a miss")
	check(not again.station_progress().passed, "7 of 10 does not pass")


func test_palengke_buttons_have_icon_and_word() -> void:
	# REQ-510: a large button per move with an icon and its word.
	for which in [MarketLook.KEEP, MarketLook.THROW]:
		var b := MarketLook.button(which)
		var word := Texts.PRACTICE_KEEP if which == MarketLook.KEEP else Texts.PRACTICE_THROW
		check_eq(b.text, word, "%s button shows its word" % which)
		check(b.icon != null, "%s button has its icon" % which)
		check(b.custom_minimum_size.x >= 200 and b.custom_minimum_size.y >= 120, "%s button is a large tap target" % which)
		b.free()
	var colours := [MarketLook.COLOURS.keep, MarketLook.COLOURS.throw, MoveButton.COLOURS.r, MoveButton.COLOURS.d]
	for i in colours.size():
		for j in range(i + 1, colours.size()):
			check(colours[i] != colours[j], "SARIWA, IBALIK, ROLYO and DAGIT each keep their own colour")
	for line in [Texts.MARKET_ASK, Texts.MARKET_FRESH, Texts.MARKET_THROWN, Texts.PRACTICE_NOT_FRESH]:
		check(not line.is_empty() and not line.to_lower().contains("mali"), "market line never says mali")


# --- Paligsahan: the kapitan's contest, the mastery gate (REQ-108, REQ-114) ---

func test_contest_routes_test_only() -> void:
	var areas := _areas()
	var bukal: Dictionary = areas[0]
	check(ContestLook.handles(bukal, "paligsahan"), "Paligsahan opens the kapitan's contest")
	check(not ContestLook.handles(bukal, "pampang"), "Pampang is not the contest")
	check(not ContestLook.handles(bukal, "palengke"), "Palengke is not the contest")
	check(not ContestLook.handles(areas[1], "paligsahan"), "Isla Loro's contest is in the running game, not fishing")
	check(not ContestLook.handles(bukal, "nowhere"), "unknown station")
	for station: Dictionary in bukal.stations:
		var scenes := int(FishLook.handles(bukal, station.id)) + int(MarketLook.handles(bukal, station.id)) \
				+ int(ContestLook.handles(bukal, station.id))
		check_eq(scenes, 1, "%s opens exactly one scene" % station.id)


func test_contest_pips_and_lines() -> void:
	var empty := ContestLook.pips([])
	check_eq(empty.size(), Mastery.WINDOW_SIZE, "15 pips")
	check(not empty.has(ContestLook.PIP_RIGHT) and not empty.has(ContestLook.PIP_MISS), "nothing played: all empty")
	var some := ContestLook.pips([1, 0, 1])
	check_eq(some.slice(0, 4), [ContestLook.PIP_RIGHT, ContestLook.PIP_MISS, ContestLook.PIP_RIGHT, ContestLook.PIP_EMPTY],
		"oldest first, then empty")
	var long: Array = []
	for i in 20:
		long.append(0 if i < 5 else 1)
	check(not ContestLook.pips(long).has(ContestLook.PIP_MISS), "only the last 15 are shown")
	check_eq(ContestLook.lamp_line(Mastery.progress([1, 1, 0])), Texts.CONTEST_LAMP_FILLING % [2, 3], "2 of 3 right")
	var full_low: Array = []
	for i in 15:
		full_low.append(1 if i < 11 else 0)
	check_eq(ContestLook.lamp_line(Mastery.progress(full_low)), Texts.CONTEST_LAMP_FULL % [11, 15], "11 of 15: keep going")
	full_low[14] = 1
	check_eq(ContestLook.lamp_line(Mastery.progress(full_low)), Texts.CONTEST_LAMP_LIT, "12 of 15 lights the lamp")
	var status := {"vowel": Mastery.progress(full_low), "consonant": Mastery.progress([1]), "wy": Mastery.progress([])}
	check_eq(ContestLook.lit_count(status), 1, "one lamp lit")
	check_eq(ContestLook.welcome_lines(false)[0], Texts.CONTEST_WELCOME, "the kapitan says the goal")
	check_eq(ContestLook.welcome_lines(true)[0], Texts.CONTEST_ALREADY_WON, "a winner is told they have the medal")
	check_eq(ContestLook.medal_lines("Isla Bukal", false), [Texts.CONTEST_MEDAL % "Isla Bukal", Texts.CONTEST_SEE_AMBO],
		"medal, then Mang Ambo for the boat")
	check_eq(ContestLook.medal_lines("Isla Bukal", true).size(), 1, "no Mang Ambo line with a boat")


func test_contest_board_shows_lamps() -> void:
	var board := ContestBoard.new()
	var trainer := _trainer("paligsahan")
	var windows := {}
	for context: String in trainer.contexts:
		windows[context] = Profile.context_window(trainer.profile, "din_rin", context)
	for i in 15:
		windows.vowel.append(1)
	windows.consonant.append_array([1, 0, 1])
	board.show_status(trainer.gate_status(), windows)
	var shown := board.shown()
	check_eq(shown.size(), 3, "a lamp per context")
	check(shown.vowel.lit and is_equal_approx(shown.vowel.fill, 1.0), "15 of 15: lit")
	check(not shown.consonant.lit and is_equal_approx(shown.consonant.fill, 2.0 / 12.0), "2 right of 12 needed fills a sixth")
	check_eq(shown.consonant.pips[1], ContestLook.PIP_MISS, "a miss shows as a hollow pip")
	check(not shown.wy.lit and shown.wy.fill == 0.0, "w/y not played: dark")
	check_eq(shown.wy.line, Texts.CONTEST_LAMP_FILLING % [0, 0], "w/y line")
	check(ContestBoard.row_width() < 640, "the board leaves room for the HUD box at the top right")
	board.free()


func test_contest_no_help_and_every_first_try_counts() -> void:
	var profile := Profile.create("ANA-04", 4, _areas())
	var trainer := _trainer("paligsahan", profile)
	var missed_context := ""
	var glow_left := 0
	for i in 40:
		var shown := trainer.next_round()
		var form := RuleEngine.FORM_R if shown.answer == RuleEngine.word_for(shown.pair, RuleEngine.FORM_R) else RuleEngine.FORM_D
		check_eq(FishLook.fish_model(shown.help_level, form, shown.context), FishLook.FISH_PLAIN, "always the plain fish")
		check(shown.counts, "every first try counts in the contest")
		if shown.context == missed_context and glow_left > 0:
			check_eq(int(shown.help_level), HelpFader.LEVEL_MEDIUM, "the glow comes back after a miss")
			glow_left -= 1
		else:
			check_eq(int(shown.help_level), HelpFader.LEVEL_NONE, "no help in the contest")
		if i == 3:
			var miss := trainer.submit(RuleEngine.decide(shown.word_before, shown.pair).other)
			check(miss.counted_for_gate and not miss.correct, "a first-try miss counts against the lamp")
			missed_context = shown.context
			glow_left = StationTypes.TEST_HELP_ITEMS
			var retry := trainer.submit(shown.answer)
			check(not retry.counted_for_gate, "the retry does not count")
		else:
			trainer.submit(shown.answer)
	check_eq(glow_left, 0, "the glow came back for exactly two sentences")


func test_contest_lines_use_the_rule() -> void:
	var lines := [Texts.CONTEST_WELCOME, Texts.CONTEST_ALREADY_WON, Texts.CONTEST_BOARD, Texts.CONTEST_LAMP_FILLING,
		Texts.CONTEST_LAMP_FULL, Texts.CONTEST_LAMP_LIT, Texts.CONTEST_LAMP_JUST_LIT, Texts.CONTEST_MEDAL, Texts.CONTEST_SEE_AMBO]
	for line: String in lines:
		# Any din/rin, dito/rito ... in the game's own lines must follow the rule it teaches.
		var words := line.replace("!", " ").replace(".", " ").replace(",", " ").split(" ", false)
		# Word by word, so "Maliwanag" [lit] is fine but "mali" [wrong] never appears.
		check(not line.is_empty() and not "mali" in Array(words).map(func(w: String) -> String: return w.to_lower()),
			"contest line never says mali")
		for i in range(1, words.size()):
			var word := words[i].to_lower()
			for pair: String in RuleEngine.PAIRS:
				if RuleEngine.is_pair_word(word, pair):
					check_eq(word, RuleEngine.decide(words[i - 1], pair).answer, "'%s %s' follows the rule" % [words[i - 1], word])



# --- Isla Loro: Takbo, the messenger's run, and its Paligsahan (REQ-106, REQ-108, GDD 7.2) ---

func test_running_routes_takbo_and_contest() -> void:
	var areas := _areas()
	var loro: Dictionary = areas[1]
	check(RunLook.handles_practice(loro, "takbo"), "Takbo opens the run")
	check(RunLook.handles_contest(loro, "paligsahan"), "Isla Loro's Paligsahan opens the run in full mist")
	check(not RunLook.handles_practice(loro, "paligsahan"), "the contest is not practice")
	check(not RunLook.handles_contest(loro, "takbo"), "Takbo is not the contest")
	check(not RunLook.handles_practice(loro, "nowhere") and not RunLook.handles_contest(loro, "nowhere"), "unknown station")
	for station: Dictionary in areas[0].stations:
		check(not RunLook.handles_practice(areas[0], station.id) and not RunLook.handles_contest(areas[0], station.id),
			"Isla Bukal's %s is not the running game" % station.id)
	for station: Dictionary in loro.stations:
		var scenes := int(FishLook.handles(loro, station.id)) + int(MarketLook.handles(loro, station.id)) \
				+ int(ContestLook.handles(loro, station.id)) + int(RunLook.handles_practice(loro, station.id)) \
				+ int(RunLook.handles_contest(loro, station.id))
		check_eq(scenes, 1, "Isla Loro's %s opens exactly one scene" % station.id)


func test_running_obstacle_by_ending() -> void:
	# A vowel, w or y ending: a stream, leap over it (RAGASA, r form); a consonant: a log, duck (DAPA, d form).
	for item: Dictionary in _bank("daw_raw") + _bank("din_rin"):
		var shown := {"answer": item.answer, "pair": item.pair}
		var form := RunLook.form_of(shown)
		var kind := RunLook.obstacle_for(form)
		if item.context == RuleEngine.CONTEXT_CONSONANT:
			check(form == RuleEngine.FORM_D and kind == RunLook.LOG, "%s: consonant -> log -> DAPA" % item.id)
		else:
			check(form == RuleEngine.FORM_R and kind == RunLook.STREAM, "%s: vowel or w/y -> stream -> RAGASA" % item.id)
	check_eq(Texts.MOVES[Texts.GAME_RUNNING][RuleEngine.FORM_R], "RAGASA", "the r form is RAGASA (leap)")
	check_eq(Texts.MOVES[Texts.GAME_RUNNING][RuleEngine.FORM_D], "DAPA", "the d form is DAPA (duck)")


func test_running_help_is_mist() -> void:
	check(RunLook.obstacle_seen(HelpFader.LEVEL_FULL) and RunLook.glows(HelpFader.LEVEL_FULL), "full help: obstacle seen, ending glows")
	check(not RunLook.obstacle_seen(HelpFader.LEVEL_MEDIUM) and RunLook.glows(HelpFader.LEVEL_MEDIUM), "medium help: the sign only, ending glows")
	check(not RunLook.obstacle_seen(HelpFader.LEVEL_NONE) and not RunLook.glows(HelpFader.LEVEL_NONE), "no help: the sign only, no glow")
	check(RunLook.mist(HelpFader.LEVEL_NONE) > RunLook.mist(HelpFader.LEVEL_MEDIUM), "less help, more mist")
	check_eq(RunLook.mist(HelpFader.LEVEL_FULL), 0.0, "full help: clear air")
	check_eq(RunLook.lane_x(-3), RunLook.LANES[0], "lanes clamp left")
	check_eq(RunLook.lane_x(9), RunLook.LANES[2], "lanes clamp right")


func test_running_contest_has_no_help() -> void:
	var profile := Profile.create("ANA-04", 4, _areas())
	profile.areas.daw_raw.unlocked = true
	var trainer := _trainer("paligsahan", profile, 1)
	var glow_left := 0
	var missed_context := ""
	for i in 30:
		var shown := trainer.next_round()
		check(shown.counts, "every first try counts in Isla Loro's contest")
		check(not RunLook.obstacle_seen(shown.help_level), "the contest never shows the stream or log first")
		if shown.context == missed_context and glow_left > 0 and not shown.is_review:
			check(RunLook.glows(shown.help_level), "the glow comes back after a miss")
			glow_left -= 1
		elif glow_left == 0:
			check_eq(RunLook.mist(shown.help_level), RunLook.mist(HelpFader.LEVEL_NONE), "full mist in the contest")
		if i == 2:
			trainer.submit(RuleEngine.decide(shown.word_before, shown.pair).other)
			missed_context = shown.context
			glow_left = StationTypes.TEST_HELP_ITEMS
		trainer.submit(shown.answer)


func test_running_pieces() -> void:
	var gate := RunProps.gate()
	check(gate.get_child_count() > 4, "the gate has posts, a crossbar and a board")
	var stream := RunProps.obstacle(RunLook.STREAM)
	var log_piece := RunProps.obstacle(RunLook.LOG)
	check_eq(stream.name, "Stream", "the r form gets the stream")
	check_eq(log_piece.name, "Log", "the d form gets the log")
	check(RunProps.LOG_HEIGHT > 1.0 and RunProps.LOG_HEIGHT < 1.8, "the log is at a child's head height")
	var parrot := RunProps.parrot()
	check(AnimatedModel.find_animation_player(parrot) != null, "the loro is the animated Blender model")
	for node: Node in [gate, stream, log_piece, parrot, RunProps.coconut()]:
		node.free()


func test_running_move_buttons_have_icon_and_word() -> void:
	for form in [RuleEngine.FORM_R, RuleEngine.FORM_D]:
		var b := MoveButton.for_move(Texts.GAME_RUNNING, form)
		check_eq(b.text, Texts.MOVES[Texts.GAME_RUNNING][form], "%s running button shows its move word" % form)
		check(b.icon != null, "%s running button has its icon" % form)
		check(b.custom_minimum_size.x >= 200 and b.custom_minimum_size.y >= 120, "%s running button is a large tap target" % form)
		b.free()


func test_running_lines_use_the_rule() -> void:
	var lines := [Texts.RUN_START, Texts.RUN_LANES, Texts.RUN_PASSED, Texts.RUN_COCONUTS, Texts.RUN_CONTEST_WELCOME,
		Texts.RUN_CONTEST_ALREADY_WON, Texts.LAOT_SOON, Texts.HUB_SOON, Texts.AREA_MASTERED_LAST]
	for hint_context in ["vowel", "consonant", "wy"]:
		lines.append(Texts.hint(Texts.GAME_RUNNING, hint_context, "a"))
	for line: String in lines:
		var words := line.replace("!", " ").replace(".", " ").replace(",", " ").replace(":", " ").split(" ", false)
		check(not line.is_empty() and not "mali" in Array(words).map(func(w: String) -> String: return w.to_lower()),
			"running line never says mali")
		for i in range(1, words.size()):
			var word := words[i].to_lower()
			for pair: String in RuleEngine.PAIRS:
				if RuleEngine.is_pair_word(word, pair):
					check_eq(word, RuleEngine.decide(words[i - 1], pair).answer, "'%s %s' follows the rule" % [words[i - 1], word])


func test_laot_waits_as_a_placeholder() -> void:
	var loro: Dictionary = _areas()[1]
	check("laot" in StationTypes.COMING_SOON.get("daw_raw", []), "Isla Loro's hub shows Laot as coming soon")
	for station: Dictionary in loro.stations:
		check(station.id != "laot", "Laot is not in the learning path yet, so it never locks the contest")

func test_hud_today_stops_at_the_daily_goal() -> void:
	check_eq(HudStats.today_shown(0), 0, "no bituin yet today")
	check_eq(HudStats.today_shown(7), 7, "below the goal shows the count")
	check_eq(HudStats.today_shown(Trainer.DAILY_GOAL), Trainer.DAILY_GOAL, "the goal shows 12/12")
	check_eq(HudStats.today_shown(19), Trainer.DAILY_GOAL, "past the goal still shows 12/12, not 19/12")
	check(Texts.TODAY.ends_with("/%d" % Trainer.DAILY_GOAL), "the HUD text and the daily goal agree")


func test_talk_panel_shows_one_sentence_at_a_time() -> void:
	var talk := preload("res://scripts/ui/talk_panel.gd")
	var ambo: PackedStringArray = talk.pages_of("Ako si Mang Ambo, gumagawa ng bangka. Manalo ka sa paligsahan sa Isla Bukal at mag-ipon ng 50 barya. Gagawin kong bangkang pangisda ang balsa mo!")
	check_eq(ambo.size(), 3, "Mang Ambo's long talk is three pages")
	check_eq(ambo[2], "Gagawin kong bangkang pangisda ang balsa mo!", "the last page is the last sentence")
	var hut: PackedStringArray = talk.pages_of("Ito ang bahay mo. Gusto mo bang tingnan ang Isla Ko?")
	check_eq(hut.size(), 1, "a very short first sentence joins the next one")
	check_eq(talk.pages_of("Isa lang").size(), 1, "a line with no full stop is one page")
	check_eq(talk.pages_of("May 2.5 na barya ka.").size(), 1, "a dot inside a number does not cut the line")


# --- the sea (REQ-104) ---

func test_sea_buoys_hold_every_side() -> void:
	for has_boat in [false, true]:
		var box := SeaLayout.area(has_boat)
		var start := SeaLayout.home_start()
		var who := "boat" if has_boat else "raft"
		for push in [Vector3(-500, 0, 0), Vector3(500, 0, 0), Vector3(0, 0, 500), Vector3(0, 0, -500)]:
			var stopped := SeaLayout.keep_inside(start + push, has_boat)
			check(box.has_point(Vector2(stopped.x, stopped.z)) or box.end.x == stopped.x or box.end.y == stopped.z,
				"%s stops at the buoys going %s" % [who, push.normalized()])
			check(not stopped.is_equal_approx(start + push), "%s cannot sail past the buoys %s" % [who, push.normalized()])
		for buoy in SeaLayout.buoy_positions(has_boat):
			check(not box.has_point(Vector2(buoy.x, buoy.z)), "%s buoys are on the edge, not inside" % who)
	check(SeaLayout.RAFT_AREA.encloses(Rect2(SeaLayout.RAFT_AREA.position, SeaLayout.RAFT_AREA.size)) \
		and SeaLayout.BOAT_AREA.encloses(SeaLayout.RAFT_AREA), "the boat's ring takes in the raft's ring")


func test_sea_docks_reachable_and_locked_islands_outside() -> void:
	var area_count := _areas().size()
	var reach := SeaLayout.DOCK_REACH
	check(_dock_inside(SeaLayout.HOME_POSITION, false), "raft reaches the home dock")
	check(_dock_inside(SeaLayout.PATH_POSITIONS[0], false), "raft reaches the Isla Bukal dock")
	check(not _dock_reachable(SeaLayout.PATH_POSITIONS[1], false, reach), "the raft cannot reach the Isla Loro dock")
	for i in area_count:
		check(_dock_inside(SeaLayout.PATH_POSITIONS[i], true), "boat reaches the dock of island %d" % (i + 1))
	for i in range(area_count, SeaLayout.PATH_POSITIONS.size()):
		check(not _dock_reachable(SeaLayout.PATH_POSITIONS[i], true, reach), "planned island %d stays behind the buoys" % (i + 1))
	var centres: Array[Vector3] = [SeaLayout.HOME_POSITION]
	centres.append_array(SeaLayout.PATH_POSITIONS)
	for i in centres.size():
		for j in range(i + 1, centres.size()):
			check(centres[i].distance_to(centres[j]) > SeaLayout.ISLAND_RADIUS * 2 + 10, "islands %d and %d do not overlap" % [i, j])
	var trip := SeaLayout.home_start().distance_to(SeaLayout.dock_position(SeaLayout.PATH_POSITIONS[0])) / Boat.RAFT_SPEED
	check(trip >= 5.0 and trip <= 7.0, "home to Isla Bukal takes 5-7 s on the raft (%.1f s)" % trip)


func _dock_inside(centre: Vector3, has_boat: bool) -> bool:
	var dock := SeaLayout.dock_position(centre)
	return SeaLayout.area(has_boat).has_point(Vector2(dock.x, dock.z))


## True when the vessel can get within `reach` of the island's dock ring.
func _dock_reachable(centre: Vector3, has_boat: bool, reach: float) -> bool:
	var dock := SeaLayout.dock_position(centre)
	var nearest := SeaLayout.keep_inside(dock, has_boat)
	return nearest.distance_to(dock) < reach


func test_sea_edge_tags_move_apart() -> void:
	var boxes: Array[Rect2] = [Rect2(100, 300, 160, 40), Rect2(110, 310, 140, 40), Rect2(100, 300, 120, 40)]
	var moved := SeaLayout.separate_tags(boxes)
	check_eq(moved.size(), 3, "every tag is kept")
	check_eq(moved[0], boxes[0], "the first tag stays where it was")
	for i in moved.size():
		for j in range(i + 1, moved.size()):
			check(not moved[i].intersects(moved[j]), "tags %d and %d do not overlap" % [i, j])
	var top := SeaLayout.separate_tags(boxes, [true, true, true] as Array[bool])
	for i in top.size():
		check_eq(top[i].position.y, boxes[i].position.y, "a top-edge tag %d moves sideways only" % i)
		for j in range(i + 1, top.size()):
			check(not top[i].intersects(top[j]), "top-edge tags %d and %d do not overlap" % [i, j])
	var apart: Array[Rect2] = [Rect2(0, 0, 100, 40), Rect2(500, 500, 100, 40)]
	check_eq(SeaLayout.separate_tags(apart), apart, "tags that do not touch stay put")


func test_sea_buoy_lines() -> void:
	var start := SeaLayout.home_start()
	var north := start + Vector3(0, 0, -500)
	check_eq(SeaLayout.buoy_line(north, false), Texts.SAIL_BUOYS, "the raft's north buoys point to the boat")
	for push in [Vector3(-500, 0, 0), Vector3(500, 0, 0), Vector3(0, 0, 500)]:
		check_eq(SeaLayout.buoy_line(start + push, false), Texts.SAIL_SEA_END, "a side buoy says the sea ends (%s)" % push.normalized())
		check_eq(SeaLayout.buoy_line(start + push, true), Texts.SAIL_SEA_END, "with the boat too (%s)" % push.normalized())
	check_eq(SeaLayout.buoy_line(north, true), Texts.SAIL_SEA_END, "the boat's outer ring never mentions the boat")
	check(not Texts.SAIL_SEA_END.contains("bangka"), "the sea-end line does not mention the boat")


func test_sea_tags_clear_of_each_other_and_joystick() -> void:
	var view := Rect2(8, 8, 1264, 704)
	var joystick := Rect2(30, 450, 240, 240).grow(12)
	var hud := Rect2(660, 64, 604, 106).grow(8)
	var no_go: Array[Rect2] = [joystick, hud, Rect2(0, 0, 1280, 64)]
	# Like Locrene's check-5 screenshots: tags piled on one spot, and one on the joystick.
	var piles := [
		[Rect2(400, 180, 140, 40), Rect2(410, 180, 120, 40), Rect2(480, 180, 160, 40)],
		[Rect2(60, 590, 140, 40), Rect2(40, 600, 140, 40)],
		[Rect2(1100, 120, 160, 40), Rect2(1050, 180, 140, 40), Rect2(1100, 200, 120, 40)],
	]
	var forwards: Array[Vector2] = [Vector2(-0.6, -0.8), Vector2(0.6, -0.8), Vector2(-1, 0)]
	for pile: Array in piles:
		var boxes: Array[Rect2] = []
		boxes.assign(pile)
		var sideways: Array[bool] = []
		for box in boxes:
			sideways.append(box.position.y < 300 or box.position.y > 500)
		var placed := SeaLayout.place_tags(boxes, forwards.slice(0, boxes.size()), sideways, view, no_go)
		for i in placed.size():
			var bounds_i := SeaLayout.tag_bounds(placed[i], forwards[i])
			check(view.encloses(bounds_i), "tag %d stays on screen" % i)
			for area in no_go:
				check(not bounds_i.intersects(area), "tag %d keeps off the joystick, HUD and hint" % i)
			for j in range(i + 1, placed.size()):
				check(not bounds_i.intersects(SeaLayout.tag_bounds(placed[j], forwards[j])), "tags %d and %d do not overlap" % [i, j])


func test_sea_hints_fit_two_lines() -> void:
	var font := ThemeDB.fallback_font
	var longest := ""
	var constants: Dictionary = (Texts as Script).get_script_constant_map()
	for key: String in constants:
		if key.begins_with("SAIL_") and constants[key] is String:
			var text: String = constants[key]
			var width := SeaLayout.hint_width(font, text, 1280)
			check(SeaLayout.hint_lines(font, text, width) <= 2, "%s fits in 2 lines at 1280x720" % key)
			if text.length() > longest.length():
				longest = text
	check(longest == Texts.SAIL_BUOYS or longest.length() > 0, "found the longest sail hint")
	check(SeaLayout.hint_width(font, Texts.SAIL_HINT, 1280) > 1000, "a short hint keeps the whole top line")


## The jump never takes the child off a cliff or up a wall, but can land on a ledge no
## higher than its feet; walking keeps the freeze fix's slope rule.
func test_player_cliff_rule_with_jump() -> void:
	var player: Node3D = load("res://scripts/world/player.gd").new()
	var step: float = player.MAX_STEP
	check(player._can_stand(1.0 + step, 1.0, 1.0, 0.0), "walking over a small edge")
	check(not player._can_stand(1.6, 1.0, 1.0, 0.1), "walking up a cliff stops")
	check(not player._can_stand(0.4 + 0.7, 1.8, 1.8, 0.1), "walking off a cliff stops")
	check(not player._can_stand(NAN, 1.0, 1.0, 0.1), "never into the sea")
	player._airborne = true
	check(player._can_stand(1.6, 1.0, 1.7, 0.1), "a jump lands on a ledge below its feet")
	check(not player._can_stand(2.2, 1.0, 1.7, 0.1), "a jump cannot climb a wall above its feet")
	check(not player._can_stand(0.4 + 0.7, 1.8, 2.4, 0.1), "a jump never goes off a cliff")
	player.free()
