extends SceneTree
## Screenshots of Isla Ko: rich (237 bituin, red shirt, five stamps), new (8 bituin, few
## stamps) and the catch journal. Run with a window:
##   godot --path . --resolution 1280x720 -s res://tests/isla_ko_shots.gd -- out=C:/shots

const PROFILES := "user://isla_ko_shots_profiles.json"

var _out := "user://isla_ko_shots"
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
	store.attempt_log.logs_dir = "user://isla_ko_shots_logs"
	store.load_profiles()
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(20)
	_main.screen()._sign_in("TESTSHOTS", 4)
	await _frames(40)
	store.current.bituin = 237
	store.current.shirt = 0
	store.current.stamps = ["2026-12-05", "2026-12-06", "2026-12-08", "2026-12-11", "2026-12-12"]
	_main.show_isla_ko()
	await _frames(30)
	await _shot("isla_ko_237")
	_main._isla_ko.closed.emit()
	store.current.bituin = 40
	store.current.shirt = 1
	store.current.stamps = ["2026-12-11", "2026-12-12"]
	_main.show_isla_ko()
	await _frames(30)
	await _shot("isla_ko_40")
	var first: Array = store.items_of(store.areas[0].id)
	for i in 6:
		store.current.caught[first[i].id] = i + 1
	_main._isla_ko._show_journal()
	await _frames(10)
	await _shot("isla_ko_journal")
	_main._isla_ko._show_summary()
	await _frames(5)
	_main._isla_ko.find_child("More", true, false).pressed.emit()
	await _frames(40)
	await _shot("isla_ko_slid")
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(_out.path_join(shot_name + ".png"))
	print("shot ", shot_name)
