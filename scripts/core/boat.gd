class_name Boat
extends RefCounted
## Raft or fishing boat (REQ-104, REQ-201, SDD 2.3-2.4). Mang Ambo turns the raft into
## the boat for 50 coins and the Isla Bukal medal. The raft cannot pass the buoys, so
## only the first island is reachable until the boat is built.

const COST := 50
const MEDAL_AREA := "din_rin"
## The one setting that switches the medal rule off (GDD §6.4): Project > Project
## Settings > D R Adventure > Boat > Require Medal (in project.godot). Without the
## setting the medal is needed.
const REQUIRE_MEDAL_SETTING := "d_r_adventure/boat/require_medal"
const REQUIRE_MEDAL := true  ## the default when the setting is missing
const RAFT_SPEED := 6.0
const BOAT_SPEED := 10.0


## True when the boat needs the Isla Bukal medal as well as the coins.
static func require_medal() -> bool:
	return bool(ProjectSettings.get_setting(REQUIRE_MEDAL_SETTING, REQUIRE_MEDAL))


static func has_boat(profile: Dictionary) -> bool:
	return bool(profile.get("boat", false))


static func has_medal(profile: Dictionary) -> bool:
	var areas: Dictionary = profile.get("areas", {})
	return areas.has(MEDAL_AREA) and bool(areas[MEDAL_AREA].get("mastered", false))


static func coins_missing(profile: Dictionary) -> int:
	return maxi(COST - int(profile.get("coins", 0)), 0)


static func can_upgrade(profile: Dictionary) -> bool:
	return not has_boat(profile) and coins_missing(profile) == 0 \
			and (has_medal(profile) or not require_medal())


## Takes 50 coins and gives the boat. Returns false (and changes nothing) if not allowed.
static func upgrade(profile: Dictionary) -> bool:
	if not can_upgrade(profile):
		return false
	profile.coins = int(profile.coins) - COST
	profile.boat = true
	return true


## The raft reaches only the first island of the learning path (index 0).
static func can_reach(profile: Dictionary, area_index: int) -> bool:
	return area_index == 0 or has_boat(profile)


static func speed(profile: Dictionary) -> float:
	return BOAT_SPEED if has_boat(profile) else RAFT_SPEED
