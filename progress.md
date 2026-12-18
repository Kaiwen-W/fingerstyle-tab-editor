# Progress

_Last updated: 2026-12-17_

## Current milestone
**M2 — Show the tab.** S2.1, S2.2 (basic tab layout), S2.3 (rhythm in three styles; S2.4 folded in), S2.5 (bar-level marks, option A) and S2.5a (the reference's look, plus an opaque toolbar) are done. Next is S2.6 (techniques I), which starts with mockups; ask before starting it.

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

- S2.2 (snapshots `basic`, `basic-dark` approved by the user 2026-12-17): engine library `TabRender` (`TabStyle`, `BarSpacing`, `TabLayout`, `TabDrawing`, `TabImage`, `TabFonts`); `tabtool render`; `scripts/review.sh` + our own snapshot helper (`Tests/TabKitTests/Support/Snapshot.swift`); app `ScoreView` (scrolling page: header + tab), zoom (toolbar, View menu, pinch), section jumps with a highlight, sidebar follows the scroll; `--zoom`/`--jump` screenshot options.

- S2.3 (snapshots `rhythm-under`, `rhythm-split`, `rhythm-numbers`, `rhythm-split-busy`, `rhythm-tuplets` approved by the user 2026-12-17): Bravura 1.482 in `TabRender/Resources` (OFL licence beside it); `RhythmStyle` (A under the tab, B voice 1 above / voice 2 below, C stems on the numbers); `RhythmLayout.swift` (stems, beams by the file's grouping, flags, dots, rests, tuplets, tie arcs, circles); drawing with Bravura glyphs; `tabtool render --rhythm`; app: toolbar switch + View › Rhythm (⌘1–⌘3), `RhythmSetting` remembered in the app's preferences (default B), `--rhythm` screenshot option.

- S2.5 (11 snapshots approved by the user 2026-12-18; keeps the 3 + 2 line split): option A from the mockups (canvas "Tab Editor S2.5 mockups"). Engine `BarMarks.swift` (`TabLayout.Marks`), `BarMarkLayout.swift` (bar plans, room, rows, placement), drawing in `TabDrawing.drawMarks` (Bravura time-signature digits, Segno/Coda, tempo note; swing sign drawn by hand); `BarSpacing.reserve`; `SongOverview.key`/`keyName`; app header shows the key.

- S2.5a (11 snapshots approved by the user 2026-12-18): look A from the canvas "Tab Editor tab style mockups". `TabFonts` uses Arial (fret numbers, string names) and Times New Roman (bar numbers, bold section names without a box, marks), both built into macOS; `TabColors` black lines (light) / near-white (dark); strings ½ pt drawn on whole pixels; stems 0.8, beams 2.4; time signatures at 0.67 × tab height; app tab colours use the text colour for strings and bar lines. Tests: `TabStyleTests`. The toolbar is opaque: `ScoreViewController` puts the scroll view below the window's safe area (no content insets) inside `PageBackgroundView`, which paints the page colour behind the toolbar and a separator line along its bottom edge (`theTabStopsBelowTheToolbar`).

## Next
- S2.6 (techniques I: hammer/pull, slides, bends, vibrato, dead and ghost notes, accents, staccato, harmonics, grace notes): mockups first, in the reference's style.
- Your checks for S2.1 (I can't do these): double-click a .gp5 in Finder once the app is installed (`scripts/build-app.sh`, needs your OK); File › Open Recent.
- Your checks for S2.2: pinch-zoom and ⌘+/⌘−/⌘0 in the real app; the glide when jumping.
- Your checks for S2.3: the toolbar switch and ⌘1–⌘3 in the real app, and that the style is still chosen after quitting and reopening (needs `scripts/build-app.sh` again, with your OK).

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
- New York (the Mac's serif) can't be requested by name; `TabFonts` loads it from `/System/Library/Fonts/NewYork.ttf` (0.2 ms), falling back to Iowan Old Style.
- A momentary `NSSegmentedControl` ignores `selectedSegment` set in code (reads back -1): tests call the click handler with a segment number instead.
- AppKit's source-list selection highlight is a material that renders solid black in window pictures; the sidebar draws its own grey selection (`SectionRowView`).
- The toolbar's blur over scrolled content doesn't render in window pictures; since S2.5a the tab no longer scrolls under the toolbar at all (opaque strip).
- A view controller's root view built with constraints needs a starting frame (`NSView(frame:)`), or the split view can give its column 1 pt of width.
- `NSBox` separators draw their line 1 pt above their frame; draw such lines yourself for exact placement.
- Filling a rectangle in Core Graphics clears the path being built: stroke lines before `fill(_:)` calls (S2.5 repeat signs lost their thin lines).
- Bravura's time-signature digits (U+E080…) are centred on the baseline, each two staff spaces (half the font size) tall; the tab uses size = 0.67 × tab height (S2.5a).
- Arial and Times New Roman come with macOS (`/System/Library/Fonts/Supplemental`); `TabFonts` asks for them by PostScript name and falls back to Helvetica and Times.
- `references/notation-reference.pdf` (the user's style reference) is not in git; render its pages with CoreGraphics (`CGPDFDocument`), since `pdftoppm`/poppler isn't installed.
- No macOS font has the Unicode music symbols (rests etc.); Bravura's SMuFL code points (U+E000…) are used instead.
- App tests that change the rhythm style use their own `UserDefaults` suite (`RhythmSwitchTests`), so the test run never changes the user's real setting.
