class_name Texts
extends RefCounted
## Every Filipino line of the learning core in one place, so the teacher check
## (GDD Open decision 10) can review them together. [English] follows each line.
## Feedback never says "mali" [wrong]; the standard form is "mas wasto" [more correct]
## (REQ-112; KWF, 2014, p. 36).

const GAME_FISHING := "fishing"
const GAME_RUNNING := "running"

## 1st miss: a hint in the game's own terms that points to the ending (REQ-112).
## {e} = the ending letters. Fishing lines follow the SRS example (UC-112); the
## running lines and the vowel/w-y/exception fishing lines still need the teacher check.
const HINTS := {
	GAME_FISHING: {
		"consonant": "Matigas ang buntot, sumabit ang tali! Ang dulo ay '{e}'.",
			# [The tail is hard, the line got caught! The ending is '{e}'.]
		"vowel": "Malambot ang buntot, dumulas ang isda! Ang dulo ay '{e}'.",
			# [The tail is soft, the fish slipped away! The ending is '{e}'.]
		"wy": "Malambot ang buntot, dumulas ang isda! Ang dulo ay '{e}'.",
		"exception": "May tinik ang buntot! Tingnan ang dulo: '-{e}'.",
			# [The tail is spiny! Look at the ending: '-{e}'.]
	},
	GAME_RUNNING: {
		"consonant": "Napaatras ka! Tingnan ang dulo ng salita: '{e}'.",
			# [You stepped back! Look at the end of the word: '{e}'.]
		"vowel": "Napaatras ka! Tingnan ang dulo ng salita: '{e}'.",
		"wy": "Napaatras ka! Tingnan ang dulo ng salita: '{e}'.",
		"exception": "Napaatras ka! Tingnan ang dulo ng salita: '-{e}'.",
	},
}

## 2nd miss and later: the rule in words. {w} = the word as written, {e} = ending,
## {a} = the standard ("mas wasto") form.
const RULES := {
	"consonant": "Ang '{w}' ay nagtatapos sa katinig na '{e}'. Kapag katinig ang dulo, mas wasto ang '{a}'.",
		# ['{w}' ends in the consonant '{e}'. When the ending is a consonant, '{a}' is more correct.]
	"vowel": "Ang '{w}' ay nagtatapos sa patinig na '{e}'. Kapag patinig ang dulo, mas wasto ang '{a}'.",
		# ['{w}' ends in the vowel '{e}'. When the ending is a vowel, '{a}' is more correct.]
	"wy": "Ang '{w}' ay nagtatapos sa '{e}'. Kapag 'w' o 'y' ang dulo, mas wasto ang '{a}'.",
		# ['{w}' ends in '{e}'. When the ending is 'w' or 'y', '{a}' is more correct.]
	"exception": "Ang '{w}' ay nagtatapos sa '-{e}'. Kapag -ra, -ri, -raw o -ray ang dulo, mas wasto ang '{a}' para hindi magkasunod ang dalawang 'r'.",
		# ['{w}' ends in '-{e}'. After -ra, -ri, -raw or -ray, '{a}' is more correct so two r sounds do not follow each other.]
}

const EXAMPLE := "Halimbawa: {s}"  # [For example: {s}]
const STAMP_EARNED := "May selyo ka na ngayong araw!"  # [You have today's stamp!]
const NEW_DECORATION := "Bago sa isla mo: {d}"  # [New on your island: {d}]
const STATION_PASSED := "Galing! Bukas na ang susunod na lugar."  # [Great! The next place is open.]
const AREA_MASTERED := "Nanalo ka sa paligsahan! Bukas na ang susunod na isla."
	# [You won the contest! The next island is open.]
## The contest of the last island built so far (no next island to open yet).
const AREA_MASTERED_LAST := "Nanalo ka sa paligsahan!"  # [You won the contest!]
const STATION_LOCKED := "Tapusin muna ang naunang lugar."  # [Finish the earlier place first.]
const CODE_TOO_SHORT := "Maikli ang code. Gumamit ng 2 hanggang 10 titik o numero."
	# [The code is short. Use 2 to 10 letters or numbers.]

