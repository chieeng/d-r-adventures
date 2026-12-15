class_name IslandScreen
extends Node3D
## Island hub (REQ-105, Feature Completion Matrix 7): the child walks off the raft onto the
## island. Villagers offer the stations: Mang Tibo the Pampang, Aling Nena the Palengke and
## the kapitan the Paligsahan (Isla Loro: the messenger runs Takbo, a fisherman says the
## Laot is coming soon). A sign over each villager shows "!" (open, play next), a star
## (passed) or a lock (closed); a villager whose station is closed says what to finish
## first. The raft at the dock goes back to the sea. Emits `station_chosen` or `to_sea`.

signal station_chosen(station_id: String)
signal to_sea

## Display names of the stations (teacher check).
const STATION_NAMES := {
	"pampang": "Pampang (pangingisda)",  # [Shore (fishing)]
	"palengke": "Palengke (pagsusuri)",  # [Market (proofreading)]
	"paligsahan": "Paligsahan",  # [Contest]
	"takbo": "Takbo (pagtakbo)",  # [Running]
	"laot": "Laot",  # [Open sea]
}

## Who offers each station, and where on the island they stand (a Places marker).
const VILLAGERS := {
	"pampang": ["MangTibo", "Shore"],
	"takbo": ["Mensahero", "Shore"],
	"palengke": ["AlingNena", "Stall"],
	"paligsahan": ["Kapitan", "Plaza"],
	"laot": ["Mangingisda", "Beach"],
}
## Which way each place faces (radians about y; 0 = +z, PI/2 = +x towards the dock).
const FACING := {"Shore": PI / 2, "Stall": PI / 2, "Plaza": 0.0, "Beach": PI / 2}
## How far in front of the villager the child stands to talk (past the stall counter).
const TALK_REACH := {"Stall": 2.5}
## The station props are taken from the station scenes, so they look the same there.
## Loaded when the hub is built, not preloaded: paligsahan.tscn and palengke.tscn inherit
## pampang.tscn, whose FishingScreen script uses IslandScreen.STATION_NAMES, so a preload
## here made a loop (island_screen.gd -> paligsahan.tscn -> fishing_screen.gd ->
## island_screen.gd) and Godot stopped it with "Busy" / "Failed loading resource".
const PALENGKE_PATH := "res://scenes/world/palengke.tscn"
const PALIGSAHAN_PATH := "res://scenes/world/paligsahan.tscn"
## The scene's ground is Isla Bukal's (hill, spring and stream); other islands with a
## ground of their own (IslandLooks.OWN, e.g. Isla Loro's jungle ridge) swap theirs in,
## and islands without one yet use the home island's.
const OTHER_GROUND := preload("res://assets/models/island_home.glb")
const SCENE_GROUND := "din_rin"

const TALK_RADIUS := 2.0
const SIGN_HEIGHT := 2.6  ## above the villager's feet
const SIGN_HEIGHTS := {"Stall": 3.6}  ## higher than Aling Nena's awning
const SIGN_SIZE := 1.4
const PROMPT_OVER_SIGN := 0.3  ## the talk bubble takes the sign's place (a little higher)
const SIGN_NEXT := Color(1.0, 0.62, 0.1)
const SIGN_PASSED := Color(1.0, 0.86, 0.25)
const SIGN_LOCKED := Color(0.55, 0.56, 0.62)
## Station states shown by the signs.
const NEXT := "next"
const PASSED := "passed"
const CLOSED := "closed"
const SOON := "soon"

const CLOSE_DISTANCE := 8.0
## Where the bangka is tied up when the learner has it (as at home): beside the dock.
const BOAT_AT_DOCK := Vector3(17.6, 0, 6.4)
const GLIDE_DISTANCE := 4.2  ## camera distance when it glides to a villager to start
const GLIDE_TIME := 0.9
const MESSAGE_TIME := 7.0

var area_id := ""
var came_from := ""  ## the station just played: the child starts beside its villager

var _states := {}       ## station id -> NEXT / PASSED / CLOSED / SOON
var _villagers := {}    ## station id -> person node
var _signs := {}        ## station id -> sign node
var _open_spot: TalkSpot
var _asked: TalkSpot  ## the spot whose talk bubble the child tapped (opens from further away)
var _leaving := false
var _message_left := 0.0
var _time := 0.0
var _houses: Array = []  ## the village's houses, which the child can walk into (WalkInHouse)

