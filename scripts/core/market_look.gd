class_name MarketLook
extends RefCounted
## What the Palengke (Aling Nena's market stall) shows for a round (REQ-107, GDD §7.1):
## proofreading. A fish on the stall already "says" a whole written sentence with one
## form in the blank (Trainer `shown_form`, half the time the standard one).
##   SARIWA [fresh: keep it]  -> the learner says the shown form is right
##   IBALIK [throw it back]   -> the fish goes back in the water, bites again, and is
##                               landed with ROLYO (r form) or DAGIT (d form) as in Pampang
## Help is capped at 1 here (StationTypes.REPAIR), so the fish is always the plain one
## and only the ending of the word before glows. Kept apart from PalengkeScreen so the
## tests can check it without the Store autoload (like FishLook for Pampang).

const KEEP := "keep"
## The form written on the fish: always this colour and underlined, right or not.
const SHOWN_COLOUR := "#9fe0ff"
const THROW := "throw"
## SARIWA is green with a tray and a tick, IBALIK purple with an arrow back to the
## waves. Neither uses the blue of ROLYO or the orange of DAGIT.
const COLOURS := {KEEP: Color("4c9a3f"), THROW: Color("7a5bb5")}
const ICONS := {
	KEEP: preload("res://assets/art/icon_sariwa.svg"),
	THROW: preload("res://assets/art/icon_ibalik.svg"),
}


## True for the stations PalengkeScreen plays: proofreading in the fishing game.
static func handles(area: Dictionary, station_id: String) -> bool:
	if area.get("game", "") != Texts.GAME_FISHING:
		return false
	for station: Dictionary in area.get("stations", []):
		if station.id == station_id:
			return station.type == StationTypes.REPAIR
	return false


## True when SARIWA is the right call: the form on the fish is the standard one.
static func keep_is_right(shown: Dictionary) -> bool:
	return String(shown.get("shown_form", "")) == String(shown.get("answer", ""))


## The big SARIWA or IBALIK button (REQ-510): picture on top, word below.
static func button(which: String) -> Button:
	var text := Texts.PRACTICE_KEEP if which == KEEP else Texts.PRACTICE_THROW
	return MoveButton.make(text, ICONS[which], COLOURS[which])


## The sentence on the fish: the shown form in the blank, underlined and in SHOWN_COLOUR and, when `glow`,
## the ending of the word before in the glow colour (BBCode). If the sentence does
## not have the word before just ahead of the blank, it is shown without the glow.
static func sentence_bbcode(shown: Dictionary, glow: bool) -> String:
	var parts := String(shown.sentence).split(ItemBank.BLANK)
	var head := parts[0].strip_edges()
	var tail := parts[1] if parts.size() > 1 else ""
	var word := String(shown.word_before).strip_edges()
	if not word.is_empty() and head.ends_with(word):
		var lead := head.substr(0, head.length() - word.length())
		head = lead + FishLook.word_bbcode(word, String(shown.ending), glow)
	return "%s [color=%s][u]%s[/u][/color]%s" % [head, SHOWN_COLOUR, shown.shown_form, tail]
