# D-R Adventure

A 3D island game for Grade 4 learners that teaches the Filipino D-R sound rules
(din/rin, daw/raw, and the other pairs). Capstone project.

This is the rebuild. The earlier build is kept, read-only, at
[chieeng/d-r-adventures-old](https://github.com/chieeng/d-r-adventures-old).

The design documents (Proposal, SRS, SDD, GDD) are kept outside this repository.
**The final Proposal wins** when documents disagree. Build only what the documents
describe; see [CONTRIBUTING.md](CONTRIBUTING.md).

## Open the project

1. Install **Godot 4.7.2** (standard build, not .NET):
   <https://godotengine.org/download/archive/>. Everyone must use the same version.
2. Clone this repository (see CONTRIBUTING.md).
3. In Godot's Project Manager choose **Import**, pick `project.godot`, then **Run** (F5).

The game uses the Compatibility renderer and a 1280x720 landscape screen.
On a computer, drag the on-screen joystick with the mouse or use the arrow keys.

## What is built so far

| Part | Requirement | State |
|---|---|---|
| Start screen, learner codes, several learners on one device | REQ-101 | Done |
| Home island (Isla Tahanan): joystick walking, talks with Mang Ambo, at the hut and at the dock | REQ-102 | Done |
| Isla Ko: 8 decorations, 4 shirt colours, daily stamps, catch journal | REQ-103 | Done |
| Sailing between islands, buoys, locked islands | REQ-104 | Done |
| Island hub with villagers and station signs | REQ-105 | Done |
| Isla Bukal (din/rin): Pampang, Palengke, Paligsahan | REQ-106 to REQ-108 | Done |
| Learning core: rule engine, item-bank check, fading help, feedback after a miss, spaced review, mastery gate, rewards | REQ-109 to REQ-115 | Done (174 sentences in play; none checked by a Filipino teacher yet) |
| Boat upgrade by Mang Ambo | REQ-201 | Done |
| Isla Loro (daw/raw): Takbo and its Paligsahan | REQ-202 to REQ-204 | Done |
| Laot (three-word choice) | REQ-205 | Placeholder that says "Malapit na" |
| Isla Kabibe (dito/rito, diyan/riyan) | REQ-301 | Playable with the fishing game; its own mini-game is not designed yet |
| Island 4 (doon/roon and the exceptions) and the mixed-review island | REQ-401 to REQ-403 | Not built (only the exception rule and the spiny fish) |
| Research log and ZIP export | REQ-501, REQ-502 | Done |
| Android build | REQ-503 to REQ-506, REQ-516 | Debug APK builds for arm64-v8a and armeabi-v7a; speed not yet measured on the minimum phone |

The scripts in `tests/` check the game without a person playing it: `run_tests.gd` (the
learning rules) and `smoke_play.gd` (an automated play-through of three islands) run
headless; the others open a window. See the top of each file for its command.

## Folders

| Folder | What is in it |
|---|---|
| `scenes/` | Godot scenes: `main.tscn`, `world/` (islands, props), `ui/` (HUD) |
| `scripts/` | GDScript, same layout as `scenes/` |
| `assets/models/` | `.glb` models made by the Blender script (do not edit by hand) |
| `assets/materials/` | Shared materials (vertex colours, sea) |
| `tools/blender/make_models.py` | Makes every model; Godot ignores this folder |
| `addons/godot_ai/` | Editor plugin used for AI-assisted building; safe to leave on |

## Art rules (from the documents)

Low-poly, **no textures**: colours live in the models' vertex colours. One sun light,
soft round blob shadows, light haze on the horizon.

To change or add a model, edit `tools/blender/make_models.py` and run it with
Blender 5.3 from this folder:

```
"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --factory-startup --python tools/blender/make_models.py -- assets/models
```
