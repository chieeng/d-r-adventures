class_name SailScreen
extends Node3D
## The sea between the islands (REQ-104, SDD 2.3). The learner steers the raft or boat
## with the joystick (arrow keys on a computer). Near an island's dock the talk panel
## asks "Dadaong ka ba?"; Dumaong emits `docked`. Sailing is never scored or timed and
## the vessel never sinks. The raft stops at the row of buoys until Mang Ambo builds
## the boat (REQ-201). Islands are placed from data/areas.json in learning-path order;
## planned islands without an entry show "Malapit na".
## An island out of view gets a name tag at the screen edge with an arrow pointing to it.
## Stubbed: the boat
## is the raft model with a sail until a boat model is made in make_models.py.

signal docked(area_id: String)  ## "" = home island

const ISLAND_SCENE := preload("res://assets/models/island_home.glb")
const PALM_SCENE := preload("res://scenes/world/props/palm_tree.tscn")
const RAFT_SCENE := preload("res://assets/models/raft.glb")
const DOCK_SCENE := preload("res://assets/models/dock.glb")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const SEA_MATERIAL := preload("res://assets/materials/sea.tres")

const ISLAND_SCALE := 0.6
const ISLAND_RADIUS := 12.5  ## island_home.glb is about 39 wide; 0.6 of its half plus a beach
const DOCK_REACH := 6.0      ## how near the yellow ring the docking question opens
const DOCK_OUT := 9.0        ## the ring sits this far south of the beach, at the dock's end
const NEAR_ISLAND := 40.0    ## closer than this to an island (but not at its ring): hint to find the dock
const BUOY_LINE_Z := -85.0   ## the raft cannot sail north of this line
## Island positions on the sea, home first, then the learning path, then planned islands.
const HOME_POSITION := Vector3(0, 0, 0)
const PATH_POSITIONS: Array[Vector3] = [
	Vector3(-35, 0, -55), Vector3(40, 0, -120), Vector3(-40, 0, -175),
	Vector3(25, 0, -230), Vector3(-10, 0, -290),
]
const PLANNED_NAMES: Array[String] = ["Isla 3", "Isla 4", "Isla ng Balik-aral"]  # names not decided yet
const CAMERA_OFFSET := Vector3(0, 30, 32)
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
var _hint := ""


func _ready() -> void:
	_build_world()
	_hud = HUD_SCENE.instantiate()
	add_child(_hud)
	_hud.joystick.changed.connect(func(direction: Vector2) -> void: _joystick = direction)
	_hud.talk_panel.answered.connect(_on_answered)
	_set_hint(Texts.SAIL_HINT)
	_tags = Control.new()
	_tags.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_tags)
	_hud.move_child(_tags, 0)  # under the joystick and the talk panel
	_tags.draw.connect(_draw_edge_tags)
	_camera.global_position = _vessel.global_position + CAMERA_OFFSET
	_camera.look_at(_vessel.global_position)


func _physics_process(delta: float) -> void:
	var direction := _joystick
	var keys := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if keys != Vector2.ZERO:
		direction = keys
	direction = direction.limit_length(1.0)
	if direction != Vector2.ZERO:
		var step := Vector3(direction.x, 0, direction.y) * _speed * delta
		var target := _keep_off_islands(_vessel.position + step)
		_at_buoys = not _has_boat and target.z < BUOY_LINE_Z
		if _at_buoys:
			target.z = BUOY_LINE_Z
		_vessel.position = target
		_vessel.rotation.y = lerp_angle(_vessel.rotation.y, atan2(step.x, step.z), 1.0 - exp(-8.0 * delta))
	_camera.global_position = _camera.global_position.lerp(_vessel.global_position + CAMERA_OFFSET, 1.0 - exp(-4.0 * delta))
	_check_docks()
	_tags.queue_redraw()
	_ring_time += delta
	var pulse := 1.0 + 0.12 * sin(_ring_time * 4.0)
	for ring in _rings:
		ring.scale = Vector3(pulse, 1, pulse)


