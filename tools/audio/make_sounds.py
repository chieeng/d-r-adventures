"""Make the game's sound effects and the wave ambience from code (no recordings, no licences).

Run from the project folder (a-igame-dev):
    python tools/audio/make_sounds.py assets/audio

Every sound is built from sine tones, simple envelopes and filtered noise with a fixed seed,
so running it again gives the same files. Mono, 22 050 Hz, 16-bit WAV (small, loads fast on
phones). The waves loop is made so its end joins its start without a click.
"""

import math
import os
import random
import struct
import sys
import wave

RATE = 22050


def write(path, samples):
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = min(1.0, 0.89 / peak)  # about -1 dBFS at most
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s * scale)) * 32767)) for s in samples))
    print("wrote", path)


def silence(seconds):
    return [0.0] * int(seconds * RATE)


def tone(freq, seconds, attack=0.005, decay=None, shape="sine", bend=0.0, volume=1.0):
    """A tone with a quick attack and an exponential fade (`decay` = time to fall to ~5 %)."""
    n = int(seconds * RATE)
    decay = decay or seconds
    out = []
    phase = 0.0
    for i in range(n):
        t = i / RATE
        f = freq * (1.0 + bend * t / seconds)
        phase += 2 * math.pi * f / RATE
        if shape == "sine":
            v = math.sin(phase)
        elif shape == "soft":  # sine with a little third harmonic: a warm marimba-like tone
            v = math.sin(phase) + 0.25 * math.sin(3 * phase)
        else:
            v = math.sin(phase)
        env = min(1.0, t / attack) * math.exp(-3.0 * t / decay)
        out.append(v * env * volume)
    return out


def noise(seconds, rng, cutoff=0.2, attack=0.01, decay=None, volume=1.0, sweep=0.0):
    """Low-passed white noise (one-pole filter; `cutoff` 0..1, higher = brighter)."""
    n = int(seconds * RATE)
    decay = decay or seconds
    out = []
    y = 0.0
    for i in range(n):
        t = i / RATE
        c = max(0.01, min(1.0, cutoff + sweep * t / seconds))
        y += c * (rng.uniform(-1, 1) - y)
        env = min(1.0, t / attack) * math.exp(-3.0 * t / decay)
        out.append(y * env * volume * 2.5)
    return out


def mix(*parts, at=None):
    at = at or [0.0] * len(parts)
    length = max(int(a * RATE) + len(p) for p, a in zip(parts, at))
    out = [0.0] * length
    for p, a in zip(parts, at):
        o = int(a * RATE)
        for i, s in enumerate(p):
            out[o + i] += s
    return out


NOTE = {"C5": 523.25, "D5": 587.33, "E5": 659.25, "G5": 783.99, "A5": 880.0, "C6": 1046.5,
        "E6": 1318.5, "G4": 392.0, "C4": 261.63, "E4": 329.63, "A3": 220.0}


def main():
    out = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "assets/audio")
    os.makedirs(out, exist_ok=True)
    rng = random.Random(7)

    # Tap: a short soft wooden click for every button.
    write(os.path.join(out, "tap.wav"), mix(tone(NOTE["G5"], 0.07, decay=0.04, shape="soft", volume=0.6),
                                             noise(0.03, rng, cutoff=0.5, decay=0.015, volume=0.3)))
    # Coin: two bright notes, a classic pick-up.
    write(os.path.join(out, "coin.wav"), mix(tone(NOTE["E6"] * 0.75, 0.08, decay=0.07, volume=0.5),
                                              tone(NOTE["E6"], 0.25, decay=0.2, volume=0.6), at=[0.0, 0.06]))
    # Catch: a rising three-note marimba line (correct answer).
    write(os.path.join(out, "correct.wav"), mix(tone(NOTE["C5"], 0.3, decay=0.2, shape="soft"),
                                                 tone(NOTE["E5"], 0.3, decay=0.2, shape="soft"),
                                                 tone(NOTE["G5"], 0.5, decay=0.35, shape="soft"),
                                                 at=[0.0, 0.09, 0.18]))
    # Miss: a gentle low "boop" that bends down. Kind, not harsh: a child hears it a lot.
    write(os.path.join(out, "miss.wav"), mix(tone(NOTE["E4"], 0.32, decay=0.25, shape="soft", bend=-0.25, volume=0.7),
                                              tone(NOTE["C4"], 0.36, decay=0.3, shape="soft", bend=-0.2, volume=0.5),
                                              at=[0.0, 0.1]))
    # Splash: noise that opens then fades, with a few droplets.
    drops = [tone(rng.uniform(1200, 2200), 0.06, decay=0.04, bend=0.6, volume=0.25) for _ in range(4)]
    write(os.path.join(out, "splash.wav"), mix(noise(0.45, rng, cutoff=0.08, sweep=0.35, attack=0.02, decay=0.3),
                                                *drops, at=[0.0, 0.08, 0.14, 0.2, 0.27]))
    # Cast: a quick whoosh (noise sweeping up then down).
    write(os.path.join(out, "cast.wav"), noise(0.3, rng, cutoff=0.05, sweep=0.4, attack=0.12, decay=0.25, volume=0.6))
    # Medal / station passed: a short fanfare (C-E-G-C up, then a held chord).
    fan = mix(tone(NOTE["C5"], 0.2, decay=0.15, shape="soft"), tone(NOTE["E5"], 0.2, decay=0.15, shape="soft"),
              tone(NOTE["G5"], 0.2, decay=0.15, shape="soft"), tone(NOTE["C6"], 0.9, decay=0.7, shape="soft"),
              tone(NOTE["E5"], 0.9, decay=0.7, shape="soft", volume=0.5),
              tone(NOTE["G5"], 0.9, decay=0.7, shape="soft", volume=0.5),
              at=[0.0, 0.12, 0.24, 0.36, 0.36, 0.36])
    write(os.path.join(out, "fanfare.wav"), fan)
    # Talk: a tiny two-note "hello" when a villager opens a talk.
    write(os.path.join(out, "talk.wav"), mix(tone(NOTE["A5"], 0.09, decay=0.07, shape="soft", volume=0.5),
                                              tone(NOTE["D5"] * 1.5, 0.12, decay=0.1, shape="soft", volume=0.5),
                                              at=[0.0, 0.08]))

    # Waves: 8 s of slow swells of soft noise. The swell is a whole number of cycles over the
    # loop, and the last half second fades into the first, so the loop never clicks.
    seconds = 8.0
    n = int(seconds * RATE)
    y1 = y2 = 0.0
    raw = []
    for i in range(n + RATE // 2):
        t = i / RATE
        y1 += 0.03 * (rng.uniform(-1, 1) - y1)
        y2 += 0.15 * (rng.uniform(-1, 1) - y2)
        swell = 0.55 + 0.45 * math.sin(2 * math.pi * t * 2 / seconds) ** 2  # two swells per loop
        raw.append((y1 * 3.0 + y2 * 0.6 * swell) * swell)
    tail = RATE // 2
    waves = raw[:n]
    for i in range(tail):  # cross-fade the extra half second into the start
        k = i / tail
        waves[i] = waves[i] * k + raw[n + i] * (1 - k)
    write(os.path.join(out, "waves.wav"), waves)


if __name__ == "__main__":
    main()