# --- home island, Isla Ko, boat and sailing (REQ-101 to REQ-104, REQ-201) ---
const START_TITLE := "D-R Adventure"
const START_SAVED := "Ituloy ang laro:"  # [Continue playing:]
const START_NEW := "Bagong manlalaro"  # [New player]
const START_CODE := "Code mo"  # [Your code]
const START_GRADE := "Baitang"  # [Grade]
const START_GO := "Simulan"  # [Start]
## Research export (REQ-502); wording from SRS UC-502.
const EXPORT_BUTTON := "I-export ang tala"  # [Export the records]
const EXPORT_DONE := "Nai-save ang tala (%d na sagot)."  # [Records saved (%d answers).]
const EXPORT_FAIL := "Hindi nai-save ang tala. Subukan ulit."  # [Records not saved. Try again.]
const EXPORT_WHERE := "Nasa: %s"  # [In: %s]
const HINT_WALK_FIRST := "Gamitin ang joystick para maglakad."  # [Use the joystick to walk.]
const JUMP_BUTTON := "TALON"  # [Jump] the round button at the bottom right of the islands

const AMBO_OFFER := "May %d barya ka na at ang medalya ng Isla Bukal! Gagawin ko na ba ang bangka mo?"
	# [You have %d coins and the Isla Bukal medal! Shall I build your boat now?]
const AMBO_OFFER_YES := "Oo, gawin na!"  # [Yes, build it!]
const AMBO_NEED_COINS := "Kulang ka pa ng %d barya."  # [You still need %d coins.]
const AMBO_NEED_MEDAL := "Kailangan mo rin ang medalya ng Isla Bukal."  # [You also need the Isla Bukal medal.]
const AMBO_HAS_BOAT := "Ang ganda ng bangka mo! Mag-ingat sa paglalayag."  # [Your boat is lovely! Sail safely.]
const AMBO_THANKS := "Salamat po!"  # [Thank you!]
const BOAT_DONE := "Tapos na ang bangka mo! Kaya mo nang pumunta sa Isla Loro."
	# [Your boat is done! You can go to Isla Loro now.]
## Mang Ambo's panel right after the upgrade: what the bangka changes (teacher check).
const BOAT_NEWS_TITLE := "Ang bago mong bangka!"  # [Your new boat!]
const BOAT_NEWS_FROM := "Sabi ni Mang Ambo:"  # [Mang Ambo says:]
const BOAT_NEWS := [
	"Mas mabilis na ang paglalayag mo.",  # [You sail faster now.]
	"Wala nang boya na haharang sa iyo.",  # [No more buoys will stop you.]
	"Makararating ka na sa Isla Loro!",  # [You can reach Isla Loro now!]
]
const BOAT_NEWS_OK := "Sige po!"  # [Okay!]

const ISLA_KO_TITLE := "Isla Ko"  # [My Island]
const ISLA_KO_BITUIN := "Bituin mo: %d"  # [Your bituin: %d]
const ISLA_KO_DECORATIONS := "Mga Palamuti"  # [Decorations]
const ISLA_KO_NEEDS := "%d bituin pa"  # [%d more bituin]
const ISLA_KO_SHIRTS := "Kulay ng damit"  # [Shirt colour]
const SHIRT_WORN := "Suot"  # [Wearing]
## The four shirt colours under their swatches in Isla Ko (teacher check).
const SHIRT_NAMES := ["Dilaw", "Asul", "Berde", "Pula"]  # [Yellow, Blue, Green, Red]
const ISLA_KO_STAMPS := "Mga Selyo: %d"  # [Stamps: %d]
const ISLA_KO_JOURNAL := "Talaan ng Huli"  # [Catch journal]
const JOURNAL_EMPTY := "Wala pang laman. Mangisda muna!"  # [Nothing yet. Go fishing first!]
const BACK := "Balik"  # [Back]
const LATER := "Mamaya na"  # [Later]

