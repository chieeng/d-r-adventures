extends SceneTree
## Automated play-through of the wired game: start screen -> home island -> Maglayag ->
## sail to Isla Bukal -> win Pampang, Palengke (Aling Nena's stall) and the kapitan's contest -> back home -> Mang Ambo
## builds the boat -> sail past the buoys to Isla Loro -> win Takbo (the messenger's run)
## and Isla Loro's Paligsahan (the run in full mist) -> sail on to Isla Kabibe (the 3rd
## island, dito/rito and diyan/riyan in the fishing game) and win its three stations. Uses its own profile and log
## files, never the learners' ones. Run from the project folder:
##   godot --headless --path . -s res://tests/smoke_play.gd

## The north edge of the raft's buoy ring (SeaLayout.RAFT_AREA). Class names that use
## the Store are not used here because this script compiles before that autoload exists.
const BUOY_LINE_Z := -50.0

var _failures: Array[String] = []
var _main: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var store: Node = root.get_node("Store")
	DirAccess.remove_absolute("user://smoke_profiles.json")
	store.profiles_path = "user://smoke_profiles.json"
	store.attempt_log.logs_dir = "user://smoke_logs"
	store.load_profiles()

	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(2)
	var start: Node = _main.screen()
	check(_is(start, "start_screen"), "opens on the start screen")
	_check_export_button(start, store)
	start._sign_in("SMOKE-1", 4)
	await _frames(2)
	check(_main.tutorial != null and paused, "a new player sees how to play first, and the game waits")
	_main.tutorial.skip_button.pressed.emit()
	await _frames(1)
	check(_main.tutorial == null and not paused, "Laktawan closes it and the game goes on")
	check(_main.screen().has_signal("talk_chosen"), "home island after sign-in")
	var hud: CanvasLayer = _main.screen().get_node("HUD")
	check(hud.stats.visible, "HUD stats shown")
	var home: Node = _main.screen()
	check_eq(home.new_signs().size(), 3, "a new player sees '!' over the hut, Mang Ambo and the dock")
	check_eq(home.medals_shown(), 0, "no medals on the stand yet")
	check(not home.lamp_lit(0) and not home.lamp_lit(1), "the signpost's lanterns are dark")
	await _check_walk_and_jump(home)
	home._seen_place("hut")
	check(not home.new_signs().has("hut"), "the hut's '!' goes once the child has been there")
	check(store.current.seen_hints.has("talk_hut"), "and it is remembered")

	# Hut opens Isla Ko, Balik closes it.
	_main.screen().talk_chosen.emit("hut")
	await _frames(2)
	check(_main._isla_ko != null, "Isla Ko opens")
	_main._isla_ko._show_journal()
	_main._isla_ko.closed.emit()
	await _frames(2)

	# Mang Ambo without coins or medal.
	_main.screen().talk_chosen.emit("mang_ambo")
	check(not store.current.boat, "no boat without coins and medal")

	# Maglayag -> sea -> dock at Isla Bukal.
	_main.screen().talk_chosen.emit("dock")
	await _frames(2)
	var sea: Node = _main.screen()
	check(_is(sea, "sail_screen"), "Maglayag opens the sea")
	check(not sea._hud.jump_button.visible, "no jump button at sea")
	await _sail_north(sea)
	check(sea._vessel.position.z >= BUOY_LINE_Z, "raft stops at the buoys")
	check(sea._vessel.get_node_or_null("Bangka") == null, "the raft before the upgrade")
	check_eq(sea._hint, Texts.ISLAND_LOCKED % ["Isla Loro", "Isla Bukal"], "the north buoys say Isla Loro opens with the Isla Bukal medal")
	var hint: Label = sea._hud.get_node("Hint")
	await _frames(1)
	check(hint.get_line_count() <= 2 and hint.get_global_rect().end.x <= hint.get_viewport_rect().size.x,
		"the north buoy hint wraps on screen (%d lines)" % hint.get_line_count())
	_check_tags_everywhere(sea)
	await _check_buoy_sides(sea)
	_check_tags_apart(sea, "at home")
	sea._vessel.position = Vector3(36, 0, 30)  # far south-east: Isla Bukal and Isla Loro both off to the north-west
	await _frames(2)
	_check_tags_apart(sea, "in the south-east")
	sea.place_at("din_rin")
	await _frames(3)
	check(sea._hud.talk_panel.visible, "docking question at Isla Bukal")
	sea._hud.talk_panel._answer(true)
	await _frames(2)
	check(_is(_main.screen(), "island_screen"), "Dumaong opens the island hub")
	check(_main.screen()._hud._jump_enabled, "the island hub has the jump button")
	await _check_hub_villagers(_main.screen())

	for station_id in ["pampang", "palengke", "paligsahan"]:
		if station_id == "pampang":
			# Through Mang Tibo's talk: "Mangisda", the camera glides to him, then the station.
			var hub: Node = _main.screen()
			hub._open_spot = null
			hub._player.global_position = hub.talk_spot("pampang").global_position
			await _frames(2)
			check(hub._hud.talk_panel.visible, "Mang Tibo's talk opens beside him")
			while hub._hud.talk_panel.next_page():
				pass
			hub._hud.talk_panel._on_first()
			await create_timer(1.2).timeout
		else:
			_main.screen().station_chosen.emit(station_id)
			await _frames(2)
		var station: Node = _main.screen()
		# Pampang and Paligsahan are 3D fishing scenes (cast first, then a move), Palengke
		# is Aling Nena's stall; Isla Loro's stations are still 2D.
		# The fish only comes up at the bite, so it is recorded after the move.
		var contest := _is(station, "contest_screen")
		var fishing := _is(station, "fishing_screen") or contest
		var market := _is(station, "palengke_screen")
		check(_is(station, "fishing_screen") == (station_id == "pampang"), station_id + " opens the right scene")
		check(market == (station_id == "palengke"), station_id + " opens the right scene (market)")
		check(contest == (station_id == "paligsahan"), station_id + " opens the right scene (contest)")
		var fish_seen := {}
		if market:
			await _check_market_first_fish(station)
		if contest:
			await _check_contest_first_fish(station)
		if fishing and not contest:
			check(station.cast(), "Pampang: the cast works")
			var first: Dictionary = station.current_round()
			var missed: Dictionary = station.choose("x")
			check(not missed.correct and not missed.feedback.hint.is_empty(), "Pampang: a miss shows the hint")
			check(station.fish_shown() != "fish_plain", "Pampang: a miss brings back the tail")
			for button: Button in station.move_buttons().values():
				check(button.visible and button.icon != null and not button.text.is_empty(), "Pampang: move button with icon and word")
			station.choose(first.answer)
			station.next()
		var rounds := 0
		var kept := 0
		var thrown := 0
		while station._pass_message.is_empty() and rounds < 300:
			if market:
				# Aling Nena's fish: SARIWA when its form is right, else IBALIK and a move.
				var offered: Dictionary = station.current_round()
				if offered.shown_form == offered.answer:
					check(station.keep().correct, "Palengke: SARIWA keeps a fresh fish")
					kept += 1
				else:
					check(station.throw_back(), "Palengke: IBALIK throws the fish back")
					check(station.choose(offered.answer).correct, "Palengke: the move lands it")
					thrown += 1
				if station._pass_message.is_empty():
					station.next()
				rounds += 1
				if rounds % 20 == 0:
					await _frames(1)
				continue
			if fishing:
				station.cast()
			var shown: Dictionary = station.current_round()
			if contest:
				check(int(shown.help_level) <= 1, "Paligsahan: never full help")
			var words: Array = station.answer_words()
			if station._trainer.station_type == StationTypes.REPAIR and not shown.answer in words:
				station._show_move_buttons()  # IBALIK, then the move
			station.choose(shown.answer)
			if fishing:
				fish_seen[station.fish_shown()] = true  # the fish out after the bite
			if station._pass_message.is_empty():
				if fishing:
					station.next()
				else:
					station._on_next()
			rounds += 1
			if rounds % 20 == 0:
				await _frames(1)
		check(not station._pass_message.is_empty(), "%s passed (%d rounds)" % [station_id, rounds])
		if contest:
			check(fish_seen.keys() == ["fish_plain"], "Paligsahan: only the plain fish (%s)" % [fish_seen.keys()])
			var lamps: Dictionary = station.lamps()
			check(lamps.size() == 3, "Paligsahan: three lamps")
			for context: String in lamps:
				check(lamps[context].lit, "Paligsahan: the %s lamp is lit at the win" % context)
			check(station._feedback.text.contains(Texts.CONTEST_MEDAL % "Isla Bukal"), "Paligsahan: the kapitan gives the medal")
			check(station._feedback.text.contains(Texts.CONTEST_SEE_AMBO), "Paligsahan: sends the learner to Mang Ambo")
			await create_timer(1.4).timeout  # the medal flies for ContestScreen.MEDAL_TIME (1.1 s)
			check(station.medal_on_child(), "Paligsahan: the medal hangs on the child")
			station.next()
		elif fishing:
			check(fish_seen.has("fish_plain"), "Pampang: help fades to the plain fish")
			check(fish_seen.has("fish_open") or fish_seen.has("fish_shut"), "Pampang: a tail fish under full help")
			station.next()
		elif market:
			check(kept > 0 and thrown > 0, "Palengke: both SARIWA and IBALIK were played (%d, %d)" % [kept, thrown])
			station.next()
		else:
			station._on_next()
		await _frames(2)
		check(_is(_main.screen(), "island_screen"), "back to the hub after " + station_id)
		var back: Node = _main.screen()
		check_eq(back.sign_of(station_id), "passed", "a star over the villager after " + station_id)
		var villager: Node3D = back.villager_of(station_id)
		check(villager != null and back._player.global_position.distance_to(villager.global_position) < 6.0,
			"the child starts beside the villager after " + station_id)
		check(not back._hud.talk_panel.visible, "the talk does not pop open again after " + station_id)

	check(store.current.areas.din_rin.mastered, "Isla Bukal medal")
	check(store.current.areas.daw_raw.unlocked, "Isla Loro unlocked")
	check(store.current.coins >= 50, "earned at least 50 coins (%d)" % store.current.coins)

	# Back to sea, home, Mang Ambo builds the boat.
	_main.screen().to_sea.emit()
	await _frames(2)
	_main.screen().place_at("")
	await _frames(3)
	_main.screen()._hud.talk_panel._answer(true)
	await _frames(2)
	check(_main.screen().has_signal("talk_chosen"), "docked at home")
	check_eq(_main.screen().medals_shown(), 1, "the Isla Bukal medal hangs on the stand at home")
	check(_main.screen().lamp_lit(0) and not _main.screen().lamp_lit(1), "Isla Bukal's lantern is lit")
	check(not _main.screen().new_signs().has("hut"), "the hut's '!' stays gone")
	var coins_before: int = store.current.coins
	_main.screen().talk_chosen.emit("mang_ambo")
	check(store.current.boat, "boat built")
	check_eq(store.current.coins, coins_before - 50, "50 coins taken")
	check(_main.screen().has_boat_shown(), "the boat replaces the raft at the dock")
	check(_main.screen().boat_news_open(), "Mang Ambo's panel says what is new")
	check(_main.screen().camera_on_boat(), "the camera shows the new bangka")
	_main.screen().close_boat_news()
	check(not _main.screen().boat_news_open() and not _main.screen().camera_on_boat(), "Sige po! closes it, camera back on the child")
	check(_main.screen().get_node("HUD").get_node("Hint").text == Texts.BOAT_DONE, "Mang Ambo says the boat is done")

	# With the boat, Isla Loro is reachable.
	_main.screen().talk_chosen.emit("dock")
	await _frames(2)
	sea = _main.screen()
	check(sea._vessel.get_node_or_null("Bangka") != null, "the sea shows the fishing boat, not the raft")
	check(sea._speed > 6.0, "the boat sails faster than the raft (%.1f)" % sea._speed)
	var buoys := 0
	for node in sea.get_children():
		if node is MeshInstance3D and (node as MeshInstance3D).mesh is SphereMesh:
			buoys += 1
	check(buoys == 0, "no buoys with the boat (%d)" % buoys)
	await _sail_north(sea)
	check(sea._vessel.position.z < BUOY_LINE_Z, "boat passes the buoys")
	sea.place_at("daw_raw")
	await _frames(3)
	sea._hud.talk_panel._answer(true)
	await _frames(2)
	check(_is(_main.screen(), "island_screen") and _main.screen().area_id == "daw_raw", "docked at Isla Loro")
	check(_main.screen().has_node("Bangka") and not _main.screen().get_node("Raft").visible,
		"the bangka waits at Isla Loro's dock, not the raft")
	await _play_isla_loro(store)
	await _play_isla_kabibe(store)

	var saved := FileAccess.get_file_as_string("user://smoke_profiles.json")
	check(saved.contains("\"boat\": true"), "boat saved")
	print("smoke play: %d failed" % _failures.size())
	for failure in _failures:
		printerr("FAIL " + failure)
	quit(0 if _failures.is_empty() else 1)


