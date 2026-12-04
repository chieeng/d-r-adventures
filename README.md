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
| Project setup, home island (Isla Tahanan) scenery | — | Done |
| 8 home-island decorations, unlocked by bituin | REQ-103 (part) | Done (preview slider until profiles exist) |
| Joystick walking, talks at the hut, Mang Ambo and the dock | REQ-102 | Done (answers show "Malapit na!" until the next screens exist) |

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
