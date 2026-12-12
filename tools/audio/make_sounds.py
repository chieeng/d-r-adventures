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
    make_moves(out)
    make_jump(out)
    make_steps(out)
    make_runner(out)


def make_moves(out):
    """The big move buttons: one short, soft sound each, so a tap feels like the action.
    None is a rising or falling tune, so none sounds like the right or wrong answer
    (those come right after, from correct.wav and miss.wav). Its own seed, so the
    sounds above stay exactly as they were."""
    rng = random.Random(21)
    # ROLYO: a fishing reel winding, quick clicks that speed up.
    clicks, at, gap = [], [], 0.045
    t = 0.0
    for _ in range(7):
        clicks.append(mix(tone(rng.uniform(2300, 2600), 0.02, attack=0.001, decay=0.012, volume=0.5),
                          noise(0.015, rng, cutoff=0.6, attack=0.001, decay=0.008, volume=0.35)))
        at.append(t)
        t += gap
        gap *= 0.85
    write(os.path.join(out, "move_rolyo.wav"), mix(*clicks, at=at))
    # DAGIT: a quick swish of the rod and a tiny "tink" as the hook snaps.
    write(os.path.join(out, "move_dagit.wav"), mix(noise(0.16, rng, cutoff=0.05, sweep=0.6, attack=0.04, decay=0.1, volume=0.7),
                                                    tone(NOTE["E6"] * 1.5, 0.08, attack=0.002, decay=0.05, volume=0.25),
                                                    at=[0.0, 0.11]))
    # RAGASA: a dash, a soft whoosh of air with a light footstep.
    write(os.path.join(out, "move_ragasa.wav"), mix(noise(0.3, rng, cutoff=0.04, sweep=0.35, attack=0.08, decay=0.22, volume=0.7),
                                                     tone(150, 0.08, attack=0.002, decay=0.05, volume=0.5),
                                                     at=[0.0, 0.0]))
    # DAPA: dropping flat, a soft low thud and a short slide on the ground.
    write(os.path.join(out, "move_dapa.wav"), mix(tone(160, 0.18, attack=0.003, decay=0.12, shape="soft", volume=0.8),
                                                   noise(0.25, rng, cutoff=0.08, attack=0.03, decay=0.2, volume=0.4),
                                                   at=[0.0, 0.04]))
    # SARIWA: the fish set down in the tray, a woody "tok" with a soft shine.
    write(os.path.join(out, "move_sariwa.wav"), mix(tone(NOTE["G4"], 0.1, attack=0.002, decay=0.06, shape="soft", volume=0.6),
                                                     noise(0.03, rng, cutoff=0.4, attack=0.001, decay=0.015, volume=0.25),
                                                     tone(NOTE["C6"], 0.3, attack=0.004, decay=0.25, volume=0.12),
                                                     at=[0.0, 0.0, 0.03]))
    # IBALIK: the fish tossed back, a short toss whoosh and a small plop in the water.
    plop = tone(420, 0.09, attack=0.002, decay=0.07, bend=0.5, volume=0.45)
    write(os.path.join(out, "move_ibalik.wav"), mix(noise(0.18, rng, cutoff=0.05, sweep=0.3, attack=0.05, decay=0.12, volume=0.55),
                                                     plop,
                                                     noise(0.15, rng, cutoff=0.12, attack=0.005, decay=0.1, volume=0.3),
                                                     at=[0.0, 0.2, 0.21]))



def make_jump(out):
    """TALON: a light, playful hop up and a soft landing on sand or grass. Its own seed."""
    rng = random.Random(33)
    # Jump: a soft "boing" sliding up, with a little puff of air.
    write(os.path.join(out, "jump.wav"), mix(tone(NOTE["C5"], 0.2, attack=0.005, decay=0.16, shape="soft", bend=0.6, volume=0.55),
                                              noise(0.12, rng, cutoff=0.08, sweep=0.3, attack=0.02, decay=0.08, volume=0.3)))
    # Land: a soft low thump and a little scuff of sand.
    write(os.path.join(out, "land.wav"), mix(tone(170, 0.12, attack=0.002, decay=0.08, shape="soft", bend=-0.3, volume=0.7),
                                              noise(0.14, rng, cutoff=0.25, attack=0.005, decay=0.09, volume=0.35)))



