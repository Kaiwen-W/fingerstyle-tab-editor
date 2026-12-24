#!/usr/bin/env python3
"""Stand-in recordings of a knock, a golpe and a nail snare (S8.3, choice 4b), four takes of each,
made by altering the user's own thumps and slaps. Never replaces a file: real recordings can take
their place under the same names (knock1.wav ... nail-snare4.wav, 44.1 kHz, mono, 16-bit).

usage: scripts/make-stand-in-hits.py [folder]     (default: SoundBanks/My-guitar-hits)
"""

import array
import cmath
import math
import pathlib
import sys
import wave

RATE = 44_100


def read(path):
    with wave.open(str(path)) as file:
        assert (file.getframerate(), file.getnchannels(), file.getsampwidth()) == (RATE, 1, 2), path
        return [s / 32768 for s in array.array("h", file.readframes(file.getnframes()))]


def write(path, samples):
    scale = 0.7 * 32767 / max(abs(s) for s in samples)
    with open(path, "xb") as out, wave.open(out, "wb") as file:  # "x": fails if it exists
        file.setparams((1, 2, RATE, 0, "NONE", ""))
        file.writeframes(array.array("h", [round(s * scale) for s in samples]).tobytes())


def fourier(x):
    if len(x) == 1:
        return x
    half = len(x) // 2
    even, odd = fourier(x[::2]), fourier(x[1::2])
    turned = [cmath.exp(-1j * math.pi * k / half) * odd[k] for k in range(half)]
    return [e + t for e, t in zip(even, turned)] + [e - t for e, t in zip(even, turned)]


def band(samples, low, high):
    """Only what is between two pitches, in Hz."""
    size = 2 ** math.ceil(math.log2(2 * len(samples)))
    spectrum = fourier([complex(s) for s in samples] + [0j] * (size - len(samples)))
    for k in range(size):
        pitch = min(k, size - k) * RATE / size
        spectrum[k] /= math.sqrt(1 + (low / max(pitch, 1)) ** 6) * math.sqrt(1 + (pitch / high) ** 6)
    back = fourier([s.conjugate() for s in spectrum])
    return [s.real / size for s in back[: len(samples)]]


def higher(samples, times):
    count = math.ceil((len(samples) - 1) / times)
    places = [k * times for k in range(count)]
    return [
        samples[int(p)] + (p - int(p)) * (samples[int(p) + 1] - samples[int(p)]) for p in places
    ]


def dying(samples, seconds):
    return [s * math.exp(-k / RATE / seconds) for k, s in enumerate(samples)]


def added(a, b, share):
    size = max(len(a), len(b))
    a, b = a + [0.0] * (size - len(a)), b + [0.0] * (size - len(b))
    return [x + share * y for x, y in zip(a, b)]


def main():
    default = pathlib.Path(__file__).resolve().parent.parent / "SoundBanks/My-guitar-hits"
    folder = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else default
    names = [f"{kind}{take}.wav" for kind in ("knock", "golpe", "nail-snare") for take in range(1, 5)]
    there = [name for name in names if (folder / name).exists()]
    if there:
        sys.exit(f"error: already there, nothing was written: {', '.join(there)}")
    for take in range(1, 5):
        thump, slap = read(folder / f"thump{take}.wav"), read(folder / f"slap{take}.wav")
        write(folder / f"knock{take}.wav", dying(band(higher(thump, 2.0), 180, 3500), 0.07))
        tap = dying(band(higher(thump, 3.0), 350, 6000), 0.035)
        click = dying(band(slap, 2500, 12_000), 0.012)
        write(folder / f"golpe{take}.wav", added(tap, click, 0.35))
        write(
            folder / f"nail-snare{take}.wav",
            dying(band(higher(slap, 1.35), 2200, 14_000), 0.09))
    print(f"wrote {len(names)} recordings to {folder}")


main()
