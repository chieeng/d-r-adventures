class_name SailScreen
extends Node3D
## The sea between the islands (REQ-104, SDD 2.3). The learner steers the raft or boat
## with the joystick (arrow keys on a computer). The learner's child stands on the
## vessel, and the camera follows close behind (it faces north and never turns, so the
## joystick and the edge tags stay simple); leaving a dock starts with a short zoom from
## a wide view down to the child, during which the learner can already steer. Near an island's dock the talk panel
## asks "Dadaong ka ba?"; Dumaong emits `docked`. Sailing is never scored or timed and
## the vessel never sinks. A ring of buoys holds the raft (home and Isla Bukal); after
## Mang Ambo builds the boat (REQ-201) a wider ring takes in Isla Loro. Positions and
## areas are in SeaLayout. Islands are placed from data/areas.json in learning-path order;
## planned islands without an entry show "Malapit na".
## An island out of view gets a name tag at the screen edge with an arrow pointing to it.
## After the upgrade the vessel is the fishing boat (BoatModel), faster and with no buoys.

signal docked(area_id: String)  ## "" = home island

const PERSON_SCENE := preload("res://scenes/world/props/person.tscn")
const RAFT_SCENE := preload("res://assets/models/raft.glb")
const DOCK_SCENE := preload("res://assets/models/dock.glb")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const SEA_MATERIAL := preload("res://assets/materials/sea.tres")

const ISLAND_SCALE := 0.6
const NEAR_ISLAND := 30.0    ## closer than this to an island (but not at its ring): hint to find the dock
## Names of the path's 3rd, 4th and 5th islands while they are not built (names not decided
## yet). An island listed in data/areas.json takes its own name and drops out of this list.
const PLANNED_NAMES: Array[String] = ["Isla 3", "Isla 4", "Isla ng Balik-aral"]
const CAMERA_CLOSE := 13.0        ## camera distance behind the vessel while sailing
const CAMERA_CLOSE_PITCH := -22.0
const CAMERA_WIDE := 44.0         ## where the zoom starts when leaving a dock
const CAMERA_WIDE_PITCH := -43.0
const ZOOM_TIME := 1.2
const SPEED_UP := 5.0    ## how fast the vessel reaches full speed when the joystick is held
const SLOW_DOWN := 2.2   ## how fast it drifts to a stop when let go
const RAFT_TOP := 0.48  ## height of the raft's deck (raft.glb)
const TAG_INSET := 110.0      ## how far from the left, right and bottom edges the tags sit
const TAG_INSET_TOP := 96.0  ## just under the hint line; the HUD box is kept clear by tag_no_go()
const NAME_GAP := Vector2(260, 56)  ## floating names closer than this on screen would cover each other
const TAG_OPEN := Color(0.2, 0.55, 0.35, 0.92)
const TAG_CLOSED := Color(0.45, 0.43, 0.4, 0.85)
const TAG_LOCK_ROOM := 30.0  ## room for the padlock before a locked island's name

var start_area := ""  ## island the vessel starts next to ("" = home)

var _vessel: Node3D
var _camera: FollowCamera
var _hud: CanvasLayer
var _joystick := Vector2.ZERO
var _spots: Array[TalkSpot] = []
var _open_spot: TalkSpot
var _speed := Boat.RAFT_SPEED
var _has_boat := false
var _islands: Array[Dictionary] = []  ## {name, centre, talk_id}
var _path: Array[Dictionary] = []  ## the learning path in order, built and planned (IslandLock.path)
var _tags: Control  ## draws the edge name tags
var _rings: Array[Node3D] = []
var _ring_time := 0.0
var _at_buoys := false
var _buoy_line := ""  ## the hint for the buoys the vessel is stopped at
var _hint := ""
var _child: Node3D  ## the learner's child on the vessel
var _velocity := Vector3.ZERO  ## the vessel speeds up and slows down instead of jumping
var _turn_rate := 0.0  ## radians per second the vessel is turning now (it leans into turns)
var _wave_time := 0.0
var _wake: CPUParticles3D


