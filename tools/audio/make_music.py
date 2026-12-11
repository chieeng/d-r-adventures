"""Make the calm background music and the island ambience (birds, waves) from code.

No recordings and no samples: every sound is built here from sine tones and shaped noise
with fixed seeds, so the files are our own work (no licence needed) and running it again
gives the same sound.

Run from the project folder (needs Python 3, numpy and ffmpeg on the PATH):
    pip install numpy
    python tools/audio/make_music.py assets/audio

It writes three OGG Vorbis loops (stereo, 32 000 Hz):
    music_calm.ogg   80 s, 72 bpm, soft pad + kalimba-like tune in C major pentatonic
    amb_waves.ogg    30 s, gentle waves rolling in on a beach
    amb_birds.ogg    41 s, songbirds and a far-off dove, sparse
Each loop is rendered "round": whatever spills past the end is added back to the start
(echo tails too), so the end joins the start with no click or gap. Godot loops them
(loop=true in each .ogg.import).
"""

import os
import subprocess
import sys
import tempfile
import wave

import numpy as np

RATE = 32000


# ---------------------------------------------------------------- helpers

def secs(n):
    return int(round(n * RATE))


def add_round(buf, sound, at, pan=0.0):
    """Adds a mono `sound` into the stereo loop `buf` at time `at` (s), wrapping round
    the end. `pan` -1 (left) .. 1 (right), equal-power."""
    left = np.cos((pan + 1) * np.pi / 4)
    right = np.sin((pan + 1) * np.pi / 4)
    n = buf.shape[0]
    idx = (secs(at) + np.arange(sound.shape[0])) % n
    np.add.at(buf[:, 0], idx, sound * left)
    np.add.at(buf[:, 1], idx, sound * right)


def echo_round(buf, delay, gain, taps=4, cross=True):
    """A soft echo on a looped buffer: copies rolled round by `delay`, each quieter, and
    swapped left/right when `cross` (a gentle ping-pong)."""
    out = buf.copy()
    layer = buf
    for _ in range(taps):
        layer = np.roll(layer, secs(delay), axis=0) * gain
        if cross:
            layer = layer[:, ::-1]
        out += layer
    return out


def room_round(buf, amount=0.25):
    """A small, cheap 'room': a handful of short rolled copies at odd delays."""
    out = buf.copy()
    for d, g in ((0.031, 0.5), (0.047, 0.42), (0.071, 0.35), (0.113, 0.28), (0.173, 0.2), (0.241, 0.14)):
        out += np.roll(buf[:, ::-1], secs(d), axis=0) * g * amount
    return out


def lowpass_round(x, cutoff_hz, slope=2):
    """Low-pass a looped signal in the frequency domain (round by nature)."""
    spec = np.fft.rfft(x, axis=0)
    f = np.fft.rfftfreq(x.shape[0], 1 / RATE)
    gain = 1.0 / (1.0 + (f / cutoff_hz) ** (2 * slope)) ** 0.5
    return np.fft.irfft(spec * gain[:, None] if x.ndim == 2 else spec * gain, n=x.shape[0], axis=0)


def highpass_round(x, cutoff_hz):
    """High-pass a looped signal in the frequency domain."""
    spec = np.fft.rfft(x, axis=0)
    f = np.fft.rfftfreq(x.shape[0], 1 / RATE)
    gain = 1.0 / np.sqrt(1.0 + (cutoff_hz / np.maximum(f, 1e-3)) ** 4)
    return np.fft.irfft(spec * gain[:, None], n=x.shape[0], axis=0)


def band_noise_round(n, rng, low_hz, high_hz, tilt=-0.5):
    """Looped noise with energy between low_hz and high_hz (soft edges), pink-ish tilt."""
    spec = rng.normal(size=n // 2 + 1) + 1j * rng.normal(size=n // 2 + 1)
    f = np.fft.rfftfreq(n, 1 / RATE)
    f[0] = 1.0
    shape = (f ** tilt) / np.sqrt(1 + (low_hz / f) ** 4) / np.sqrt(1 + (f / high_hz) ** 4)
    x = np.fft.irfft(spec * shape, n=n)
    return x / (np.max(np.abs(x)) + 1e-12)


def env_ad(n, attack, decay_to_5pct):
    t = np.arange(n) / RATE
    return np.minimum(1.0, t / max(attack, 1e-4)) * np.exp(-3.0 * t / decay_to_5pct)


def fade_edges(x, fade):
    k = min(secs(fade), x.shape[0] // 2)
    if k > 0:
        ramp = 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, k))
        x[:k] *= ramp
        x[-k:] *= ramp[::-1]
    return x


