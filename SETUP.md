# D-R Adventure: home island wiring (part 2)

Tested on Godot 4.7.2 with your rebuild repo plus the learning core (part 1):
- `tests/run_tests.gd`: 297 checks, all pass.
- `tests/smoke_play.gd` is an automated play-through, and it passes. It goes start screen -> home -> Maglayag
  -> sail to Isla Bukal -> win Pampang, Palengke and Paligsahan -> sail home -> Mang Ambo builds the boat
  -> sail past the buoys to Isla Loro.
- The pictures in `screenshots/` were rendered from this build.

## 1. Copy the files

Unzip **into the repo root** and let it replace the files that are already there.

**Replaced:** if you changed any of these yourself since my last zip, merge them by hand instead of overwriting.

| File | Change |
|---|---|
| `scripts/main.gd` | Switches screens. Start screen first, then the home island. The hut, dock and Mang Ambo are wired, and the "Malapit na!" stubs are gone |
| `scripts/world/home_island.gd` | Adds `set_talk()` (for Mang Ambo's changing line) and `set_shirt()` |
| `scripts/ui/hud.gd` | Adds the coins, bituin and lamps box (`HudStats`) in code. `hud.tscn` is not touched |
| `scripts/ui/texts.gd` | New Filipino lines for these screens (teacher check) |
| `scripts/autoload/store.gd` | Adds `gate_status()`, `target_area()` and `notify_changed()` |
| `tests/run_tests.gd` | Adds the boat checks |

**New:**

| File | What it is | Requirement |
|---|---|---|
| `scripts/screens/start_screen.gd` | Saved-code buttons, plus a new player row (code, grade, Simulan) | REQ-101 |
| `scripts/ui/hud_stats.gd` | Top right of the HUD: Barya, Bituin, Ngayon x/12, and the 3 contest lamps | REQ-115, 108 |
| `scripts/screens/isla_ko.gd` | Isla Ko from the hut: the 8 decorations (or how many bituin are still needed), 4 shirt colours, stamps, catch journal | REQ-103 |
| `scripts/core/boat.gd` | 50 coins + Isla Bukal medal builds the boat. The raft stops at the buoys | REQ-201, 104 |
| `scripts/screens/sail_screen.gd` | The sea. Steer the balsa with the joystick, follow the edge arrows, dock with "Dumaong" | REQ-104 |
| `scripts/screens/island_screen.gd` | Island hub placeholder that lists the stations in order | REQ-105 |
| `scripts/screens/station_screen.gd` | Plain placeholder station. It plays any station through the real Trainer (ROLYO/DAGIT, SARIWA/IBALIK, feedback, passing) | REQ-106 to 108, 202, 203 |
| `scripts/ui/ui_kit.gd` | Panels and buttons in the talk-panel style | |
| `tests/smoke_play.gd` | The play-through above | |

There are no new scenes, no `.tscn` edits and no new autoloads. The screens are built in code,
so nobody's scene gets a merge conflict. Godot picks up the new class names when you open the project.

## 2. Check it

```
"C:\path\to\Godot_v4.7.2-stable_win64_console.exe" --headless --path . -s res://tests/run_tests.gd
"C:\path\to\Godot_v4.7.2-stable_win64_console.exe" --headless --path . -s res://tests/smoke_play.gd
```
You should see `297 checks, 0 failed` and `smoke play: 0 failed`. Then press F5:
type a code (e.g. `ANA-04`), tap Simulan, walk to the dock and tap **Maglayag!**.
The sea opens. Follow the green "Isla Bukal" arrow (up and to the left). Each island has a dock on its south
(bottom) side with a pulsing **yellow ring** at its end. Steer the balsa into the ring and the
"Dadaong ka ba?" panel opens; tap **Dumaong**.

Tip: a code starting with `TEST` (e.g. `TEST-1`) opens every island and gives the boat, for checking quickly.

## 3. How the flow works now

- **Start:** the start screen opens. Tap a saved code, or type a code, pick a grade and tap Simulan. Then the home island opens.
- **Hut -> Tingnan:** Isla Ko opens over the island. Tapping a shirt colour saves it and recolours the child. Balik closes it.
- **Dock -> Maglayag!:** the sea opens. Near an island the hint says to go to the yellow ring at the end of its dock. In the ring it asks "Narito ka na sa ... Dadaong ka ba?" and Dumaong opens the island.
- **Mang Ambo -> Sige po!:** with 50 coins and the medal he builds the boat ("Tapos na ang bangka mo!").
  Otherwise the hint line says how many coins are missing and whether the medal is needed.
  Once you can afford it, his line changes to the offer, with "Oo, gawin na!".
- **Island hub:** stations open in order. A locked one says "Tapusin muna ang naunang lugar."
  Bumalik sa dagat goes back to the sea. Dock at Isla Tahanan to go home.
- **Station:** the placeholder plays the station. Passing it returns to the hub with the pass message.

## 4. What is stubbed (say so in the feature matrix)

- **Fishing and running mini-games:** `station_screen.gd` is a flat 2D stand-in that uses the real learning core.
  The 3D Pampang and Takbo scenes replace it later with the same `Store.make_trainer` / `Store.answer` calls.
- **Island hubs:** a list of stations, not villagers on a 3D island.
- **Sea:** islands out of view get a name tag with an arrow at the screen edge (green = you can dock, grey = locked).
  The boat is the raft model with a sail until `make_models.py` gets a boat.
  The home island still shows the raft at the dock after the upgrade.
- **Islands 3, 4 and mixed review:** shown on the sea as "Isla 3", "Isla 4" and "Isla ng Balik-aral".
  Docking says "Wala pang daungan sa islang iyan. Malapit na!".
- **Reopening where the learner stopped:** after sign-in the game always opens on the home island. `last_area` is saved but not used yet.
- **Still not built:** the export button (REQ-502) and decoration-unlock messages.