# --- pause panel (the round button at the top right, or the phone's back button) ---
const PAUSE_TITLE := "Nakahinto ang laro"  # [The game is paused]
const PAUSE_RESUME := "Ituloy"  # [Continue]
const PAUSE_TO_START := "Bumalik sa Simula"  # [Back to the start] (the start screen, where a player is chosen; teacher check)
const PAUSE_SOUND_ON := "Tunog: Bukas"  # [Sound: On]
const PAUSE_SOUND_OFF := "Tunog: Sarado"  # [Sound: Off]
const PAUSE_SAVED := "Naka-save ang laro mo."  # [Your game is saved.]
const PAUSE_HOW_TO := "Paano Maglaro"  # [How to play] opens the tutorial again (teacher check)

# --- first-time tutorial: how the game works, shown once per player (teacher check) ---
## Each step: a short title, one or two short lines (read aloud if the phone has a
## Filipino voice), the picture drawn in the card (Tutorial) and the parts of the
## screen it points at, if they are showing.
const TUTORIAL_STEPS := [
	{"id": "welcome", "title": "Maligayang pagdating!", "targets": [],
		"text": "Ito ang Isla Tahanan. Ipapakita ko sa iyo kung paano maglaro."},
		# [Welcome! This is Home Island. I will show you how to play.]
	{"id": "walk", "title": "Maglakad at tumalon", "targets": ["joystick", "jump"],
		"text": "Igalaw ang joystick para maglakad. Pindutin ang TALON para tumalon."},
		# [Walk and jump. Move the joystick to walk. Press TALON to jump.]
	{"id": "talk", "title": "Makipag-usap", "targets": [],
		"text": "Lumapit sa tao o lugar. Pindutin ang bula para makipag-usap."},
		# [Talk. Go near a person or place. Press the bubble to talk.]
	{"id": "sail", "title": "Maglayag", "targets": [],
		"text": "Pumunta sa daungan at pindutin ang Sakay. Maglayag papunta sa isla!"},
		# [Sail. Go to the dock and press Sakay. Sail to an island!]
	{"id": "answer", "title": "Piliin: r o d?", "targets": [],
		"text": "Basahin ang pangungusap. Pindutin ang ROLYO kung r, o DAGIT kung d."},
		# [Choose: r or d? Read the sentence. Press ROLYO for r, or DAGIT for d.]
	{"id": "help", "title": "Subukan ulit", "targets": [],
		"text": "Nakawala ang isda? Basahin ang tulong, saka subukan ulit!"},
		# [Try again. Did the fish get away? Read the help, then try again!]
	{"id": "coins", "title": "Barya at bituin", "targets": ["coins"],
		"text": "Tamang sagot sa unang subok = barya at bituin. Ipunin ang barya para sa bangka!"},
		# [Coins and bituin. A right answer on the first try = a coin and a bituin. Save coins for the boat!]
	{"id": "lamps", "title": "Mga ilaw at medalya", "targets": ["lamps"],
		"text": "Sindihan ang mga ilaw. Manalo sa paligsahan para sa medalya!"},
		# [Lamps and medal. Light the lamps. Win the contest for the medal!]
	{"id": "pause", "title": "Huminto", "targets": ["pause"],
		"text": "Pindutin ito para huminto. Nandito rin ang Paano Maglaro kung gusto mo itong ulitin."},
		# [Stop. Press this to stop. Paano Maglaro is here too if you want to see this again.]
]
const TUTORIAL_SKIP := "Laktawan"  # [Skip]
const TUTORIAL_PREV := "Bumalik"  # [Go back]
const TUTORIAL_NEXT := "Susunod"  # [Next]
const TUTORIAL_DONE := "Maglaro na!"  # [Let's play!]
const TUTORIAL_STEP := "%d / %d"  # step number out of all steps
## The words inside the tutorial's pictures.
const TUTORIAL_SAMPLE := "Masaya _in si Ana."  # [Ana is happy too.] the blank is r or d
const TUTORIAL_HELP_SAMPLE := "Tingnan ang dulo!"  # [Look at the ending!]

