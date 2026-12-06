class_name ContestLook
extends RefCounted
## What the Paligsahan (the kapitan's contest) shows (REQ-108, REQ-114, GDD §7.1, §8.6,
## §10.2). The contest plays like Pampang with no help: the Trainer caps help at 0
## (StationTypes.TEST), so the fish is always the plain one and nothing glows, except
## that a first-attempt miss brings medium help (the glow) back for the next two
## sentences of that context. Every first attempt counts.
## The board shows one lamp per context of the island (patinig, katinig, w/y): each
## lamp has the last 15 counted first attempts as pips (filled = right, hollow = not
## yet right) and lights when the window is full with at least 12 right. When every
## lamp is lit the island's medal is won (Trainer sets the island "mastered").
## Kept apart from ContestScreen so the tests can check it without the Store autoload.

const PIP_RIGHT := "right"
const PIP_MISS := "miss"
const PIP_EMPTY := "empty"


## True for the stations ContestScreen plays: the contest in the fishing game.
static func handles(area: Dictionary, station_id: String) -> bool:
	if area.get("game", "") != Texts.GAME_FISHING:
		return false
	for station: Dictionary in area.get("stations", []):
		if station.id == station_id:
			return station.type == StationTypes.TEST
	return false


## The 15 pips of one lamp, oldest first: "right", "miss" or "empty" (not played yet).
static func pips(window: Array, size: int = Mastery.WINDOW_SIZE) -> Array[String]:
	var out: Array[String] = []
	var start := maxi(window.size() - size, 0)
	for i in range(start, window.size()):
		out.append(PIP_RIGHT if int(window[i]) == 1 else PIP_MISS)
	while out.size() < size:
		out.append(PIP_EMPTY)
	return out


## The line beside a lamp: "Maliwanag na!" when lit; else how many are right of the
## answers in the window ("9/11 tama"), and, once the window is full of 15 but under
## 12 right, "Tuloy lang!". `progress` is Mastery.progress (count, correct, size,
## needed, passed).
static func lamp_line(progress: Dictionary) -> String:
	if bool(progress.passed):
		return Texts.CONTEST_LAMP_LIT
	if int(progress.count) < int(progress.size):
		return Texts.CONTEST_LAMP_FILLING % [int(progress.correct), int(progress.count)]
	return Texts.CONTEST_LAMP_FULL % [int(progress.correct), int(progress.count)]


## How many of the island's lamps are lit. `status` is Trainer.gate_status().
static func lit_count(status: Dictionary) -> int:
	var lit := 0
	for context in status:
		if bool(status[context].passed):
			lit += 1
	return lit


## The kapitan's lines when the learner arrives: the medal already won, or the goal.
static func welcome_lines(mastered: bool) -> Array[String]:
	if mastered:
		return [Texts.CONTEST_ALREADY_WON, Texts.FISH_CAST]
	return [Texts.CONTEST_WELCOME, Texts.FISH_CAST]


## Lines when the medal is won now: the island's medal, and Mang Ambo when there is no
## boat yet (the Isla Bukal medal is half of the boat's price, GDD §6.4).
static func medal_lines(island_name: String, has_boat: bool) -> Array[String]:
	var lines: Array[String] = [Texts.CONTEST_MEDAL % island_name]
	if not has_boat:
		lines.append(Texts.CONTEST_SEE_AMBO)
	return lines
