#!/usr/bin/env python3
"""Generates the bundled sounds, all in one "glass" style:

  chime.wav           slouch alert: a clear high ding, then a fifth below
  chime_urgent.wav    third reminder in a row: two quick rising triplets, brighter
  sfx_tick.wav        calibration hold, once per second (very soft)
  sfx_calibrated.wav  baseline saved: two quick notes going up
  sfx_start.wav       session started: soft rising pair
  sfx_stop.wav        session stopped: soft falling pair
  sfx_break_start.wav break started: one low, gentle note
  sfx_break_end.wav   break over: two light notes
  silence.wav         1 s of silence, looped to keep the app running in the background

Usage: python3 tools/make_sounds.py   (needs numpy)"""
import os, wave
import numpy as np

OUT = os.path.join(os.path.dirname(__file__), "..", "Bixy", "Resources", "Sounds")
SR = 44100
rng = np.random.default_rng(7)  # fixed seed: the reverb tail is the same on every run


def write(name, samples):
    data = (np.clip(samples, -1, 1) * 32767).astype("<i2").tobytes()
    with wave.open(os.path.join(OUT, name), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data)


def glass(freq, dur=1.6, decay=1.0):
    """Struck glass: a few inharmonic partials with a soft mallet attack."""
    t = np.arange(int(dur * SR)) / SR
    s = np.zeros_like(t)
    for ratio, amp, rate in [(1, 1.0, 2.2), (2.76, 0.32, 5), (5.4, 0.12, 9), (8.9, 0.05, 14)]:
        s += amp * np.sin(2 * np.pi * freq * ratio * t) * np.exp(-t * rate * decay)
    return s * (1 - np.exp(-t * 1500))


def at(sig, start, total):
    out = np.zeros(int(total * SR))
    i = int(start * SR)
    n = min(len(sig), len(out) - i)
    out[i:i + n] += sig[:n]
    return out


def reverb(x, size=1.4, wet=0.22, pre=0.012):
    """Convolution with decaying, darkened noise: a soft small-room tail."""
    n = int(size * SR)
    t = np.arange(n) / SR
    ir = rng.standard_normal(n) * np.exp(-t * 6.5 / size)
    ir = np.convolve(ir, np.ones(12) / 12, mode="same")
    ir = np.concatenate([np.zeros(int(pre * SR)), ir])
    ir /= np.sqrt(np.sum(ir ** 2))
    tail = np.convolve(x, ir)
    dry = np.concatenate([x, np.zeros(len(tail) - len(x))])
    return dry * (1 - wet) + tail * wet * 0.9


def finish(x, peak, fade=0.2):
    x = x / np.max(np.abs(x)) * peak
    f = min(int(fade * SR), len(x) // 2)
    x[-f:] *= np.linspace(1, 0, f) ** 2
    nz = np.nonzero(np.abs(x) > 1e-4)[0]
    return x[: nz[-1] + 1]


def main():
    os.makedirs(OUT, exist_ok=True)
    E6, A5, B5, E5, Cs6, Fs6 = 1318.5, 880.0, 987.77, 659.25, 1108.73, 1479.98

    # Peaks: the alert is the loudest; effects sit well below it.
    alert = at(glass(E6, 2.0), 0, 2.0) + 0.7 * at(glass(A5, 2.0), 0.12, 2.0)
    write("chime.wav", finish(reverb(alert), 0.5, 0.25))

    tick = glass(Fs6, 0.25, decay=6)
    write("sfx_tick.wav", finish(reverb(tick, size=0.5, wet=0.15), 0.12, 0.05))

    calibrated = at(glass(B5, 1.2, 1.3), 0, 1.3) + 0.9 * at(glass(E6, 1.2, 1.3), 0.09, 1.3)
    write("sfx_calibrated.wav", finish(reverb(calibrated), 0.32))

    start = at(glass(A5, 1.0, 1.6), 0, 1.1) + 0.85 * at(glass(Cs6, 1.0, 1.6), 0.1, 1.1)
    write("sfx_start.wav", finish(reverb(start), 0.26))

    stop = at(glass(Cs6, 1.0, 1.6), 0, 1.1) + 0.85 * at(glass(A5, 1.0, 1.6), 0.1, 1.1)
    write("sfx_stop.wav", finish(reverb(stop), 0.24))

    write("sfx_break_start.wav", finish(reverb(glass(E5, 1.4, 1.2)), 0.22))

    brk_end = at(glass(B5, 0.9, 1.8), 0, 1.0) + 0.8 * at(glass(B5, 0.9, 1.8), 0.13, 1.0)
    write("sfx_break_end.wav", finish(reverb(brk_end), 0.24))

    # Urgent: same glass, but two quick rising triplets an octave up, louder.
    A6, Cs7, E7 = 1760.0, 2217.46, 2637.02
    urgent = np.zeros(int(1.9 * SR))
    for offset in (0.0, 0.55):
        for k, (f, a) in enumerate([(A6, 0.8), (Cs7, 0.85), (E7, 1.0)]):
            urgent += a * at(glass(f, 1.3, 1.6), offset + k * 0.085, 1.9)
    urgent += 0.5 * at(glass(A5, 1.9, 1.0), 0.0, 1.9)  # low body under the strikes
    write("chime_urgent.wav", finish(reverb(urgent), 0.62, 0.25))

    write("silence.wav", np.zeros(SR))


if __name__ == "__main__":
    main()