func _ready() -> void:
	_build_world()
	_hud = HUD_SCENE.instantiate()
	add_child(_hud)
	_hud.joystick.changed.connect(func(direction: Vector2) -> void: _joystick = direction)
	_hud.talk_panel.answered.connect(_on_answered)
	_setup_hint_line()
	_set_hint(Texts.SAIL_HINT)
	_tags = Control.new()
	_tags.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_tags)
	_hud.move_child(_tags, 0)  # under the joystick and the talk panel
	_tags.draw.connect(_draw_edge_tags)
	_place_camera(1.0)
	# Zoom from the wide view down behind the child; steering already works during it.
	var zoom := create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	zoom.tween_property(_camera, "distance", CAMERA_CLOSE, ZOOM_TIME)
	zoom.tween_property(_camera, "pitch_degrees", CAMERA_CLOSE_PITCH, ZOOM_TIME)


func _process(delta: float) -> void:  # every drawn frame, so the camera follows smoothly
	var direction := _joystick
	var keys := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if keys != Vector2.ZERO:
		direction = keys
	direction = direction.limit_length(1.0)
	var wanted_velocity := _camera.flat_direction(direction) * _speed  # up = away from the camera
	var rate := SPEED_UP if direction != Vector2.ZERO else SLOW_DOWN
	_velocity = _velocity.lerp(wanted_velocity, 1.0 - exp(-rate * delta))
	var turn := 0.0
	if _velocity.length() > 0.05:
		var wanted := _keep_off_islands(_vessel.position + _velocity * delta)
		var target := SeaLayout.keep_inside(wanted, _has_boat)
		_at_buoys = not target.is_equal_approx(wanted)
		if _at_buoys:
			_buoy_line = _lock_line_north(wanted, SeaLayout.buoy_line(wanted, _has_boat))
		if not target.is_equal_approx(_vessel.position + _velocity * delta):
			_velocity = (target - _vessel.position) / delta  # stopped by the buoys or an island
		_vessel.position = Vector3(target.x, _vessel.position.y, target.z)
		if _velocity.length() > 0.3:
			var before := _vessel.rotation.y
			_vessel.rotation.y = lerp_angle(before, atan2(_velocity.x, _velocity.z), 1.0 - exp(-6.0 * delta))
			turn = angle_difference(before, _vessel.rotation.y) / delta
	_turn_rate = lerpf(_turn_rate, turn, 1.0 - exp(-6.0 * delta))
	_ride_the_waves(delta)
	_check_docks()
	_update_name_tags()
	_tags.queue_redraw()
	_ring_time += delta
	var pulse := 1.0 + 0.12 * sin(_ring_time * 4.0)
	for ring in _rings:
		ring.scale = Vector3(pulse, 1, pulse)


## The vessel bobs and rolls on the waves, dips its nose as it speeds up and leans into
## turns; a white wake trails behind it while it moves. Looks only: where it is stays the same.
func _ride_the_waves(delta: float) -> void:
	_wave_time += delta
	var speed := Vector2(_velocity.x, _velocity.z).length()
	var calm := 0.6 if _has_boat else 1.0  # the bigger bangka rocks less
	_vessel.position.y = sin(_wave_time * 1.7) * 0.07 * calm
	_vessel.rotation.x = sin(_wave_time * 1.15 + 0.6) * 0.035 * calm - speed * 0.004
	_vessel.rotation.z = sin(_wave_time * 1.35) * 0.05 * calm - clampf(_turn_rate * 0.12, -0.14, 0.14)
	if _wake:
		_wake.emitting = speed > 0.8


## A trail of white foam behind the vessel (world space, so it stays where it was made).
func _make_wake(stern_z: float, width: float) -> CPUParticles3D:
	var wake := CPUParticles3D.new()
	wake.name = "Wake"
	wake.position = Vector3(0, 0.02, stern_z)
	wake.local_coords = false
	wake.amount = 36
	wake.lifetime = 1.8
	wake.emitting = false
	var foam := PlaneMesh.new()
	foam.size = Vector2(0.5, 0.5)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	foam.material = mat
	wake.mesh = foam
	wake.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	wake.emission_box_extents = Vector3(width, 0, 0.1)
	wake.direction = Vector3(0, 0, -1)
	wake.spread = 25.0
	wake.gravity = Vector3.ZERO
	wake.initial_velocity_min = 0.2
	wake.initial_velocity_max = 0.6
	wake.angle_min = 0.0
	wake.angle_max = 360.0
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.6))
	grow.add_point(Vector2(1, 2.4))
	wake.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.6))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	wake.color_ramp = fade
	return wake


## Moves the camera `weight` of the way to its place behind the vessel (FollowCamera:
## drag to turn it; it swings back behind the vessel as it sails).
func _place_camera(weight: float) -> void:
	_camera.place(weight)


