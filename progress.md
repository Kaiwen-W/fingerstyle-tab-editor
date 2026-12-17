# Progress

_Last updated: 2026-12-17_

## Current milestone
**M2 — Show the tab.** S2.1 (app opens a file) is done. Next: **S2.2** (basic tab layout), a UI slice, so it starts with mockups of how the tab is drawn; waiting for the user.

## Done
- Phases 1–3: interview, stack choice (AppKit + Swift package + XcodeGen), plan.md approved (draft 3).
- M0: git repo, engine package, empty app shell, scripts, trivial tests. Failing tests, warnings and bad formatting each make the checks fail (verified).
- `gp5-examples/` committed unchanged (sha256: soft-spot `2f1a463f…`, no-punctuation `8dfa3e84…`).
- S0.1: app screenshot mode + `scripts/app-screenshot.sh out/x.png [light|dark]`.
- S1.0 spike: PyGuitarPro 0.11 in `tools/pygp/.venv`; `scripts/pygp` (inventory, roundtrip, make-fixtures); `scripts/musescore-check.sh`; `Fixtures/generated/lyrics-thump.gp5`. Findings are in plan.md §4.
- S1.1: `ByteReader`/`ByteWriter`/`CP1252`/`GP5Error` in `TabKit/GP5` (`ByteIOTests`).
- S1.2: song header read/write (`SongHeader`, `GP5HeaderCodec`) matches PyGuitarPro and reproduces header bytes exactly; `tabtool dump/json`, `scripts/compare.sh`, `scripts/pygp json/references/compare`, `Fixtures/reference/`.
- S1.3: bar headers + tracks (`Song`, `MeasureHeader`, `Track`, `GP5StructureCodec`); `GP5.read/write`; generated `structure.gp5`; dump lists tracks and bar events.
- S1.4: bars/voices/beats/notes incl. all techniques (`Measure`, `GP5MeasureCodec`); whole files reproduced byte for byte; ASCII tab in dump; PyGuitarPro tie-lookup bug patched in `tools/pygp` (no-punctuation bar 47).
- S1.5: every technique compared with PyGuitarPro (`ReferenceJSONNotes`); generated `techniques.gp5`/`techniques-500.gp5` (44 techniques); technique marks in the ASCII tab.
- S1.6: edited songs round-trip exactly; `tabtool roundtrip [--edit]`; `scripts/writer-check.sh` (PyGuitarPro MATCH + MuseScore opens edited files) runs in `check.sh`.
- S1.7: ~2,200 damaged-file cases never crash or hang; impossible counts refused before allocating; `Fixtures/broken/` errors are one readable line.
- Decided: chord-like beat text is shown as chord names, with an offer to convert it to real GP5 chords (S4.3). MuseScore showing chords as plain text is fine.
- S2.1: the app opens .gp5 files (File › Open, Open Recent, Finder) into a window with the sidebar (track picker, sections, summary) and the song header; broken files get the style-2 alert; starting without a file shows the Recent window. Engine `SongOverview`; app `TabDocument`, `TabDocumentController`, `DocumentWindowController`, sidebar/score views, `OpenFailure(+Alert)`, `RecentTabsWindowController`, `MainMenu`. `scripts/build-app.sh` (installs to ~/Applications); `scripts/app-screenshot.sh` takes a file or `--recent` files.

## Next
- S2.2 (UI): mockups of how the tab itself is drawn (fret numbers on six lines, bar lines, spacing, line breaks), then tests. Also arrives in S2.2: clicking a section jumps to it, and zoom.
- Your checks for S2.1 (I can't do these): double-click a .gp5 in Finder once the app is installed; File › Open Recent.

## Open questions
- More real .gp5 files with bends, grace notes, palm mute, tuplets, repeats/endings, lyrics would improve coverage.
- From plan.md: paper size (M7), M8 hit codes, shortcut map (S3.1), tuning-change behaviour (S3.8), lyrics rule (S4.4), playback scheduling (S5.0).

## Environment notes
- `xcodebuild` prints "CoreSimulator is out of date" warnings: an iOS-simulator component on this Mac is older than Xcode 27.2 expects. Harmless for macOS builds; the scripts hide it. Fixing it means installing system components (ask the user first).
- XcodeGen 2.46.0 is installed (latest is 2.49.1); 2.46.0 works.
- AppKit's `NSBitmapImageRep.colorAt` labels colours with the wrong colour space: read raw components from sRGB images, never `usingColorSpace(.sRGB)`.
- PyGuitarPro's `Fingering` has a hidden value `unknown` (-2) that doesn't show up when listing the enum; real fingers are 0–4.
- MuseScore's command-line converter crashes (segfault) on some broken files; `musescore-check.sh` still reports them as failures.
- AppKit hands document-open errors to `presentError` wrapped in its own error ("The document … could not be opened"); ours is the underlying error (`OpenFailure.find(in:)`).
- Alerts have a see-through background that is empty offscreen; alert screenshots paint the window colour behind them.
- A test that indexes into an empty list crashes the app-test host and `xcodebuild test` then hangs; use `try #require` before indexing.
