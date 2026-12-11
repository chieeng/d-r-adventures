# Where the game's sounds come from

Every sound in this folder was made by our team's own code. There are no recordings,
no samples, no downloaded music and nothing made by an AI music service, so no licence
or credit to anyone else is needed and the game can be shared and shown freely.

| File | Made by | What it is |
|---|---|---|
| tap, coin, correct, miss, splash, cast, fanfare, talk, waves (.wav) | `tools/audio/make_sounds.py` | sound effects (sine tones and filtered noise) |
| music_calm.ogg | `tools/audio/make_music.py` | 80 s calm loop, 72 bpm, C major pentatonic: soft pad, kalimba-like tune, soft bass |
| amb_waves.ogg | `tools/audio/make_music.py` | 30 s loop of gentle waves (shaped noise) |
| amb_birds.ogg | `tools/audio/make_music.py` | 41 s loop of songbird calls and a far-off dove (sine sweeps) |

To make them again: `pip install numpy`, have ffmpeg on the PATH, then from the project
folder run `python tools/audio/make_music.py assets/audio`. The fixed seeds give the same
sound each time (the .ogg bytes can differ slightly because of the encoder's stream id).