## Name tags at the screen edge for islands out of view (REQ-104), each with an arrow
## pointing the way. Green: you can dock there; grey: locked or not built yet.
## Tags that would cover each other are moved apart (SeaLayout.separate_tags).
func _draw_edge_tags() -> void:
	if _hud.talk_panel.visible:
		return  # the docking question is open: no tags over it
	var tags := edge_tags()
	var font := _tags.get_theme_default_font()
	for tag: Dictionary in tags:
		var box: Rect2 = tag.box
		var colour: Color = tag.colour
		_tags.draw_rect(box, colour)
		var text_x := box.position.x + 14
		if tag.locked:  # a padlock before the name: closed, not only grey
			_tags.draw_texture_rect(IslandLock.icon(), Rect2(text_x - 4, box.get_center().y - 15, 30, 30), false)
			text_x += TAG_LOCK_ROOM
		_tags.draw_string(font, Vector2(text_x, box.get_center().y + 8), tag.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
		var forward: Vector2 = tag.forward
		var side := Vector2(-forward.y, forward.x)
		var tip := SeaLayout.arrow_tip(box, forward)
		var base := tip - forward * SeaLayout.ARROW_LENGTH
		_tags.draw_colored_polygon(PackedVector2Array([tip, base + side * SeaLayout.ARROW_HALF_WIDTH, base - side * SeaLayout.ARROW_HALF_WIDTH]), colour)


## The names floating over the islands in view. Where two would cover each other (far
## islands close together near the horizon) only the nearer island's name shows, and none
## covers the hint line at the top.
func _update_name_tags() -> void:
	if _camera == null or _tags == null:
		return
	var view := _tags.size
	var hint: Label = _hud.get_node("Hint")
	var order := _islands.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _vessel.position.distance_to(a.centre) < _vessel.position.distance_to(b.centre))
	var shown: Array[Vector2] = []
	for island: Dictionary in order:
		var tag: Label3D = island.tag
		var point := tag.global_position
		var screen := _camera.unproject_position(point)
		var free := not _camera.is_position_behind(point) and Rect2(Vector2.ZERO, view).grow(-30).has_point(screen) \
			and not Rect2(screen - NAME_GAP / 2.0, NAME_GAP).intersects(hint.get_global_rect().grow(8)) \
			and not Rect2(screen - NAME_GAP / 2.0, NAME_GAP).intersects(_hud.stats.content_rect())  # never over the coins and lamps
		for other in shown:
			if absf(other.x - screen.x) < NAME_GAP.x and absf(other.y - screen.y) < NAME_GAP.y:
				free = false
		tag.visible = free
		if free:
			shown.append(screen)


## The edge tags to draw now: {text, box, colour, forward, bounds}, placed so that no
## tag or arrow covers another, the joystick, the HUD box or the hint line.
func edge_tags() -> Array[Dictionary]:
	var view := _tags.size
	var centre := view / 2.0
	var font := _tags.get_theme_default_font()
	var tags: Array[Dictionary] = []
	var boxes: Array[Rect2] = []
	var sideways: Array[bool] = []  ## true for a tag on the top or bottom edge
	for island in _islands:
		if String(island.talk_id).begins_with("planned") and _path_index(island.talk_id) != IslandLock.first_locked(Store.current, _path):
			continue  # only the next locked island of those not built yet, so the edge stays readable
		var centre_3d: Vector3 = island.centre
		var offset := Vector2(centre_3d.x - _vessel.position.x, centre_3d.z - _vessel.position.z)
		var point := centre_3d + Vector3(0, 2, 0)
		var screen := _camera.unproject_position(point)
		if not _camera.is_position_behind(point) and Rect2(Vector2.ZERO, view).grow(-30).has_point(screen):
			continue  # in view: its floating name (or a nearer island's) is enough
		# The island's way on the screen (the camera turns, so this follows its heading).
		var direction := _camera.screen_direction(Vector3(offset.x, 0, offset.y))
		if direction.length() < 1.0:
			continue
		var half := Vector2(centre.x - TAG_INSET, (view.y - TAG_INSET - TAG_INSET_TOP) / 2.0)
		var middle := Vector2(centre.x, (TAG_INSET_TOP + view.y - TAG_INSET) / 2.0)
		var fit_x := half.x / maxf(absf(direction.x), 0.001)
		var fit_y := half.y / maxf(absf(direction.y), 0.001)
		var fit := minf(fit_x, fit_y)
		sideways.append(fit_y <= fit_x)
		var at := middle + direction * fit
		var text: String = island.name
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22)
		var locked := _island_state(island.talk_id) != "open"
		if locked:
			text_size.x += TAG_LOCK_ROOM
		boxes.append(Rect2(at - Vector2(text_size.x / 2 + 14, 20), Vector2(text_size.x + 28, 40)))
		tags.append({
			"text": text,
			"colour": TAG_CLOSED if locked else TAG_OPEN,
			"forward": direction.normalized(),
			"locked": locked,
		})
	var forwards: Array[Vector2] = []
	for tag in tags:
		forwards.append(tag.forward)
	var placed := SeaLayout.place_tags(boxes, forwards, sideways, Rect2(Vector2(8, 8), view - Vector2(16, 16)), tag_no_go())
	for i in tags.size():
		tags[i].box = placed[i]
		tags[i].bounds = SeaLayout.tag_bounds(placed[i], forwards[i])
	return tags