## The child speeds up smoothly, runs at a full push, jumps with the TALON button and
## lands back on the ground; the button hides while a talk is open.
func _check_walk_and_jump(home: Node) -> void:
	var player: Node3D = home._player
	var jump: Control = home._hud.jump_button
	home._hud.talk_panel.close()
	await _frames(1)
	check(jump.visible, "the TALON button shows on the home island")
	check(jump.get_global_rect().size.x >= 150.0, "the TALON button is big enough for a child's thumb")
	check(not jump.get_global_rect().intersects(home._hud.joystick.get_global_rect()),
		"the TALON button keeps off the joystick")
	var start := player.global_position
	var ground := start.y
	jump.press()
	var top := ground
	var was_airborne := false
	for i in 600:
		await process_frame
		top = maxf(top, player.global_position.y)
		was_airborne = was_airborne or player.is_airborne()
		if was_airborne and not player.is_airborne():
			break
	check(was_airborne, "the TALON button makes the child jump")
	check(top > ground + 0.5, "the jump goes up (%.2f m)" % (top - ground))
	check(not player.is_airborne() and absf(player.global_position.y - ground) < 0.05,
		"the child lands back on the ground (%.2f)" % player.global_position.y)
	player.joystick_direction = Vector2(0, -0.5)
	await _frames(2)
	var early: float = player.current_speed()
	await _frames(60)
	check(early < player.current_speed(), "the child speeds up instead of starting at full speed")
	player.joystick_direction = Vector2(0, -1)
	await _frames(60)
	check(player.current_speed() > player.speed + 0.3,
		"a full push runs (%.2f m/s)" % player.current_speed())
	player.joystick_direction = Vector2.ZERO
	await _frames(60)
	check_eq(player.current_speed(), 0.0, "the child stops when the joystick is let go")
	home._hud.talk_panel.show()
	await _frames(1)
	check(not jump.visible, "the TALON button hides while a talk is open")
	home._hud.talk_panel.close()
	player.global_position = start
	await _frames(1)