const SAIL_HINT := "Gamitin ang joystick para maglayag."  # [Use the joystick to sail.]
const SAIL_DOCK_ASK := "Narito ka na sa %s. Dadaong ka ba?"  # [You are at %s. Will you dock?]
const SAIL_DOCK := "Dumaong"  # [Dock]
## The raft's north buoys, toward the far islands: only the boat gets past them (GDD §6.4).
const SAIL_BUOYS := "Malayo pa ang susunod na isla. Magpagawa ng bangka kay Mang Ambo para makarating sa malayong isla."
	# [The next island is still far. Have Mang Ambo build a boat to reach the faraway island.] (teacher check)
## Every other buoy (west, east, south, and the boat's outer ring): nothing lies beyond.
const SAIL_SEA_END := "Hanggang dito na lang ang dagat. Bumalik sa mga isla."
	# [The sea ends here. Go back to the islands.] (teacher check)
const SAIL_FIND_DOCK := "Pumunta sa dilaw na bilog sa dulo ng daungan para dumaong."
	# [Go to the yellow ring at the end of the dock to dock.]
const SAIL_NO_DOCK := "Wala pang daungan sa islang iyan. Malapit na!"  # [That island has no dock yet. Coming soon!]
const SAIL_LOCKED := "Manalo muna sa paligsahan ng naunang isla."  # [Win the earlier island's contest first.]
## A locked island at sea (IslandLock): its name, then the island whose Paligsahan opens it (teacher check).
const ISLAND_LOCKED := "Sarado pa ang %s. Manalo muna sa Paligsahan ng %s para mabuksan ito."
	# [%s is still closed. Win the Paligsahan of %s first to open it.]
const ISLAND_COMING_SOON := "Malapit na ang %s! Hindi pa ito bukas."  # [%s is coming soon! It is not open yet.] (teacher check)
const HOME_NAME := "Isla Tahanan"  # [Home Island]

const HUB_TO_SEA := "Bumalik sa dagat"  # [Back to the sea]
const HUB_PASSED := "Tapos na"  # [Done]
const HUB_LOCKED := "Sarado pa"  # [Not open yet]
## Walkable island hub (REQ-105): the villagers offer the stations (teacher check).
const HUB_OFFERS := {
	"pampang": ["Mang Tibo", "Magandang araw! Ako si Mang Tibo. Tara, mangisda tayo sa pampang!", "Mangisda"],
		# [Good day! I am Mang Tibo. Come, let's fish at the shore!] [Fish]
	"palengke": ["Aling Nena", "Ako si Aling Nena ng palengke. Tulungan mo akong suriin ang mga isda!", "Tumulong"],
		# [I am Aling Nena of the market. Help me check the fish!] [Help]
	"paligsahan": ["Kapitan", "Ako ang kapitan ng isla. Handa ka na ba sa paligsahan?", "Sumali"],
		# [I am the island's captain. Are you ready for the contest?] [Join]
	"takbo": ["Mensahero", "May sulat akong ihahatid. Samahan mo akong tumakbo!", "Tumakbo"],
		# [I have a letter to deliver. Run with me!] [Run]
	"laot": ["Mangingisda", "Malapit na ang Laot! Babalikan kita.", "Sige po"],
		# [The open sea is coming soon! I will come back for you.] [Okay]
}
## What a closed station's villager asks for first (%s = the earlier station's task).
const HUB_CLOSED := "Sarado pa ito. Tapusin mo muna ang %s."  # [This is not open yet. Finish %s first.]
const HUB_TASKS := {
	"pampang": "pangingisda kay Mang Tibo",  # [fishing with Mang Tibo]
	"palengke": "pagtulong kay Aling Nena",  # [helping Aling Nena]
	"takbo": "pagtakbo kasama ang mensahero",  # [running with the messenger]
	"paligsahan": "paligsahan",  # [the contest]
}
const HUB_OK := "Sige po"  # [Okay]
const HUB_AGAIN := "Tapos ka na rito! Gusto mo bang maglaro ulit?"  # [You are done here! Play again?]
const HUB_AGAIN_YES := "Maglaro ulit"  # [Play again]
const HUB_FIND_NEXT := "Lumapit sa taong may ! sa ulo para magsimula."
	# [Go to the person with ! over their head to start.]
