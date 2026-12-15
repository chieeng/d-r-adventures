extends Node3D
## Isla Tahanan, the home island lobby (REQ-102). Joins the joystick to the child,
## keeps the camera following, and opens a talk when the child is near the hut,
## Mang Ambo or the dock. Emits talk_chosen when the learner picks the first answer.

signal talk_chosen(talk_id: String)

const GULL := preload("res://scenes/world/props/gull.tscn")
const GULLS_OVER := Vector3(2.0, 11.0, -8.0)  ## the middle of the gulls' circles, above the treetops
const HINT_WALK := "Gamitin ang joystick para maglakad."  # [Use the joystick to walk.]
## The walk hint is only for a new player: it shows on their first session until the
## child has walked this many seconds, then it is saved in the profile as seen.
const WALK_TO_LEARN := 1.5
const SEEN_WALK := "walk"  ## entry in profile.seen_hints
## Camera distance while it shows the new bangka (it is close behind the child otherwise).
const FOCUS_DISTANCE := 18.0
const CLOSE_DISTANCE := 8.0
## Where the fishing boat is tied up: beside the dock, a little further out than the
## raft so its outriggers clear the planks.
const BOAT_AT_DOCK := Vector3(17.6, 0, 6.4)
## How far left of the bangka the camera aims while Mang Ambo's panel is open.
const FOCUS_SHIFT := 6.0
## The island's progress where the child (and a parent looking on) can see it: a stand by
## the hut with each island's medal once won, and a signpost with a board and a lantern
## for each island, lit when its medal is won.
const MEDAL_STAND_AT := Vector3(-1.4, 1.25, 0.4)
const SIGNPOST_AT := Vector3(1.6, 1.25, 3.4)
const PEGS := [Vector3(-0.45, 1.02, 0.14), Vector3(0.45, 1.02, 0.14)]
const BOARDS := [Vector3(-0.55, 1.75, 0.14), Vector3(0.55, 1.2, 0.14)]  ## on the signpost
const LANTERN_SIDE := 0.85
const LAMP_LIT := Color(1.0, 0.82, 0.3)
const LAMP_DARK := Color(0.32, 0.27, 0.22)
## "!" over the hut, Mang Ambo and the dock until the child has gone to each once.
const SEEN_TALK := "talk_"  ## + talk id, in profile.seen_hints
const NEW_SIGN_HEIGHT := 2.4
## The hut's "!" floats over its roof, where it is seen from the yard. Its talk (the baul
## that opens Isla Ko) is inside, so its bubble floats just over the chest.
const HUT_SIGN_HEIGHT := 6.5
const HUT_PROMPT_HEIGHT := 1.5
const FAR_RANGE := preload("res://assets/models/far_range.glb")
const TREES_FILE := "res://data/home_trees.json"
const PLANT_REACH := 34.0  ## metres from the camera to a plant cell's middle where it is hidden
## The child's turn on arrival: the model faces +z, the camera is to the south.
const FACING_CAMERA := 0.0
## The island names on the signpost: big letters on a dark board of their own, so a child
## can read them from the path (they were small and pale on the grass).
const SIGN_FONT := 72
const SIGN_PIXEL := 0.0042
const SIGN_BOARD := Color(0.3, 0.19, 0.1)
const SIGN_BOARD_HEIGHT := 0.4
## The talk bubble takes the place of a place's "!" (a little higher) when the child is near.
const PROMPT_OVER_SIGN := 0.3

var _open_spot: TalkSpot  ## the spot the child is standing at (talk open or set aside)
var _focus: Node3D        ## while set, the camera looks at this instead of the child
var _news: Control        ## Mang Ambo's "what is new" panel after the upgrade
var _walk_hint_showing := false
var _walked := 0.0
var _last_position := Vector3.ZERO
var _new_signs := {}  ## talk id -> the "!" floating over that place
var _asked: TalkSpot  ## the spot whose talk bubble the child tapped (opens from further away)
var _time := 0.0
var _gulls: Array[Node3D] = []
var _houses: Array = []  ## the houses the child can walk into (WalkInHouse)

@onready var _player: Node3D = $Player
@onready var _camera: FollowCamera = $Camera
@onready var _hud: CanvasLayer = $HUD


