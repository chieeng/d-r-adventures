class_name HelpFader
extends RefCounted
## Help per context (REQ-111, SDD 6.3). Level 2 = full (cue visible and the last letters
## glow), 1 = medium (only the letters glow), 0 = none. Three first-attempt correct
## answers in a row in a context drop the level by one; any first-attempt miss brings
## it back to 2. Retries never change it. The screen shows min(level, station max_help).

const LEVEL_FULL := 2
const LEVEL_MEDIUM := 1
const LEVEL_NONE := 0
const STREAK_TO_FADE := 3


static func new_state() -> Dictionary:
	return {"level": LEVEL_FULL, "streak": 0}


## Updates a context's state after a FIRST attempt (call it for first attempts only).
static func update(state: Dictionary, correct: bool) -> void:
	if not correct:
		state.level = LEVEL_FULL
		state.streak = 0
		return
	state.streak = int(state.streak) + 1
	if state.streak >= STREAK_TO_FADE:
		state.level = maxi(int(state.level) - 1, LEVEL_NONE)
		state.streak = 0


## Only first attempts at medium or no help count for stations and the gate (REQ-114).
static func counts_for_gate(help_level: int) -> bool:
	return help_level <= LEVEL_MEDIUM