const HUB_RAFT := "Daungan"  # [Dock]
const HUB_RAFT_LINE := "Bumalik sa dagat?"  # [Back to the sea?]
const HUB_RAFT_YES := "Maglayag!"  # [Sail!]
const COINS := "Barya: %d"  # [Coins: %d]
const BITUIN := "Bituin: %d"  # [Bituin: %d]
const TODAY := "Ngayon: %d/12"  # [Today: %d/12]
const LAMP_NAMES := {"vowel": "Patinig", "consonant": "Katinig", "wy": "W at Y", "exception": "-ra -ri"}
	# [Vowel, Consonant, W and Y, -ra -ri]
## The short names under the HUD's coin, star and sun (teacher check).
const HUD_NAMES := {"coin": "Barya", "star": "Bituin", "today": "Ngayon"}  # [Coins, Bituin, Today]
## What each HUD picture means, shown (and read aloud) when the child taps it (teacher check).
const HUD_TIPS := {
	"coin": "Barya mo ito. Ipunin para sa bangka at sa mga palamuti!",
	# [These are your coins. Save them for the boat and the decorations!]
	"star": "Lahat ng bituin mo. Tamang sagot sa unang subok = isang bituin!",
	# [All your bituin. A right answer on the first try = one bituin!]
	"today": "Bituin mo ngayong araw. Abutin ang 12 para sa selyo!",
	# [Your bituin today. Reach 12 for the stamp!]
}
const HUD_LAMP_TIP := "Ilaw ng %s: %d/%d tama. Sindihan ito para sa medalya!"
	# [The %s lamp: %d/%d right. Light it for the medal!]
const HUD_LAMP_TIP_LIT := "Ilaw ng %s: maliwanag na!"  # [The %s lamp: lit!]
## The bubble over a place or person the child can talk to (tap it, or walk closer).
const TALK_PROMPT := "Usap"  # [Talk]
## "hut" is the chest (baul) in the bahay kubo, which opens Isla Ko (teacher check).
const TALK_PROMPTS := {"hut": "Buksan", "dock": "Sakay", "sea": "Sakay"}  # [Open, Get on board]

const FISH_CAST := "Pindutin ang tubig para maghagis."  # [Tap the water to cast.] (Pampang 3D; teacher check)
const PRACTICE_NEXT := "Susunod"  # [Next]
const PRACTICE_KEEP := "SARIWA"  # [Fresh: keep it]
const PRACTICE_THROW := "IBALIK"  # [Throw it back]
const PRACTICE_NOT_FRESH := "Hindi pa sariwa!"  # [Not fresh yet!]
const PRACTICE_CAUGHT := "Huli!"  # [Caught!]
## Station titles the learner sees (short; IslandScreen.STATION_NAMES keeps the teacher's names).
const STATION_TITLES := {
	"pampang": "Mangisda tayo!",  # [Let's fish!]
	"palengke": "Palengke ni Aling Nena",  # [Aling Nena's market]
	"paligsahan": "Paligsahan",  # [Contest]
	"takbo": "Takbo, mensahero!",  # [Run, messenger!]
}
const PRACTICE_PROGRESS := "Tama sa huling 10: %d/8"  # [Right in the last 10: %d/8]
const PRACTICE_LOOK := "Tingnan ang dulo: '%s'"  # [Look at the ending: '%s']
## Move names: the R-named move gives the r form, the D-named move the d form.
const MOVES := {
	GAME_FISHING: {"r": "ROLYO", "d": "DAGIT"},
	GAME_RUNNING: {"r": "RAGASA", "d": "DAPA"},
}

