#!/usr/bin/env python3
"""Synthesises sounds for the cat pack. Pure Python, no dependencies.

Run (on the server or a Mac):  python3 tools/make_sounds.py
Writes WAV files into Resources/Sounds/cat/.

Everything here is synthesised from scratch — our own, licence-clean.
"""
import math
import os
import random
import struct
import wave

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "Resources", "Sounds", "cat")


def write_wav(name, samples):
    """16-bit mono WAV with soft limiting and click-free edges."""
    fade = int(0.01 * SR)  # 10 ms
    n = len(samples)
    out = []
    for i, s in enumerate(samples):
        if i < fade:
            s *= i / fade
        if i > n - fade:
            s *= (n - i) / fade
        s = math.tanh(s)  # soft clipper instead of a hard cut
        out.append(struct.pack("<h", int(s * 32000)))
    path = os.path.join(OUT, name)
    with wave.open(path, "w") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(out))
    print(f"  {name:24s} {n / SR:4.2f}s")


def env(t, dur, attack, release):
    """Envelope: attack and decay, in seconds."""
    if t < attack:
        return t / attack
    if t > dur - release:
        return max(0.0, (dur - t) / release)
    return 1.0


def meow(dur, f_start, f_peak, f_end, breathy=0.06, vib_hz=6.0, vib_depth=0.03):
    """Meow: pitch contour up then down, three harmonics, vibrato, a little breath."""
    n = int(dur * SR)
    peak_at = 0.35 * dur
    samples = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        if t < peak_at:
            f = f_start + (f_peak - f_start) * (t / peak_at)
        else:
            f = f_peak + (f_end - f_peak) * ((t - peak_at) / (dur - peak_at))
        f *= 1.0 + vib_depth * math.sin(2 * math.pi * vib_hz * t)
        phase += 2 * math.pi * f / SR
        s = (math.sin(phase)
             + 0.45 * math.sin(2 * phase)
             + 0.20 * math.sin(3 * phase))
        s += breathy * (random.random() * 2 - 1)
        samples.append(0.55 * s * env(t, dur, 0.05, 0.18))
    return samples


def purr(dur=2.4):
    """Purr: a low 45–90 Hz rumble modulated by ~25 Hz pulses, with a
    breathing wave on top. The pulse rate matches a real cat."""
    n = int(dur * SR)
    samples = []
    for i in range(n):
        t = i / SR
        pulse = 0.5 * (1 + math.sin(2 * math.pi * 25 * t))   # 25 Hz pulses
        pulse = pulse ** 1.6                                  # sharpen them
        rumble = (math.sin(2 * math.pi * 48 * t)
                  + 0.6 * math.sin(2 * math.pi * 72 * t + 1.0)
                  + 0.35 * math.sin(2 * math.pi * 96 * t + 2.1))
        breath = 0.75 + 0.25 * math.sin(2 * math.pi * 0.45 * t)  # in and out
        noise = 0.05 * (random.random() * 2 - 1)
        samples.append(0.5 * breath * pulse * (rumble * 0.33 + noise)
                       * env(t, dur, 0.15, 0.3))
    return samples


def hiss(dur=0.55):
    """Hiss: bright noise with a fast attack and decay."""
    samples = []
    prev = 0.0
    for i in range(int(dur * SR)):
        t = i / SR
        raw = random.random() * 2 - 1
        bright = raw - prev  # thin out the lows, keep the hissy top
        prev = raw
        shape = math.exp(-3.5 * t) if t > 0.06 else t / 0.06
        samples.append(0.8 * bright * shape)
    return samples


def chirp(dur=0.22, f0=650, f1=950):
    """A short "mrp?" — a surprised chirp for a light slap."""
    n = int(dur * SR)
    samples = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        f = f0 + (f1 - f0) * (t / dur)
        phase += 2 * math.pi * f / SR
        s = math.sin(phase) + 0.3 * math.sin(2 * phase)
        samples.append(0.5 * s * env(t, dur, 0.02, 0.08))
    return samples


def trill(notes, note_dur=0.14, gap=0.03):
    """Quick notes in a row: a welcoming trill when the charger goes in."""
    samples = []
    for f in notes:
        n = int(note_dur * SR)
        phase = 0.0
        for i in range(n):
            t = i / SR
            fr = f * (1.0 + 0.02 * math.sin(2 * math.pi * 9 * t))
            phase += 2 * math.pi * fr / SR
            s = math.sin(phase) + 0.35 * math.sin(2 * phase)
            samples.append(0.5 * s * env(t, note_dur, 0.02, 0.05))
        samples.extend([0.0] * int(gap * SR))
    return samples


def main():
    os.makedirs(OUT, exist_ok=True)
    random.seed(7)  # reproducible: the same files on every run
    print("Synthesising the cat pack:")
    write_wav("lidOpen.wav", meow(0.65, 380, 720, 480))          # bright meow
    write_wav("lidClose.wav", meow(0.85, 560, 620, 300))         # sad, downward meow
    write_wav("lidMove.wav", purr())                              # purr
    write_wav("slapSoft.wav", chirp())                            # surprised chirp
    write_wav("slapHard.wav", hiss())                             # hiss
    write_wav("powerConnected.wav", trill([520, 660, 780]))       # happy trill
    write_wav("powerDisconnected.wav", trill([660, 520, 410]))    # downward trill
    print("Done.")


if __name__ == "__main__":
    main()