@onready var _player: Node3D = $Player
@onready var _camera: FollowCamera = $Camera
@onready var _hud: CanvasLayer = $HUD


func _ready() -> void:
	if area_id != SCENE_GROUND and not area_id.is_empty():
		var old := $Ground/Island
		var own: Dictionary = IslandLooks.OWN.get(area_id, {})
		var ground: Node3D = (own.ground if own.has("ground") else OTHER_GROUND).instantiate()
		$Ground.remove_child(old)
		old.free()
		ground.name = "Island"
		$Ground.add_child(ground)
	_build_houses(area_id if not area_id.is_empty() else SCENE_GROUND)
	_add_ground_collision($Ground/Island)
	_add_ground_collision($Dock)
	GrassField.grow($Ground/Island, hash(area_id))
	IslandLooks.cull_far_bamboo($Ground/Island)
	IslandLooks.add_landmark_block(self, area_id if not area_id.is_empty() else SCENE_GROUND)
	AmbientLife.add(self, _player, area_id == "daw_raw")  # leaves from Isla Loro's jungle
	_settle_on_ground()
	var store := get_node_or_null("/root/Store")
	var areas: Array = store.areas if store else []
	if not area_id.is_empty():  # the other islands on the horizon, as from home and the sea
		IslandLooks.add_far(self, IslandLooks.sea_position(area_id, areas), areas, area_id)
	if store and store.is_signed_in():
		_hud.stats.area_id = area_id
		_hud.stats.refresh()
		_player.get_node("Body").shirt_color = IslaKo.SHIRTS[
				clampi(int(store.current.get("shirt", 0)), 0, IslaKo.SHIRTS.size() - 1)].color
	_place_villagers()
	_add_station_props()
	_show_vessel(store != null and store.is_signed_in() and Boat.has_boat(store.current))
	_add_talk(_marker("Raft"), "sea", Texts.HUB_RAFT, Texts.HUB_RAFT_LINE, Texts.HUB_RAFT_YES, 1.6)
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
	_start_position()
	_camera.distance = CLOSE_DISTANCE
	_camera.target = _player
	for node in _player.obstacles:
		_camera.add_occluder(node, float(node.get_meta("block_radius")))
	for person: Node3D in _villagers.values():
		_camera.add_occluder(person, 0.45)
	_camera.snap_behind()
	if came_from.is_empty() and _first_open() != "":
		show_message(Texts.HUB_FIND_NEXT)  # arriving from the sea: where to go first


func _process(delta: float) -> void:
	_time += delta
	_spin_signs()
	_fly_gulls()
	WalkInHouse.track(_houses, _player.global_position, _camera)
	if _message_left > 0.0:
		_message_left -= delta
		if _message_left <= 0.0:
			_hud.show_hint("")
	if _leaving:
		_hud.talk_prompt.track(_camera, _player.global_position, self, true)
		return
	var spot := _nearest_spot()
	if spot != _open_spot:
		_open_spot = spot
		if spot:
			_hud.talk_panel.open(spot)
			_greet(spot.talk_id)
		else:
			_hud.talk_panel.close()
	_hud.talk_prompt.track(_camera, _player.global_position, self, _hud.talk_panel.visible)


## Opens a villager's (or the raft's) talk from where the child stands (a tap on its
## talk bubble); it stays open until the child walks out of the bubble's reach.
func open_talk(spot: TalkSpot) -> void:
	if _leaving:
		return
	_asked = spot
	_open_spot = spot
	_hud.talk_panel.open(spot)
	_greet(spot.talk_id)


## A line in the hint bar at the top (the station's last message, "Tapos na!" ...).
## An empty message changes nothing (main.gd passes "" when there is none to show).
func show_message(text: String) -> void:
	if text.is_empty():
		return
	_hud.show_hint(text)
	_message_left = MESSAGE_TIME


## The sign over a station's villager: NEXT ("!"), PASSED (star), CLOSED (lock) or SOON.
func sign_of(station_id: String) -> String:
	return _states.get(station_id, "")


## The villager offering a station (for the tests), or null.
func villager_of(station_id: String) -> Node3D:
	return _villagers.get(station_id)