## Screen areas the edge tags must keep clear of: the joystick (a tap there must
## never hit a tag), the HUD box at the top right and the hint line at the top.
func tag_no_go() -> Array[Rect2]:
	var hint: Label = _hud.get_node("Hint")
	return [
		_hud.joystick.get_global_rect().grow(12),
		_hud.stats.content_rect().grow(8),
		hint.get_global_rect().grow(8),  # the hint line sits left of the HUD box now
	]


## Moves the vessel to an island's dock point (used by tests and the play-through).
func place_at(area_id: String) -> void:
	for spot in _spots:
		if spot.talk_id == area_id:
			_vessel.position = spot.position
			return


func _check_docks() -> void:
	var nearest: TalkSpot
	for spot in _spots:
		if Vector2(spot.position.x - _vessel.position.x, spot.position.z - _vessel.position.z).length() < SeaLayout.DOCK_REACH:
			nearest = spot
	if nearest == null:
		if _at_buoys:
			_set_hint(_buoy_line)
		elif _near_an_island():
			_set_hint(Texts.SAIL_FIND_DOCK)
		elif _hint != Texts.SAIL_BUOYS and _hint != Texts.SAIL_SEA_END and _hint != _buoy_line:  # a buoy line stays
			_set_hint(Texts.SAIL_HINT)
	if nearest == _open_spot:
		return
	_open_spot = nearest
	_hud.talk_panel.close()
	if nearest == null:
		return
	if _island_state(nearest.talk_id) == "open":
		_hud.talk_panel.open(nearest)
	else:  # locked, or not built yet: say what to finish first
		_set_hint(IslandLock.locked_line(Store.current, _path, _path_index(nearest.talk_id)))


func _set_hint(text: String) -> void:
	if text != _hint:
		_hint = text
		_hud.show_hint(text)
		_fit_hint_line()


## The hint line wraps (centred, at most 2 lines) instead of running off the screen.
func _setup_hint_line() -> void:
	var hint: Label = _hud.get_node("Hint")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.max_lines_visible = 2
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	hint.anchor_left = 0.0
	hint.anchor_right = 0.0
	_hud.hint_follows_stats = false  # the sea fits its hint line itself (_fit_hint_line)


## One line left of the HUD box (it sits in the top row beside the pause button); a hint
## too long for that goes across the whole width (two lines at most) just under the top
## row, so the islands' names near the horizon stay readable.
func _fit_hint_line() -> void:
	var hint: Label = _hud.get_node("Hint")
	var view_width := _hud.get_viewport().get_visible_rect().size.x
	var font := hint.get_theme_font("font")
	# Left of the coins box, which now sits up in the top row beside the pause button.
	var width := minf(SeaLayout.hint_width(font, _hint, view_width),
			_hud.stats.content_rect().position.x - SeaLayout.HINT_SIDE - 12.0)
	var lines := SeaLayout.hint_lines(font, _hint, width)
	var top := 16.0
	if lines > 1:  # too long for one line beside the box: the whole width, under the top row
		width = view_width - SeaLayout.HINT_SIDE * 2
		lines = SeaLayout.hint_lines(font, _hint, width)
		top = _hud.stats.content_rect().end.y + 8.0
	hint.offset_left = SeaLayout.HINT_SIDE
	hint.offset_right = SeaLayout.HINT_SIDE + width
	hint.offset_top = top
	hint.offset_bottom = top + font.get_height(SeaLayout.HINT_FONT_SIZE) * clampi(lines, 1, 2) + 4


