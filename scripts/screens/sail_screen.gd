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
## Stubbed: the boat
## is the raft model with a sail until a boat model is made in make_models.py.

signal docked(area_id: String)  ## "" = home island

const ISLAND_SCENE := preload("res://assets/models/island_home.glb")
const PALM_SCENE := preload("res://scenes/world/props/palm_tree.tscn")
const PERSON_SCENE := preload("res://scenes/world/props/person.tscn")
const RAFT_SCENE := preload("res://assets/models/raft.glb")
const DOCK_SCENE := preload("res://assets/models/dock.glb")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const SEA_MATERIAL := preload("res://assets/materials/sea.tres")

const ISLAND_SCALE := 0.6
const NEAR_ISLAND := 30.0    ## closer than this to an island (but not at its ring): hint to find the dock
const PLANNED_NAMES: Array[String] = ["Isla 3", "Isla 4", "Isla ng Balik-aral"]  # names not decided yet
const CAMERA_CLOSE := Vector3(0, 9, 12)   ## behind and above the child while sailing
const CAMERA_WIDE := Vector3(0, 30, 32)   ## where the zoom starts when leaving a dock
const ZOOM_TIME := 1.2
const RAFT_TOP := 0.48  ## height of the raft's deck (raft.glb)
const TAG_INSET := 110.0      ## how far from the left, right and bottom edges the tags sit
const TAG_INSET_TOP := 200.0  ## keeps tags below the hint line and the HUD box
const TAG_VIEW_DISTANCE := 70.0  ## further than this an island is lost in the haze
const TAG_OPEN := Color(0.2, 0.55, 0.35, 0.92)
const TAG_CLOSED := Color(0.45, 0.43, 0.4, 0.85)

var start_area := ""  ## island the vessel starts next to ("" = home)

var _vessel: Node3D
var _camera: Camera3D
var _hud: CanvasLayer
var _joystick := Vector2.ZERO
var _spots: Array[TalkSpot] = []
var _open_spot: TalkSpot
var _speed := Boat.RAFT_SPEED
var _has_boat := false
var _islands: Array[Dictionary] = []  ## {name, centre, talk_id}
var _tags: Control  ## draws the edge name tags
var _rings: Array[Node3D] = []
var _ring_time := 0.0
var _at_buoys := false
var _buoy_line := ""  ## the hint for the buoys the vessel is stopped at
var _hint := ""
var _camera_offset := CAMERA_WIDE  ## tweened to CAMERA_CLOSE when the screen opens
var _child: Node3D  ## the learner's child on the vessel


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
	# Zoom from the wide view down to the child; steering already works during it.
	create_tween().tween_property(self, "_camera_offset", CAMERA_CLOSE, ZOOM_TIME) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _physics_process(delta: float) -> void:
	var direction := _joystick
	var keys := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if keys != Vector2.ZERO:
		direction = keys
	direction = direction.limit_length(1.0)
	if direction != Vector2.ZERO:
		var step := Vector3(direction.x, 0, direction.y) * _speed * delta
		var wanted := _keep_off_islands(_vessel.position + step)
		var target := SeaLayout.keep_inside(wanted, _has_boat)
		_at_buoys = not target.is_equal_approx(wanted)
		if _at_buoys:
			_buoy_line = SeaLayout.buoy_line(wanted, _has_boat)
		_vessel.position = target
		_vessel.rotation.y = lerp_angle(_vessel.rotation.y, atan2(step.x, step.z), 1.0 - exp(-8.0 * delta))
	_place_camera(1.0 - exp(-4.0 * delta))
	_check_docks()
	_tags.queue_redraw()
	_ring_time += delta
	var pulse := 1.0 + 0.12 * sin(_ring_time * 4.0)
	for ring in _rings:
		ring.scale = Vector3(pulse, 1, pulse)