def hz(note):
    """'C4' -> Hz (A4 = 440)."""
    names = {"C": -9, "D": -7, "E": -5, "F": -4, "G": -2, "A": 0, "B": 2}
    semis = names[note[0]] + (12 * (int(note[-1]) - 4))
    if "#" in note:
        semis += 1
    if "b" in note[1:-1]:
        semis -= 1
    return 440.0 * 2 ** (semis / 12)


def write_ogg(path, stereo, quality):
    peak = np.max(np.abs(stereo))
    stereo = stereo * (0.89 / peak)  # about -1 dBFS at most
    pcm = (np.clip(stereo, -1, 1) * 32767).astype("<i2")
    with tempfile.TemporaryDirectory() as tmp:
        wav_path = os.path.join(tmp, "out.wav")
        with wave.open(wav_path, "wb") as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(pcm.tobytes())
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", wav_path, "-c:a", "libvorbis",
                        "-q:a", str(quality), "-map_metadata", "-1", path], check=True)
    rms = 20 * np.log10(np.sqrt(np.mean((pcm / 32767.0) ** 2)) + 1e-12)
    print("wrote %s  (%.1f s, %d KB, RMS %.1f dBFS)" % (path, stereo.shape[0] / RATE,
                                                      os.path.getsize(path) // 1024, rms))


# ---------------------------------------------------------------- music

BPM = 72
BEAT = 60.0 / BPM
BAR = 4 * BEAT

# Four chords, two bars each, played three times = 24 bars (80 s).
# Fmaj7 - C/E - Am7 - Gsus2: warm, no tension, no clear "end", so it loops well.
CHORDS = [
    ("F2", ["F3", "A3", "C4", "E4"]),
    ("E2", ["E3", "G3", "C4", "D4"]),
    ("A2", ["E3", "G3", "A3", "C4"]),
    ("G2", ["D3", "G3", "A3", "D4"]),
]
SCALE = ["E4", "G4", "A4", "C5", "D5", "E5", "G5", "A5", "C6"]  # C major pentatonic
CHORD_TONES = [{"C", "E", "A"}, {"C", "E", "G", "D"}, {"A", "C", "E", "G"}, {"G", "D", "A"}]


def pad_voice(freq, seconds, rng):
    n = secs(seconds)
    t = np.arange(n) / RATE
    v = np.zeros(n)
    for detune in (-0.0018, 0.0, 0.0021):
        ph = rng.uniform(0, 2 * np.pi)
        v += np.sin(2 * np.pi * freq * (1 + detune) * t + ph)
        v += 0.12 * np.sin(4 * np.pi * freq * (1 + detune) * t + ph)
    # slow swell in and out (no edges), with a tiny breathing tremolo
    env = np.sin(np.pi * np.clip(t / seconds, 0, 1)) ** 1.5
    env *= 1 + 0.08 * np.sin(2 * np.pi * 0.23 * t + rng.uniform(0, 6))
    return v * env / 3


def kalimba(freq, seconds=2.4):
    """A soft plucked tone: a sine with a quick, quiet overtone (like a kalimba tine)."""
    n = secs(seconds)
    t = np.arange(n) / RATE
    body = np.sin(2 * np.pi * freq * t) * env_ad(n, 0.006, seconds)
    tine = 0.18 * np.sin(2 * np.pi * freq * 5.4 * t) * env_ad(n, 0.002, 0.18)
    knock = 0.1 * np.sin(2 * np.pi * freq * 2.0 * t) * env_ad(n, 0.003, 0.5)
    return body + tine + knock


def soft_bass(freq, seconds):
    n = secs(seconds)
    t = np.arange(n) / RATE
    v = np.sin(2 * np.pi * freq * t) + 0.15 * np.sin(4 * np.pi * freq * t)
    env = np.minimum(1, t / 0.08) * np.exp(-1.2 * t / seconds)
    return v * env


def make_music(path):
    rng = np.random.default_rng(2026)
    bars = 24
    n = secs(bars * BAR)
    pad = np.zeros((n, 2))
    lead = np.zeros((n, 2))
    low = np.zeros((n, 2))

    for bar in range(0, bars, 2):
        root, voicing = CHORDS[(bar // 2) % 4]
        start = bar * BAR
        for k, note in enumerate(voicing):
            # each chord swells over 2 bars + 1 beat so it overlaps the next (no gaps)
            add_round(pad, pad_voice(hz(note), 2 * BAR + 1.5 * BEAT, rng) * 0.15,
                      start - 0.75 * BEAT, pan=(k - 1.5) * 0.35)
        add_round(low, soft_bass(hz(root), 2 * BAR) * 0.11, start, pan=0.0)
        add_round(low, soft_bass(hz(root), BAR) * 0.06, start + BAR + 2 * BEAT, pan=0.0)

    # The tune: 4-bar phrases. Phrase 1, 3 and 5 sing; 2, 4 and 6 answer more quietly
    # and sparsely, so the piece breathes. Notes walk the pentatonic scale in small steps.
    rhythms = [
        [0, 1, 1.5, 2.5],            # bar 1 of a phrase (beats)
        [0, 1.5, 3],
        [0, 1, 2, 2.5],
        [0],                         # bar 4: one long note, then rest
    ]
    pos = 4  # index into SCALE (D5)
    for bar in range(bars):
        phrase, in_phrase = divmod(bar, 4)
        answer = phrase % 2 == 1
        chord = CHORD_TONES[(bar // 2) % 4]
        beats = rhythms[in_phrase]
        if answer:
            beats = [b for b in beats if b in (0, 1.5, 2.5)][:2]
        for b in beats:
            step = int(rng.choice([-2, -1, -1, 0, 1, 1, 2]))
            pos = int(np.clip(pos + step, 1, len(SCALE) - 2))
            if b == 0:  # strong beat: land on a note of the chord
                for d in (0, 1, -1, 2, -2):
                    p = int(np.clip(pos + d, 0, len(SCALE) - 1))
                    if SCALE[p][0] in chord:
                        pos = p
                        break
            freq = hz(SCALE[pos]) * (0.5 if answer else 1.0)
            vel = (0.55 if answer else 0.8) * rng.uniform(0.85, 1.0) * (1.0 if b == 0 else 0.8)
            when = bar * BAR + b * BEAT + rng.uniform(-0.012, 0.012)  # a human touch
            add_round(lead, kalimba(freq, 3.2 if in_phrase == 3 else 2.4) * vel * 0.5, when,
                      pan=rng.uniform(-0.35, 0.35))

    # A few high "sparkle" bells, very quiet, once every 4 bars
    for bar in range(2, bars, 4):
        note = ["E5", "G5", "A5", "D5"][(bar // 4) % 4]
        add_round(lead, kalimba(hz(note) * 2, 2.0) * 0.1, bar * BAR + 3 * BEAT, pan=0.6 if bar % 8 else -0.6)

    lead = echo_round(lead, BEAT * 0.75, 0.28, taps=3)
    mixdown = room_round(pad * 1.0 + lead + low, amount=0.3)
    mixdown = lowpass_round(mixdown, 6500)  # nothing sharp or hissy
    mixdown = highpass_round(mixdown, 70)  # phone speakers cannot play deep bass anyway
    write_ogg(path, mixdown, quality=2)


# ---------------------------------------------------------------- ambience: waves

def make_waves(path):
    rng = np.random.default_rng(11)
    seconds = 30.0
    n = secs(seconds)
    t = np.arange(n) / RATE
    out = np.zeros((n, 2))
    # Wave swells: whole numbers of cycles in 30 s so the loop is seamless.
    # Sharper rise as a wave rolls in, long wash back out.
    swell = np.zeros(n)
    for cycles, weight, phase in ((4, 1.0, 0.3), (5, 0.55, 2.1), (3, 0.35, 4.0)):
        s = 0.5 + 0.5 * np.sin(2 * np.pi * cycles * t / seconds + phase)
        swell += weight * s ** 3
    swell /= swell.max()
    for ch in range(2):
        rumble = band_noise_round(n, rng, 40, 380, tilt=-0.4)
        wash = band_noise_round(n, rng, 500, 3800, tilt=-0.6)
        foam = band_noise_round(n, rng, 2500, 7000, tilt=-0.5)
        lag = np.roll(swell, secs(0.35 + 0.12 * ch))   # the wash follows the swell a little
        later = np.roll(swell, secs(0.9 + 0.1 * ch))
        out[:, ch] = (0.4 * rumble * (0.35 + 0.65 * swell)
                      + 0.45 * wash * (0.12 + 0.88 * lag ** 1.4)
                      + 0.08 * foam * later ** 2)
    write_ogg(path, out, quality=1)


# ---------------------------------------------------------------- ambience: birds

def tweet(rng):
    """A quick rising 'tweet', two to four in a row."""
    parts = []
    f0 = rng.uniform(2600, 3400)
    for _ in range(int(rng.integers(2, 5))):
        n = secs(rng.uniform(0.05, 0.08))
        t = np.arange(n) / RATE
        f = f0 * (1 + 0.45 * (t / t[-1]) ** 0.7)
        ph = 2 * np.pi * np.cumsum(f) / RATE
        env = np.sin(np.pi * t / t[-1]) ** 2
        parts.append(np.sin(ph) * env)
        parts.append(np.zeros(secs(rng.uniform(0.06, 0.11))))
    return np.concatenate(parts)


def trill(rng):
    """A short warble: a tone wobbling fast in pitch."""
    n = secs(rng.uniform(0.45, 0.8))
    t = np.arange(n) / RATE
    f = rng.uniform(3200, 4200) + rng.uniform(250, 420) * np.sin(2 * np.pi * rng.uniform(18, 28) * t)
    env = np.sin(np.pi * t / t[-1]) ** 1.5 * (0.6 + 0.4 * np.sin(2 * np.pi * 7 * t) ** 2)
    return np.sin(2 * np.pi * np.cumsum(f) / RATE) * env


def whistle(rng):
    """A clear two-note whistle sliding up (a bulbul-like call)."""
    parts = []
    for a, b, dur in ((1.0, 1.0, 0.22), (1.25, 1.33, 0.3)):
        n = secs(dur)
        t = np.arange(n) / RATE
        base = rng.uniform(1900, 2300)
        f = base * (a + (b - a) * t / t[-1])
        env = np.sin(np.pi * t / t[-1]) ** 1.2
        parts.append(np.sin(2 * np.pi * np.cumsum(f) / RATE) * env)
        parts.append(np.zeros(secs(0.05)))
    return np.concatenate(parts)


def dove(rng):
    """A far-off dove: three low, soft 'hoo' sounds (the quiet humming under the birds)."""
    parts = []
    base = rng.uniform(430, 520)
    for dur, bend in ((0.45, -0.05), (0.32, -0.03), (0.6, -0.08)):
        n = secs(dur)
        t = np.arange(n) / RATE
        f = base * (1 + bend * t / t[-1])
        env = np.sin(np.pi * t / t[-1]) ** 2
        v = np.sin(2 * np.pi * np.cumsum(f) / RATE) + 0.2 * np.sin(4 * np.pi * np.cumsum(f) / RATE)
        parts.append(v * env)
        parts.append(np.zeros(secs(0.18)))
    return np.concatenate(parts)


def make_birds(path):
    rng = np.random.default_rng(5)
    seconds = 41.0  # not a multiple of the waves' 30 s, so the two never line up the same
    n = secs(seconds)
    out = np.zeros((n, 2))
    calls = [(tweet, 0.55), (trill, 0.35), (whistle, 0.45)]
    when = 0.7
    while when < seconds - 0.5:
        call, gain = calls[int(rng.integers(0, len(calls)))]
        pan = rng.uniform(-0.8, 0.8)
        far = rng.uniform(0.5, 1.0)  # some birds nearer than others
        sound = call(rng) * gain * far
        add_round(out, sound, when, pan)
        if rng.random() < 0.35:  # another bird answers
            add_round(out, call(rng) * gain * far * 0.6, when + rng.uniform(0.6, 1.2), -pan)
        when += rng.uniform(1.6, 4.2)
    for at in (6.0, 23.5, 35.0):
        add_round(out, dove(rng) * 0.1, at, rng.uniform(-0.5, 0.5))
    out = room_round(out, amount=0.35)
    out = lowpass_round(out, 7500)
    write_ogg(path, out, quality=1)


def main():
    folder = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "assets/audio")
    os.makedirs(folder, exist_ok=True)
    make_music(os.path.join(folder, "music_calm.ogg"))
    make_waves(os.path.join(folder, "amb_waves.ogg"))
    make_birds(os.path.join(folder, "amb_birds.ogg"))


if __name__ == "__main__":
    main()