## Isla Bukal's villagers: Mang Tibo's "!" (next), the others locked; the kapitan says
## what to finish first and cannot be started; the raft at the dock goes to sea.
func _check_hub_villagers(hub: Node) -> void:
	check_eq(hub.sign_of("pampang"), "next", "Mang Tibo has the \"!\" sign")
	check_eq(hub.sign_of("palengke"), "closed", "Aling Nena's stall is locked at first")
	check_eq(hub.sign_of("paligsahan"), "closed", "the kapitan's contest is locked at first")
	for id in ["pampang", "palengke", "paligsahan"]:
		check(hub.villager_of(id) != null and hub.talk_spot(id) != null, "a villager offers " + id)
	var kapitan: Node = hub.talk_spot("paligsahan")
	check(kapitan.line.contains("Aling Nena") and kapitan.second_answer.is_empty(),
		"the kapitan says to help Aling Nena first")
	check(not hub.choose("paligsahan"), "a locked station does not start")
	check(hub.talk_spot("sea") != null and hub.talk_spot("sea").line == Texts.HUB_RAFT_LINE, "the raft asks to go back to sea")
	check(hub.get_node("Raft").visible and not hub.has_node("Bangka"), "the raft waits at Isla Bukal's dock (no boat yet)")
	check_eq(hub._hud.get_node("Hint").text, Texts.HUB_FIND_NEXT, "arriving from the sea says to go to the \"!\"")
	await _frames(1)


