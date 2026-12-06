class_name FishLook
extends RefCounted
## What the Pampang fishing scene shows for a round (REQ-106, GDD §8.3): which fish,
## whether the ending glows, and the coloured texts. Kept apart from FishingScreen so
## the tests can check it without the Store autoload.

const GLOW := "#f2b632"
const WORD_COLOUR := "#e8443a"  ## the d/r word in the landed sentence
const FISH_DIR := "res://assets/models/"
const FISH_OPEN := "fish_open"
const FISH_SHUT := "fish_shut"
const FISH_PLAIN := "fish_plain"
const FISH_SPINY := "fish_spiny"

## True for the stations this scene plays: practice by a move in the fishing game
## (Pampang). Every other station still uses StationScreen.
static func handles(area: Dictionary, station_id: String) -> bool:
	if area.get("game", "") != Texts.GAME_FISHING:
		return false
	for station: Dictionary in area.get("stations", []):
		if station.id == station_id:
			return station.type == StationTypes.BUILD
	return false


## The fish model for a help level: the tail shape only under full help (the lantern).
## `form` is the answer's form (RuleEngine.FORM_R / FORM_D).
static func fish_model(help_level: int, form: String, context: String) -> String:
	if help_level < HelpFader.LEVEL_FULL:
		return FISH_PLAIN
	if context == RuleEngine.CONTEXT_EXCEPTION:
		return FISH_SPINY
	return FISH_OPEN if form == RuleEngine.FORM_R else FISH_SHUT


## True when the ending of the word glows (help 1 and 2).
static func glows(help_level: int) -> bool:
	return help_level >= HelpFader.LEVEL_MEDIUM


## The word before, with its ending in the glow colour when `glow` (BBCode).
static func word_bbcode(word: String, ending: String, glow: bool) -> String:
	if not glow or ending.is_empty() or not word.to_lower().ends_with(ending.to_lower()):
		return word
	var cut := word.length() - ending.length()
	return "%s[color=%s]%s[/color]" % [word.substr(0, cut), GLOW, word.substr(cut)]


## The whole sentence with the d/r word in colour (BBCode).
static func sentence_bbcode(item: Dictionary, answer: String) -> String:
	return ItemBank.fill(item, "[color=%s]%s[/color]" % [WORD_COLOUR, answer])