## Moves the camera `weight` of the way to its place behind the child. It always faces
## north: only its height angle follows the offset, never its heading.
func _place_camera(weight: float) -> void:
	_camera.global_position = _camera.global_position.lerp(_vessel.global_position + _camera_offset, weight)
	_camera.rotation = Vector3(-atan2(_camera_offset.y, _camera_offset.z), 0, 0)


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
		_tags.draw_string(font, Vector2(box.position.x + 14, box.get_center().y + 8), tag.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
		var forward: Vector2 = tag.forward
		var side := Vector2(-forward.y, forward.x)
		var tip := SeaLayout.arrow_tip(box, forward)
		var base := tip - forward * SeaLayout.ARROW_LENGTH
		_tags.draw_colored_polygon(PackedVector2Array([tip, base + side * SeaLayout.ARROW_HALF_WIDTH, base - side * SeaLayout.ARROW_HALF_WIDTH]), colour)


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
		if String(island.talk_id).begins_with("planned"):
			continue  # islands not built yet get no edge tag, so the edge stays readable
		var centre_3d: Vector3 = island.centre
		var offset := Vector2(centre_3d.x - _vessel.position.x, centre_3d.z - _vessel.position.z)
		var point := centre_3d + Vector3(0, 2, 0)
		var screen := _camera.unproject_position(point)
		if offset.length() < TAG_VIEW_DISTANCE and not _camera.is_position_behind(point) \
				and Rect2(Vector2.ZERO, view).grow(-30).has_point(screen):
			continue  # in view: its floating tag is enough
		# The camera faces north without turning, so world x is screen x and world z is screen y.
		var direction := offset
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
		boxes.append(Rect2(at - Vector2(text_size.x / 2 + 14, 20), Vector2(text_size.x + 28, 40)))
		tags.append({
			"text": text,
			"colour": TAG_OPEN if _island_state(island.talk_id) == "open" else TAG_CLOSED,
			"forward": direction.normalized(),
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
		_hud.stats.get_global_rect().grow(8),
		Rect2(0, 0, _tags.size.x, hint.offset_bottom + 8),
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
		elif _hint != Texts.SAIL_BUOYS and _hint != Texts.SAIL_SEA_END:
			_set_hint(Texts.SAIL_HINT)
	if nearest == _open_spot:
		return
	_open_spot = nearest
	_hud.talk_panel.close()
	if nearest == null:
		return
	var state := _island_state(nearest.talk_id)
	match state:
		"open":
			_hud.talk_panel.open(nearest)
		"planned":
			_set_hint(Texts.SAIL_NO_DOCK)
		"locked":
			_set_hint(Texts.SAIL_LOCKED)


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


## One line across the top when the hint fits, else two lines left of the HUD box.
func _fit_hint_line() -> void:
	var hint: Label = _hud.get_node("Hint")
	var view_width := _hud.get_viewport().get_visible_rect().size.x
	var font := hint.get_theme_font("font")
	var width := SeaLayout.hint_width(font, _hint, view_width)
	var lines := SeaLayout.hint_lines(font, _hint, width)
	hint.offset_left = SeaLayout.HINT_SIDE
	hint.offset_right = SeaLayout.HINT_SIDE + width
	hint.offset_top = 16
	hint.offset_bottom = 16 + font.get_height(SeaLayout.HINT_FONT_SIZE) * clampi(lines, 1, 2) + 4


## "open", "locked" or "planned" for a dock's island.
func _island_state(talk_id: String) -> String:
	if talk_id == "":
		return "open"
	if talk_id.begins_with("planned"):
		return "planned"
	return "open" if Store.is_area_open(talk_id) else "locked"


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
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.62, 0.83, 0.95)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.86, 0.91, 1)
	environment.ambient_light_energy = 0.55
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.62, 0.83, 0.95)
	environment.fog_density = 0.004
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 0, 0)
	sun.light_color = Color(1, 0.96, 0.88)
	sun.light_energy = 1.1
	add_child(sun)

	var sea := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1200, 1200)
	sea.mesh = plane
	sea.material_override = SEA_MATERIAL
	sea.position = Vector3(0, -0.1, -150)
	add_child(sea)

	_add_island(SeaLayout.HOME_POSITION, Texts.HOME_NAME, "")
	var index := 0
	for a: Dictionary in Store.areas:
		if index >= SeaLayout.PATH_POSITIONS.size():
			break
		_add_island(SeaLayout.PATH_POSITIONS[index], a.get("name", a.id), a.id)
		index += 1
	for planned_name in PLANNED_NAMES:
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

	_camera = Camera3D.new()
	_camera.fov = 50
	add_child(_camera)
	_camera.current = true


func _add_island(centre: Vector3, island_name: String, talk_id: String) -> void:
	var island: Node3D = ISLAND_SCENE.instantiate()
	island.scale = Vector3.ONE * ISLAND_SCALE
	island.position = centre
	add_child(island)
	var palm: Node3D = PALM_SCENE.instantiate()
	palm.position = centre + Vector3(2, 0.8, -2)
	add_child(palm)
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
	_islands.append({"name": island_name, "centre": centre, "talk_id": talk_id})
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
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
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
	mesh.radius = 0.6
	mesh.height = 1.2
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.9, 0.3, 0.2)
	for at in SeaLayout.buoy_positions(_has_boat):
		var buoy := MeshInstance3D.new()
		buoy.mesh = mesh
		buoy.material_override = material
		buoy.position = at + Vector3(0, 0.2, 0)
		add_child(buoy)


func _make_vessel() -> Node3D:
	var vessel := Node3D.new()
	var raft: Node3D = RAFT_SCENE.instantiate()
	vessel.add_child(raft)
	if _has_boat:
		raft.scale = Vector3(1.3, 1.3, 1.6)
		var sail := MeshInstance3D.new()
		var cloth := PrismMesh.new()
		cloth.size = Vector3(0.1, 3.0, 2.0)
		sail.mesh = cloth
		var white := StandardMaterial3D.new()
		white.albedo_color = Color(0.97, 0.95, 0.9)
		sail.material_override = white
		sail.position = Vector3(0, 1.9, 0)
		vessel.add_child(sail)
	# The learner's child, in the Isla Ko shirt colour, faces the way the vessel goes
	# (behind the sail on the boat).
	_child = PERSON_SCENE.instantiate()
	_child.position = Vector3(0, RAFT_TOP * raft.scale.y, -1.3 if _has_boat else 0.0)
	if Store.is_signed_in():
		_child.shirt_color = IslaKo.SHIRTS[clampi(int(Store.current.shirt), 0, IslaKo.SHIRTS.size() - 1)].color
	vessel.add_child(_child)
	return vessel