## Isla Loro (GDD 7.2): Takbo with a wrong move then the right one, played to its pass;
## the hub's Laot placeholder; the Paligsahan in full mist played to the medal.
func _play_isla_loro(store: Node) -> void:
	var hub: Node = _main.screen()
	check(hub.sign_of("laot") == "soon" and hub.talk_spot("laot") != null,
		"Isla Loro's hub shows Laot (coming soon)")
	hub.station_chosen.emit("takbo")
	await _frames(2)
	var takbo: Node = _main.screen()
	check(_is(takbo, "running_screen"), "Takbo opens the 3D run")
	takbo.instant = true
	var shown: Dictionary = takbo.current_round()
	check(not shown.is_empty() and takbo.answer_words().size() == 2, "a gate with RAGASA and DAPA")
	for button: Button in takbo.move_buttons().values():
		check(button.visible and button.icon != null, "Takbo: move button with icon and word")
	check(takbo.gate_z() < takbo.child_z(), "the gate stands ahead of the child")
	await _frames(10)
	check(takbo.child_z() > takbo.gate_z() + takbo.STOP_GAP - 0.01, "the child never runs into the gate without a move")
	takbo.arrive()
	check_eq(takbo.state, takbo.State.WAITING, "the child jogs in place at the gate")
	var wrong: String = RuleEngine.decide(shown.word_before, shown.pair).other
	var result: Dictionary = takbo.choose(wrong)
	check(not result.correct and not result.feedback.hint.is_empty(), "running feedback")
	check(takbo.obstacle_shown() and takbo.mist() == 0.0, "after a miss the mist lifts and the stream or log shows")
	check_eq(takbo.state, takbo.State.WAITING, "a miss ends nothing: the child stepped back and waits")
	check(is_equal_approx(takbo.child_z(), takbo.gate_z() + takbo.STOP_GAP), "stepped back to before the gate")
	check(takbo.word_glows(), "the ending glows on the retry")
	var passed_gate: float = takbo.gate_z()
	var right: Dictionary = takbo.choose(shown.answer)
	check(right.correct and takbo.child_z() < passed_gate, "the right move gets the child past the gate")
	check(takbo.gate_z() < takbo.child_z(), "the next gate stands ahead")
	check(takbo._sentence.visible and takbo._sentence.text.contains(shown.answer), "the news is shown with the right word")
	var gates := 1
	while takbo.state != takbo.State.DONE and gates < 40:
		shown = takbo.current_round()
		takbo.choose(shown.answer)
		gates += 1
	check(store.current.areas.daw_raw.stations.takbo.passed, "Takbo passed at 8 of the last 10 (%d gates)" % gates)
	takbo.next()
	await _frames(2)
	check(_is(_main.screen(), "island_screen"), "Susunod goes back to Isla Loro's hub")

	_main.screen().station_chosen.emit("paligsahan")
	await _frames(2)
	var contest: Node = _main.screen()
	check(_is(contest, "run_contest_screen"), "Isla Loro's Paligsahan opens the run in full mist")
	contest.instant = true
	shown = contest.current_round()
	check_eq(int(shown.help_level), 0, "no help in the contest")
	check(not contest.obstacle_shown() and contest.mist() > 0.0 and not contest.word_glows(), "full mist: the sign only")
	check_eq(contest.lamps().size(), 3, "the contest board has three lamps")
	check(not contest.medal_on_child(), "no Isla Loro medal yet")
	gates = 0
	var won := false
	while not won and gates < 200:
		shown = contest.current_round()
		won = contest.choose(shown.answer).area_mastered
		gates += 1
	check(won and store.current.areas.daw_raw.mastered, "Isla Loro's medal won (%d gates)" % gates)
	check(contest.medal_on_child(), "the medal hangs on the child")
	check_eq(contest._pass_message, Texts.AREA_MASTERED, "Isla Loro's medal opens the next island")
	check(store.current.areas.dito_diyan.unlocked, "Isla Kabibe unlocked")
	contest.next()
	await _frames(2)
	check(_is(_main.screen(), "island_screen"), "back to Isla Loro's hub after the medal")

