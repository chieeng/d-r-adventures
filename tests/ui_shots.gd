extends SceneTree
## Screenshots of each screen at the window size Godot was started with, for checking the
## layout on phone shapes (not a pass/fail test). Uses its own profile file. Run with a
## window (not --headless), for example a tall 20:9 phone:
##   godot --path . --resolution 1600x720 -s res://tests/ui_shots.gd -- out=C:/shots
## Writes start, home, hud_tip, near_ambo, pause, isla_ko, sea, hub, pampang, paligsahan,
## takbo and hub_loro .png files.

const PROFILES := "user://ui_shots_profiles.json"

var _out := "user://ui_shots"
var _main: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("out="):
			_out = arg.substr(4)
	DirAccess.make_dir_recursive_absolute(_out)
	var store: Node = root.get_node("Store")
	DirAccess.remove_absolute(PROFILES)
	store.profiles_path = PROFILES
	store.attempt_log.logs_dir = "user://ui_shots_logs"
	store.load_profiles()
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(20)
	await _shot("start")
	_main.screen()._sign_in("TESTSHOTS", 4)
	for area_id in store.current.areas:
		store.current.areas[area_id].unlocked = true
	store.current.coins = 64
	store.notify_changed()
	await _frames(60)
	await _shot("home")
	# The lamps part-way (one lit, one 5 of 12) and a tapped lamp's tip.
	var stats: HudStats = _main.screen().get_node("HUD").stats
	var keys: Array = stats.lamp_order()
	stats._lamps[keys[0]] = {"correct": 12, "needed": 12, "passed": true}
	stats._lamps[keys[1]] = {"correct": 5, "needed": 12, "passed": false}
	stats.queue_redraw()
	stats.tap(keys[1])
	await _frames(5)
	await _shot("hud_tip")
	stats.hide_tip()
	stats.refresh()
	var home: Node = _main.screen()
	# Walk next to Mang Ambo's spot's edge, so the talk prompt shows.
	var player: Node3D = home.get_node("Player")
	var ambo: Node3D = home.get_node("TalkSpots/MangAmbo")
	var away := (player.global_position - ambo.global_position)
	away.y = 0
	player.global_position = ambo.global_position + away.normalized() * 2.6
	await _frames(30)
	await _shot("near_ambo")
	_main.pause_menu.open()
	await _frames(5)
	await _shot("pause")
	_main.pause_menu.close()
	_main.show_isla_ko()
	await _frames(20)
	await _shot("isla_ko")
	_main._isla_ko.closed.emit()
	_main.show_sea()
	await _frames(60)
	await _shot("sea")
	var first: String = store.areas[0].id
	_main.show_island(first)
	await _frames(60)
	await _shot("hub")
	_main.show_station("pampang", first)
	await _frames(60)
	await _shot("pampang")
	_main.show_station("paligsahan", first)
	await _frames(60)
	await _shot("paligsahan")
	var second: String = store.areas[1].id
	_main.show_station("takbo", second)
	await _frames(60)
	await _shot("takbo")
	_main.show_island(second)
	await _frames(60)
	await _shot("hub_loro")
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(_out.path_join(shot_name + ".png"))
	print("shot ", shot_name)
