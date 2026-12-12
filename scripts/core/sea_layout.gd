class_name SeaLayout
extends RefCounted
## Where things are on the sea (REQ-104), kept apart from SailScreen so the tests can
## check it without the Store autoload: the islands, their dock rings, the buoy areas
## and the spacing of the edge name tags.
##
## The islands sit close together so a trip is short (home to Isla Bukal is about 6-7 s
## on the raft): sailing is a break between learning, not the learning itself.
## A ring of buoys holds the raft (home and Isla Bukal). With the boat the buoys are
## gone (GDD §6.4); its sailing area is wider and takes in Isla Loro and Isla Kabibe (the
## 3rd island), and at its edge the hint says the sea ends there. Planned islands stay
## outside both areas (Isla 4's dock ring is 7.5 past the boat's north edge).

const ISLAND_RADIUS := 12.5  ## island_home.glb is about 39 wide; 0.6 of its half plus a beach
const DOCK_REACH := 6.0      ## how near the yellow ring the docking question opens
const DOCK_OUT := 9.0        ## the ring sits this far south of the beach, at the dock's end
## How far south of its centre each island's sand reaches on the sea, under the dock (the
## grounds differ in size). The dock is made long enough to run ON_SAND onto it.
const SHORE := {"": 10.75, "din_rin": 9.25, "daw_raw": 12.25}
const PLAIN_SHORE := 8.5  ## islands still to come (island_home.glb)
const ON_SAND := 1.0
const PLANK_STEP := 0.89  ## dock.glb's plank spacing, so a second piece lines up with the first
## Island positions, home first, then the learning path, then planned islands.
const HOME_POSITION := Vector3(0, 0, 0)
const PATH_POSITIONS: Array[Vector3] = [
	Vector3(-24, 0, -26), Vector3(26, 0, -80), Vector3(-26, 0, -130),
	Vector3(18, 0, -168), Vector3(-6, 0, -206),
]
## Sailing areas inside the buoys, as x/z rectangles (Rect2 x = world x, y = world z).
const RAFT_AREA := Rect2(-46, -50, 86, 96)   ## x -46..40, z -50..46
const BOAT_AREA := Rect2(-46, -139, 96, 185)  ## x -46..50, z -139..46
const BUOY_SPACING := 6.0
const TAG_GAP := 6.0  ## space kept between two edge tags
const TAG_STEP := 8.0  ## how far a tag slides per try while looking for a free place
const ARROW_LENGTH := 22.0
const ARROW_HALF_WIDTH := 13.0
## The hint line at the top wraps to at most 2 lines and keeps clear of the HUD box
## (coins, bituin, lamps) at the top right.
const HINT_FONT_SIZE := 28
const HINT_SIDE := 24.0      ## left margin of the hint line
const HINT_HUD_GAP := 460.0  ## the hint stops this far from the right edge when it wraps


static func area(has_boat: bool) -> Rect2:
	return BOAT_AREA if has_boat else RAFT_AREA


## Where an island's dock ring (and its docking question) is.
static func dock_position(centre: Vector3) -> Vector3:
	return centre + Vector3(0, 0, ISLAND_RADIUS + DOCK_OUT)


## How far further in a second piece of dock goes so the dock reaches the island's sand.
## `start` is how far south of the centre the dock begins; 0 when it already reaches.
static func dock_back(area_id: String, start: float) -> float:
	var gap := start - (float(SHORE.get(area_id, PLAIN_SHORE)) - ON_SAND)
	return maxf(0.0, ceilf(gap / PLANK_STEP) * PLANK_STEP)


## Where the vessel starts at the home island: just outside its dock ring, so the
## docking question does not open as soon as the learner sets sail.
static func home_start() -> Vector3:
	return dock_position(HOME_POSITION) + Vector3(0, 0, DOCK_REACH + 2)


## Keeps a point inside the sailing area: the buoys stop the vessel gently.
static func keep_inside(point: Vector3, has_boat: bool) -> Vector3:
	var box := area(has_boat)
	return Vector3(clampf(point.x, box.position.x, box.end.x), point.y, clampf(point.z, box.position.y, box.end.y))


## The hint for a vessel stopped at the buoys while heading for `wanted`: only the
## raft's north line (toward the far islands) mentions the boat, because the boat gets
## past it (GDD §6.4). Every other buoy says the sea ends there: nothing lies beyond it.
static func buoy_line(wanted: Vector3, has_boat: bool) -> String:
	if not has_boat and wanted.z < RAFT_AREA.position.y:
		return Texts.SAIL_BUOYS
	return Texts.SAIL_SEA_END


## Buoy positions along the edge of the raft's sailing area, one every BUOY_SPACING.
## None with the boat: the buoys disappear once Mang Ambo builds it (GDD §6.4).
static func buoy_positions(has_boat: bool) -> Array[Vector3]:
	var points: Array[Vector3] = []
	if has_boat:
		return points
	var box := area(has_boat).grow(2.0)  # just outside where the vessel stops (the raft is about 3 wide)
	var across := int(ceil(box.size.x / BUOY_SPACING))
	var down := int(ceil(box.size.y / BUOY_SPACING))
	for i in across:
		var x := box.position.x + box.size.x * i / across
		points.append(Vector3(x, 0, box.position.y))
		points.append(Vector3(box.end.x - box.size.x * i / across, 0, box.end.y))
	for i in down:
		var z := box.position.y + box.size.y * i / down
		points.append(Vector3(box.end.x, 0, z))
		points.append(Vector3(box.position.x, 0, box.end.y - box.size.y * i / down))
	return points