## The vessel the learner came in at the dock: the raft, or the bangka once Mang Ambo
## has built it (the same one the sea screen shows).
func _show_vessel(has_boat: bool) -> void:
	$Raft.visible = not has_boat
	if not has_boat:
		return
	var boat := BoatModel.make()
	boat.name = "Bangka"
	add_child(boat)
	boat.position = BOAT_AT_DOCK
	boat.rotation_degrees.y = 90  # bow out to sea, along the dock
	var bob := FloatBob.new()
	bob.rock = 0.025
	boat.add_child(bob)


## The first station with a "!" sign, or "" when none is waiting.
func _first_open() -> String:
	for id: String in _villagers:
		if _states.get(id, "") == NEXT:
			return id
	return ""


## The talk spot of a station or "sea" (for the tests).
func talk_spot(talk_id: String) -> TalkSpot:
	for spot: TalkSpot in get_tree().get_nodes_in_group("talk_spot"):
		if spot.talk_id == talk_id and is_ancestor_of(spot):
			return spot
	return null


## Starts a station: the camera glides to the villager, then the station opens.
## Closed and coming-soon stations do not start.
func choose(station_id: String) -> bool:
	if _leaving or not _states.get(station_id, "") in [NEXT, PASSED]:
		return false
	_leaving = true
	_hud.talk_panel.close()
	_hud.joystick.visible = false
	_player.joystick_direction = Vector2.ZERO
	_player.set_moving(false)
	var person: Node3D = _villagers[station_id]
	_camera.focus_point = person.global_position + Vector3(0, 1.3, 0)
	var glide := create_tween()
	glide.tween_property(_camera, "distance", GLIDE_DISTANCE, GLIDE_TIME) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	glide.tween_callback(func() -> void: station_chosen.emit(station_id))
	return true


## Every station of the island, plus the "coming soon" ones, gets its villager; the
## villagers of other islands leave.
func _place_villagers() -> void:
	var store := get_node_or_null("/root/Store")
	var stations: Array = store.area(area_id).get("stations", []) if store else []
	var ids: Array[String] = []
	for i in stations.size():
		var id: String = stations[i].id
		ids.append(id)
		_states[id] = _state_of(store, id)
		if _states[id] == CLOSED and i > 0:
			_states[id + ":before"] = stations[i - 1].id
	for soon: String in StationTypes.COMING_SOON.get(area_id, []):
		ids.append(soon)
		_states[soon] = SOON
	var used := {}
	for id in ids:
		if not VILLAGERS.has(id):
			continue
		var person := get_node_or_null("People/" + String(VILLAGERS[id][0])) as Node3D
		var place := _marker(VILLAGERS[id][1])
		if person == null or used.has(person):
			continue
		used[person] = true
		person.global_position = place.global_position
		person.rotation.y = FACING.get(VILLAGERS[id][1], 0.0)
		_villagers[id] = person
		person.set_meta("block_radius", 0.45)
		person.set_meta("reach", float(TALK_REACH.get(VILLAGERS[id][1], 1.2)))
		var spot := _add_offer(id, person, float(person.get_meta("reach")))
		spot.prompt_anchor = person  # the talk bubble floats over the villager's "!"
		spot.prompt_height = float(SIGN_HEIGHTS.get(VILLAGERS[id][1], SIGN_HEIGHT)) + PROMPT_OVER_SIGN
		if _states[id] != SOON:
			_signs[id] = _make_sign(_states[id], person)
			_signs[id].set_meta("height", float(SIGN_HEIGHTS.get(VILLAGERS[id][1], SIGN_HEIGHT)))
	for person in get_node("People").get_children():
		if not used.has(person):
			person.queue_free()


func _state_of(store: Node, station_id: String) -> String:
	if store == null or not store.is_signed_in():
		return NEXT  # scene run on its own (F6)
	if Profile.station_state(store.current, area_id, station_id).passed:
		return PASSED
	return NEXT if store.is_station_open(area_id, station_id) else CLOSED