## Isla Kabibe, the 3rd island (REQ-301): from Isla Loro's hub back to sea, dock at its
## ring, then Pampang, Palengke and the Paligsahan in the fishing game with dito/rito
## and diyan/riyan (plus review sentences of the earlier islands), played to the medal.
func _play_isla_kabibe(store: Node) -> void:
	_main.screen().to_sea.emit()
	await _frames(2)
	var sea: Node = _main.screen()
	check(sea._island_state("dito_diyan") == "open", "Isla Kabibe is open at sea after Isla Loro's medal")
	var names: Array = []
	for island: Dictionary in sea._islands:
		names.append(island.name)
	check(names.has("Isla Kabibe") and not names.has("Isla 3") and names.has("Isla 4"),
		"the sea shows Isla Kabibe in Isla 3's place, Isla 4 still to come (%s)" % [names])
	sea.place_at("dito_diyan")
	await _frames(3)
	check(sea._hud.talk_panel.visible, "docking question at Isla Kabibe")
	sea._hud.talk_panel._answer(true)
	await _frames(2)
	var hub: Node = _main.screen()
	check(_is(hub, "island_screen") and hub.area_id == "dito_diyan", "docked at Isla Kabibe")
	check_eq(hub.sign_of("pampang"), "next", "Isla Kabibe: Mang Tibo has the \"!\" sign")
	var pairs := {}
	var review := 0
	for station_id in ["pampang", "palengke", "paligsahan"]:
		_main.screen().station_chosen.emit(station_id)
		await _frames(2)
		var station: Node = _main.screen()
		var market := _is(station, "palengke_screen")
		var contest := _is(station, "contest_screen")
		check(market == (station_id == "palengke") and contest == (station_id == "paligsahan"),
			"Isla Kabibe: %s opens the right scene" % station_id)
		var rounds := 0
		while station._pass_message.is_empty() and rounds < 400:
			if market:
				var offered: Dictionary = station.current_round()
				if offered.shown_form == offered.answer:
					station.keep()
				else:
					station.throw_back()
					station.choose(offered.answer)
			else:
				station.cast()
				var shown: Dictionary = station.current_round()
				pairs[shown.pair] = true
				if bool(shown.get("is_review", false)):
					review += 1
				station.choose(shown.answer)
			if station._pass_message.is_empty():
				station.next()
			rounds += 1
			if rounds % 20 == 0:
				await _frames(1)
		check(not station._pass_message.is_empty(), "Isla Kabibe: %s passed (%d rounds)" % [station_id, rounds])
		if contest:
			check(station._feedback.text.contains(Texts.CONTEST_MEDAL % "Isla Kabibe"), "Isla Kabibe: the kapitan gives its medal")
			check_eq(station._pass_message, Texts.AREA_MASTERED_LAST, "no island after Isla Kabibe is built yet")
		station.next()
		await _frames(2)
		check(_is(_main.screen(), "island_screen"), "back to Isla Kabibe's hub after " + station_id)
	check(store.current.areas.dito_diyan.mastered, "Isla Kabibe medal")
	check(pairs.has("dito_rito") and pairs.has("diyan_riyan"), "Isla Kabibe plays both dito/rito and diyan/riyan (%s)" % [pairs.keys()])
	check(review > 0, "Isla Kabibe mixes in review sentences from the earlier islands (%d)" % review)