## Name tags at the screen edge for islands out of view (REQ-104), each with an arrow
## pointing the way. Green: you can dock there; grey: locked or not built yet.
func _draw_edge_tags() -> void:
	var view := _tags.size
	var centre := view / 2.0
	var font := _tags.get_theme_default_font()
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
		var half := Vector2(centre.x - TAG_INSET, centre.y - TAG_INSET_TOP)
		var middle := Vector2(centre.x, (TAG_INSET_TOP + view.y - TAG_INSET) / 2.0)
		half.y = (view.y - TAG_INSET - TAG_INSET_TOP) / 2.0
		var fit := minf(half.x / maxf(absf(direction.x), 0.001), half.y / maxf(absf(direction.y), 0.001))
		var at := middle + direction * fit
		var colour := TAG_OPEN if _island_state(island.talk_id) == "open" else TAG_CLOSED
		var text: String = island.name
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22)
		var box := Rect2(at - Vector2(text_size.x / 2 + 14, 20), Vector2(text_size.x + 28, 40))
		_tags.draw_rect(box, colour)
		_tags.draw_string(font, Vector2(box.position.x + 14, at.y + 8), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
		var forward := direction.normalized()
		var side := Vector2(-forward.y, forward.x)
		var tip := at + forward * (maxf(box.size.x, box.size.y) / 2 + 26)
		var base := tip - forward * 22
		_tags.draw_colored_polygon(PackedVector2Array([tip, base + side * 13, base - side * 13]), colour)


## Moves the vessel to an island's dock point (used by tests and the play-through).
func place_at(area_id: String) -> void:
	for spot in _spots:
		if spot.talk_id == area_id:
			_vessel.position = spot.position
			return


func _check_docks() -> void:
	var nearest: TalkSpot
	for spot in _spots:
		if Vector2(spot.position.x - _vessel.position.x, spot.position.z - _vessel.position.z).length() < DOCK_REACH:
			nearest = spot
	if nearest == null:
		if _at_buoys:
			_set_hint(Texts.SAIL_BUOYS)
		elif _near_an_island():
			_set_hint(Texts.SAIL_FIND_DOCK)
		elif _hint != Texts.SAIL_BUOYS:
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
	var centres: Array[Vector3] = [HOME_POSITION]
	centres.append_array(PATH_POSITIONS)
	for centre in centres:
		var offset := Vector2(point.x - centre.x, point.z - centre.z)
		if offset.length() < ISLAND_RADIUS:
			if offset == Vector2.ZERO:
				offset = Vector2.DOWN
			var pushed := Vector2(centre.x, centre.z) + offset.normalized() * ISLAND_RADIUS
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

	_add_island(HOME_POSITION, Texts.HOME_NAME, "")
	var index := 0
	for a: Dictionary in Store.areas:
		if index >= PATH_POSITIONS.size():
			break
		_add_island(PATH_POSITIONS[index], a.get("name", a.id), a.id)
		index += 1
	for planned_name in PLANNED_NAMES:
		if index >= PATH_POSITIONS.size():
			break
		_add_island(PATH_POSITIONS[index], planned_name, "planned_%d" % index)
		index += 1

	_has_boat = Boat.has_boat(Store.current)
	_speed = Boat.speed(Store.current)
	if not _has_boat:
		_add_buoys()
	_vessel = _make_vessel()
	add_child(_vessel)
	_vessel.position = HOME_POSITION + Vector3(0, 0, ISLAND_RADIUS + DOCK_REACH + 2)
	if not start_area.is_empty():
		place_at(start_area)
		_vessel.position.z += DOCK_REACH + 2  # just outside the dock, so the question does not reopen

	_camera = Camera3D.new()
	_camera.fov = 50
	_camera.rotation_degrees = Vector3(-43, 0, 0)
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
	spot.position = centre + Vector3(0, 0, ISLAND_RADIUS + DOCK_OUT)
	add_child(spot)
	_spots.append(spot)
	# A dock reaching out from the south beach, with a pulsing yellow ring at its end.
	var dock: Node3D = DOCK_SCENE.instantiate()
	dock.rotation_degrees.y = -90  # the model runs along +x; turn it to run south
	dock.position = centre + Vector3(0, 0, ISLAND_RADIUS + DOCK_OUT - 8.5)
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
	for x in range(-120, 121, 10):
		var buoy := MeshInstance3D.new()
		buoy.mesh = mesh
		buoy.material_override = material
		buoy.position = Vector3(x, 0.2, BUOY_LINE_Z - 1)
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
	return vessel