## The talk in front of a villager: the offer, "play again", or what to finish first.
func _add_offer(station_id: String, person: Node3D, reach: float) -> TalkSpot:
	var offer: Array = Texts.HUB_OFFERS.get(station_id, [STATION_NAMES.get(station_id, station_id), "", Texts.HUB_OK])
	var speaker: String = offer[0]
	var line: String = offer[1]
	var yes: String = offer[2]
	var no := "Mamaya na"
	match _states[station_id]:
		PASSED:
			line = Texts.HUB_AGAIN
			yes = Texts.HUB_AGAIN_YES
		CLOSED:
			var before: String = _states.get(station_id + ":before", "")
			line = Texts.HUB_CLOSED % Texts.HUB_TASKS.get(before, STATION_NAMES.get(before, before))
			yes = Texts.HUB_OK
			no = ""
		SOON:
			no = ""
	var front := person.global_position + Vector3(sin(person.rotation.y), 0, cos(person.rotation.y)) * reach
	var spot := _add_talk(front, station_id, speaker, line, yes, TALK_RADIUS)
	spot.second_answer = no
	return spot


func _add_talk(at: Variant, talk_id: String, speaker: String, line: String, yes: String,
		radius: float) -> TalkSpot:
	var spot := TalkSpot.new()
	spot.name = "Talk_" + talk_id
	spot.talk_id = talk_id
	spot.speaker = speaker
	spot.line = line
	spot.first_answer = yes
	spot.radius = radius
	add_child(spot)
	spot.global_position = at.global_position if at is Node3D else at
	return spot


## Aling Nena's stall and the kapitan's medal table with the banderitas, taken from the
## station scenes (their scripts never run: the scenes are not added to the tree).
func _add_station_props() -> void:
	if _villagers.has("palengke"):
		var stall := _take(load(PALENGKE_PATH), "Stall")
		add_child(stall)
		stall.global_position = _marker("Stall").global_position + Vector3(1.1, 0, 0)
		stall.rotation.y = PI / 2  # its counter faces the dock, Aling Nena behind it
		stall.set_meta("block_radius", 1.3)
		stall.set_meta("camera_radius", 2.0)  # the awning and the star sign
	if _villagers.has("paligsahan"):
		var paligsahan: PackedScene = load(PALIGSAHAN_PATH)
		var table := _take(paligsahan, "MedalTable")
		add_child(table)
		table.global_position = _marker("Plaza").global_position + Vector3(1.8, 0, 0.8)
		table.set_meta("block_radius", 0.9)
		table.set_meta("camera_radius", 1.4)
		var flags := _take(paligsahan, "Banderitas")
		add_child(flags)
		# In the station scene the flags hang across z = 12.2; here, behind the table.
		flags.scale = Vector3(0.65, 1, 1)  # a shorter string: the hill is to the west
		flags.position = Vector3(_marker("Plaza").global_position.x - 0.1, _marker("Plaza").global_position.y - 1.6,
				_marker("Plaza").global_position.z - 3.6 - 9.6)


static func _take(scene: PackedScene, child: String) -> Node3D:
	var root := scene.instantiate()
	var node := root.get_node(child) as Node3D
	root.remove_child(node)
	for owned in node.find_children("*", "", true, false):
		owned.owner = null
	root.free()
	return node


## A sign that floats and turns over a villager's head.
func _make_sign(state: String, person: Node3D) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Sign"
	add_child(holder)
	holder.global_position = person.global_position + Vector3(0, SIGN_HEIGHT, 0)
	match state:
		NEXT:
			var bar := MeshInstance3D.new()
			var capsule := CapsuleMesh.new()
			capsule.radial_segments = 12
			capsule.rings = 2
			capsule.radius = 0.1
			capsule.height = 0.5
			bar.mesh = capsule
			bar.position.y = 0.2
			holder.add_child(bar)
			var dot := MeshInstance3D.new()
			var ball := SphereMesh.new()
			ball.radial_segments = 12
			ball.rings = 6
			ball.radius = 0.1
			ball.height = 0.2
			dot.mesh = ball
			dot.position.y = -0.2
			holder.add_child(dot)
			_paint(holder, SIGN_NEXT)
		PASSED:
			var star := MeshInstance3D.new()
			star.mesh = _star_mesh(0.34, 0.15, 0.08)
			holder.add_child(star)
			_paint(holder, SIGN_PASSED)
		CLOSED:
			var body := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(0.36, 0.28, 0.14)
			body.mesh = box
			holder.add_child(body)
			var shackle := MeshInstance3D.new()
			var ring := TorusMesh.new()
			ring.rings = 16
			ring.ring_segments = 6
			ring.inner_radius = 0.08
			ring.outer_radius = 0.13
			shackle.mesh = ring
			shackle.rotation.x = PI / 2
			shackle.position.y = 0.15
			holder.add_child(shackle)
			_paint(holder, SIGN_LOCKED)
	holder.scale = Vector3.ONE * SIGN_SIZE
	holder.set_meta("state", state)
	return holder