func _ready() -> void:
	_add_ground_collision($Ground/Island)
	_add_ground_collision($Dock)
	GrassField.grow($Ground/Island, 11)
	_cull_small_plants($Ground/Island)
	IslandLooks.add_landmark_block(self, "")
	_add_tree_blocks()
	AmbientLife.add(self, _player)
	_add_gulls()
	_add_far_islands()
	_add_far_range()
	_add_progress()
	_add_new_signs()
	for node in find_children("*", "Node3D", true, false):
		if node.has_meta("block_radius"):
			_player.obstacles.append(node)
	_player.camera = _camera
	_hud.joystick.changed.connect(func(direction: Vector2) -> void:
		_player.joystick_direction = direction)
	_hud.jump_pressed.connect(_player.jump)
	_hud.enable_jump()
	_hud.talk_panel.answered.connect(_on_answered)
	_hud.talk_prompt.tapped.connect(open_talk)
	for spot: TalkSpot in get_tree().get_nodes_in_group("talk_spot"):
		if is_ancestor_of(spot):  # the bubble shows where the "!" is (or was)
			spot.prompt_height = HUT_PROMPT_HEIGHT if spot.talk_id == "hut" else NEW_SIGN_HEIGHT + PROMPT_OVER_SIGN
	if _is_new_player():
		_hud.show_hint(HINT_WALK)
		_walk_hint_showing = true
	_last_position = _player.global_position
	_player.rotation.y = PI  # north, into the island: the camera goes behind this way
	_camera.target = _player
	for node in _player.obstacles:  # trees, the hut, decorations: the camera never looks through them
		_camera.add_occluder(node, float(node.get_meta("block_radius")))
	for person in get_node("People").get_children():
		_camera.add_occluder(person as Node3D, 0.45)
	_houses = [WalkInHouse.prepare($Hut/Model)]
	_camera.snap_behind()
	# On arrival (Continue, or back from the sea) the child turns round to greet the
	# learner: its face is on the screen. The camera stays put, and the child turns to
	# walk the moment the joystick moves.
	_player.rotation.y = FACING_CAMERA


func _process(delta: float) -> void:
	_time += delta
	_spin_new_signs()
	_fly_gulls()
	WalkInHouse.track(_houses, _player.global_position, _camera)
	# The bangka sits right of centre, clear of the panel on the left.
	if _focus:
		_camera.focus_point = _focus.global_position - _camera.global_basis.x * FOCUS_SHIFT
	else:
		_camera.focus_point = null
	if _walk_hint_showing:
		_learn_walking(delta)
	var spot := _nearest_spot()
	if spot != _open_spot:
		_open_spot = spot
		if spot:
			_hud.talk_panel.open(spot)
			_greet(spot)
			_seen_place(spot.talk_id)
		else:
			_hud.talk_panel.close()
	_hud.talk_prompt.track(_camera, _player.global_position, self,
			_hud.talk_panel.visible or _news != null or not _hud.joystick.visible)


## Opens a place's talk from where the child stands (a tap on its talk bubble); it stays
## open until the child walks out of the bubble's reach.
func open_talk(spot: TalkSpot) -> void:
	_asked = spot
	_open_spot = spot
	_hud.talk_panel.open(spot)
	_greet(spot)
	_seen_place(spot.talk_id)


## Shows a line in the hint bar (also used by main.gd for screens not built yet).
func show_hint(text: String) -> void:
	_walk_hint_showing = false
	_hud.show_hint(text)


## True for a learner on their first session who has not yet learned to walk.
func _is_new_player() -> bool:
	var store := get_node_or_null("/root/Store")
	if store == null or not store.is_signed_in():
		return true  # scene run on its own (F6): keep the hint
	var profile: Dictionary = store.current
	return int(profile.get("sessions", 0)) <= 1 and not SEEN_WALK in profile.get("seen_hints", [])


## Once the child has walked for WALK_TO_LEARN seconds, hides the hint for good.
func _learn_walking(delta: float) -> void:
	if _player.global_position.distance_to(_last_position) > 0.001:
		_walked += delta
	_last_position = _player.global_position
	if _walked < WALK_TO_LEARN:
		return
	_walk_hint_showing = false
	_hud.show_hint("")
	var store := get_node_or_null("/root/Store")
	if store and store.is_signed_in():
		var seen: Array = store.current.get("seen_hints", [])
		seen.append(SEEN_WALK)
		store.current.seen_hints = seen
		store.save()