# --- Palengke: Aling Nena's market stall, proofreading (REQ-107; teacher check) ---
const MARKET_ASK := "Sariwa ba ang isdang ito? Basahin ang sinasabi niya."
	# [Is this fish fresh? Read what it says.]
const MARKET_FRESH := "Sariwa nga! Sa bilao na siya."  # [Fresh indeed! Into the tray it goes.]
const MARKET_THROWN := "Ibinalik sa dagat. Hulihin ulit gamit ang ROLYO o DAGIT!"
	# [Thrown back into the sea. Catch it again with ROLYO or DAGIT!]


# --- Paligsahan: the kapitan's contest (REQ-108, REQ-114; teacher check) ---
const CONTEST_WELCOME := "Ako ang kapitan. Dito, wala nang ilaw sa isda. Sindihan ang tatlong ilaw para sa medalya!"
	# [I am the kapitan. Here the fish have no light. Light the three lamps for the medal!]
const CONTEST_ALREADY_WON := "Nasa iyo na ang medalya! Puwede ka pang mangisda rito."
	# [You already have the medal! You can still fish here.]
const CONTEST_BOARD := "Mga ilaw ng paligsahan"  # [The contest lamps]
const CONTEST_LAMP_FILLING := "%d/%d tama"  # [%d of %d right] (right / answers so far)
const CONTEST_LAMP_FULL := "%d/%d tama. Tuloy lang!"  # [%d of %d right. Keep going!]
const CONTEST_LAMP_LIT := "Maliwanag na!"  # [Lit!]
const CONTEST_LAMP_JUST_LIT := "Nagliwanag ang ilaw ng %s!"  # [The %s lamp lit up!]
const CONTEST_MEDAL := "Iyo na ang medalya ng %s!"  # [The %s medal is yours!]
const CONTEST_SEE_AMBO := "Ipakita ito kay Mang Ambo para sa bangka mo."
	# [Show it to Mang Ambo for your boat.]


# --- Isla Loro: Takbo, the messenger's run, and its Paligsahan (REQ-106, REQ-108; teacher check) ---
const RUN_START := "Ikaw ang mensahero! Basahin ang karatula, saka pumili: RAGASA o DAPA."
	# [You are the messenger! Read the sign, then choose: RAGASA or DAPA.]
const RUN_LANES := "Mag-swipe pakaliwa o pakanan para lumipat ng daan."
	# [Swipe left or right to change lanes.]
const RUN_PASSED := "Nakalusot ka!"  # [You got through!]
const RUN_COCONUTS := "Niyog: %d"  # [Coconuts: %d]
const RUN_CONTEST_WELCOME := "Makapal ang ulap dito. Basahin ang karatula! Sindihan ang tatlong ilaw para sa medalya."
	# [The mist is thick here. Read the sign! Light the three lamps for the medal.]
const RUN_CONTEST_ALREADY_WON := "Nasa iyo na ang medalya! Puwede ka pang tumakbo rito."
	# [You already have the medal! You can still run here.]
## Laot (GDD §7.3, the three-word choice) waits for the adviser's decision.
const LAOT_SOON := "Malapit na ang Laot!"  # [Laot is coming soon!]
const HUB_SOON := "Malapit na"  # [Coming soon]


## Game-terms hint for the 1st miss.
static func hint(game: String, context: String, ending: String) -> String:
	var lines: Dictionary = HINTS.get(game, HINTS[GAME_FISHING])
	return String(lines.get(context, lines["consonant"])).format({"e": ending})


## The rule in words for the 2nd and later misses.
static func rule(word_before: String, context: String, ending: String, answer: String) -> String:
	var line: String = RULES.get(context, RULES["consonant"])
	return line.format({"w": word_before.strip_edges().rstrip(".,!?;:"), "e": ending, "a": answer})


static func example(sentence: String) -> String:
	return EXAMPLE.format({"s": sentence})