## Moves name-tag boxes apart so none covers another: a box that overlaps an earlier
## one moves away from it until it is clear, sideways for a tag on the top or bottom
## edge (`sideways[i]`), up or down for a tag on the left or right edge. Moving along
## the edge keeps each arrow clear of the other tags. Returns the moved boxes in order.
## (place_tags below also keeps the arrows, the joystick and the HUD clear.)
static func separate_tags(boxes: Array[Rect2], sideways: Array[bool] = []) -> Array[Rect2]:
	var forwards: Array[Vector2] = []
	for box in boxes:
		forwards.append(Vector2.ZERO)
	var view := Rect2(-100000, -100000, 200000, 200000)
	return place_tags(boxes, forwards, sideways, view, [])


## The tip of a tag's arrow: just outside the box, in the direction of the island.
static func arrow_tip(box: Rect2, forward: Vector2) -> Vector2:
	if forward == Vector2.ZERO:
		return box.get_center()
	var half := box.size / 2
	var leave := minf(half.x / maxf(absf(forward.x), 0.001), half.y / maxf(absf(forward.y), 0.001))
	return box.get_center() + forward * (leave + ARROW_LENGTH + 4)


## Everything a tag covers on screen: its box and its arrow.
static func tag_bounds(box: Rect2, forward: Vector2) -> Rect2:
	if forward == Vector2.ZERO:
		return box
	return box.expand(arrow_tip(box, forward)).grow(ARROW_HALF_WIDTH)


## Places the edge tags so that no tag (box and arrow) touches another tag or any
## `no_go` rectangle (the joystick, the HUD box, the hint line), and all stay in `view`.
## Each tag starts at its preferred box and slides along its screen edge (sideways for
## the top and bottom edges, up and down for the sides) to the nearest free place; if
## its edge is full it tries the other direction. Returns the boxes in the same order.
static func place_tags(preferred: Array[Rect2], forwards: Array[Vector2], sideways: Array[bool],
		view: Rect2, no_go: Array[Rect2]) -> Array[Rect2]:
	var placed: Array[Rect2] = []
	var taken: Array[Rect2] = no_go.duplicate()
	for index in preferred.size():
		var box := preferred[index]
		var forward := forwards[index] if index < forwards.size() else Vector2.ZERO
		var along_x := index < sideways.size() and sideways[index]
		box = _into_view(box, forward, view)  # a long name (with its padlock) at a side edge
		var found := _free_spot(box, forward, along_x, view, taken)
		if found.size == Vector2.ZERO:
			found = _free_spot(box, forward, not along_x, view, taken)
		if found.size == Vector2.ZERO:
			found = box  # no free place at all (not expected with a few tags)
		placed.append(found)
		taken.append(tag_bounds(found, forward).grow(TAG_GAP / 2))
	return placed


## Moves a tag in from the screen edge just enough that its box and arrow are in `view`.
static func _into_view(box: Rect2, forward: Vector2, view: Rect2) -> Rect2:
	var bounds := tag_bounds(box, forward)
	var shift := Vector2.ZERO
	if bounds.end.x > view.end.x:
		shift.x = view.end.x - bounds.end.x
	elif bounds.position.x < view.position.x:
		shift.x = view.position.x - bounds.position.x
	if bounds.end.y > view.end.y:
		shift.y = view.end.y - bounds.end.y
	elif bounds.position.y < view.position.y:
		shift.y = view.position.y - bounds.position.y
	box.position += shift
	return box


## The nearest free box to `box` moving along one axis; a zero-size Rect2 if none.
static func _free_spot(box: Rect2, forward: Vector2, along_x: bool, view: Rect2, taken: Array[Rect2]) -> Rect2:
	var reach := view.size.x if along_x else view.size.y
	var steps := int(reach / TAG_STEP) + 1
	for k in steps * 2 + 1:
		var shift := TAG_STEP * ceili(k / 2.0) * (1 if k % 2 == 1 else -1)  # 0, +1, -1, +2, -2, ...
		var moved := box
		if along_x:
			moved.position.x += shift
		else:
			moved.position.y += shift
		var bounds := tag_bounds(moved, forward)
		if not view.encloses(bounds):
			continue
		var clear := true
		for other in taken:
			if other.intersects(bounds.grow(TAG_GAP / 2)):
				clear = false
				break
		if clear:
			return moved
	return Rect2()


## How many lines `text` takes in the hint line `width` wide.
static func hint_lines(font: Font, text: String, width: float) -> int:
	var lines := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, width, HINT_FONT_SIZE,
		-1, TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE).y
	return roundi(lines / font.get_height(HINT_FONT_SIZE))


## Width of the hint line for `text` in a view `view_width` wide: the whole top when it
## fits on one line (it sits above the HUD box), else the part left of the HUD box.
static func hint_width(font: Font, text: String, view_width: float) -> float:
	var full := view_width - HINT_SIDE * 2
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, HINT_FONT_SIZE).x <= full:
		return full
	return view_width - HINT_SIDE - HINT_HUD_GAP