static func _paint(holder: Node3D, colour: Color) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for mesh: MeshInstance3D in holder.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = material
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## A five-pointed star, `depth` thick, facing +z.
static func _star_mesh(outer: float, inner: float, depth: float) -> ArrayMesh:
	var rim: Array[Vector2] = []
	for i in 10:
		var angle := PI / 2 + i * PI / 5
		var r := outer if i % 2 == 0 else inner
		rim.append(Vector2(cos(angle), sin(angle)) * r)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [1.0, -1.0]:
		var z: float = depth * 0.5 * side
		for i in 10:
			var a := rim[i]
			var b := rim[(i + 1) % 10]
			if side > 0:
				st.add_vertex(Vector3(0, 0, z))
				st.add_vertex(Vector3(b.x, b.y, z))
				st.add_vertex(Vector3(a.x, a.y, z))
			else:
				st.add_vertex(Vector3(0, 0, z))
				st.add_vertex(Vector3(a.x, a.y, z))
				st.add_vertex(Vector3(b.x, b.y, z))
	for i in 10:
		var a := rim[i]
		var b := rim[(i + 1) % 10]
		var h := depth * 0.5
		for v in [Vector3(a.x, a.y, h), Vector3(b.x, b.y, h), Vector3(a.x, a.y, -h),
				Vector3(b.x, b.y, h), Vector3(b.x, b.y, -h), Vector3(a.x, a.y, -h)]:
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()


func _spin_signs() -> void:
	for id: String in _signs:
		var board: Node3D = _signs[id]
		var person: Node3D = _villagers[id]
		board.rotation.y = _time * 1.6
		board.global_position = person.global_position + Vector3(0, float(board.get_meta("height")) + sin(_time * 2.4) * 0.08, 0)
		# Near the villager the sign gives way to the talk bubble, in the same place.
		var asked: TalkSpot = _hud.talk_prompt.spot
		board.visible = asked == null or asked.talk_id != id


## The gulls circle slowly over the village.
func _fly_gulls() -> void:
	for i in 2:
		var gull := get_node_or_null("Village/Gull%d" % (i + 1)) as Node3D
		if gull == null:
			continue
		var angle := _time * (0.25 + i * 0.07) + i * PI
		var radius := 9.0 + i * 3.0
		gull.position = Vector3(cos(angle) * radius, 8.0 + i + sin(_time * 0.8 + i) * 0.4, sin(angle) * radius)
		gull.rotation.y = atan2(-sin(angle), cos(angle))  # along the circle


## The child starts on the dock by the raft, or beside the villager whose station they
## just played (outside the talk circle, so the talk does not pop open again).
func _start_position() -> void:
	var person: Node3D = _villagers.get(came_from)
	if person == null:
		_player.global_position = $Player.global_position
		_player.rotation.y = -PI / 2  # facing west, into the island
		return
	var front := Vector3(sin(person.rotation.y), 0, cos(person.rotation.y))
	var at := person.global_position + front * (float(person.get_meta("reach")) + TALK_RADIUS + 0.6)
	# Stand on the ground at that spot, not at the villager's height: the player stops on any
	# rise steeper than its MAX_STEP, so starting above or below the ground kept it stuck.
	var y := ground_height(at.x, at.z)
	_player.global_position = Vector3(at.x, person.global_position.y if is_nan(y) else y, at.z)
	_player.rotation.y = atan2(-front.x, -front.z)  # facing the villager


func _marker(place: String) -> Marker3D:
	return get_node("Places/" + place) as Marker3D


