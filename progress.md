# Progress

_Last updated: 2026-12-17_

## Current milestone
**M1 — GP5 open and save.** Next slice: **S1.0** (spike: what's in your files). Approved, including the PyGuitarPro install.

## Done
- Phases 1–3: interview, stack choice (AppKit + Swift package + XcodeGen), plan.md approved (draft 3).
- M0: git repo, engine package, empty app shell, scripts, trivial tests. Failing tests, warnings and bad formatting each make the checks fail (verified).
- `gp5-examples/` committed unchanged (sha256: soft-spot `2f1a463f…`, no-punctuation `8dfa3e84…`).
- S0.1: app screenshot mode + `scripts/app-screenshot.sh out/x.png [light|dark]` (12 app tests).

## Next
- S1.0: create `tools/pygp/.venv` (git-ignored), install PyGuitarPro 0.11, inventory the two files, check MuseScore with lyrics, `(T)` text and a chord name.

## Open questions
- From plan.md: paper size (M7), M8 hit codes, shortcut map (S3.1), tuning-change behaviour (S3.8), lyrics rule (S4.4), playback scheduling (S5.0).

## Environment notes
- `xcodebuild` prints "CoreSimulator is out of date" warnings: an iOS-simulator component on this Mac is older than Xcode 27.2 expects. Harmless for macOS builds; the scripts hide it. Fixing it means installing system components (ask the user first).
- XcodeGen 2.46.0 is installed (latest is 2.49.1); 2.46.0 works.
- AppKit's `NSBitmapImageRep.colorAt` labels colours with the wrong colour space: read raw components from sRGB images, never `usingColorSpace(.sRGB)`.