## "open", "locked" or "planned" for a dock's island.
func _island_state(talk_id: String) -> String:
	if talk_id == "":
		return "open"
	if talk_id.begins_with("planned"):
		return "planned"
	return "open" if Store.is_area_open(talk_id) else "locked"


## Where a dock's island is in the learning path (-1 for home).
func _path_index(talk_id: String) -> int:
	for i in _path.size():
		if _path[i].id == talk_id:
			return i
	return -1


## At the north edge of the sailing area: if the next island beyond it is locked, say
## what to finish first instead of `line` (the boat, or the end of the sea).
func _lock_line_north(wanted: Vector3, line: String) -> String:
	var box := SeaLayout.area(_has_boat)
	if wanted.z >= box.position.y:
		return line
	for i in mini(_path.size(), SeaLayout.PATH_POSITIONS.size()):
		if SeaLayout.PATH_POSITIONS[i].z < box.position.y:  # the first island beyond this edge
			var locked := IslandLock.locked_line(Store.current, _path, i)
			return line if locked.is_empty() else locked
	return line


func _near_an_island() -> bool:
	for island in _islands:
		var centre: Vector3 = island.centre
		if Vector2(centre.x - _vessel.position.x, centre.z - _vessel.position.z).length() < NEAR_ISLAND:
			return true
	return false


func _on_answered(talk_id: String, chose_first: bool) -> void:
	if chose_first:
		docked.emit(talk_id)


func _keep_off_islands(point: Vector3) -> Vector3:
	var centres: Array[Vector3] = [SeaLayout.HOME_POSITION]
	centres.append_array(SeaLayout.PATH_POSITIONS)
	for centre in centres:
		var offset := Vector2(point.x - centre.x, point.z - centre.z)
		if offset.length() < SeaLayout.ISLAND_RADIUS:
			if offset == Vector2.ZERO:
				offset = Vector2.DOWN
			var pushed := Vector2(centre.x, centre.z) + offset.normalized() * SeaLayout.ISLAND_RADIUS
			point = Vector3(pushed.x, point.y, pushed.y)
	return point


# --- building the scene in code ---

func _build_world() -> void:
	var environment: Environment = preload("res://assets/materials/day_environment.tres")  # sky, haze, glow
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-32, 75, 0)  # low and from the side: lit and shaded faces read clearly
	sun.light_color = Color(1, 0.9, 0.74)
	sun.light_energy = 1.3
	add_child(sun)

	var sea := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1200, 1200)
	sea.mesh = plane
	sea.material_override = SEA_MATERIAL
	sea.position = Vector3(0, -0.1, -150)
	add_child(sea)

	_path = IslandLock.path(Store.areas, planned_names(Store.areas.size()))
	_add_island(SeaLayout.HOME_POSITION, Texts.HOME_NAME, "")
	var index := 0
	for a: Dictionary in Store.areas:
		if index >= SeaLayout.PATH_POSITIONS.size():
			break
		_add_island(SeaLayout.PATH_POSITIONS[index], a.get("name", a.id), a.id)
		index += 1
	for planned_name in planned_names(Store.areas.size()):
		if index >= SeaLayout.PATH_POSITIONS.size():
			break
		_add_island(SeaLayout.PATH_POSITIONS[index], planned_name, "planned_%d" % index)
		index += 1

	_has_boat = Boat.has_boat(Store.current)
	_speed = Boat.speed(Store.current)
	_add_buoys()
	_vessel = _make_vessel()
	add_child(_vessel)
	_vessel.position = SeaLayout.home_start()
	if not start_area.is_empty():
		place_at(start_area)
		_vessel.position.z += SeaLayout.DOCK_REACH + 2  # just outside the dock, so the question does not reopen

	_camera = FollowCamera.new()
	_camera.fov = 55
	_camera.target = _vessel
	_camera.distance = CAMERA_WIDE
	_camera.pitch_degrees = CAMERA_WIDE_PITCH
	_camera.min_pitch_degrees = -70.0
	_camera.swing_behind = 0.8
	_camera.swing_cone_degrees = 180.0  # the boat turns slowly: keep following it round
	add_child(_camera)
	_camera.current = true


