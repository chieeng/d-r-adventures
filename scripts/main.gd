extends Node
## Entry point. Switches between screens (SDD 2: main.gd):
##   start screen -> home island -> (Isla Ko over the home island)
##                -> sea -> island hub -> station -> island hub -> sea -> home island
## Mang Ambo builds the boat (REQ-201) through Boat and Store.

const HOME_ISLAND := preload("res://scenes/world/home_island.tscn")
const ISLAND_HUB := preload("res://scenes/world/island_hub.tscn")
const PAMPANG := preload("res://scenes/world/pampang.tscn")
const PALENGKE := preload("res://scenes/world/palengke.tscn")
const PALIGSAHAN := preload("res://scenes/world/paligsahan.tscn")
const TAKBO := preload("res://scenes/world/takbo.tscn")
const TAKBO_PALIGSAHAN := preload("res://scenes/world/takbo_paligsahan.tscn")

var _screen: Node  ## the screen being shown
var _home: Node    ## the home island while it is the screen, else null
var _isla_ko: Control
var pause_menu: PauseMenu  ## the pause button and panel, on every screen but the start
var music: Music  ## calm music from the start screen on, waves and birds on the islands
var tutorial: Tutorial    ## "Paano Maglaro" while it is open, else null


func _ready() -> void:
	if OS.has_feature("mobile"):
		_phone_quality()
	Sfx.load_setting()
	music = Music.new()
	music.name = "Music"
	add_child(music)
	# The phone's back button opens the pause panel instead of closing the app; on the
	# start screen it still closes the app (see _notification).
	get_tree().quit_on_go_back = false
	pause_menu = PauseMenu.new()
	pause_menu.name = "PauseMenu"
	add_child(pause_menu)
	pause_menu.to_start.connect(show_start)
	pause_menu.how_to_play.connect(show_tutorial)
	show_start()


## The phone's back button (Android): opens or closes the pause panel; on the start
## screen there is nothing to pause, so it closes the app as before.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if tutorial:
			tutorial.back_pressed()  # like Laktawan
		elif _screen is StartScreen:
			get_tree().quit()
		else:
			pause_menu.back_pressed()


## Phones (Android 8, 2 GB): the glow pass is the costliest effect, so it goes; the 3D world
## draws at 75 % of the screen's pixels (the menus and text stay sharp); and the frame rate
## holds at 60, so 90/120 Hz screens do not run the phone hot and then stutter. Far away,
## meshes switch to the lighter levels of detail Godot made for them on import a little
## sooner (a change of under 4 pixels on screen), so far islands cost less; near models
## are drawn in full.
func _phone_quality() -> void:
	var env: Environment = load("res://assets/materials/day_environment.tres")
	env.glow_enabled = false
	get_viewport().scaling_3d_scale = 0.75
	get_viewport().mesh_lod_threshold = 4.0
	Engine.max_fps = 60


func show_start() -> void:
	var start := StartScreen.new()
	start.started.connect(show_home)
	_switch_to(start)


func show_home() -> void:
	_home = HOME_ISLAND.instantiate()
	_switch_to(_home)
	_home.talk_chosen.connect(_on_talk_chosen)
	_home.set_shirt(IslaKo.SHIRTS[clampi(int(Store.current.shirt), 0, IslaKo.SHIRTS.size() - 1)].color)
	_home.show_vessel(Boat.has_boat(Store.current))
	_update_mang_ambo()
	if Tutorial.should_show(Store.current):
		show_tutorial()  # a new player's first visit: how the game works


## Opens "Paano Maglaro" over the screen being shown; the game waits until it closes.
## Its cards point at the joystick, TALON, the coins box, the lamps and the pause button
## when the screen has them.
func show_tutorial() -> void:
	if tutorial or _screen is StartScreen:
		return
	tutorial = Tutorial.new()
	tutorial.name = "Tutorial"
	var hud := _screen.get_node_or_null("HUD")
	tutorial.targets = {
		"joystick": _rect_of.bind(hud.get("joystick") if hud else null),
		"jump": _rect_of.bind(hud.get("jump_button") if hud else null),
		"coins": _stats_rect.bind(hud.get("stats") if hud else null, false),
		"lamps": _stats_rect.bind(hud.get("stats") if hud else null, true),
		"pause": _rect_of.bind(pause_menu.button),
	}
	tutorial.closed.connect(func() -> void:
		tutorial = null
		get_tree().paused = false)
	add_child(tutorial)
	get_tree().paused = true


## A part's rectangle on the screen, or an empty one when it is not showing.
static func _rect_of(control: Variant) -> Rect2:
	if control is Control and is_instance_valid(control) and (control as Control).is_visible_in_tree():
		return (control as Control).get_global_rect()
	return Rect2()