func _nearest_spot() -> TalkSpot:
	var best: TalkSpot
	var best_distance := INF
	for spot: TalkSpot in get_tree().get_nodes_in_group("talk_spot"):
		var distance := spot.flat_distance(_player.global_position)
		if distance < spot.radius and distance < best_distance:
			best = spot
			best_distance = distance
	if best == null and _asked:  # the tapped bubble's talk stays while the child is near
		if _asked.flat_distance(_player.global_position) < _asked.radius + TalkPrompt.REACH:
			return _asked
		_asked = null
	return best


func _on_answered(talk_id: String, chose_first: bool) -> void:
	# "Mamaya na": the panel stays closed until the child walks away and back.
	if chose_first:
		talk_chosen.emit(talk_id)


## Changes what a talk spot says (main.gd uses it for Mang Ambo's boat offer).
func set_talk(talk_id: String, line: String, first_answer: String) -> void:
	for spot: TalkSpot in get_tree().get_nodes_in_group("talk_spot"):
		if spot.talk_id == talk_id and is_ancestor_of(spot):
			spot.line = line
			spot.first_answer = first_answer
			if spot == _open_spot:
				_hud.talk_panel.open(spot)


## The raft at the dock, or the fishing boat once Mang Ambo has built it (REQ-201).
## `built_now` plays the moment of the upgrade: the raft goes and the boat pops up.
func show_vessel(has_boat: bool, built_now := false) -> void:
	var raft: Node3D = $Raft
	var boat := get_node_or_null("Bangka") as Node3D
	raft.visible = not has_boat
	if not has_boat:
		if boat:
			boat.queue_free()
		return
	if boat == null:
		boat = BoatModel.make()
		add_child(boat)
		boat.position = BOAT_AT_DOCK
		boat.rotation_degrees.y = 90  # bow out to sea, along the dock
		var bob := FloatBob.new()
		bob.rock = 0.025  # the bangka is bigger: it rocks less
		boat.add_child(bob)
	if built_now:
		boat.scale = Vector3.ONE * 0.05
		var tween := boat.create_tween()
		tween.tween_property(boat, "scale", Vector3.ONE, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## The other islands on the horizon, where the sea screen has them (SeaLayout), so the
## world looks the same from the island and from the raft. The sea screen shows islands
## at SEA_SCALE; here the home island is full size, so the distances grow to match, and the
## sea map's south (the docks' side) is this island's east (its dock's side).
func _add_far_islands() -> void:
	var store := get_node_or_null("/root/Store")
	IslandLooks.add_far(self, SeaLayout.HOME_POSITION, store.areas if store else [], "")


## Mang Ambo waves and talks when the child comes to him.
func _greet(spot: TalkSpot) -> void:
	var person := get_node_or_null("People/" + String(spot.name)) as AnimatedModel
	if person:
		person.play_for("wave", 1.6, "talk")
		var back_to_work := person.create_tween()  # dies with Mang Ambo if the island closes
		back_to_work.tween_interval(4.0)
		back_to_work.tween_callback(func() -> void:
			if person.current() == "talk":
				person.play(person.animation))


## Right after the upgrade: the camera swings to the new bangka at the dock and Mang
## Ambo's panel says what changed (faster, no more buoys, Isla Loro). "Sige po!" closes
## it and the camera goes back to the child. The child cannot walk while it is open.
func show_boat_news() -> void:
	var boat := get_node_or_null("Bangka") as Node3D
	if boat == null:
		return
	_focus = boat
	_camera.distance = FOCUS_DISTANCE
	_hud.talk_panel.close()
	_hud.joystick.visible = false
	_player.joystick_direction = Vector2.ZERO
	var layer := UiKit.overlay(self, 20)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_news = layer
	# On the left, so the bangka on the right side of the dock stays in view.
	var rows := UiKit.panel_at(layer, Rect2(0.03, 0.2, 0.44, 0.56))
	var plank := UiKit.plank_title(Texts.BOAT_NEWS_TITLE)
	plank.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	rows.add_child(plank)
	rows.add_child(UiKit.label(Texts.BOAT_NEWS_FROM, 22, UiKit.TITLE_COLOR, true))
	for line: String in Texts.BOAT_NEWS:
		rows.add_child(UiKit.label("• " + line, 26, UiKit.TEXT_COLOR, true))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(spacer)
	var ok := UiKit.button(Texts.BOAT_NEWS_OK, UiKit.GO_COLOR, 220)
	ok.size_flags_horizontal = Control.SIZE_SHRINK_END
	ok.pressed.connect(close_boat_news)
	rows.add_child(ok)


## Closes Mang Ambo's panel; the camera goes back to the child.
func close_boat_news() -> void:
	if _news:
		_news.get_parent().queue_free()
		_news = null
	_focus = null
	_camera.distance = CLOSE_DISTANCE
	_hud.joystick.visible = true


## True while Mang Ambo's "what is new" panel is open (for the tests).
func boat_news_open() -> bool:
	return _news != null


## True when the camera is looking at the bangka (for the tests).
func camera_on_boat() -> bool:
	return _focus != null and _focus == get_node_or_null("Bangka")


## True when the fishing boat is shown at the dock (for the tests).
func has_boat_shown() -> bool:
	var boat := get_node_or_null("Bangka") as Node3D
	return boat != null and boat.visible and not $Raft.visible


## Recolours the child's shirt (Isla Ko).
func set_shirt(color: Color) -> void:
	_player.get_node("Body").shirt_color = color


## The small plants (ferns, gabi, reeds, gumamela, sampaguita) are in ground cells of their
## own (tools/blender PlantCells); each is drawn only near the camera, nearer on phones.
func _cull_small_plants(island: Node) -> void:
	var reach := PLANT_REACH * (0.7 if OS.has_feature("mobile") else 1.0)
	for mesh: MeshInstance3D in island.find_children("CanopyPlants*", "MeshInstance3D", true, false):
		mesh.visibility_range_end = reach
		mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED  # fading would make them see-through (costly)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Hazy hills and mountains on the horizon, for depth. They take their own material, which
## paints the haze itself: the engine's fog would turn them white at that distance.
func _add_far_range() -> void:
	var range_node: Node3D = FAR_RANGE.instantiate()
	add_child(range_node)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://assets/materials/far_range.gdshader")
	for mesh: MeshInstance3D in range_node.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = mat
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The highland's trees have no collision (the ground check would stand the child on a
## trunk's top), so each trunk gets a ring the child walks round (data/home_trees.json,
## written by tools/blender with the island).
func _add_tree_blocks() -> void:
	var file := FileAccess.open(TREES_FILE, FileAccess.READ)
	if file == null:
		return
	var data: Variant = JSON.parse_string(file.get_as_text())
	if not data is Dictionary:
		return
	var holder := Node3D.new()
	holder.name = "TreeBlocks"
	add_child(holder)
	for trunk: Array in data.get("trunks", []):
		var block := Node3D.new()
		block.position = Vector3(float(trunk[0]), 0, float(trunk[1]))
		block.set_meta("block_radius", float(trunk[2]))
		holder.add_child(block)


## Two gulls circle slowly over the island, as over the other islands' villages, so the
## sky at home is not empty.
func _add_gulls() -> void:
	for i in 2:
		var gull: Node3D = GULL.instantiate()
		gull.name = "Gull%d" % (i + 1)
		gull.scale = Vector3.ONE * 1.5
		add_child(gull)
		_gulls.append(gull)
	_fly_gulls()


func _fly_gulls() -> void:
	for i in _gulls.size():
		var angle := _time * (0.22 + i * 0.06) + i * PI
		var radius := 12.0 + i * 5.0
		_gulls[i].position = GULLS_OVER + Vector3(cos(angle) * radius, i * 1.5 + sin(_time * 0.8 + i) * 0.5, sin(angle) * radius)
		_gulls[i].rotation.y = atan2(-sin(angle), cos(angle))  # along the circle


## The island model has no collision of its own; the child's ground check needs it.
func _add_ground_collision(root: Node) -> void:
	PondWater.apply(root)  # ripples of light on the ponds and streams
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_name := String(mesh.name)
		if mesh_name.contains("Canopy") or mesh_name.contains("Water") or mesh_name.contains("Foam"):
			continue  # treetops, water and foam: nothing to stand on
		mesh.create_trimesh_collision()


## The medal stand by the hut and the signpost on the path (see MEDAL_STAND_AT).
func _add_progress() -> void:
	var stand: Node3D = preload("res://assets/models/medal_stand.glb").instantiate()
	stand.name = "MedalStand"
	stand.position = MEDAL_STAND_AT
	stand.set_meta("block_radius", 0.8)
	stand.set_meta("camera_radius", 1.3)
	add_child(stand)
	var post: Node3D = preload("res://assets/models/signpost.glb").instantiate()
	post.name = "Signpost"
	post.position = SIGNPOST_AT
	post.set_meta("block_radius", 0.4)
	post.set_meta("camera_radius", 1.3)  # the two boards reach well past the post
	add_child(post)
	refresh_progress()


## Puts each won medal on its peg and lights its lantern (called again after a session).
func refresh_progress() -> void:
	var stand := get_node_or_null("MedalStand") as Node3D
	var post := get_node_or_null("Signpost") as Node3D
	if stand == null or post == null:
		return
	for holder: Node in [stand, post]:
		for old in holder.get_children():
			if old.has_meta("progress"):
				old.free()
	var store := get_node_or_null("/root/Store")
	var areas: Array = store.areas if store else []
	var states: Dictionary = store.current.get("areas", {}) if store and store.is_signed_in() else {}
	for i in mini(areas.size(), PEGS.size()):
		var id := String(areas[i].id)
		var won := bool(states.get(id, {}).get("mastered", false))
		var peg: Node3D
		if won:
			peg = ContestScreen.make_medal()
			peg.scale = Vector3.ONE * 0.9
		else:
			peg = _empty_peg()
		peg.position = PEGS[i]
		peg.set_meta("progress", id)
		stand.add_child(peg)
		_add_board(post, i, String(areas[i].get("name", id)), won)
		if i > 0 and not (store and IslandLock.is_open(store.current, id)):
			_add_lock(post, i, String(areas[i].get("name", id)))


## A faint ring where a medal will hang: the place is there, waiting to be filled.
func _empty_peg() -> Node3D:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.rings = 16
	torus.ring_segments = 6
	torus.inner_radius = 0.17
	torus.outer_radius = 0.22
	ring.mesh = torus
	ring.rotation_degrees.x = 90
	var faint := StandardMaterial3D.new()
	faint.albedo_color = Color(0.45, 0.36, 0.25)
	ring.material_override = faint
	ring.name = "EmptyPeg"
	return ring


## The island's name on its board and the lantern under it (lit, with a star, when won).
func _add_board(post: Node3D, index: int, island_name: String, won: bool) -> void:
	var at: Vector3 = BOARDS[index]
	var side := signf(at.x)
	var label := Label3D.new()
	label.text = island_name
	label.font_size = SIGN_FONT
	label.pixel_size = SIGN_PIXEL
	label.outline_size = 14
	label.modulate = Color(1, 0.97, 0.88)
	label.outline_modulate = Color(0.12, 0.07, 0.03)
	label.position = at + Vector3(0, 0, 0.05)
	label.name = "Name%d" % index
	label.set_meta("progress", island_name)
	post.add_child(label)
	var width := sign_width(island_name)
	var board := MeshInstance3D.new()  # the dark board behind the letters
	var box := BoxMesh.new()
	box.size = Vector3(width, SIGN_BOARD_HEIGHT, 0.05)
	board.mesh = box
	var wood := StandardMaterial3D.new()
	wood.albedo_color = SIGN_BOARD
	board.material_override = wood
	board.position = at + Vector3(0, 0, 0.01)
	board.name = "Board%d" % index
	board.set_meta("progress", island_name)
	post.add_child(board)
	var lamp := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radial_segments = 12
	ball.rings = 6
	ball.radius = 0.11
	ball.height = 0.24
	lamp.mesh = ball
	lamp.position = Vector3(side * LANTERN_SIDE, at.y - 0.42, 0.1)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = LAMP_LIT if won else LAMP_DARK
	if won:
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lamp.material_override = glow
	lamp.name = "Lamp%d" % index
	lamp.set_meta("progress", island_name)
	lamp.set_meta("lit", won)
	post.add_child(lamp)
	if won:  # not by colour alone: a star on the board's end as well
		var star := MeshInstance3D.new()
		star.mesh = IslandScreen._star_mesh(0.13, 0.06, 0.04)
		star.position = Vector3(at.x + side * (width / 2.0 + 0.12), at.y, 0.16)
		var gold := StandardMaterial3D.new()
		gold.albedo_color = IslandScreen.SIGN_PASSED
		gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		star.material_override = gold
		star.set_meta("progress", island_name)
		post.add_child(star)


## A padlock on a locked island's board, where the star goes once it is won.
func _add_lock(post: Node3D, index: int, island_name: String) -> void:
	var at: Vector3 = BOARDS[index]
	var side := signf(at.x)
	var lock := Sprite3D.new()
	lock.texture = IslandLock.icon()
	lock.pixel_size = 0.4 / IslandLock.ICON_SIZE  # 0.4 m, a little taller than the board
	lock.position = Vector3(at.x + side * (sign_width(island_name) / 2.0 + 0.24), at.y, 0.12)
	lock.name = "Lock%d" % index
	lock.set_meta("progress", island_name)
	post.add_child(lock)


## True when the island's board on the signpost has a padlock (for the tests).
func board_locked(index: int) -> bool:
	return get_node_or_null("Signpost/Lock%d" % index) != null


## How wide an island's board on the signpost is: its name in the sign's letters, plus room.
static func sign_width(island_name: String) -> float:
	var font: Font = ThemeDB.fallback_font
	var custom := String(ProjectSettings.get_setting("gui/theme/custom_font", ""))
	if not custom.is_empty() and ResourceLoader.exists(custom):
		font = load(custom)
	return font.get_string_size(island_name, HORIZONTAL_ALIGNMENT_LEFT, -1, SIGN_FONT).x * SIGN_PIXEL + 0.24


## True when the island's lantern on the signpost is lit (for the tests).
func lamp_lit(index: int) -> bool:
	var lamp := get_node_or_null("Signpost/Lamp%d" % index)
	return lamp != null and bool(lamp.get_meta("lit", false))


## The medal stand's medal count (for the tests).
func medals_shown() -> int:
	var stand := get_node_or_null("MedalStand")
	return 0 if stand == null else stand.find_children("Medal", "", false, false).size()


## A "!" over each place the child has not gone to yet (same look as the hubs' signs).
func _add_new_signs() -> void:
	var store := get_node_or_null("/root/Store")
	var seen: Array = store.current.get("seen_hints", []) if store and store.is_signed_in() else []
	for spot: TalkSpot in get_tree().get_nodes_in_group("talk_spot"):
		if not is_ancestor_of(spot) or (SEEN_TALK + spot.talk_id) in seen:
			continue
		var mark := Node3D.new()
		mark.name = "New_" + spot.talk_id
		var bar := MeshInstance3D.new()
		var capsule := CapsuleMesh.new()
		capsule.radial_segments = 12
		capsule.rings = 2
		capsule.radius = 0.1
		capsule.height = 0.5
		bar.mesh = capsule
		bar.position.y = 0.2
		mark.add_child(bar)
		var dot := MeshInstance3D.new()
		var ball := SphereMesh.new()
		ball.radial_segments = 12
		ball.rings = 6
		ball.radius = 0.1
		ball.height = 0.2
		dot.mesh = ball
		dot.position.y = -0.2
		mark.add_child(dot)
		IslandScreen._paint(mark, IslandScreen.SIGN_NEXT)
		mark.scale = Vector3.ONE * IslandScreen.SIGN_SIZE
		add_child(mark)
		var base := spot.global_position + Vector3(0, NEW_SIGN_HEIGHT, 0)
		if spot.talk_id == "hut":
			base = ($Hut as Node3D).global_position + Vector3(0, HUT_SIGN_HEIGHT, 0)
		mark.set_meta("base", base)
		mark.global_position = mark.get_meta("base")
		_new_signs[spot.talk_id] = mark


func _spin_new_signs() -> void:
	for id: String in _new_signs:
		var mark: Node3D = _new_signs[id]
		mark.rotation.y = _time * 1.6
		mark.global_position = mark.get_meta("base") + Vector3(0, sin(_time * 2.4) * 0.08, 0)
		# Near the place the "!" gives way to the talk bubble, in the same place.
		var asked: TalkSpot = _hud.talk_prompt.spot
		mark.visible = asked == null or asked.talk_id != id


## The child has come to a place: its "!" pops away and is remembered in the profile.
func _seen_place(talk_id: String) -> void:
	if not _new_signs.has(talk_id):
		return
	var mark: Node3D = _new_signs[talk_id]
	_new_signs.erase(talk_id)
	var tween := mark.create_tween()
	tween.tween_property(mark, "scale", Vector3.ZERO, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_callback(mark.queue_free)
	var store := get_node_or_null("/root/Store")
	if store and store.is_signed_in():
		var seen: Array = store.current.get("seen_hints", [])
		if not (SEEN_TALK + talk_id) in seen:
			seen.append(SEEN_TALK + talk_id)
			store.current.seen_hints = seen
			store.save()


## The "!" signs still showing, by talk id (for the tests).
func new_signs() -> Array:
	return _new_signs.keys()
