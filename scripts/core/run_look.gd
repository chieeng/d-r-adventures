class_name RunLook
extends RefCounted
## What the Isla Loro running game shows for a gate (REQ-106, REQ-108, GDD §7.2).
## Daw/raw mean "they say", so the child is a messenger running along the island's path
## with news. A gate stands across the path with a sign showing the word before the
## d/r word. Its ending decides what lies past the gate:
##   vowel, w or y -> a stream across the path -> RAGASA (leap over) -> the r form
##   consonant     -> a log at head height     -> DAPA (duck under)  -> the d form
##   -ra -ri -raw -ray (Island 4 only)         -> the log as well    -> the d form
## Help (from the Trainer, capped at 2 at Takbo and 0 at the Paligsahan):
##   2 = clear air: the stream or log is seen from afar and the ending glows
##   1 = light mist: only the sign is seen, its ending still glows
##   0 = full mist: only the sign, no glow (the contest)
## After a miss the mist lifts at that gate, so the learner sees what stopped them.
## Only the move is scored; lane changes are for fun; road coins add to the learner's coins.
## Kept apart from RunningScreen so the tests can check it without the Store autoload.

const STREAM := "stream"
const LOG := "log"
## Fog density by help level (Environment.fog_density).
const MIST := {0: 0.05, 1: 0.025, 2: 0.0}
const LANES := [-1.6, 0.0, 1.6]  ## x of the three lanes


## True for the stations RunningScreen plays: practice by a move in the running game (Takbo).
static func handles_practice(area: Dictionary, station_id: String) -> bool:
	return _station_type(area, station_id) == StationTypes.RUN


## True for the stations RunContestScreen plays: the contest in the running game.
static func handles_contest(area: Dictionary, station_id: String) -> bool:
	return _station_type(area, station_id) == StationTypes.TEST


static func _station_type(area: Dictionary, station_id: String) -> String:
	if area.get("game", "") != Texts.GAME_RUNNING:
		return ""
	for station: Dictionary in area.get("stations", []):
		if station.id == station_id:
			return station.type
	return ""


## RuleEngine.FORM_R or FORM_D for the round's answer.
static func form_of(shown: Dictionary) -> String:
	return RuleEngine.FORM_R if shown.answer == RuleEngine.word_for(shown.pair, RuleEngine.FORM_R) else RuleEngine.FORM_D


## What lies past the gate for a form: the stream (r form) or the log (d form).
static func obstacle_for(form: String) -> String:
	return STREAM if form == RuleEngine.FORM_R else LOG


## True when the stream or log is seen before the move (full help, or after a miss).
static func obstacle_seen(help_level: int) -> bool:
	return help_level >= HelpFader.LEVEL_FULL


## True when the ending of the word on the sign glows (help 1 and 2).
static func glows(help_level: int) -> bool:
	return help_level >= HelpFader.LEVEL_MEDIUM


static func mist(help_level: int) -> float:
	return float(MIST.get(clampi(help_level, 0, 2), 0.0))


## The x of a lane (0 left, 1 middle, 2 right), clamped.
static func lane_x(lane: int) -> float:
	return LANES[clampi(lane, 0, LANES.size() - 1)]
