# Progress

_Last updated: 2026-12-21_

## Current milestone
**M3 — Edit the tab.** M2 is complete through S2.8 (`45f7824`). S3.1 (cursor, Go to and shortcut map) is committed (`3a3dcda`). S3.2 (typing, deleting, undo) is built and checked, waiting for the user's OK to commit. See [HANDOFF.md](HANDOFF.md).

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

- S2.6 (2 new snapshots `techniques`, `techniques-dark` and 9 redrawn ones approved by the user 2026-12-20): option A from the canvas "Tab Editor S2.6 technique mockups" (details in plan.md). Engine `Techniques.swift` (`TabLayout.Techniques`: arcs, slides, texts, vibratos, bends, articulations, `row`), `TechniqueLayout.swift` (hammer/slide links per voice and string, room for grace notes, slide dashes and bends, `needsTechniqueRow`, `placeTechniques`), `TabDrawing.drawTechniques`; `NoteMark.Kind` (.fret/.grace); `BarSpacing` columns keep room before/after a number; style B moves voice 1's rhythm above the row; style C puts the row above the rhythm. Dead notes are now "X". `techniques-500.gp5` is checked to lay out the same as `techniques.gp5` (no snapshot of its own). Not shown: pinch and semi harmonics, trills, tremolo picking, whammy bar, fade-in. No app changes.
  - Three older tests still check exact values. `TabLayoutTests.deadNotesAreDrawnAsX` counts capital X marks instead of lowercase x. `TabLayoutTests.linesStackDownThePage` includes the 20-point technique row on Soft Spot's first line (slide and hammer-on in bar 2). `BarMarkLayoutTests.extraRowsOnlyOnLinesThatNeedThem` includes it on both the first and second lines (vibrato in bar 5).
  - The earlier full check passed the engine and writer checks but failed `WindowSnapshotTests.snapshotShowsTheWindowContent` with the L24i-10 as main display. With the built-in display confirmed as main on 2026-12-20, `scripts/check.sh` printed `ALL CHECKS PASSED` on retry. All 146 engine tests passed, all six files round-tripped byte for byte, and PyGuitarPro and MuseScore read the edited copies. App tests had 66 passes, 0 failures and 0 skips, including the unchanged window test.
  - Updated AGENTS.md and plan.md on 2026-12-20. Before UI tests or code, a lower-level model makes a page with 2–3 designs for the user to choose from.

- Window-picture colour fix (2026-12-20, S0.1 follow-up). `WindowSnapshot` sets sRGB on the empty image before drawing. A new test with a Display P3 window failed before the fix and passed after it. The original red-pixel test remains unchanged. Offscreen captures with both connected display profiles gave pure red (255, 0, 0) at the original 1× and 2× scales. Checked the light and dark Soft Spot pictures in `out/window-colour/`.

### S2.7 — Techniques II
- The user approved all 13 snapshots on 2026-12-20, including the new `right-hand` and `right-hand-boxed` pictures and 11 updated pictures. `scripts/check.sh` printed `ALL CHECKS PASSED` (166 engine tests, six byte-identical files, edited copies checked with PyGuitarPro and MuseScore, 71 app passes with no failures or skips). Full log in `out/s27/final-approved.log`.
- The user picked B in `out/s27/artificial.html`, based on `references/artificial-harmonic-reference.png`. Show the played fret with a smaller bracketed touch fret, a wider gap before the next beat and one AH label and capped dashed line for a run. The old naming test now expects AH and still checks T.H. 12 and alignment. GP5 stores pitch and octave. The usual touch offsets are 12, 7 and 5. For unrecognised combinations the display assumes the octave (+12). GP5 data is unchanged.
- The reference passage in `out/s27/ah/reference.gp5` was recreated for screenshot review and round-tripped byte for byte. The tests cover the last `2<14>` and `0<12>` at three widths, breaks between ranges, other intervals and rhythm circles. AH shares the technique row when clear. The original bend test passes unchanged. Reviewed light and dark screenshots at 125% and 200% in `out/s27/ah/`.
- Bar 5 follow-up. The user chose joined tips for paired slides and compact harmonic brackets B from `out/s27/harmonics.html`. Both fixes are implemented. Single slides retain their original slant. The fret and spacing stay in place. The three regression tests cover the joins, single slides and rendered brackets around 5, 12 and (5). See `out/s27/bar5/compact-red.log` and `compact-green.log`. Reviewed the rebuilt light and dark pictures at 125% and 200% and the fret 12 examples in No Punctuation. Four candidates changed since the last review (`techniques`, `techniques-dark`, `marks-time`, `rhythm-split-busy`).
- The user chose the revised mockup and softer grey A on 2026-12-20. Sol's previews are in `out/s27/designs.html`, `out/s27/revised.html` and `out/s27/fingering.html`. The combined staff and tab view is a preview of S6.3. Staff fingering must always appear in normal ink regardless of the tab preference.
- View › Show Fingering on Tab starts off. When enabled, small grey numbers and letters flank the fret. View › Tap, Slap & Pop offers Full words (default) and Boxed initials. Both settings are independent, shared across song windows and remembered on relaunch. They do not change GP5 data.
- P.M. sits below the bass rhythm with an upward end hook for a range. Let ring stays above. Added strums, rolls, rasgueado, chord names and stored diagrams. Soft Spot has 110 GP5 chord names without diagrams. No Punctuation uses plain beat text for chord names (S4.3). See plan.md for how stroke speed and contradictory barres are handled.
- Tests failed first for missing marks, placement, menu actions, hidden fingering and its colour (logs in `out/s27/*red.log`). Three older tests still check exact heights. `linesStackDownThePage` and `extraRowsOnlyOnLinesThatNeedThem` include chord names and let ring. `theRowIsAddedOnlyToLinesThatUseIt` accounts for the let-ring row when effects are removed. Soft Spot still splits into 4 + 4.

