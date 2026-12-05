class_name RuleEngine
extends RefCounted
## The KWF d/r rule as code (REQ-109, SDD 6.1; KWF, 2014, pp. 35-36). It is the single
## authority for every answer: the mini-games ask it which form fits, and the item bank
## is checked against it when it loads (REQ-110).
##
## The form depends on the last sound of the word before the d/r word:
##   vowel (a e i o u)        -> r form   ("Masaya rin")
##   semivowel w or y         -> r form   ("Ikaw rin", "Matibay rin")
##   any other consonant      -> d form   ("Gutom din")
##   ends in -ra -ri -raw -ray -> d form   ("Mura din", "Maaraw din")  exception
##   -ro and -re are NOT exceptions       ("Libro rin")
## Pure static functions: no state, no drawing code, safe to call from tests.

const CONTEXT_VOWEL := "vowel"
const CONTEXT_CONSONANT := "consonant"
const CONTEXT_WY := "wy"
const CONTEXT_EXCEPTION := "exception"
const CONTEXT_UNKNOWN := "unknown"
## Every context an item may be tagged with (unknown is never valid in an item).
const CONTEXTS: Array[String] = [CONTEXT_VOWEL, CONTEXT_CONSONANT, CONTEXT_WY, CONTEXT_EXCEPTION]

const FORM_D := "d"
const FORM_R := "r"

## pair id -> the d word and the r word.
const PAIRS := {
	"din_rin": {"d": "din", "r": "rin"},
	"daw_raw": {"d": "daw", "r": "raw"},
	"dito_rito": {"d": "dito", "r": "rito"},
	"diyan_riyan": {"d": "diyan", "r": "riyan"},
	"doon_roon": {"d": "doon", "r": "roon"},
}

const VOWELS := "aeiou"
const SEMIVOWELS := "wy"
## Longest first so "raw" is found before "ra" would be tried on "-aw".
const EXCEPTION_ENDINGS: Array[String] = ["raw", "ray", "ra", "ri"]
## Accented letters found in Filipino texts -> plain letter.
const ACCENTS := {
	"á": "a", "à": "a", "â": "a", "ä": "a",
	"é": "e", "è": "e", "ê": "e", "ë": "e",
	"í": "i", "ì": "i", "î": "i", "ï": "i",
	"ó": "o", "ò": "o", "ô": "o", "ö": "o",
	"ú": "u", "ù": "u", "û": "u", "ü": "u",
	"ñ": "n",
}


## Cleans the word before the d/r word: keeps only the last word, lower case, accents
## removed, punctuation stripped from both ends ("Gutom," -> "gutom",
## "si Ána" -> "ana"). Returns "" when nothing usable is left.
static func normalize(text: String) -> String:
	var words := text.strip_edges().split(" ", false)
	if words.is_empty():
		return ""
	var word := words[words.size() - 1].to_lower()
	var plain := ""
	for ch in word:
		plain += ACCENTS.get(ch, ch)
	var first := 0
	var last := plain.length() - 1
	while first <= last and not _is_letter(plain[first]):
		first += 1
	while last >= first and not _is_letter(plain[last]):
		last -= 1
	if first > last:
		return ""
	return plain.substr(first, last - first + 1)


## Finds the context of a word before the d/r word.
## Returns {word, context, form, ending}: `form` is "d", "r" or "" (unknown);
## `ending` is the letters the screen makes glow ("m", "a", "w", or "ra" for an exception).
static func analyze(word_before: String) -> Dictionary:
	var word := normalize(word_before)
	var result := {"word": word, "context": CONTEXT_UNKNOWN, "form": "", "ending": ""}
	if word.is_empty():
		return result
	for ending in EXCEPTION_ENDINGS:
		if word.length() > ending.length() and word.ends_with(ending):
			result.context = CONTEXT_EXCEPTION
			result.form = FORM_D
			result.ending = ending
			return result
	var last := word[word.length() - 1]
	result.ending = last
	if last in VOWELS:
		result.context = CONTEXT_VOWEL
		result.form = FORM_R
	elif last in SEMIVOWELS:
		result.context = CONTEXT_WY
		result.form = FORM_R
	else:
		result.context = CONTEXT_CONSONANT
		result.form = FORM_D
	return result


## The standard ("mas wasto") form for a pair after a word.
## Returns {word, context, form, ending, answer, other}; `answer` is the standard word
## ("rin") and `other` the non-standard one ("din"). Both are "" when the pair id is
## unknown or the context is unknown.
static func decide(word_before: String, pair_id: String) -> Dictionary:
	var result := analyze(word_before)
	result.answer = ""
	result.other = ""
	if not PAIRS.has(pair_id) or result.form.is_empty():
		return result
	var pair: Dictionary = PAIRS[pair_id]
	result.answer = pair[result.form]
	result.other = pair[FORM_R if result.form == FORM_D else FORM_D]
	return result


## True when `word` is either form of the pair ("din" or "rin" for din_rin).
static func is_pair_word(word: String, pair_id: String) -> bool:
	if not PAIRS.has(pair_id):
		return false
	return word == PAIRS[pair_id].d or word == PAIRS[pair_id].r


## The pair's word for a form ("d" or "r").
static func word_for(pair_id: String, form: String) -> String:
	if not PAIRS.has(pair_id) or not PAIRS[pair_id].has(form):
		return ""
	return PAIRS[pair_id][form]


static func _is_letter(ch: String) -> bool:
	return (ch >= "a" and ch <= "z")