## The planned islands still to come when `built` islands are in data/areas.json: the
## first two (Isla Bukal, Isla Loro) never were in PLANNED_NAMES.
static func planned_names(built: int) -> Array[String]:
	return PLANNED_NAMES.slice(clampi(built - 2, 0, PLANNED_NAMES.size()))


func _add_island(centre: Vector3, island_name: String, talk_id: String) -> void:
	var island := IslandLooks.make(talk_id)  # Isla Bukal has its own hill and stream
	island.scale = Vector3.ONE * ISLAND_SCALE
	island.position = centre
	island.rotation_degrees.y = float(island.get_meta("sea_turn"))
	add_child(island)
	var tag := Label3D.new()
	tag.text = island_name
	tag.font_size = 64
	tag.outline_size = 16
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.fixed_size = true
	tag.pixel_size = 0.0008
	tag.position = centre + Vector3(0, 5, 0)
	add_child(tag)
	if _island_state(talk_id) != "open":  # a padlock over a locked island's name
		tag.modulate = Color(0.82, 0.82, 0.82)
		var lock := Sprite3D.new()
		lock.name = "Lock"
		lock.texture = IslandLock.icon()
		lock.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lock.no_depth_test = true
		lock.fixed_size = true
		lock.pixel_size = tag.pixel_size
		lock.offset = Vector2(0, 80)  # above the name, in pixels
		lock.render_priority = 1
		tag.add_child(lock)
	_islands.append({"name": island_name, "centre": centre, "talk_id": talk_id, "tag": tag})
	var spot := TalkSpot.new()
	spot.talk_id = talk_id
	spot.speaker = island_name
	spot.line = Texts.SAIL_DOCK_ASK % island_name
	spot.first_answer = Texts.SAIL_DOCK
	spot.second_answer = Texts.LATER
	spot.position = SeaLayout.dock_position(centre)
	add_child(spot)
	_spots.append(spot)
	# A dock reaching out from the south beach, with a pulsing yellow ring at its end.
	var dock: Node3D = DOCK_SCENE.instantiate()
	dock.rotation_degrees.y = -90  # the model runs along +x; turn it to run south
	dock.position = SeaLayout.dock_position(centre) - Vector3(0, 0, 8.5)
	add_child(dock)
	# Where the dock stops short of the beach, a second piece behind it carries it onto the sand.
	var back := SeaLayout.dock_back(talk_id, dock.position.z - centre.z)
	if back > 0.0:
		var to_shore: Node3D = DOCK_SCENE.instantiate()
		to_shore.rotation_degrees.y = -90
		to_shore.position = dock.position - Vector3(0, 0.03, back)  # a hair lower: no flicker where they overlap
		add_child(to_shore)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.rings = 48
	torus.ring_segments = 8
	torus.inner_radius = 2.6
	torus.outer_radius = 3.2
	ring.mesh = torus
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.85, 0.2)
	ring.material_override = glow
	ring.position = spot.position + Vector3(0, 0.15, 0)
	add_child(ring)
	_rings.append(ring)


func _add_buoys() -> void:
	var mesh := SphereMesh.new()
	mesh.radial_segments = 16
	mesh.rings = 8
	mesh.radius = 0.6
	mesh.height = 1.2
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.9, 0.3, 0.2)
	Toon.shade(material)
	for at in SeaLayout.buoy_positions(_has_boat):
		var buoy := MeshInstance3D.new()
		buoy.mesh = mesh
		buoy.material_override = material
		buoy.position = at + Vector3(0, 0.2, 0)
		add_child(buoy)


func _make_vessel() -> Node3D:
	var vessel := Node3D.new()
	if _has_boat:
		vessel.add_child(BoatModel.make())
	else:
		vessel.add_child(RAFT_SCENE.instantiate())
	# The learner's child, in the Isla Ko shirt colour, faces the way the vessel goes
	# (behind the mast on the boat).
	_child = PERSON_SCENE.instantiate()
	_child.position = BoatModel.CHILD_AT if _has_boat else Vector3(0, RAFT_TOP, 0.0)
	_child.animation = "sit"  # sits on the deck (the sit animation lowers the body to it)
	if Store.is_signed_in():
		_child.shirt_color = IslaKo.SHIRTS[clampi(int(Store.current.shirt), 0, IslaKo.SHIRTS.size() - 1)].color
	vessel.add_child(_child)
	_wake = _make_wake(-2.4 if _has_boat else -1.2, 0.5 if _has_boat else 0.7)
	vessel.add_child(_wake)
	return vessel