### S2.8 — Speed with a 100-bar song
- On 2026-12-21 the user confirmed smooth scrolling through Soft Spot in the workspace Release build. No installation was performed.
- `scripts/test.sh --release PerformanceTests` passed on the first run. No speed changes were needed. The test constructs a GP5 in memory from Soft Spot and the first 11 bars repeated. It checks all 100 bar indexes, labels, spacing and both rhythm voices at 760 and 500 pt. The final nine-sample release run measured 4.21 ms median for GP5 decoding plus layout and 4.21 ms for full layout at the new width (limits 1,000 ms and 50 ms). Debug checks correctness only. See `out/s28/performance-release-final.log`.
- Release compiler diagnostics prompted two fixes. Reference JSON now converts optional integers directly. All six comparisons matched PyGuitarPro. TabDocument publishes the loaded song and overview as one pair under a lock, outside of file reading and window creation. The Release app rebuilt and displayed bar 89. Xcode's App Intents metadata tool still reports there is no AppIntents dependency.
- Full check on 2026-12-21 printed `ALL CHECKS PASSED` with 167 engine tests in 21 suites, six byte-identical GP5 round trips and 71 app cases with zero failures or skips. See `out/s28/check.log`.

### Session handoff — 2026-12-21
- Verified `24482b0` (S2.6), `1ae577a` (window colours), `7b61129` (S2.7) and `45f7824` (S2.8). The handoff rerun passed with 3.92 ms and 3.84 ms release medians. Strict lint, both app builds and the full check passed again, with 167 engine tests, 71 app cases and six file checks. See `out/handoff/`.
- The user requested a WIP commit of HANDOFF.md, progress.md and the existing AGENTS.md model table. Keep the two reference assets and the scheduled-task lock untracked.