## Palengke's first fish: a wrong call first, then the way it is meant to be landed.
## A fresh fish: IBALIK still works (the move then answers). A fish that is not fresh:
## SARIWA is a miss with "Hindi pa sariwa!", SARIWA goes away and IBALIK is left.
func _check_market_first_fish(station: Node) -> void:
	var shown: Dictionary = station.current_round()
	check(station.on_stall() and not shown.is_empty(), "Palengke: a fish waits on the stall")
	check(not shown.shown_form.is_empty(), "Palengke: the fish shows a form")
	check(int(shown.help_level) <= 1, "Palengke: help capped at 1")
	check(station.cast() == false, "Palengke: no casting at the market")
	for button: Button in station.market_buttons().values():
		check(button.visible and button.icon != null and not button.text.is_empty(), "Palengke: SARIWA/IBALIK with icon and word")
	check(station.choose(shown.answer).is_empty(), "Palengke: no move while the fish is on the stall")
	if shown.shown_form != shown.answer:
		var missed: Dictionary = station.keep()
		check(not missed.correct and missed.shown_form == shown.shown_form, "Palengke: SARIWA on a stale fish is a miss")
		check(station._feedback.text.begins_with(Texts.PRACTICE_NOT_FRESH), "Palengke: 'Hindi pa sariwa!' shown")
		check(not station.market_buttons().keep.visible and station.market_buttons().throw.visible, "Palengke: only IBALIK is left")
	check(station.throw_back(), "Palengke: IBALIK works")
	check(not station.on_stall(), "Palengke: the fish left the stall")
	await create_timer(1.6).timeout  # the throw, the rod swing and the bite
	check(station.fish_shown() == "fish_plain", "Palengke: the plain fish bites again")
	for button: Button in station.move_buttons().values():
		check(button.visible and button.icon != null, "Palengke: ROLYO/DAGIT come up after IBALIK")
	check(station.word_glows() == (int(station._help_shown) >= 1), "Palengke: the ending glows at help 1")
	var landed: Dictionary = station.choose(shown.answer)
	check(landed.correct, "Palengke: the move lands the thrown-back fish")
	station.next()
	await _frames(2)
	check(station.on_stall(), "Palengke: Susunod brings a new fish to the stall")