func _nearest_spot() -> TalkSpot:
	var best: TalkSpot
	var best_distance := INF
	for spot: TalkSpot in get_tree().get_nodes_in_group("talk_spot"):
		if not is_ancestor_of(spot):
			continue
		var offset := spot.global_position - _player.global_position
		var distance := Vector2(offset.x, offset.z).length()
		if distance < spot.radius and distance < best_distance:
			best = spot
			best_distance = distance
	if best == null and _asked:  # the tapped bubble's talk stays while the child is near
		if _asked.flat_distance(_player.global_position) < _asked.radius + TalkPrompt.REACH:
			return _asked
		_asked = null
	return best


func _on_answered(talk_id: String, chose_first: bool) -> void:
	# "Mamaya na" or "Sige po": the panel stays closed until the child walks away and back.
	if not chose_first:
		return
	if talk_id == "sea":
		to_sea.emit()
	else:
		choose(talk_id)


## The villager turns to the child, waves and talks.
func _greet(talk_id: String) -> void:
	var person := _villagers.get(talk_id) as AnimatedModel
	if person == null:
		return
	var to_child := _player.global_position - person.global_position
	var turn := create_tween()
	turn.tween_property(person, "rotation:y",
			person.rotation.y + angle_difference(person.rotation.y, atan2(to_child.x, to_child.z)), 0.35)
	person.play_for("wave", 1.6, "talk")
	var back_to_work := person.create_tween()  # dies with the villager if the hub closes
	back_to_work.tween_interval(4.0)
	back_to_work.tween_callback(func() -> void:
		if person.current() == "talk":
			person.play(person.animation))


## The island model has no collision of its own; the child's ground check needs it.
## The stream and the spring pool are walked through, so the water gets none.
func _add_ground_collision(root: Node) -> void:
	PondWater.apply(root)  # ripples of light on the ponds and streams
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if not String(mesh.name).contains("Water") and not String(mesh.name).contains("Canopy") and not String(mesh.name).contains("Foam"):
			mesh.create_trimesh_collision()


## Huts, palms, the cat and the villagers' places stand on the ground wherever it is
## (the hill and the stream banks are not flat). Rocks and gulls keep their height.
## The village's houses in the island's own style (IslandLooks.house).
## The child can walk into them (WalkInHouse), so each island has its own places for them
## (IslandLooks.HUB_HOUSES), and the village palms that would stand in one are moved.
func _build_houses(id: String) -> void:
	var spots := IslandLooks.hub_houses(id)
	var names := ["Hut1", "Hut2"]
	for i in names.size():
		var hut := get_node_or_null("Village/" + names[i]) as Node3D
		if hut == null:
			continue
		var old := hut.get_node_or_null("Model")
		if old:
			hut.remove_child(old)
			old.free()
		var spot: Vector3 = spots[i]
		hut.position = Vector3(spot.x, hut.position.y, spot.z)
		hut.rotation = Vector3(0, deg_to_rad(spot.y), 0)
		hut.scale = Vector3.ONE
		hut.remove_meta("block_radius")  # its floor and walls stop the child now
		var shadow := hut.get_node_or_null("BlobShadow") as Node3D
		if shadow:
			shadow.scale = Vector3(6.6, 1, 6.6)
		var model := IslandLooks.new_house(id, true)
		model.name = "Model"
		hut.add_child(model)
		_houses.append(WalkInHouse.prepare(model))
	var moves: Dictionary = IslandLooks.HUB_PALMS.get(id, {})
	for palm_name: String in moves:
		var palm := get_node_or_null("Village/" + palm_name) as Node3D
		if palm:
			palm.position = Vector3(moves[palm_name].x, palm.position.y, moves[palm_name].y)


func _settle_on_ground() -> void:
	var nodes: Array[Node] = $Places.get_children()
	for node in $Village.get_children():
		if not String(node.name).begins_with("Rock") and not String(node.name).begins_with("Gull"):
			nodes.append(node)
	for node: Node3D in nodes:
		var at := node.global_position
		var y := ground_height(at.x, at.z)
		if not is_nan(y):
			node.global_position.y = y


## Height of the ground (or the dock) at a point, or NAN over the sea.
func ground_height(x: float, z: float) -> float:
	var hit := get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(Vector3(x, 30, z), Vector3(x, -5, z), WalkInHouse.GROUND))
	return NAN if hit.is_empty() else float(hit.position.y)
