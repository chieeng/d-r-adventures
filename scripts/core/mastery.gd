class_name Mastery
extends RefCounted
## Sliding windows of counted first attempts (REQ-114, SDD 6.6).
## A window is an Array of 0/1, oldest first.
##   Practice station: passed at 8 correct of the last 10 counted first attempts.
##   Contest (mastery gate): every context of the island has a full window of 15 with at
##   least 80% (12 of 15) correct.

const WINDOW_SIZE := 15
const PASS_RATE := 0.8
const STATION_WINDOW_SIZE := 10
const STATION_PASS_COUNT := 8


## Adds one result and drops the oldest beyond `size`.
static func push(window: Array, correct: bool, size: int = WINDOW_SIZE) -> void:
	window.append(1 if correct else 0)
	while window.size() > size:
		window.pop_front()


static func correct_count(window: Array) -> int:
	var total := 0
	for value in window:
		total += int(value)
	return total


## Correct answers a full window needs: 12 for 15 at 80%.
static func needed(size: int = WINDOW_SIZE, rate: float = PASS_RATE) -> int:
	return ceili(size * rate - 0.0001)


## True when the window is full and at or above the pass rate.
static func passes(window: Array, size: int = WINDOW_SIZE, rate: float = PASS_RATE) -> bool:
	return window.size() >= size and correct_count(window) >= needed(size, rate)


static func station_passes(window: Array) -> bool:
	return window.size() >= STATION_WINDOW_SIZE and correct_count(window) >= STATION_PASS_COUNT


## For lamps and progress bars: {count, correct, size, needed, passed}.
static func progress(window: Array, size: int = WINDOW_SIZE) -> Dictionary:
	return {
		"count": window.size(),
		"correct": correct_count(window),
		"size": size,
		"needed": needed(size),
		"passed": passes(window, size),
	}
