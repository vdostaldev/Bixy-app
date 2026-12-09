#!/usr/bin/env python3
"""Generates the bundled sounds: a soft two-note chime and a silent loop.
Usage: python3 tools/make_sounds.py   (needs numpy)"""
import os, wave
import numpy as np

OUT = os.path.join(os.path.dirname(__file__), "..", "SlouchAlert", "Resources", "Sounds")
SR = 44100


def write(path, samples):
    data = (np.clip(samples, -1, 1) * 32767).astype("<i2").tobytes()
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data)


def bell(freq, dur, start, total):
    t = np.arange(int(total * SR)) / SR - start
    on = t >= 0
    t = np.where(on, t, 0)
    env = np.where(on, (1 - np.exp(-t * 90)) * np.exp(-t * 3.2 / dur), 0)
    tone = (np.sin(2 * np.pi * freq * t)
            + 0.28 * np.sin(2 * np.pi * freq * 2.0 * t) * np.exp(-t * 4)
            + 0.08 * np.sin(2 * np.pi * freq * 3.01 * t) * np.exp(-t * 7))
    return env * tone


def main():
    os.makedirs(OUT, exist_ok=True)
    total = 1.6
    s = bell(659.25, 1.2, 0.0, total) + 0.8 * bell(987.77, 1.3, 0.16, total)  # E5 then B5
    s *= 0.35 / np.max(np.abs(s))
    fade = np.linspace(1, 0, int(0.15 * SR))
    s[-len(fade):] *= fade
    write(os.path.join(OUT, "chime.wav"), s)
    write(os.path.join(OUT, "silence.wav"), np.zeros(SR))


if __name__ == "__main__":
    main()
