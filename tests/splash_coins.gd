extends SceneTree
## The water splash you can see, and the coins on Isla Loro's road.
## Pampang: the hook dropping in, and the fish pulled by ROLYO or DAGIT, each leave a
## WaterSplash (drops and foam rings) on the water where it happened, which then goes away.
## Palengke: the thrown-back fish splashes where it lands. Takbo and its contest: the
## pickups on the road are gold coins (no coconuts); running through one chimes, counts it
## and adds 1 to the learner's saved coins (the HUD's coin count).
## Uses its own profile file, never the learners'. Run from the project folder:
##   godot --headless --path . -s res://tests/splash_coins.gd

const PROFILES := "user://splash_coins_profiles.json"

var _failures: Array[String] = []
var _checks := 0
var _sfx: GDScript
var _played: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var store: Node = root.get_node("Store")
	DirAccess.remove_absolute(PROFILES)
	store.profiles_path = PROFILES
	store.attempt_log.logs_dir = "user://splash_coins_logs"
	store.load_profiles()
	store.sign_in("TESTSPLASHCOIN", 4)
	for area_id in store.current.areas:
		store.current.areas[area_id].unlocked = true
	root.size = Vector2i(1280, 720)
	_sfx = load("res://scripts/ui/sfx.gd")
	_sfx.settings_path = "user://splash_coins_settings.cfg"
	root.child_entered_tree.connect(func(n: Node) -> void:
		if n is AudioStreamPlayer:
			_played.append(n.stream))

	await _check_pampang()
	await _check_palengke()
	for scene in ["res://scenes/world/takbo.tscn", "res://scenes/world/takbo_paligsahan.tscn"]:
		await _check_coins(scene)

	DirAccess.remove_absolute(PROFILES)
	DirAccess.remove_absolute("user://splash_coins_settings.cfg")
	print("splash and coins: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(1 if not _failures.is_empty() else 0)


func _open(path: String, station: String, area_id: String) -> Node:
	var screen: Node = load(path).instantiate()
	screen.area_id = area_id
	screen.station_id = station
	root.add_child(screen)
	await process_frame
	return screen


func _check_pampang() -> void:
	var screen: Node = await _open("res://scenes/world/pampang.tscn", "pampang", "din_rin")
	check(_splashes(screen).is_empty(), "Pampang: no splash before the cast")
	check(screen.cast(), "Pampang casts")
	await create_timer(screen.CAST_TIME + 0.1).timeout
	var drops := _splashes(screen)
	check(drops.size() == 1, "the hook dropping in makes a splash on the water")
	if drops.size() == 1:
		var at: Vector3 = drops[0].global_position
		var hook: Vector3 = screen._bobber.global_position
		check(Vector2(at.x, at.z).distance_to(Vector2(hook.x, hook.z)) < 0.1, "... where the hook is")
		check(absf(at.y - WaterSplash.WATER_Y) < 0.01, "... on the water")
		check(_meshes(drops[0], "SphereMesh") >= 6, "... with drops leaping up")
		check(_meshes(drops[0], "TorusMesh") == 2, "... and two foam rings")
		check(drops[0].size < 1.0, "the hook's splash is a small one")
	await create_timer(WaterSplash.TIME + 0.1).timeout
	check(_splashes(screen).is_empty(), "the splash goes away by itself")
	screen.move_buttons()["d"].pressed.emit()  # DAGIT
	drops = _splashes(screen)
	check(drops.size() == 1, "DAGIT pulls the fish with a splash")
	if drops.size() == 1:
		var at: Vector3 = drops[0].global_position
		var spot: Vector3 = screen._bite_spot.global_position
		check(Vector2(at.x, at.z).distance_to(Vector2(spot.x, spot.z)) < 0.1, "... where the fish is")
		check(drops[0].size > 1.0, "the fish's splash is bigger than the hook's")
	screen.queue_free()
	await process_frame


func _check_palengke() -> void:
	var screen: Node = await _open("res://scenes/world/palengke.tscn", "palengke", "din_rin")
	check(screen.throw_back(), "IBALIK throws the fish back")
	await create_timer(screen.THROW_TIME + 0.1).timeout
	var drops := _splashes(screen)
	check(not drops.is_empty(), "the thrown fish lands in the sea with a splash")
	if not drops.is_empty():
		check(drops[0].size > 1.2, "a thrown fish makes a big splash")
	screen.queue_free()
	await process_frame


func _check_coins(path: String) -> void:
	var station := "takbo" if path.ends_with("takbo.tscn") else "paligsahan"
	var screen: Node = await _open(path, station, "daw_raw")
	var where: String = station
	check(not screen._coins.is_empty(), "%s: coins wait on the road" % where)
	check(screen._track.find_children("*Coconut*", "", true, false).is_empty(), "%s: no coconuts on the road" % where)
	for coin: Node3D in screen._coins:
		check(_is_gold_coin(coin), "%s: each pickup is a gold coin" % where)
	if screen._coins.is_empty():
		return
	var coin: Node3D = screen._coins[0]
	var spin: Node3D = coin.get_node("Spin")
	var turned := spin.rotation.y
	await process_frame
	await process_frame
	check(absf(angle_difference(spin.rotation.y, turned)) > 0.001, "%s: the coins spin" % where)
	screen.lane = RunLook.LANES.find(float(coin.get_meta("lane_x")))
	screen._lane_x = float(coin.get_meta("lane_x"))
	screen.track_z = float(coin.get_meta("track_z"))
	screen.set_process(false)  # the run stands still: no other coin is picked meanwhile
	var mark := _played.size()
	var before: int = screen.coins
	var store: Node = root.get_node("Store")
	var saved_before: int = store.coins()
	screen._pick_coins()
	check(screen.coins == before + 1, "%s: running through a coin picks it up" % where)
	check(store.coins() == saved_before + 1, "%s: the coin adds 1 to the learner's coins" % where)
	var saved := RegEx.create_from_string("\"coins\":\\s*%d(\\.0)?[,}\\s]" % store.coins())
	check(saved.search(FileAccess.get_file_as_string(PROFILES)) != null,
		"%s: and it is saved" % where)
	await create_timer(1.2).timeout
	check(screen._stats.number("coin") == store.coins(), "%s: the HUD shows the new coin count" % where)
	check(_played.slice(mark).count(_sfx.SOUNDS["coin"]) == 1, "%s: a picked coin chimes" % where)
	check(not screen._coins.has(coin), "%s: the picked coin leaves the road" % where)
	screen.queue_free()
	await process_frame


## How many of `node`'s own meshes are a `mesh_class` (SphereMesh drops, TorusMesh rings).
func _meshes(node: Node, mesh_class: String) -> int:
	return node.get_children().filter(func(n: Node) -> bool:
		return n is MeshInstance3D and (n as MeshInstance3D).mesh.is_class(mesh_class)).size()


## A coin from RunProps.coin: a spinning holder with gold discs in it.
func _is_gold_coin(coin: Node3D) -> bool:
	var spin := coin.get_node_or_null("Spin")
	if spin == null:
		return false
	for piece: Node in spin.get_children():
		var mesh := piece as MeshInstance3D
		if mesh and mesh.mesh is CylinderMesh and (mesh.material_override as StandardMaterial3D).albedo_color == RunProps.GOLD:
			return true
	return false


func _splashes(screen: Node) -> Array:
	return screen.get_children().filter(func(n: Node) -> bool: return n is WaterSplash and not n.is_queued_for_deletion())


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)
