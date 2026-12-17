# Progress

_Last updated: 2026-12-17_

## Current milestone
**M1 — GP5 open and save.** S1.0 done. Next slice: **S1.1** (byte-level reading and writing), waiting for the user's go-ahead.

## Done
- Phases 1–3: interview, stack choice (AppKit + Swift package + XcodeGen), plan.md approved (draft 3).
- M0: git repo, engine package, empty app shell, scripts, trivial tests. Failing tests, warnings and bad formatting each make the checks fail (verified).
- `gp5-examples/` committed unchanged (sha256: soft-spot `2f1a463f…`, no-punctuation `8dfa3e84…`).
- S0.1: app screenshot mode + `scripts/app-screenshot.sh out/x.png [light|dark]`.
- S1.0 spike: PyGuitarPro 0.11 in `tools/pygp/.venv`; `scripts/pygp` (inventory, roundtrip, make-fixtures); `scripts/musescore-check.sh`; `Fixtures/generated/lyrics-thump.gp5`. Findings are in plan.md §4.

## Next
- S1.1: GP5 byte reader/writer primitives in `TabKit`, tests first (`ByteIOTests`).

## Open questions
- Chord names written as plain beat text (no-punctuation.gp5): treat as chord names? (plan.md Q8, settle in S4.3)
- MuseScore 4.7.8 shows GP5 chord names as plain text, not chord symbols: acceptable?
- More real .gp5 files with bends, grace notes, palm mute, tuplets, repeats/endings, lyrics would improve coverage.
- From plan.md: paper size (M7), M8 hit codes, shortcut map (S3.1), tuning-change behaviour (S3.8), lyrics rule (S4.4), playback scheduling (S5.0).

## Environment notes
- `xcodebuild` prints "CoreSimulator is out of date" warnings: an iOS-simulator component on this Mac is older than Xcode 27.2 expects. Harmless for macOS builds; the scripts hide it. Fixing it means installing system components (ask the user first).
- XcodeGen 2.46.0 is installed (latest is 2.49.1); 2.46.0 works.
- AppKit's `NSBitmapImageRep.colorAt` labels colours with the wrong colour space: read raw components from sRGB images, never `usingColorSpace(.sRGB)`.
- PyGuitarPro's `Fingering` has a hidden value `unknown` (-2) that doesn't show up when listing the enum; real fingers are 0–4.
- MuseScore's command-line converter crashes (segfault) on some broken files; `musescore-check.sh` still reports them as failures.
