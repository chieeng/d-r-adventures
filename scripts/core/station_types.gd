class_name StationTypes
extends RefCounted
## Station types and the most help each may show (REQ-111, SDD 6.3).
##   build  - practice by a move (Pampang fishing)          max help 2
##   run    - practice by a move (Takbo running)            max help 2
##   choose - three-word choice (Laot)                      max help 1
##   repair - proofread a shown sentence (Palengke)         max help 1
##   test   - contest (Paligsahan); only it can pass the gate max help 0
## The two-sentence type "long" from the old build is not used by the proposal and is left out.

const BUILD := "build"
const RUN := "run"
const CHOOSE := "choose"
const REPAIR := "repair"
const TEST := "test"

const MAX_HELP := {BUILD: 2, RUN: 2, CHOOSE: 1, REPAIR: 1, TEST: 0}
## In the contest, a first-attempt miss brings medium help back for the next two items
## of that context (REQ-108).
const TEST_HELP_ITEMS := 2
## Stations the GDD plans that are not built yet: the island hub shows them greyed out
## with "Malapit na". They are not in data/areas.json, so they never lock the stations
## after them. Laot (GDD §7.3, the three-word choice) waits for the adviser's decision.
const COMING_SOON := {"daw_raw": ["laot"]}


static func max_help(type: String) -> int:
	return int(MAX_HELP.get(type, 0))


static func is_test(type: String) -> bool:
	return type == TEST


static func is_known(type: String) -> bool:
	return MAX_HELP.has(type)