## Paligsahan's first fish: the kapitan says the goal, the board shows three dark
## lamps, the fish is plain with no glow (no help), and a miss brings the glow back for
## the next sentences of that context (medium help, REQ-108).
func _check_contest_first_fish(station: Node) -> void:
	check(station._feedback.text.begins_with(Texts.CONTEST_WELCOME), "Paligsahan: the kapitan says the goal")
	check(not station.has_medal() and not station.medal_on_child(), "Paligsahan: no medal yet")
	var lamps: Dictionary = station.lamps()
	check(lamps.size() == 3, "Paligsahan: a lamp per context")
	for context: String in lamps:
		check(not lamps[context].lit, "Paligsahan: the %s lamp starts dark" % context)
	check(not station._progress.visible and station._board.visible, "Paligsahan: the board, not the 8-of-10 line")
	check(station.cast(), "Paligsahan: the cast works")
	await create_timer(0.8).timeout  # the cast (FishingScreen.CAST_TIME, 0.6 s) and the bite
	var first: Dictionary = station.current_round()
	check(int(first.help_level) == 0, "Paligsahan: no help on the first fish")
	check(station.fish_shown() == "fish_plain" and not station.word_glows(), "Paligsahan: plain fish, no glow")
	var missed: Dictionary = station.choose(RuleEngine.decide(first.word_before, first.pair).other)
	check(not missed.correct and missed.counted_for_gate, "Paligsahan: a first-try miss counts")
	check(not missed.feedback.hint.is_empty(), "Paligsahan: a miss shows the hint")
	check(station.fish_shown() == "fish_plain", "Paligsahan: no tail after a miss either")
	# Practice answers at help 1 or 0 already filled part of the lamps, so the miss is
	# the newest pip, not the first one.
	var pips: Array = station.lamps()[first.context].pips
	check(pips[pips.size() - 1 if not pips.has(ContestLook.PIP_EMPTY) else pips.find(ContestLook.PIP_EMPTY) - 1] == ContestLook.PIP_MISS,
		"Paligsahan: the miss shows as the newest pip on its lamp (%s)" % [pips])
	station.choose(first.answer)
	station.next()
	# The next sentence of the same context comes with the glow (medium help).
	for i in 30:
		station.cast()
		var shown: Dictionary = station.current_round()
		if shown.context == first.context:
			check(int(shown.help_level) == 1, "Paligsahan: medium help after a miss in that context")
			station._bite()
			check(station.word_glows(), "Paligsahan: the ending glows again after a miss")
			station.choose(shown.answer)
			station.next()
			break
		station.choose(shown.answer)
		station.next()


func _is(node: Object, script_name: String) -> bool:
	return node != null and node.get_script() != null \
			and String(node.get_script().resource_path).ends_with("/%s.gd" % script_name)


func check(condition: bool, what: String) -> void:
	if not condition:
		_failures.append(what)


func check_eq(actual: Variant, expected: Variant, what: String) -> void:
	check(actual == expected, "%s (got %s, expected %s)" % [what, actual, expected])


