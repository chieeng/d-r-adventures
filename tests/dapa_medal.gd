extends SceneTree
## DAPA and the worn medal fit the child's body:
##   - DAPA (Takbo and Isla Loro's Paligsahan): under the log the child lies flat on the
##     ground, the head well below the log, then gets up and runs on.
##   - The contest medal (Isla Loro and Isla Bukal) hangs on the front of the chest from a
##     ribbon round the neck, is smaller than the chest, and moves with the body.
## Uses its own profile file, never the learners'. Run from the project folder:
##   godot --headless --path . -s res://tests/dapa_medal.gd

const HEAD_TOP := 0.3  ## head bone to the top of the hair, past the head's middle (make_characters.py)
const WAITING := 1  ## RunningScreen.State (named here: the test loads before the autoloads)
const MOVING := 2

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var store: Node = root.get_node("Store")
	DirAccess.remove_absolute("user://dapa_profiles.json")
	store.profiles_path = "user://dapa_profiles.json"
	store.attempt_log.logs_dir = "user://dapa_logs"
	store.load_profiles()
	store.sign_in("TESTDAPA", 4)  # a tester code opens every station
	for area_id in store.current.areas:
		store.current.areas[area_id].unlocked = true

	await _check_dapa("res://scenes/world/takbo.tscn", "takbo", "Takbo")
	await _check_dapa("res://scenes/world/takbo_paligsahan.tscn", "paligsahan", "Isla Loro Paligsahan")

	var loro: Node = await _win("res://scenes/world/takbo_paligsahan.tscn", "daw_raw", true)
	await _frames(3)
	await _check_medal(loro, "Isla Loro")
	loro.queue_free()
	var bukal: Node = await _win("res://scenes/world/paligsahan.tscn", "din_rin", false)
	await create_timer(1.4).timeout  # the medal flies for ContestScreen.MEDAL_TIME (1.1 s)
	await _check_medal(bukal, "Isla Bukal")
	bukal.queue_free()

	DirAccess.remove_absolute("user://dapa_profiles.json")
	print("dapa and medal: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(1 if not _failures.is_empty() else 0)


## Plays gates (right answers) until one needs DAPA, then watches the child go under the log.
func _check_dapa(path: String, station: String, where: String) -> void:
	var screen: Node = load(path).instantiate()
	screen.area_id = "daw_raw"
	screen.station_id = station
	root.add_child(screen)
	await _frames(3)
	var found := false
	for i in 40:
		await _until_waiting(screen)
		var round_now: Dictionary = screen.current_round()
		if round_now.answer == RuleEngine.word_for(round_now.pair, RuleEngine.FORM_D):
			found = true
			break
		screen.instant = true
		screen.choose(round_now.answer)
		screen.instant = false
	check(found, "%s: a DAPA gate comes" % where)
	if not found:
		screen.queue_free()
		return
	screen.choose(screen.current_round().answer)
	var log_bottom: float = RunProps.LOG_HEIGHT - 0.28 * 1.1  # the log's pole, RunProps.fallen_log
	var under := false
	var lowest_head := INF
	var played_duck := false
	while screen.state == MOVING:
		await process_frame
		var child: Node3D = screen._child
		played_duck = played_duck or child.current() == "duck"
		if absf(screen.track_z - screen._obstacle_z) < 0.15:
			under = true
			var ground: float = child.global_position.y
			var head := _bone(child, "head")
			var hips := _bone(child, "hips")
			var top := head.origin.y + HEAD_TOP - ground
			lowest_head = minf(lowest_head, top)
			check(top < log_bottom - 0.15, "%s: the head is well below the log (top %.2f, log %.2f)" % [where, top, log_bottom])
			check(hips.origin.y - ground < 0.4, "%s: the child is low on the ground (hips %.2f)" % [where, hips.origin.y - ground])
			check(hips.origin.y - ground > 0.15, "%s: the child is not sunk into the ground (hips %.2f)" % [where, hips.origin.y - ground])
			var flat := absf(head.origin.y - hips.origin.y)
			check(flat < 0.35, "%s: the body lies flat, not crouching (neck %.2f above hips)" % [where, flat])
	check(played_duck, "%s: the DAPA animation plays" % where)
	check(under, "%s: the child passes under the log" % where)
	for i in 20:
		await process_frame
	var anim: String = (screen._child as Node3D).current()
	check(anim == "run" or anim == "idle", "%s: the child gets up after DAPA (%s)" % [where, anim])
	screen.queue_free()
	await _frames(2)


func _until_waiting(screen: Node) -> void:
	for i in 600:
		if screen.state == WAITING:
			return
		await process_frame


## Opens a Paligsahan and answers right until the island's medal is won.
func _win(path: String, area_id: String, running: bool) -> Node:
	var screen: Node = load(path).instantiate()
	screen.area_id = area_id
	screen.station_id = "paligsahan"
	if running:
		screen.instant = true
	root.add_child(screen)
	await process_frame
	var won := false
	var rounds := 0
	while not won and rounds < 300:
		if not running:
			screen.cast()
		won = screen.choose(screen.current_round().answer).area_mastered
		if not won and not running:
			screen.next()
		rounds += 1
	check(won, "%s: the medal is won (%d rounds)" % [area_id, rounds])
	return screen


func _check_medal(screen: Node, island: String) -> void:
	var child: Node3D = screen._child
	var medal: Node3D = screen._medal
	check(screen.medal_on_child(), "%s: the medal hangs on the child" % island)
	var attach := medal.get_parent().get_parent() as BoneAttachment3D
	check(attach != null and attach.bone_name == "spine", "%s: the medal moves with the chest (spine bone)" % island)
	var disc := medal.get_child(0) as MeshInstance3D
	var radius: float = (disc.mesh as CylinderMesh).top_radius
	check(radius * 2.0 < 0.5 * 0.6, "%s: the medal is smaller than the chest (%.2f wide)" % [island, radius * 2.0])
	# Where the medal sits in the child's own space, in a few animations.
	for anim in ["cheer", "idle", "run"]:
		child.play(anim, 0.0)
		for i in 8:
			await process_frame
		var at := child.global_transform.affine_inverse() * medal.global_position
		var spine := child.global_transform.affine_inverse() * _bone(child, "spine").origin
		var neck := child.global_transform.affine_inverse() * _bone(child, "head").origin
		check(at.y > spine.y + 0.05 and at.y < neck.y - 0.12,
				"%s %s: the medal is on the chest, below the neck (%.2f, chest %.2f..%.2f)" % [island, anim, at.y, spine.y, neck.y])
		var forward := at.z - lerpf(spine.z, neck.z, 0.5)
		check(forward > 0.2 and forward < 0.32,
				"%s %s: the medal lies on the shirt front, not inside or floating (%.2f in front)" % [island, anim, forward])
		check(absf(at.x) < 0.06, "%s %s: the medal is in the middle of the chest (%.2f)" % [island, anim, at.x])
	var ribbon_top := -INF
	for piece in medal.get_children():
		if piece is MeshInstance3D and piece != disc and (piece as MeshInstance3D).mesh is BoxMesh:
			ribbon_top = maxf(ribbon_top, (piece as Node3D).position.y)
	check(ribbon_top > 0.15, "%s: the ribbon goes up to the neck" % island)


## A bone's place in the world.
func _bone(person: Node3D, bone: String) -> Transform3D:
	var skeleton: Skeleton3D = person.find_children("*", "Skeleton3D", true, false)[0]
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone))


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)
