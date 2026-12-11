class_name Speech
extends RefCounted
## Read-aloud (REQ-106, GDD §5 and §11). After a correct move the finished sentence is
## shown and spoken at the same time, through the device's own offline Filipino
## text-to-speech voice. Without a Filipino voice, or when running headless (tests,
## smoke play), nothing is spoken and the game plays normally with the sentence shown.
## Another language's voice is never used: it would mispronounce Filipino.
## Output only: no microphone and no recorded audio (Proposal limitations; recorded
## voices are a planned add-on).

## Language codes of Filipino voices: "fil" (Filipino) and "tl" (Tagalog), e.g. "fil_PH".
const LANGUAGES: Array[String] = ["fil", "tl"]

static var _voice := ""
static var _looked := false
static var _said_msec := -100000  ## when say() last spoke (Time.get_ticks_msec)


## The id of the first Filipino voice in `voices` (DisplayServer.tts_get_voices()
## entries: {id, language, ...}), or "" when there is none.
static func pick_voice(voices: Array) -> String:
	for entry: Dictionary in voices:
		var language := String(entry.get("language", "")).to_lower()
		for code in LANGUAGES:
			if language == code or language.begins_with(code + "_") or language.begins_with(code + "-"):
				return String(entry.get("id", ""))
	return ""


## True when this device can speak: TTS is on, supported and not headless.
static func is_supported() -> bool:
	return DisplayServer.get_name() != "headless" \
		and bool(ProjectSettings.get_setting("audio/general/text_to_speech", false)) \
		and DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH)


## The device's Filipino voice id, looked up once; "" when there is none.
static func voice() -> String:
	if not _looked:
		_looked = true
		_voice = pick_voice(DisplayServer.tts_get_voices()) if is_supported() else ""
	return _voice


static func has_voice() -> bool:
	return not voice().is_empty()


## Speaks `text`, stopping any sentence still being read. Returns true if it spoke.
static func say(text: String) -> bool:
	if text.strip_edges().is_empty() or not has_voice():
		return false
	DisplayServer.tts_stop()
	DisplayServer.tts_speak(text, voice())
	_said_msec = Time.get_ticks_msec()
	return true


## True while the voice reads a sentence, and for `hold` seconds after say() started it
## (the phone can take a moment to report that it speaks). The music dips under it.
static func is_speaking(hold := 0.6) -> bool:
	if Time.get_ticks_msec() - _said_msec < int(hold * 1000.0):
		return true
	return has_voice() and DisplayServer.tts_is_speaking()