def make_steps(out):
    """Soft footsteps, two of each so left and right feet differ: a hushed crunch on sand
    or grass, and a light hollow knock on the wooden dock. Its own seed."""
    rng = random.Random(44)
    for i, (cut, thump) in enumerate(((0.12, 140), (0.16, 155))):
        write(os.path.join(out, "step_sand_%d.wav" % (i + 1)),
              mix(noise(0.09, rng, cutoff=cut, attack=0.006, decay=0.06, volume=0.6),
                  tone(thump, 0.06, attack=0.003, decay=0.04, shape="soft", volume=0.35)))
    for i, (knock, ring) in enumerate(((260, 520), (235, 470))):
        write(os.path.join(out, "step_wood_%d.wav" % (i + 1)),
              mix(tone(knock, 0.09, attack=0.002, decay=0.06, shape="soft", volume=0.6),
                  tone(ring, 0.05, attack=0.001, decay=0.03, volume=0.2),
                  noise(0.02, rng, cutoff=0.5, attack=0.001, decay=0.01, volume=0.25)))


def swoosh(seconds, rng, f_from, f_to, q=2.5, attack=0.3, volume=1.0, peak_at=0.4):
    """Air rushing past: white noise through a resonant band-pass whose centre slides from
    `f_from` to `f_to` Hz. The loudness swells to its peak at `peak_at` (0..1) of the
    sound and dies away, like something flying by."""
    n = int(seconds * RATE)
    low = band = 0.0
    out = []
    for i in range(n):
        k = i / n
        f = f_from * (f_to / f_from) ** k  # slides evenly to the ear
        c = 2 * math.sin(math.pi * min(f, RATE / 6) / RATE)
        high = rng.uniform(-1, 1) - low - band / q
        band += c * high
        low += c * band
        env = (k / peak_at) ** 1.5 if k < peak_at else math.exp(-4.0 * (k - peak_at) / (1 - peak_at))
        out.append(band * env * volume * 0.6)
    return out


def spring(f_from, f_to, seconds, wobble=0.0, volume=1.0):
    """A springy "boing": a tone gliding from `f_from` to `f_to` Hz, with a quick
    wobble that dies away (`wobble` = how far it shakes, 0..1)."""
    n = int(seconds * RATE)
    phase = 0.0
    out = []
    for i in range(n):
        t = i / RATE
        k = i / n
        glide = 1 - (1 - k) ** 3  # fast at first, then settles
        f = f_from + (f_to - f_from) * glide
        f *= 1.0 + wobble * math.sin(2 * math.pi * 22 * t) * math.exp(-6 * t)
        phase += 2 * math.pi * f / RATE
        v = math.sin(phase) + 0.3 * math.sin(2 * phase) + 0.12 * math.sin(3 * phase)
        env = min(1.0, t / 0.004) * math.exp(-3.0 * t / seconds)
        out.append(v * env * volume)
    return out


def make_runner(out):
    """The Takbo runner (RunningScreen), lively like an endless runner: a quick whoosh
    each time the child swipes to another lane, a punchy springy leap over the stream
    (RAGASA) and a low sliding rush as the child drops flat under the log (DAPA).
    Our own sounds, made here. Its own seed, so every sound above stays the same."""
    rng = random.Random(55)
    # Lane swipe: a short airy whoosh rushing by, bright and quick.
    write(os.path.join(out, "run_swipe.wav"),
          mix(swoosh(0.22, rng, 700, 3200, q=2.0, peak_at=0.45, volume=0.9),
              swoosh(0.22, rng, 350, 1200, q=1.5, peak_at=0.45, volume=0.45)))
    # Leap: a tight kick off the ground, a springy boing shooting up and a rush of air.
    write(os.path.join(out, "run_jump.wav"),
          mix(tone(110, 0.07, attack=0.001, decay=0.045, shape="soft", bend=0.8, volume=0.9),
              noise(0.03, rng, cutoff=0.5, attack=0.001, decay=0.015, volume=0.4),
              spring(260, 900, 0.32, wobble=0.12, volume=0.5),
              swoosh(0.35, rng, 500, 2600, q=2.0, peak_at=0.35, volume=0.6),
              at=[0.0, 0.0, 0.015, 0.02]))
    # Dapa: a quick drop (a whoosh falling in pitch), a soft thud on the ground and a
    # short scrape of sliding on sand and grass.
    scrape = noise(0.38, rng, cutoff=0.3, attack=0.02, decay=0.3, volume=0.35, sweep=-0.2)
    write(os.path.join(out, "run_slide.wav"),
          mix(swoosh(0.2, rng, 2400, 500, q=2.0, peak_at=0.5, volume=0.75),
              tone(130, 0.14, attack=0.002, decay=0.09, shape="soft", bend=-0.3, volume=0.8),
              scrape,
              swoosh(0.4, rng, 900, 300, q=1.2, peak_at=0.15, volume=0.45),
              at=[0.0, 0.15, 0.16, 0.16]))


if __name__ == "__main__":
    main()
