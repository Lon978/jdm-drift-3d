#!/usr/bin/env python3
"""Generates the seamless engine and tire loops (needs numpy).

Both sounds are built in the frequency domain with a whole number of cycles per
loop, so the last sample flows into the first with no click.
"""
import os
import wave

import numpy as np

RATE = 22050
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")


def write(name, x, peak):
    x = x / np.max(np.abs(x)) * peak
    with wave.open(os.path.join(OUT, name), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes((x * 32767).astype("<i2").tobytes())


def band_noise(n, rng, center, width):
    """Periodic noise with a bell-shaped spectrum around `center` Hz."""
    freqs = np.fft.rfftfreq(n, 1.0 / RATE)
    shape = np.exp(-0.5 * ((freqs - center) / width) ** 2)
    spec = shape * np.exp(2j * np.pi * rng.random(len(freqs)))
    spec[0] = 0.0
    x = np.fft.irfft(spec, n)
    return x / np.std(x)


def engine(rng):
    n = RATE * 2
    t = np.arange(n) / RATE
    f0 = 55.0  # firing frequency; the game raises it with pitch_scale
    x = np.zeros(n)
    for h in range(1, 25):
        amp = 1.0 / h ** 1.15 * (1.5 if h in (2, 4) else 1.0)
        x += amp * np.sin(2 * np.pi * f0 * h * t + rng.random() * 2 * np.pi)
    for h, amp in ((0.5, 0.45), (1.5, 0.25)):  # uneven-cylinder rumble
        x += amp * np.sin(2 * np.pi * f0 * h * t)
    x /= np.std(x)
    x *= 1.0 + 0.12 * np.sin(2 * np.pi * 13.5 * t)
    x += 0.18 * band_noise(n, rng, 300.0, 180.0)
    return np.tanh(x * 0.8)


def tire(rng):
    n = RATE * 2
    t = np.arange(n) / RATE
    hiss = band_noise(n, rng, 1300.0, 420.0)
    squeal = band_noise(n, rng, 920.0, 28.0) + 0.5 * band_noise(n, rng, 1840.0, 45.0)
    wobble = 1.0 + 0.15 * np.sin(2 * np.pi * 3.0 * t) + 0.08 * np.sin(2 * np.pi * 7.5 * t)
    return np.tanh((0.55 * hiss + 0.75 * squeal) * wobble * 0.5)


if __name__ == "__main__":
    rng = np.random.default_rng(2027)
    write("engine_loop.wav", engine(rng), 0.6)
    write("tire_drift.wav", tire(rng), 0.5)