### S3.1 design — approved 2026-12-21 (no code yet)
- The user authorised S3.1. Sonnet, the lower-level model for Opus per AGENTS.md, made the mockups in place of Sol. They are `out/s31/cursor-designs.html` (private link https://claude.ai/artifact/7DUJK2hynAqFyDEyc93fws) and `out/s31/goto-designs.html` (https://claude.ai/artifact/3qYAiXia1SJNXR3X1uSYch), each with a `*-local.html` copy for opening from disk.
- Chosen: cursor A, the outlined slot with a status bar. ← and → step through every moment in either voice. The cursor follows the voice of the number it lands on; voice keys snap back to the start of the beat. Held notes stay hidden, and Tab, ⌥↑ and ⌥↓ choose a voice.
- New request, Go to: ⌘F opens a floating panel. ⌘B, ⌘S and ⌘L narrow it, and lyric search comes in S4.4. The shortcut map is approved, with ⌘J dropped and ⌘, added. All of this is in plan.md (S3.1, S4.4, §5, and open question 4 closed).
- Handoff check, 2026-12-21: `scripts/check.sh` printed `ALL CHECKS PASSED`, with 167 engine tests in 21 suites, six identical files and 71 app cases. `scripts/build.sh` passed. The logs are in `out/s31/handoff/`.

### S3.1 — Cursor, Go to and shortcut map (built 2026-12-21)
- Every test was run failing first, for the right reason (logs in `out/s31/red/`: `keys-red`, `cursor-red`, `click-red`, `goto-red`, `app-red`). Small placeholders made the new tests compile so they failed on behaviour, not on missing names.
- Screenshot replay: `--keys "right right opt+right"` (`LaunchOptions`, `KeyStroke`, `KeyReplay`); unknown names are refused with a message; `scripts/app-screenshot.sh … --keys "…"`. ⌘ keys are offered as key equivalents first, as with real typing.
- Engine `TabKit/Cursor/Cursor.swift`: `TabCursor`, `CursorMove`, `CursorMap` (moments of both voices, follow-the-number, voice keys moving back to the sounding beat's start, bars, lines via first/last moment of a bar, sections, rests, empty bars, empty voices, status text). `TabKit/Overview/GoTo.swift` (bars, sections, messages; lyrics say "Searching lyrics isn’t available yet." until S4.4). `TabRender`: `TabLayout.Bar.moments` and `TabLayout.target(at:)` for clicks; an empty bar's one moment sits at its lead. Tests: `CursorTests` (21), `GoToTests` (7); no snapshot changed.
- App: cursor A in `ScoreView` (band, voice bracket on the real stem where one is drawn, rounded slot, dashed with no beat, grey in a background window); status strip under the score column only (HANDOFF open question settled with the recommended option); keys per §5 Move/Go to rows (⇧ and ⌃ combinations do nothing yet); clicks; Page Up/Down; scrolling keeps the cursor's line in view and the sidebar shows the cursor's section; `GoToPanel` (option 2). Tests: `CursorViewTests` (11).
- Decisions while building (tell the user): plan.md's "voice keys move back to where the beat starts" was followed where the mockup's demo kept the moment; the Go to box handles ⌘A/⌘C/⌘X/⌘V/⌘Z itself because the app has no Edit menu yet; ⌘F is not in any menu yet.
- Bug found by an existing test (`theTabStopsBelowTheToolbar`): views aren't clipped to their bounds on current macOS, so a view filling its whole `dirtyRect` painted over the page. Fixed by filling only `dirtyRect ∩ bounds`.
- Screenshots (looked at, light and dark): `out/s31/cursor-*.png`, `cursor-v2-*.png`, `goto-*.png`, `goto-far-*.png`, `went-*.png`.

### S3.2 — Enter and delete notes; undo/redo (built 2026-12-21)
- Design page by Sonnet: `out/s32/editing-designs.html` (private https://claude.ai/artifact/CEyQnSKJpFFZCM1WbejD1C). The user chose typing option 1 "Straight in", empty bar (a) quarter note at the start, unsaved edits "whichever is easiest" (b: no Edited mark, closing forgets), and approved all rules (plan.md S3.2).
- Engine `TabKit/Editing/NoteEditor.swift`: `NoteEditor` (type a digit with a time, 0.8 s join window, only 1 and 2 wait and only up to the track's fret count; Esc puts back; delete with held continuations; undo/redo of whole-song snapshots with the cursor), `EditOutcome`. A new note copies a neighbour's dynamic. `EditingTests` (20): red log `out/s32/editing-red.log`. Three test-setup fixes before green: a mutating call inside `#require`, a crash on indexing turned into `#require`, made-up bars given their line-break byte; two tests made stricter so they couldn't pass without edits.
- App: keys 0–9, ⌫/⌦ (`--keys` names `delete`, `forwarddelete`), Esc, ⌘Z/⇧⌘Z; Edit menu (Undo/Redo named after the edit, `ScoreViewController.undoEdit/redoEdit` + `validateMenuItem`); status hint and refusal messages; tab and cursor moments rebuilt after each edit. `TabDocument.updateChangeCount` does nothing until S3.3, so the window is never "Edited" (the Go to field's own typing would otherwise have marked it) and closing never writes. Switching guitar track starts a fresh undo list. Tests: `EditingViewTests` (7), `MainMenuTests`, `LaunchOptionsTests`; red log `out/s32/app-red.log`.
- Screenshots (looked at, light and dark): `out/s32/typed12-*.png`, `waiting-*.png`, `deleted-*.png`, `refused-*.png`. Window pictures now come out at 1× (1040×680): the main display seems to have changed.

## Next
- Commit S3.2 when the user approves; then ask before S3.3 (new, save, save as, .bak, crash recovery).
- Your checks for S3.2: type and delete in the real app (`scripts/run.sh`), Edit › Undo/Redo names in the menu bar.
- Your checks for S3.1: arrow keys, clicks and ⌘F in the real app (`scripts/run.sh`); the cursor turning grey when another window is in front.
- The installed app (`~/Applications/Tab Editor.app`) is older than S2.6; `scripts/build-app.sh` needs the user's OK.
- Your checks for S2.1 (I can't do these): double-click a .gp5 in Finder once the app is installed (`scripts/build-app.sh`, needs your OK); File › Open Recent.
- Your checks for S2.2: pinch-zoom and ⌘+/⌘−/⌘0 in the real app; the glide when jumping.
- Your checks for S2.3: the toolbar switch and ⌘1–⌘3 in the real app, and that the style is still chosen after quitting and reopening (needs `scripts/build-app.sh` again, with your OK).

## Open questions
- More real .gp5 files with bends, grace notes, palm mute, tuplets, repeats/endings, lyrics would improve coverage.
- From plan.md: paper size (M7), M8 hit codes, tuning-change behaviour (S3.8), lyrics rule (S4.4), playback scheduling (S5.0).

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
- Before the window-picture fix, drawing through the L24i-10 profile clipped pure red to (244, 0, 5) even after sRGB conversion. The built-in screen preserved pure red. Set sRGB before drawing to avoid depending on the main display.
- Twice during S2.6, `swift test` stalled at 0% CPU, once with output piped to `grep` and once with output sent to a file. On the second occasion a process sample showed test threads waiting in Core Text font lookup. Stopping the stalled `swiftpm-testing-helper` for that run and rerunning the unchanged full check worked.
