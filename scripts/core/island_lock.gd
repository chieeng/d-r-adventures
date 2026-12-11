class_name IslandLock
extends RefCounted
## Which islands are open (REQ-105, SDD 2.3). At the start only Isla Tahanan (home) and
## the first island of the learning path (Isla Bukal) are open. Each next island opens
## when the learner wins the island before it: its Paligsahan medal, which is the
## mastery gate (80% of the last 15 counted first attempts in every context, see
## Trainer). Islands that are not built yet (Isla 3, Isla 4, ...) stay locked.
## The Trainer opens the next island when the gate is passed; this file only reads it,
## and gives the lock icon and the Filipino lines a child sees at a locked island.
##
## For the team: a TEST code (Profile.TESTER_PREFIX) opens every built island, and the
## project setting below opens them for every code:
##   Project > Project Settings > D R Adventure > Debug > Unlock All Islands
## Leave it off (false) in the build for the pupils.

const UNLOCK_ALL_SETTING := "d_r_adventure/debug/unlock_all_islands"
const UNLOCK_ALL := false  ## the default when the setting is missing

const ICON_SIZE := 64
const ICON_BODY := Color(1.0, 0.78, 0.22)
const ICON_SHACKLE := Color(0.86, 0.87, 0.9)
const ICON_DARK := Color(0.2, 0.12, 0.05)

static var _icon: ImageTexture


## True when the debug setting opens every built island for every code.
static func unlock_all() -> bool:
	return bool(ProjectSettings.get_setting(UNLOCK_ALL_SETTING, UNLOCK_ALL))


## True when the learner may dock at `area_id` (an id from data/areas.json).
static func is_open(profile: Dictionary, area_id: String) -> bool:
	if profile.is_empty():
		return false
	var states: Dictionary = profile.get("areas", {})
	if not states.has(area_id):
		return false  # not an island of the learning path (or not built yet)
	if unlock_all() or Profile.is_tester(profile):
		return true
	return bool(states[area_id].get("unlocked", false))


## True when the learner has the island's medal (its Paligsahan is won).
static func is_won(profile: Dictionary, area_id: String) -> bool:
	var states: Dictionary = profile.get("areas", {})
	return bool(states.get(area_id, {}).get("mastered", false))


## Every island of the learning path in order: the built ones from `areas`
## (data/areas.json) and then the `planned` names. [{id, name, built}]
static func path(areas: Array, planned: Array) -> Array[Dictionary]:
	var islands: Array[Dictionary] = []
	for a: Dictionary in areas:
		islands.append({"id": String(a.id), "name": String(a.get("name", a.id)), "built": true})
	for i in planned.size():
		islands.append({"id": "planned_%d" % (areas.size() + i), "name": String(planned[i]), "built": false})
	return islands


## True when island number `index` of `islands` (see path) is open: built and unlocked.
static func is_open_at(profile: Dictionary, islands: Array[Dictionary], index: int) -> bool:
	if index < 0 or index >= islands.size():
		return false
	return bool(islands[index].built) and is_open(profile, islands[index].id)


## The short line a child sees when sailing to a locked island: what to finish first.
## "" when the island is open.
static func locked_line(profile: Dictionary, islands: Array[Dictionary], index: int) -> String:
	if index < 0 or index >= islands.size() or is_open_at(profile, islands, index):
		return ""
	var island: Dictionary = islands[index]
	if index > 0:
		var before: Dictionary = islands[index - 1]
		if bool(before.built) and not is_won(profile, before.id):
			return Texts.ISLAND_LOCKED % [island.name, before.name]
	if not bool(island.built):
		return Texts.ISLAND_COMING_SOON % island.name  # the island before is won, or not built either
	return Texts.ISLAND_LOCKED % [island.name, islands[index - 1].name if index > 0 else ""]


## The first island that is not open yet, or -1 when all are open.
static func first_locked(profile: Dictionary, islands: Array[Dictionary]) -> int:
	for i in islands.size():
		if not is_open_at(profile, islands, i):
			return i
	return -1


# --- the lock icon (drawn in code, no image file to import) ---

## A padlock picture: a yellow body with a keyhole under a grey shackle, with a dark
## outline so it shows on the sea, the sky and the grey name tags.
static func icon() -> ImageTexture:
	if _icon == null:
		var image := Image.create_empty(ICON_SIZE, ICON_SIZE, false, Image.FORMAT_RGBA8)
		var samples := 4
		for y in ICON_SIZE:
			for x in ICON_SIZE:
				var sum := Color(0, 0, 0, 0)
				for sy in samples:
					for sx in samples:
						var point := Vector2(x + (sx + 0.5) / samples, y + (sy + 0.5) / samples) * (64.0 / ICON_SIZE)
						var colour := _icon_colour(point)
						sum += Color(colour.r * colour.a, colour.g * colour.a, colour.b * colour.a, colour.a)
				sum /= samples * samples
				if sum.a > 0.0:
					sum = Color(sum.r / sum.a, sum.g / sum.a, sum.b / sum.a, sum.a)
				image.set_pixel(x, y, sum)
		_icon = ImageTexture.create_from_image(image)
	return _icon


## The colour of one point of the 64 x 64 padlock (transparent outside it).
static func _icon_colour(p: Vector2) -> Color:
	var body := Rect2(13, 28, 38, 31)
	var ring_centre := Vector2(32, 25)
	var keyhole := p.distance_to(Vector2(32, 40)) < 5.0 or Rect2(29.5, 40, 5, 11).has_point(p)
	if body.has_point(p):
		return ICON_DARK if keyhole else ICON_BODY
	if body.grow(3.5).has_point(p):
		return ICON_DARK
	# The shackle: the top half of a ring, with two legs going down into the body.
	var across := absf(p.x - ring_centre.x)
	var reach := p.distance_to(ring_centre) if p.y <= ring_centre.y else across
	if p.y <= body.position.y and reach >= 10.0 and reach <= 16.0:
		return ICON_SHACKLE if reach >= 11.5 and reach <= 14.5 else ICON_DARK
	return Color(0, 0, 0, 0)