## West, east and south: the raft's buoys stop it too (REQ-104).
func _check_buoy_sides(sea: Node) -> void:
	var sides := {"west": [Vector3(-43, 0, 20), Vector2(-1, 0)], "east": [Vector3(37, 0, 20), Vector2(1, 0)],
		"south": [Vector3(0, 0, 43), Vector2(0, 1)]}
	var swing: float = sea._camera.swing_behind
	sea._camera.swing_behind = 0.0  # the camera faces north here, so the joystick pushes straight at each side
	for side: String in sides:
		sea._camera.yaw = 0.0
		sea._velocity = Vector3.ZERO
		sea._vessel.position = sides[side][0]
		sea._joystick = sides[side][1]
		await _physics_ticks(90)  # 1.5 s of sailing: far enough to reach the buoys
		sea._joystick = Vector2.ZERO
		var at: Vector3 = sea._vessel.position
		check(at.x >= -46.01 and at.x <= 40.01 and at.z <= 46.01, "raft stops at the %s buoys (%s)" % [side, at])
		check(sea._at_buoys, "buoy hint on the %s side" % side)
		await _frames(1)
		check_eq(sea._hint, Texts.SAIL_SEA_END, "the %s buoys say the sea ends here" % side)
	sea._camera.swing_behind = swing


## Edge tags over a grid of positions inside both buoy rings, plus Locrene's check-5
## spots: no tag covers another, the joystick, the HUD box or the hint line.
func _check_tags_everywhere(sea: Node) -> void:
	var spots: Array[Vector3] = [Vector3(-46, 0, -26), Vector3(-10, 0, -50), Vector3(0, 0, -50)]
	for x in range(-46, 51, 8):
		for z in range(-100, 47, 8):
			spots.append(Vector3(x, 0, z))
	var bad := 0
	var seen := 0
	for at in spots:
		sea._vessel.position = at
		sea._place_camera(1.0)
		var tags: Array = sea.edge_tags()
		var no_go: Array = sea.tag_no_go()
		seen += tags.size()
		for i in tags.size():
			for area: Rect2 in no_go:
				if (tags[i].bounds as Rect2).intersects(area):
					bad += 1
					check(false, "tag %s on a control at %s" % [tags[i].text, at])
			for j in range(i + 1, tags.size()):
				if (tags[i].bounds as Rect2).intersects(tags[j].bounds):
					bad += 1
					check(false, "tags %s and %s overlap at %s" % [tags[i].text, tags[j].text, at])
	check(seen > spots.size(), "edge tags were shown while checking (%d)" % seen)
	print("edge tags checked at %d spots (%d tags), %d problems" % [spots.size(), seen, bad])


func _check_tags_apart(sea: Node, where: String) -> void:
	var tags: Array = sea.edge_tags()
	for i in tags.size():
		for j in range(i + 1, tags.size()):
			check(not (tags[i].box as Rect2).intersects(tags[j].box), "edge tags do not overlap %s" % where)


## Starts just south of the buoys and holds the joystick up for a second.
func _sail_north(sea: Node) -> void:
	sea._vessel.position = Vector3(0, 0, BUOY_LINE_Z + 3)
	sea._joystick = Vector2(0, -1)
	await _physics_ticks(60)
	sea._joystick = Vector2.ZERO


## Physics steps, not drawn frames: headless drawing runs faster than physics.
func _physics_ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _frames(count: int) -> void:
	for i in count:
		await process_frame


## Export button (REQ-502): one tap makes one ZIP, and while the save dialog is open
## the button is disabled, so repeated taps make no extra ZIPs. Headless has no system
## dialog, so the button comes back at once; an open dialog is simulated.
func _check_export_button(start: Node, store: Node) -> void:
	var exports := "user://smoke_exports"
	store.attempt_log.exports_dir = exports
	DirAccess.make_dir_recursive_absolute(exports)
	for file_name in DirAccess.get_files_at(exports):
		DirAccess.remove_absolute(exports.path_join(file_name))
	var button: Button = start.get_node("ExportButton")
	start._export()
	check(DirAccess.get_files_at(exports).size() == 1, "one tap makes one ZIP")
	check(not button.disabled, "button back when there is no save dialog")
	button.disabled = true  # as while the save dialog is open
	start._export()
	start._export()
	check(DirAccess.get_files_at(exports).size() == 1, "no extra ZIPs while the dialog is open")
	start._on_export_place_chosen(false, PackedStringArray(), 0)
	check(not button.disabled, "Cancel brings the button back")
	start._message.text = ""