## The coins row (or the lamps row) of the coins box.
static func _stats_rect(stats: Variant, lamps: bool) -> Rect2:
	if not (stats is HudStats and is_instance_valid(stats) and (stats as HudStats).is_visible_in_tree()):
		return Rect2()
	var box := (stats as HudStats).content_rect()
	var split := HudStats.NAME_Y + 12.0
	if not lamps:
		return Rect2(box.position, Vector2(box.size.x, split))
	if (stats as HudStats).lamp_order().is_empty():
		return Rect2()
	return Rect2(box.position + Vector2(0, split), Vector2(box.size.x, box.size.y - split))


func show_isla_ko() -> void:
	var layer := UiKit.overlay(_home, 20)
	var hud := _home.get_node_or_null("HUD") as CanvasLayer
	if hud:
		hud.hide()  # the coins and lamps would peek out behind the panel
	_isla_ko = IslaKo.new()
	_isla_ko.decorations = _home.get_node("Decorations")
	layer.add_child(_isla_ko)
	_isla_ko.shirt_chosen.connect(_home.set_shirt)
	_isla_ko.closed.connect(func() -> void:
		layer.get_parent().queue_free()
		if hud:
			hud.show()
		_isla_ko = null)


func show_sea(start_area: String = "") -> void:
	var sea := SailScreen.new()
	sea.start_area = start_area
	sea.docked.connect(func(area_id: String) -> void:
		if area_id.is_empty():
			show_home()
		else:
			show_island(area_id))
	_switch_to(sea)


## `from_station`: the station just played, so the child starts beside its villager.
func show_island(area_id: String, message: String = "", from_station: String = "") -> void:
	Store.current.last_area = area_id
	Store.save()
	var hub: IslandScreen = ISLAND_HUB.instantiate()
	hub.area_id = area_id
	hub.came_from = from_station
	hub.station_chosen.connect(show_station.bind(area_id))
	hub.to_sea.connect(show_sea.bind(area_id))
	_switch_to(hub)
	hub.show_message(message)


## Pampang (practice by a move in the fishing game) opens the 3D fishing scene,
## Palengke (proofreading in the fishing game) Aling Nena's market stall and
## Paligsahan (the contest in the fishing game) the kapitan's contest. On Isla Loro,
## Takbo (practice in the running game) opens the messenger's run and its Paligsahan
## the run in full mist. Any other station still uses the 2D StationScreen.
func show_station(station_id: String, area_id: String) -> void:
	var station: Node
	if FishLook.handles(Store.area(area_id), station_id):
		station = PAMPANG.instantiate()
	elif MarketLook.handles(Store.area(area_id), station_id):
		station = PALENGKE.instantiate()
	elif ContestLook.handles(Store.area(area_id), station_id):
		station = PALIGSAHAN.instantiate()
	elif RunLook.handles_practice(Store.area(area_id), station_id):
		station = TAKBO.instantiate()
	elif RunLook.handles_contest(Store.area(area_id), station_id):
		station = TAKBO_PALIGSAHAN.instantiate()
	else:
		station = StationScreen.new()
	station.area_id = area_id
	station.station_id = station_id
	station.finished.connect(func(message: String) -> void: show_island(area_id, message, station_id))
	_switch_to(station)


## The screen being shown (for the play-through test).
func screen() -> Node:
	return _screen


func _switch_to(node: Node) -> void:
	if _screen:
		_screen.queue_free()
	if tutorial:  # never left open over another screen
		tutorial.queue_free()
		tutorial = null
		get_tree().paused = false
	_home = node if node.has_signal("talk_chosen") else null
	_isla_ko = null
	_screen = node
	add_child(node)
	if pause_menu:
		pause_menu.set_button_shown(not node is StartScreen)
	if music:
		music.go_to(Music.place_for(node))


func _on_talk_chosen(talk_id: String) -> void:
	match talk_id:
		"hut":
			show_isla_ko()
		"dock":
			show_sea()
		"mang_ambo":
			if Boat.upgrade(Store.current):
				Store.notify_changed()
				_home.show_vessel(true, true)  # the raft at the dock becomes the boat
				_home.show_hint(Texts.BOAT_DONE)
				_update_mang_ambo()
				_home.show_boat_news()  # the camera shows the bangka, Mang Ambo says what is new
			elif not Boat.has_boat(Store.current):
				_home.show_hint(_missing_for_boat())


## Mang Ambo's line follows the boat state (UC-201).
func _update_mang_ambo() -> void:
	var profile: Dictionary = Store.current
	if Boat.has_boat(profile):
		_home.set_talk("mang_ambo", Texts.AMBO_HAS_BOAT, Texts.AMBO_THANKS)
	elif Boat.can_upgrade(profile):
		_home.set_talk("mang_ambo", Texts.AMBO_OFFER % int(profile.coins), Texts.AMBO_OFFER_YES)


func _missing_for_boat() -> String:
	var parts: Array[String] = []
	var missing := Boat.coins_missing(Store.current)
	if missing > 0:
		parts.append(Texts.AMBO_NEED_COINS % missing)
	if Boat.require_medal() and not Boat.has_medal(Store.current):
		parts.append(Texts.AMBO_NEED_MEDAL)
	return " ".join(parts)
