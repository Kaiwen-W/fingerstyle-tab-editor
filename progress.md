# Progress

_Last updated: 2026-12-25_

## Current milestone
**M5 — Playback is built (S5.0–S5.6, `adb8099` to `5c00181`), pushed and installed; the user still has to check S5.5 and S5.6 by ear. M6 — Standard notation: the S6.0 spike is done; S6.1 (pitches on the staff) is done; S6.2 (rhythm on the staff) is done; S6.3 (techniques on the staff and the Tab / Staff + Tab switch) is done (8 pictures approved 2026-12-23). M6 is complete, pushed and installed. M7: S7.1 (PDF pages, `tabtool pdf`) is done (3 pictures approved 2026-12-23). S7.2 (Export as PDF in the app, `b7aad2a`), S7.3 (New Sections menu), S7.4 (Appearance menu) and S7.5 (Settings window) are done (`7b1a632`). M7 is complete, pushed and installed. M8: S8.1 dynamics (`1877e07`), S8.2 swing (`0d18a6c`) and S8.3 extra hits (`085f8c8`) are done, pushed and installed. M1–M8 are built. **M9 — AI assistant: planned and approved 2026-12-24 ([plans/ai-assistant/plan.md](plans/ai-assistant/plan.md)); S9.1 (song as text, and back), S9.2 (commands, `359befa`), S9.3 (what changed, `bc968af`), S9.4 (talking to the AI, `e4fd573`), S9.5 (Settings for AI, `6c72970`) and S9.6 (asking questions, `dc3e960`) are done; S9.7 (edits and the comparison, `71fe1dd`) and the key to the marks (`5c2dfc9`) are done; S9.8 (hear, revise, reopen) is done.** M4 — Text on the page is complete.** M2 is complete through S2.8 (`45f7824`). S3.1 (cursor, Go to and shortcut map) is committed (`3a3dcda`). S3.2 (typing, deleting, undo) is committed (`eec56a9`). S3.3 (new songs and saving) is committed (`83c6d37`). S3.4 (durations and beats) is committed (`b27b69b`), followed by the save warning for bars that are too long (`80fcfef`). S3.5 (bars and song structure) is committed (`bafd69a`). S3.6 (second voice) is committed (`cf2cb51`). S3.7 (left-hand techniques) is committed (`5b993ba`). S3.8 (right hand, tuning, capo) is committed and pushed (`817f5ff`). S3.9 (selection, copy and paste) is committed and pushed (`382f825`), and the app is installed. S4.1 (wrist thump), S4.2 (bar text), S4.3 (chord names) and S4.4 (lyrics) are committed and pushed. See [HANDOFF.md](HANDOFF.md).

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

### S3.3 — New, Save, Save As, backup, crash recovery (built 2026-12-22)
- Design page by Sonnet (the first run stopped at a usage limit after finishing the page): `out/s33/saving-designs.html` (private https://claude.ai/artifact/YVzAXeAe7VXLvDthLsmCs3). The user chose backup notice 3 (status bar), new song b (whole rest), recovery a (standard), no changes to standard behaviour.
- Engine: `Song.blank()` (`TabKit/Model/NewSong.swift`), equal to `Fixtures/generated/new-song.gp5` made by PyGuitarPro (`make_new_song_fixture` in `tools/pygp/pygp.py`, reference `Fixtures/reference/generated/new-song.json`; the other generated files stayed byte-identical). `NewSongTests` (5); `RepoFiles.allFixtures` includes it. Red: compile failure (no `blank`), `out/s33/newsong-red.log`.
- App: `TabDocument` saves (`data(ofType:)`, GP5 errors become a readable reason), backs up before overwriting (`writeSafely`, `backUp`; a failed copy stops the save; encoding is checked before the backup), tracks changes against the last saved song (`songChanged(to:)`), has no document undo manager (Go to typing never counts), makes new songs (`init(type:)`), updates the subtitle after Save As. `TabDocumentController.autosavingDelay = 15`. File menu New/Save/Save As…; Recent window "New Song"; project.yml role Viewer → Editor; status bar `showMessage(_:seconds:)`; window title from the file's name for untitled songs; screenshot `--new`. Tests: `SaveTests` (14), `MainMenuTests`, `RecentTabsTests`, `LaunchOptionsTests`. Red logs `out/s33/app-red.log` (12 failing; 2 carried-over S3.2 behaviours passing), `out/s33/new-flag-red.log`.
- Replaced S3.2's `EditingViewTests.editsAreNeverSavedAndClosingLeavesTheFileAlone` (its "never marked Edited" was the temporary S3.2 choice); its other parts live on in `SaveTests` (`typingInGoToIsNotAnEdit`, `closingWithoutSavingLeavesTheFileAlone`).
- Kept the sidebar's existing "No sections in this song" (approved in S2.1, tested) instead of the mockup's "No sections yet".
- Committed `83c6d37` (2026-12-22) after `scripts/check.sh` printed `ALL CHECKS PASSED` (220 engine tests in 25 suites, 7 files IDENTICAL + MATCH + MuseScore, app 110 passed / 0 failed / 0 skipped; `out/s33/check-commit3.log`). The two runs before it hung in font lookup (see Environment notes).
- Checked: the app-saved file `out/s33/saved-by-app.gp5` MATCHes PyGuitarPro and MuseScore opens it; `gp5-examples/` untouched (sha prefixes 2f1a463f…, 8dfa3e84…). Screenshots (looked at): `out/s33/new-*.png`, `new-typed-*.png`, `recent-*.png`, `edited-*.png`, `backup-message-*.png` (written by `SaveTests` from a temporary copy).

### Font-lookup hang fixed (2026-12-22)
- Cause: every layout and every drawing asked macOS for about 14 fonts by name. With tests running in parallel, 19 threads asked at once and the answers never came. Reproduced in 2 of 10 engine test runs, and outside the project by a small probe with a 1.5 s limit: asking every time stalled in 20 of 20 launches, loading once in 0 of 20.
- Fix: `TabFonts.Typefaces.shared` loads the seven typefaces once, one after another; every use is a resized copy. It is `@unchecked Sendable` because Core Text doesn't mark fonts Sendable; Apple's documentation says font objects can be used by several threads at once.
- Test: `TabStyleTests.fontsAreLoadedOnlyOnce` counts loads (`TabFonts.loads`), so it can't hang itself. Logs in `out/fonthang/` (`red.log`, `green.log`, `after.log`, `check.log`). Afterwards six fresh runs of the layout suites and the full check had no stall; `scripts/check.sh` printed `ALL CHECKS PASSED` (221 engine tests, 7 files, 110 app passes). No snapshot changed.

### S3.4 — Durations and beats (built 2026-12-22)
- Design page by Sonnet: `out/s34/duration-designs.html` (private https://claude.ai/artifact/5AGL5osXBdzGT9anjojW1L). The user chose looks A and C with a menu switch, a/a/a for the behaviours, and British note names.
- Engine: `Editing/DurationEditing.swift` (extension of `NoteEditor`), `Editing/BarCheck.swift` (exact counting, `Problem`, `Fill` for the ruler), `Model/NoteLength.swift`; `CursorMap.status` uses British names and adds "This bar: ½ beat too long"; `TabLayout(warningRows:)` leaves room above the rhythm (`Line.warningRow`); beams go on beat by beat past the end of an overfull bar. Tests: `DurationEditingTests`, `BarCheckTests`. No snapshot changed.
- App: `NoteMenu.swift` (menu, actions, keys), `BarLengthSetting.swift`, `BarLengthDrawing.swift` (tint, words, marks, ruler), View › Bar Lengths, `--bar-lengths quiet|ruler`. Tests: `DurationViewTests`. The status bar wording in `CursorTests`, `CursorViewTests` and `EditingViewTests` changed to British names, and `MainMenuTests` expects the Note menu, both as the user chose.
- Found by tests: a menu item with a plain letter as its key swallows that letter everywhere, even greyed out. The Note menu shows its keys but refuses them (`ShowsKeysOnly`); the tab handles them.
- Save warning (after `b27b69b`): `BarCheck.tooLongWarning(for:)` covers every track; `TabDocument.saveReport` joins it to the backup notice. Tests in `BarCheckTests` and `SaveTests`; pictures `out/s34/save-warning-*.png`.
- Red logs in `out/s34/red/`; screenshots `out/s34/quiet-*.png`, `ruler-*.png`.

### S3.5 — Bars and song structure (built 2026-12-22)
- Engine: `Editing/StructureEditing.swift` (extension of `NoteEditor`), `Editing/BarSettings.swift` (what the panel shows, `SongDirection`). Tests: `StructureEditingTests`.
- App: `BarMenu.swift` (menu, keys, `ShowsKeysOnlyMenu`, now shared with the Note menu), `BarPanelViewController.swift`, `BarPanelControls.swift`; `DocumentWindowController` holds the panel as a third split item. The sidebar, song header and Go to follow bar changes (`showOverview`). Tests: `BarPanelTests`; `MainMenuTests` expects the Bar menu.
- Found by tests and pictures: windows whose toolbars share an identifier share their items, so each window now has its own; a new bar set to 2/4 kept its 4-beat rest and was flagged, so bars of rests are refilled.
- Red logs in `out/s35/red/`; screenshots `out/s35/{panel,directions,closed}-{light,dark}.png`, `smallest-light.png`; edited songs `out/s35/edited-*.gp5`.

### S3.6 — Second voice (built 2026-12-22)
- Design page by Sonnet: `out/s36/voice-designs.html` (private https://claude.ai/artifact/PBcv7VugAKAWa86ioTF1WH). The user chose C, 1a 2a 3a 4a.
- Engine: `Editing/VoiceEditing.swift` (notes and rests where a voice has no beat), `CursorMap` stays in its voice and stops at free places, `TabLayout.Bar.x(atTick:)`. Tests: `VoiceEditingTests`.
- App: `VoiceSwitch.swift` (drawn in the accent colour as designed; macOS draws its own in grey), Note menu voice items. Tests: `VoiceSwitchTests`.
- Five older tests described rules these choices replaced and were changed to the new ones: three in `CursorTests` (follow the number), one in `EditingTests` (always a crotchet in an empty bar), one in `DurationViewTests` (the Note menu's list).
- Red logs `out/s36/red/`; pictures `out/s36/{thumb,free,song}-{light,dark}.png`; files `out/s36/written-*.gp5`, results `out/s36/files.log`.

### S3.7 — Techniques: left hand and note types (built 2026-12-22)
- The user chose B plus 1a 2a 3b 4a, with a panel that can be dragged narrower until only symbols are left. Rules in plan.md.
- Engine: `Model/Technique.swift`, `Editing/TechniqueEditing.swift`. Tests: `TechniqueEditingTests`; `TechniqueLayoutTests.aBendsAmountStaysClearOfOtherMarks`.
- App: `SidePanelViewController.swift` (Note | Bar), `TechniquePanelViewController.swift`, `PanelButton.swift`, `PanelSymbol.swift`, `TechniqueMenu.swift`, `GraceNoteBox.swift`. Tests: `TechniquePanelTests`; `MainMenuTests` expects the Technique menu.
- Bend sizes corrected: a stored 100 is a full tone (checked with MuseScore), not 50. `tools/pygp/pygp.py` had the same mistake, so `techniques.gp5`, `techniques-500.gp5` and their references were regenerated. No approved snapshot changed.
- Found in the pictures: a bend's size was written over H, P, sl., a wave or an accent on the same note; the grace box covered the strings; long names were cut off. Each got a failing test, then a fix.
- `scripts/check.sh`: `ALL CHECKS PASSED`, 333 engine tests, 162 app passes (`out/s37/check.log`). Red logs `out/s37/red/`; pictures `out/s37/{panel,panel-medium,panel-narrow,bar,bar-narrow,grace-box,grace-added}-{light,dark}.png`; files `out/s37/written-*.gp5`, results `out/s37/files.log`.
- `TabDocument.swift` gives two compiler warnings (lines 112 and 138) that don't fail the build. `66f217d` gives the same two.

### S3.8 — Right hand, tuning and capo (2026-12-22)
- The user chose B, 1a 2a 3a 4a from `out/s38/right-hand-designs.html` (made by Sonnet). Rules in plan.md S3.8.
- Engine: ten new `Technique` cases with `isForWholeBeat`, `Technique.groups(of:)` per hand, `Finger`, `toggleFinger`, `fingerRefusal`; `Editing/TrackEditing.swift` (`TuningPreset`, `TrackSettings`, `setTuning`, `setCapo`).
- App: `FingerKeys.swift` (F or ⇧F, then a finger), `TuningBox.swift` (box, and the button over the sidebar's tuning line), Left | Right | Bar in `SidePanelViewController`, a list per hand in `TechniquePanelViewController`, the menu's new items. The cursor's outline goes round fingers, grace notes and touch frets (`ScoreView.smallMarks`).
- Red first: `out/s38/red/engine-red.log` (270 issues), `out/s38/red/app-red.log` (123 issues).
- Older tests changed because the choice replaced what they checked: `TechniquePanelTests` looks for each technique in its hand's list, measures names in both lists, and leaves the right hand's keys to `RightHandPanelTests`; two loops in `TechniqueEditingTests` keep to the techniques they were written for (right-hand ones are covered in `RightHandEditingTests`).
- Files: `out/s38/written-*.gp5` MATCH in PyGuitarPro and open in MuseScore (`out/s38/files.log`). Pictures: `out/s38/{right,right-medium,right-narrow,left-asking,outline,tuning}-{light,dark}.png`.
- In Soft Spot 20 beats let only some of their notes ring: L twice there makes every note ring (⌘Z restores the file's own marks).
- `scripts/check.sh`: `ALL CHECKS PASSED`, 354 engine tests, 178 app passes (`out/s38/check.log`).

### S3.9 — Selection, copy, cut and paste (2026-12-22)
- The user chose C, 1a 2a 3a 4a from `out/s39/selection-designs.html` (made by Sonnet). Rules in plan.md S3.9.
- Engine: `Editing/TabSelection.swift` (what is selected, extending it, status words), `Editing/ClipboardEditing.swift` (`TabClip`, copy, cut, delete, paste); `TabDrawing.Highlight` colours some numbers (no snapshot changed).
- App: `SelectionEditing.swift` (keys, Edit menu commands, drawing), `TabClipboard.shared` for all windows, dragging and ⇧-click in `ScoreView`, Edit › Cut, Copy, Paste, Select Bar, Select All.
- Red first: `out/s39/red/engine-red.log` (56 issues), `out/s39/red/app-red.log` (25 issues).
- Older test changed: `CursorViewTests.everyMoveKeyDoesItsMove` said ⇧→ does nothing until S3.9; it now checks that it selects.
- Files: `out/s39/written-*.gp5` MATCH in PyGuitarPro and open in MuseScore (`out/s39/files.log`). Pictures: `out/s39/{beats,bars,strings}-{light,dark}.png`.
- Menu tests can fail now and then (3 different ones in 2 of 7 full app runs). Probably the test app was at the front with a window of its own holding the keyboard, so `isTypingElsewhere` greyed the items out; not reproduced. Don't click on or bring forward the app while tests run.
- `scripts/check.sh`: `ALL CHECKS PASSED`, 376 engine tests, 188 app passes (`out/s39/handoff-check.log`). Rerun with the same result just before the commit.

### S4.1 — Wrist thump (2026-12-22)
- The user chose A, 1a 2a 3b from `out/s41/thump-designs.html` (made by Sonnet). Rules in plan.md S4.1.
- Engine: `Editing/ThumpEditing.swift` (`Beat.hasThump`, `toggleThump`), `TabRender/ThumpLayout.swift` (rings, level in a row of their own below the stems: the user's change after seeing rings at two heights).
- App: `ThumpKey.swift` (W), the ring in the panel's Right list and "Wrist Thump" in the Technique menu. The voice bracket stops above a ring (`ScoreView.cursorBracketFrame`).
- Red first: `out/s41/red/engine-red.log`, `app-red.log` (35 issues), `bracket-red.log`, `own-row-red.log`. No older tests changed.
- The user approved the snapshots `thumps` and `thumps-dark`. `scripts/check.sh`: `ALL CHECKS PASSED`, 403 engine tests, 196 app passes (`out/s41/check.log`). The release performance test passed before the row change, not rerun since.
- Files: `out/s41/written-*.gp5` MATCH in PyGuitarPro and MuseScore's MusicXML has the "(T)" texts (`out/s41/files.log`).

### S4.2 — Bar text (2026-12-22)
- The user chose C, 1a 2a 3a from `out/s42/bar-text-designs.html` (made by Sonnet). Rules in plan.md S4.2.
- Engine: `setSectionName` in `StructureEditing.swift`, `BarSettings.sectionName`, `TabLayout.namedBar(at:)`.
- App: the first row of `BarPanelViewController`, ⌥B and "Bar Text…" in `BarMenu.swift`, `onDoubleClickName` in `ScoreView`.
- Red first: `out/s42/red/engine-red.log`, `app-red.log`. Older test changed because the choice adds a menu item: `BarPanelTests.theBarMenuListsEverythingWithItsKey` now lists "Bar Text…" (⌥B).
- `scripts/check.sh`: `ALL CHECKS PASSED`, 413 engine tests, 203 app passes (`out/s42/check.log`); release performance test 3.97 ms and 3.93 ms.
- Files: `out/s42/written-*.gp5` MATCH in PyGuitarPro and MuseScore shows the names (`out/s42/files.log`). Pictures: `out/s42/{typing,saved,medium,narrow}-{light,dark}.png`.

### S4.3 — Chord names (2026-12-22)
- The user chose A, 1a 2a 3b from `out/s43/chord-name-designs.html` (made by Sonnet; https://claude.ai/artifact/9epR8aqSsneRSwpRpXvQmt). Rules in plan.md S4.3.
- Engine: `Editing/ChordEditing.swift` (`ChordName`, `setChordName`, `convertTextChords`, `Song.chordNames(startingWith:)`), `Beat.shownChord` used by `RightHandLayout`, `Line.chordBaseline`, `TabLayout.namedChord(at:)`, `CursorMap.beatNumber(at:)`.
- App: `ChordNameField.swift` (field, list, keys, menu actions), Note menu, `onDoubleClickChord` and `onLayOut` in `ScoreView`.
- Red first: `out/s43/red/engine-red.log`, `app-red.log`. `DurationViewTests` Note menu list now has the two new items.
- Comparison helper fixed: `pygp.py` compared a chord root's letter without its sharp (F for F#); it now compares the stored byte. `KeyReplay` sends the real ⇧Tab character.
- The user approved the pictures `chord-names`, `chord-names-dark` (new), `marks-time` and `rhythm-split-busy` (No Punctuation's text chords are now drawn), and agreed to correct `TechniqueLayoutTests.namesAndDiagramsFollowTheirChord`: it said No Punctuation shows no chord names and now expects its 157.
- `scripts/check.sh`: `ALL CHECKS PASSED`, 433 engine tests, 214 app passes (`out/s43/check.log`). Release relayout 3.92 ms. `out/s43/written-*.gp5` MATCH in PyGuitarPro and MuseScore shows the names.
- Pictures: `out/s43/{field,typing,saved,no-punctuation}-{light,dark}.png`.

### S4.4 — Lyrics (2026-12-22)
- The user chose B, 1a 2a 3a from `out/s44/lyrics-designs.html` (made by Sonnet; https://claude.ai/artifact/LzNi7j8zg4Yy1ajP4m5Q49). Rules in plan.md S4.4.
- Engine: `Editing/LyricsEditing.swift` (`LyricText`, `Song.lyricNotes`/`lyricWords`, `CarriedWord`, `setLyrics`, `songWithLyrics`). While a song is edited each melody beat carries its word (`Beat.word`, never compared or stored); `NoteEditor.record` rewrites the lyric text only when the words would no longer be under their beats. `GoTo` finds lyrics.
- Drawing: `LyricsLayout.swift`, `TabStyle.lyricRowHeight`/`lyricFontSize`, `reserve` shared with chord names.
- App: `LyricsBox.swift`, ⌥L and Note › Lyrics, `ScoreView.writtenWord`, `finishLyrics()` before panel, tuning and track actions.
- Red first: `out/s44/red/engine.log`, `out/s44/red/app.log`. Two older tests changed because the feature now exists: the Note menu list (`DurationViewTests`) and the Go to hint "Searching lyrics isn’t available yet." (`GoToTests`).
- MuseScore shows all 60 test words in each real song under the right notes (`out/s44/check_words.py`); PyGuitarPro MATCH. Release relayout 4.36 ms.
- Pictures: `out/s44/{box,refused,done,goto}-{light,dark}.png`; new snapshots `lyrics`, `lyrics-dark`, approved by the user.
- `scripts/check.sh`: `ALL CHECKS PASSED`, 458 engine tests, 227 app passes (`out/s44/check.log`).

### S5.0 — Spike: audio scheduling (2026-12-22)
- Decision: Apple's `AVAudioSequencer`, given times in seconds. Its own tempo track doesn't loop, so looping across a tempo change goes wrong without that. Numbers in plan.md S5.0; raw results in `out/s50/runs/`, program `out/s50/spike.swift` (throwaway, not in git).
- GeneralUser GS 2.0.3 (32 MB, checksum equal to the author's GitHub copy) and its licence are in `SoundBanks/`, which `.gitignore` now excludes. The user asked for it inside the project. `git clean -x` would delete it.
- No app or engine code changed.

### S5.0b and S5.0c — Realistic sound, played live (2026-12-22)
- The user chose the Martin HD-28 (CC0, `SoundBanks/Martin-HD28/`) with guitarist playing rules, and their own thumps and slaps (`references/thump-and-slap.m4a` → `SoundBanks/My-guitar-hits/`), and approved the balance. All of it stays out of git.
- Our own live player held up in every test; Apple's sampler can't slide one string alone. Numbers in plan.md. Throwaway code in `out/s50b/` and `out/s50c/`; no app or engine code changed.
- `scripts/check.sh`: `ALL CHECKS PASSED`, 458 engine tests, 227 app passes.

### S5.1 — Playback events: notes and timing (2026-12-22)
- Engine `Playback/PlaybackEvents.swift` (notes, tempos, bar starts, `seconds(at:)`) and `PlaybackText.swift`; `scripts/tabtool events <file.gp5>`. Tests `PlaybackEventTests` (21); the damaged-file tests now also run playback.
- Red first: `out/s51/red/engine-red.log`. Compared with MuseScore's MIDI: `out/s51/midi.py`, `explain.py` (numbers in plan.md S5.1).
- `scripts/check.sh`: `ALL CHECKS PASSED`, 479 engine tests, 227 app passes (`out/s51/check.log`).

### S5.2 — Playback events: song structure (2026-12-22)
- Engine `Playback/PlaybackOrder.swift`; `PlaybackEvents` now follows the played order (`order`, `barStarts` for each played bar); `tabtool events --bars`. Tests `PlaybackOrderTests` (8, one with 26 small songs, written to `out/s52/cases/`).
- Red first: `out/s52/red/engine-red.log` (84 issues). MuseScore comparison: `out/s52/referee.py`, `jumps2.py`. The test songs first stored the key on every bar, which MuseScore misreads next to an ending; they now store it once.

### S5.3 — Playback events: techniques and percussion (2026-12-23)
- Engine `Playback/PlaybackPerformance.swift` (strings struck and stopped, joins, pitch movement, harmonics, strums, grace notes, thumps, slaps); `PlaybackEvents` keeps where each note is stored and finds times faster; `tabtool events --played`. Tests `PlaybackTechniqueTests` (28); the damaged-file tests also run it.
- Red first: `out/s53/red/`. Join check: `out/s53/referee.py`. Listening samples `out/s53/1-…8-….wav` (throwaway `out/s53/demo/`, `play.py`), approved by the user.
- `scripts/check.sh`: `ALL CHECKS PASSED`, 515 engine tests, 227 app passes (`out/s53/check.log`).

### S5.4 — Play and pause with a following cursor (2026-12-23)
- The user chose B, 1c 2a 3a (plan.md S5.4 has the rules, the parts and the measurements). Red first: `out/s54/red/`. Pictures: `out/s54/play-light.png`, `play-dark.png`, `paused-light.png`, `play-panel-dark.png`. The app's sound as a file: `out/s54/soft-spot.wav` (`tabtool sound`, without the room).
- One older test changed because the feature now exists: the menu list in `MainMenuTests` has Play.
- `swift format lint` crashes (exit 133) on `var (a, b): (T, T)` in a type that has its own `init`: write such variables out.
- `scripts/check.sh`: `ALL CHECKS PASSED`, 539 engine tests, 260 app passes (`out/s54/check.log`).

- Slaps, after S5.4 (`023a8fb`): they silence what rings on the low E and A only (the user's rule). Red first: `out/s55/red/slap.log`.

### S5.5, S5.6 — Practice controls, and sounds in the app (2026-12-23)
- `20c92a3` and `5c00181`; plan.md has the choices, rules and parts. `scripts/check.sh`: `ALL CHECKS PASSED`, 558 engine tests, 292 app passes (`out/s56/handoff-check.log`).

### S6.0 — Spike: notation above the tab (2026-12-23)
- Decision: one shared spacing for staff and tab, each gap the larger of the two needs. Numbers and what S6.1–S6.3 must handle are in plan.md S6.0. Throwaway code `out/s60/spike/` (`copy.py` copies `TabRender` and adds the hooks), pictures and `results.txt` in `out/s60/`.
- Bravura's positioning data, downloaded with the user's OK: `out/s60/bravura/Bravura.json` (sha256 `489fb4d7…`, as GitHub lists it). Not in the app yet.
- No app or engine code changed. `scripts/check.sh` before the spike: `ALL CHECKS PASSED`, 558 engine tests, 292 app passes.

### S6.1 — Pitches on the staff (2026-12-23)
- The user chose B, 1b 2a 3a from `out/s61/staff-designs.html` (made by Sonnet), plus the time signature on the staff and natural harmonics at their sounding pitch. Rules in plan.md S6.1.
- Engine: `TabKit/Notation/` (`WrittenPitch`, `StaffKey`, `StaffNotes`: names, signs, reminders); `Harmonic.stringPart` moved out of playback so both use it. Drawing: `TabRender/Staff.swift`, `StaffLayout.swift`, `StaffDrawing.swift`; `TabStyle.showNotation` (off, so the app is unchanged) and `tabtool render --notation`.
- Every struck note of both songs matches playback's pitches (already checked against MuseScore), without the capo and an octave up. Release layout with the staff at 500 wide: about 6 ms (No Punctuation) and 5 ms (Soft Spot).
- The user approved the four pictures.

### S6.2 — Rhythm on the staff (2026-12-23)
- The user chose A, 1a 2a 3a from `out/s62/rhythm-designs.html` (made by Sonnet). Rules in plan.md S6.2.
- Engine: `TabRender/StaffRhythm.swift` (the marks), `StaffRhythmMeasuring.swift` (beam groups, stem sides, room beside notes), `StaffRhythmLayout.swift` (placing, in staff spaces), drawing in `StaffDrawing.swift`. With the staff shown, `TabLayout` ignores the tab's rhythm style. The app is unchanged until S6.3.
- Tests: `NotationRhythmTests`, plus a time limit with the staff in `PerformanceTests`. `scripts/check.sh`: `ALL CHECKS PASSED`, 617 engine tests in 46 suites, 292 app passes. Red first: `out/s62/red.log`.
- The user approved three new pictures and three from S6.1 that now include rhythm.

- S7.2 (approved by the user 2026-12-23; their check in the installed app is still open): File › Export as PDF… (⇧⌘E). A "Save to" menu picks the folder; the last one is remembered. Engine `PDFExport`; app `ExportBox`, `ExportPDF`, `ExportSetting`; `--export` for screenshots.
- S7.3 (approved by the user 2026-12-23): View › New Sections (`TechniqueSetting.sectionsRunOn`), the export box starts as the window is, `ScoreViewController.sentTo` keeps the section a click went to, `--sections` for screenshots. Test runs use their own settings (`AppSettings.swift`, switch in `project.yml`). Test runs leave empty files in `~/Library/Preferences` (`TabEditorTests-*.plist`); 1,609 of them deleted with the user's yes (2026-12-23), later runs leave some again.
- S7.4 (approved 2026-12-23): View › Appearance, `AppearanceSetting`, `AppDelegate.setAppearanceStyle`. 
- S7.5 (C; approved 2026-12-23): Tab Editor › Settings… (⌘,). `SettingsWindowController`, `AppearanceTile`, `FolderPopUp` (shared with the export box), `Song.sample()`, `ExportSetting.didChange`. Red first: `out/s75/red/`. 658 engine and 340 app tests pass; `scripts/check.sh`: `ALL CHECKS PASSED`.

## Next
- **S9.9, the rest of the editor (engine)**, is being built ([plans/ai-assistant/plan.md](plans/ai-assistant/plan.md) §6). Its live check costs money: ask first.
- M9's spike (its folder with the runner and sound clips, its branch, and its test key in the Keychain) was deleted on 2026-12-25, as the user asked. What it showed is in the plan, §4, and in `tested-prompt.md`.
- The user listened to the spike's before and after clips (thumps, ring on, simplify) and they sound right (2026-12-24), so S9.2 and S9.4 keep those rules.
- Your checks for M8 in the installed app, on a copy of a song: ⇧, and ⇧. on the real keyboard; swing on a few bars and the Swing slider, by ear; ⇧W then K, G or N on a note, a rest and a selection, then ⌘Z; the three stand-in sounds, by ear; Guitar hits in Settings with a song open.
- Your checks for M7 in the installed app: a real export opened in Preview, Other Folder… in the export box and in Settings, and every choice in Settings (⌘,).
- S5.6, sounds in the app: committed (plan.md S5.6). Red first: `out/s56/red/app.log`. The user's check: play in the installed app.
- S5.5, practice controls: built as chosen (C, 1a + 1b with a fainter tint, 2a, 3a + 3b), committed at the user's word (2026-12-23). The user's checks by ear: a loop has no gap and the strings stop cleanly where it goes round; slower and faster keep the pitch; the metronome and count-in clicks sound right and aren't too loud; dragging a bracket while playing; the ⌥ keys on the real keyboard. Red first: `out/s55/red/engine.log`, `carry.log`, `app.log`. Pictures: `out/s55/real-light.png`, `real-dark.png`, `plain-light.png`, `open-dark.png`, `panel-light.png`.
- S5.4, play and pause with a following cursor: done; the user tried it in the real app and it all works (2026-12-23).
- Optional later: MDM Acoustic Guitar (needs the user's Pianobook login) for real palm mutes and harmonics.
- Your check for S5.0: listen to `out/s50/listen-1-built-in.wav` and `out/s50/listen-2-GeneralUser.wav`.
- Your checks for S4.4 in the real app, on a copy of a song: ⌥L on the real keyboard, typing, ⌘Z in the box, pasting words from a web page, clicking notes while the box is open, ⌘Return, Esc, and ⌘F ⌘L.
- Your checks for S4.3 in the real app, on a copy of a song: C, Return, Tab, ⇧Tab, Esc, ↓ and clicking a suggestion, double-clicking a name, and Note › Convert Text Chords then ⌘Z.
- Your checks for S4.2 in the real app, on a copy of a song: ⌥B on the real keyboard, Return, Esc, Tab and clicking elsewhere, and double-clicking a name with a real mouse.
- Your checks for S4.1 in the real app, on a copy of a song: W on a note, a rest and an empty beat, with beats selected, and ⌘Z.
- Your checks for S3.9 in the real app, on a copy of a song: ⇧ with the arrows, dragging (also past the window's edge) and ⇧-click with a real mouse, ⌘B ⌘A ⌘C ⌘X ⌘V, copying between two songs, and ⌘C ⌘V in the Go to box.
- Your checks for S3.8 in the real app, on a copy of a song: M L ⇧T ⌥S P D U ⇧D ⇧U ⌥R, F and ⇧F with a finger (above all on the real keyboard), Left | Right | Bar at several widths, clicking the tuning line, the arrows and ⌘Z in its box, Tuning… and Capo… in the Technique menu.
- Your checks for S3.7 in the real app, on a copy of a song: the letter keys on the real keyboard (above all ⌥/ ⌥\ ⌥N), dragging the panel's edge in, out and shut, resting the pointer on a symbol, ⇧G and its box, the Technique menu.
- Your checks for S3.6 in the real app, on a copy of a song: Tab, ⌥↑ ⌥↓, clicking Melody | Thumb, the Note menu's voice items, and writing a thumb part with numbers and →.
- Your checks for S3.5 in the real app, on a copy of a song: ⌘↩ ⇧⌘↩ ⌘⌫ ⌘[ ⌘] ⇧⌘D, the keys that open the panel (above all ⇧⌘]), Tab through the panel, the Bar menu, and ⌘Z while the panel has the keyboard.
- Your checks for S3.4 in the real app (`scripts/run.sh`), on a copy of a song: ⌥1–⌥7, `[` `]` `.` ⌥T R I ⇧⌫ on the real keyboard, the Note menu, View › Bar Lengths, and typing r or i in the Go to box and a Save As name.
- Your checks for S3.3 in the real app (`scripts/run.sh`), on a copy of a song: ⌘S (the .bak appears, the status bar says so), the "Do you want to save…" sheet when closing, ⌘N, and crash recovery (edit, wait 15 s, force-quit from Activity Monitor, reopen).
- Your checks for S3.2: type and delete in the real app (`scripts/run.sh`), Edit › Undo/Redo names in the menu bar.
- Your checks for S3.1: arrow keys, clicks and ⌘F in the real app (`scripts/run.sh`); the cursor turning grey when another window is in front.
- The app is now called Tirando (chosen 2026-12-24): menus, Recent window, messages, `Info.plist` and `scripts/build-app.sh`, which installs `~/Applications/Tirando.app`. Red first: `out/rename/red.log`. Installed and pushed 2026-12-24; the old app is in the Bin. The GitHub repository is now `Kaiwen-W/tirando`.
- App icon and logo added (approved 2026-12-24): `Brand/`, `App/Assets.xcassets`, `project.yml`; test `AppShellTests.theIconIsAGoldTOnBlack`. Red first: `out/rename/icon-red.log`. The user can upload `Brand/social-preview.png` in the GitHub repository's settings (it can't be done from the command line).
- `README.md` (screenshots in `docs/`) and `LICENSE` (MIT, the user's choice) added 2026-12-24.
- The installed app (`~/Applications/Tirando.app`) is S8.3 with the new name and icon (2026-12-24), with its own copy of the recordings; reinstalling needs the user's OK.
- Your checks for S2.1 (I can't do these): double-click a .gp5 in Finder once the app is installed (`scripts/build-app.sh`, needs your OK); File › Open Recent.
- Your checks for S2.2: pinch-zoom and ⌘+/⌘−/⌘0 in the real app; the glide when jumping.
- Your checks for S2.3: the toolbar switch and ⌘1–⌘3 in the real app, and that the style is still chosen after quitting and reopening (needs `scripts/build-app.sh` again, with your OK).

## Open questions
- Decided 2026-12-24: the two songs in `gp5-examples/` stay public on GitHub.
- More real .gp5 files with bends, grace notes, palm mute, tuplets, repeats/endings, lyrics would improve coverage.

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
- It happened again in 2 of 3 full checks on 2026-12-22: 19 threads in `TabFonts.init` → `XTCopyFontWithName` → `_dispatch_mach_send_and_wait_for_reply`, fontd never replying (one run sat 11.5 h). A fresh process got the same fonts at once, so fontd itself was alive. Same workaround: if the log stops growing for 2 minutes, kill the `swiftpm-testing-helper` process and rerun. Fixed later that day (see "Font-lookup hang fixed").

### S8.1 — Dynamics (done 2026-12-24; 3 pictures approved by the user)
- The user chose A + 1a 2a 3b, and Show Dynamics in Settings too (plan.md S8.1). Engine: `Dynamic.swift` (levels, `DynamicMarks`), `DynamicsEditing.swift`, `DynamicsLayout.swift`, `TabStyle.showDynamics` (off in the engine, on in the app), `tabtool render|pdf --dynamics`. App: `DynamicKeys.swift` (⇧, ⇧. and Technique › Dynamics), the panel's Right list, `TechniqueSetting.showDynamics`, View › Show Dynamics, the Settings box. `Song.sample()` now has mf and f.
- The status bar says "Loudness …" after the fret, so older tests that compare its exact text now include it (still exact; Soft Spot's levels read with PyGuitarPro): `CursorTests`, `TechniqueEditingTests`, `ThumpTests`, `RightHandEditingTests`, `CursorViewTests`, `EditingViewTests`, `ThumpViewTests`, `TechniquePanelTests`.
- Checked: app 346 tests pass; engine 681 tests pass (new pictures `dynamics`, `dynamics-dark`, `dynamics-staff`); lint, reference files, writer check and release speed tests pass. Pictures: `out/s81/app/`, `out/s75/settings-*`, `out/s38/right-*`.
- Full check: `out/s81/check.log`. Pushed and installed with S8.3.

### S8.2 — Swing (done 2026-12-24)
- The user chose B, 1a 2b (plan.md S8.2). Engine: `Feel.swift` (`Feel`, `FeelReach`), `NoteEditor.setFeel` in `StructureEditing.swift`, `PlaybackSwing.swift` (`Swing.heard/written`), `swing:` on `PlaybackEvents` and `PlaybackPerformance`, `FeelSign` in TabRender. App: `FeelButton.swift`, the Feel row in `BarPanelViewController`, Bar › Feel…, `Practice.swing`, the slider in `PracticeStripView` (only in a song with swing).
- `PlaybackEvents` times are as heard; `Place.tick` and `seconds(ofBar:tick:)` are as written, so the cursor, loops and clicks on the tab stay right.
- An older test changed: `BarPanelTests.theBarMenuListsEverythingWithItsKey` lists the new Feel… item.
- Pictures: `out/s82/app-*.png`. Clips for the user in `out/s82/sound/` as .wav (VS Code can't play .m4a). `out/s82/spike` is throwaway.

### S8.3 — Extra hits (done 2026-12-24; 6 pictures approved by the user)
- The user chose 1b 2b 3b 4b and all three looks, with a setting (plan.md S8.3). Engine: `HitEditing.swift` (was `ThumpEditing`; `GuitarHit`, `Beat.hits`, `toggleHit`), `HitLayout.swift` (was `ThumpLayout`), `HitLook`, `TabStyle.hitLook` (shapes in the engine, letters in the app), `tabtool render|pdf --hits`. App: `HitKeys.swift` (was `ThumpKey`), `WaitingKey` in `FingerKeys.swift`, `TechniqueSetting.hitLook`, the Settings row Guitar hits.
- `SoundBanks/My-guitar-hits` has 12 new files (35 recordings in all), not in git: a fresh clone runs `scripts/make-stand-in-hits.py`. Real takes can replace them under the same names.
- Older tests changed: `SoundLoadingTests` counts 35 recordings, not 23; `ThumpViewTests` finds the button in `hitButtons`; the Settings and sample tests also check the new setting.
- `out/s83/spike` and `out/s83/appsrc-before` are throwaway.
- Full check: `out/s83/check.log`. S8.1 to S8.3 are pushed, and installed in `~/Applications` (2026-12-24).

### S9.1 — Song as text, and back (done 2026-12-24)
- New folder `Packages/TabKit/Sources/TabKit/Assistant/`: `WrittenBeat.swift` (all the text says about one beat; writes it and reads it), `SongText.swift` (song or bars → text), `BarText.swift` (`BarText.rewrite` lays new bars over the old ones; `AssistantRefusal` says why not). `tabtool ai-text`. Nothing in the app uses it yet, and nothing goes online.
- A bar's own text gives back an equal bar because only what the text says differently is changed. After a rewrite the bars are turned into text again and must say what was asked, or the call is refused.
- Pitches are spelled as on the staff (E♭ or D♯ by the key and the next note) with # and b, as shapes, harmonics as they sound. The spike always wrote sharps, so S9.4's live check also tests this.
- Decided while building: a beat with a tempo or sound change can't be taken away; a rewrite that would change a note held into a bar that isn't rewritten is refused; new bends, grace notes and artificial or tapped harmonics are refused until S9.9, because the text has no size for them (existing ones keep theirs); a chord name or text left out is kept, and an empty one (`chord ""`) takes it away; a bar that never added up in the file may stay as long as it was; only six-string guitar tracks. Chord names, texts and words that go with their beat are listed in `Rewritten.lost`.
- Six small helpers in `Editing/` are no longer private, so that `BarText` uses the editor's own rules; `Beat.setText` is new. No editor behaviour changed.
- Tests: `AssistantTextTests` (27). Red first: `out/s91/red.log`, `out/s91/red2.log`. Full check: `out/s91/check.log`.

### S9.2 — Commands (done 2026-12-24)
- New in `Packages/TabKit/Sources/TabKit/Assistant/`: `AssistantTools.swift` (`run`: JSON in, a changed copy and an answer out; `problem`: why a copy can't be offered), `AssistantCommand.swift` (the commands), `AssistantEditing.swift` (marks set and removed, holding, cutting a beat for a hit), `RingOn.swift`. `tabtool ai-edit`. Nothing in the app uses it yet, and nothing goes online.
- Decided while building: several beats in one command mean the bar as it was before it; a place refused halfway is put back; a voice left out is the only one that fits, else the command is refused; a hit where no beat starts cuts a rest if there is one, else a held note (never one with a bend, trill, tremolo or tremolo bar); a hammer-on or slide moves to the end of a note that is held on; deleting a beat with a tempo or sound change is refused; words, chord names, texts and hits that go with a beat are said; only the first 8 changed bars are sent back.
- Ring on picks its bass notes from the bar as it was, D string included, as in the spike. The same chord name written again is no change. Soft Spot itself holds the F♯ of bar 2 over the change to Bm/F♯; it rings half a beat longer, as in the 21.5 of the plan.
- A copy whose bars aren't full is still returned, with "NOT RIGHT YET", so that the model can mend it; `problem` must be asked before it is offered (S9.4).
- Ring on over a whole song takes about 2 s in a debug build: run it off the main thread (S9.4).
- Tests: `AssistantCommandTests` (20). Red first: `out/s92/red.log`, `out/s92/red2.log`. Edited copies: `out/s92/*.gp5`. Full check: `out/s92/check.log`.

### S9.3 — What changed (done 2026-12-24)
- `SongChanges(before:after:track:)` in `Assistant/`: bars, notes, beats, settings, and all of it in words. `tabtool changes`. Nothing in the app uses it yet.
- Bars are matched as a diff matches lines; two bars with nothing in common are still one changed bar. Bar numbers in the words are the new song's (a deleted bar has its old one).
- A note is compared with everything it is held for, so a held note cut in two isn't a change to the note; if nothing else changed there, the bar is "written differently". The same fret counts as moved up to a minim away, else as removed and added.
- It is empty only when the songs are equal. What it can't name gets a general line ("Something the tab doesn't show changed"). Such a detail can go unnamed when the same bar also has a change it can name (how notes are beamed, for example).
- `bars` has a bar for a time signature, key or swing only where the change starts, not every bar it carries on to.
- Tests: `SongChangesTests` (21). Red first: `out/s93/red.log`, `out/s93/red2.log`. Full check: `out/s93/check.log`.

### S9.4 — Talking to the AI (done 2026-12-24)
- In `Assistant/`: `AssistantConversation` (the chat: up to 10 rounds, works on a copy, remembers Keep and Discard, tells the AI of the player's own edits, puts everything back when an answer fails), `OpenAIFormat` (the only file that knows OpenAI's format), `AssistantConnection` (key, address and network), `AssistantPrompt` (rules and tools), `AssistantProblem` (messages). `tabtool ask`, `scripts/ai-check.py`. **The app itself still doesn't use any of it and never goes online**; the README changes in S9.5.
- Prompt: the tested one, with pitches as shapes and the paragraph about chords, so questions and edits share one. The facts come in S9.6.
- Decided while building: redirects are never followed; no cookies, cache or proxy (for a local model); a server's own error text is never passed on; a bar left unfinished goes back to the AI as another round; if the player edits before the AI's first change, that change isn't made and the AI is told; "Nothing in the song was changed." is said when the AI tried and nothing changed (S9.6 decides what to show when it claims an edit without trying).
- The tests' saved answers are written by hand in OpenAI's format; the live run confirmed the format.
- Live, OpenAI GPT-6.2 Sol ($0.32): 18 of 18 edits, tune and bass kept in 6 of 6, 100% of the first message from the cache. The first count was 15: `ai-check.py` called a note that had moved "lost loudness", which the experiment's rule doesn't. The experiment's own judge gave 18 of 18 (`out/s94/spike-judge.py`), so the script was put right and the same results judged again (`--again`). Results: `out/ai-check/2026-12-24-192420`.
- Live, Qwen4 35B on this Mac, first run: **13 of 18, and the plan asks for 14** (thumps 5 of 6, simplify 3 of 6, ring on 5 of 6; tune and bass kept in 3 of 5). The experiment's own judge agrees. All five failures are the model's: one thump left out, two bars with a different tune, one bar set to the notes it already had and called simplified, let ring marks put on in place of held notes. Results: `out/ai-check/2026-12-24-192419`.
- Found in that run: Qwen4 in LM Studio often gives the same call twice in one answer, and both were run. Now a call that repeats the one just before it is done once and the model is told (red first: the edit was made twice). None of the five failures had such a repeat. The first live runs were made before this fix.
- The user chose to improve the prompt for local models only. `AssistantPrompt.reminders` comes after the song, for "This Mac" only; OpenAI's prompt and tools are unchanged, so it wasn't run again. Simplify is spelled out as a recipe (copy what starts at @1–@4), because "keep the first note of each beat" was read as every written beat.
- Tried on 20 bars that the check doesn't use, the same 20 for both (`out/s94/holdout.py`): 16 passed with the reminders, 12 without; tune and bass fully kept in 8 and 4. The wording was adjusted on 10 of them, where both prompts passed 9; on the other 10 it was 7 against 3.
- Live, Qwen4, second run, with reminders: **14 of 18** (thumps 5 of 6, simplify 3 of 6, ring on 6 of 6; tune and bass kept in 4 of 4). Just enough, and one edit either way is luck. **Simplify is no better on the check's two bars**, and S9.11 asks for 4 of 6. Seen: the model leaves out everything (melody null), or says it is done without calling the tool. Results: `out/ai-check/2026-12-24-202045`.
- `thePlaceIsSaid` failed now and then: its helper wrote JSON in no fixed order. Fixed, and it now also compares the bytes sent.
- Tests: `AssistantConversationTests` (25). Red first: `out/s94/red.log`. Full check: `out/s94/check3.log`.

### S9.5 — Settings for AI (done 2026-12-25)
- The user picked design B (`out/s95/ai-settings-designs.html`, made by Sonnet; https://claude.ai/artifact/MnMnEP8sPzA3WwB4LetXxd): Settings has two pages, Tab (what was there, unchanged) and AI.
- Engine: `AssistantModels.swift` asks for the list of models, which is also how a key is checked (free, nothing of a song is sent). OpenAI's list shows GPT-6 and later chat models, without dated copies. New messages for a key without permission, a spending limit reached, and no models.
- App: `AssistantSetting` (provider, a model for each, address; in the preferences), `KeyStore` (the key; the Keychain, or memory in test runs), `AssistantSettingsViewController`. A key is kept only after OpenAI accepts it, and is never shown again. Only Check goes online.
- Settled: plain `http://localhost` needs no `NSAllowsLocalNetworking`.
- The app finds the key without reading it. Nothing reads it until S9.6, so whether macOS asks after a rebuild shows only then.
- No test uses the real Keychain or a real account. The user tried their own key in the installed app on 2026-12-25, and it works as expected.
- With a saved key there is no Check button, as in the design: to get a new list of models, remove the key and paste it again.
- The help links open the README on GitHub, so they work after the next push.
- Tests: `AssistantModelsTests` (6), `AssistantSettingTests`, more in `SettingsWindowTests`. Red first: `out/s95/red/`. Pictures: `out/s95/app/`. Full check: `out/s95/check3.log`.

### S9.6 — Asking questions (done 2026-12-25)
- The user picked "A, 1a 2a" (`out/s96/ask-designs.html`, made by Sonnet; https://claude.ai/artifact/2a8g9ezqWyRGuKbsZdmTiB): a chat in the side panel, three example questions while it is empty, and a New Chat button. ⌘J opens it, Esc goes back to the tab.
- Engine: `SongFacts` works out the key, the role of each chord name and the bass line for the bars asked about, and they go with every question. The conversation counts all the tokens it used.
- App: `AssistantSession` (one for each song window), `AskPanelViewController`, `AskExchangeView`, `QuestionBox`, `AnswerText`. Ask keeps its own panel width (340); below 216 it is a symbol.
- Decided while building: a long answer is shown from its question on, not from its end; another model, key or track starts a new conversation under the old answers, with a note; a change the AI makes is dropped, with a note, until S9.7; while the question box has the keyboard, no key acts on the song.
- The key is read at the first question, away from the main thread, and kept in memory until the settings change or the song closes.
- Screenshots: `--ask Fixtures/assistant/<name>.json` (`SavedAsk.swift`; made-up answers, a pretend key).
- Screenshot mode now waits for answers, which let macOS open the flags' values as files and stop at an error box (0 of 16 pictures finished). `NSTreatUnknownArgumentsAsOpen` is off there now (16 of 16).
- An Objective-C exception inside an app test can show up later as a crash in `ScoreView.isFlipped`; look for "exception" in `build/t.log`. Here it was ⌘Z after a test had set the text view's `string` itself.
- Tests: `SongFactsTests` (13), `AskPanelTests` (20), `SavedAskTests` (3), more in `AssistantConversationTests` and `LaunchOptionsTests`. Red first: `out/s96/red/`. Pictures: `out/s96/app/`.
- Live with Qwen4 (free, 2026-12-25; answers in `out/s96/live/`): at first it refused one of the four questions ("my role is to modify the tab"), so its reminders now say what to do with a question, and the facts say when a bass line goes "up and down". After that, 12 of 12 answers had the key and every chord name right. Explanations still have slips: it often calls a bass line that turns a descent. Thinking that ends in `</think>` is cut from local answers.
- Qwen4's edits with the facts: 13 of 18 (`out/ai-check/2026-12-25-191444`), against 14 of 18 in S9.4: no real difference. OpenAI's prompt is unchanged, except for the facts.
- Live with Sol (2026-12-25): the key, every chord name and the bass lines are right in all four answers (`out/s96/answers.md`). Its edits with the facts: 18 of 18 for $0.17 (`out/ai-check/2026-12-25-194429`), against 15 of 18 in S9.4. So one prompt works for questions and edits.
- Keychain, seen by the user: at the first question macOS asks for the password ("Tirando wants to use your confidential information…"), and after that not again for the same build. Whether it asks after a rebuild wasn't tried (the user skipped it), so the README still says it may.
- `scripts/check.sh` failed once on `ThumpViewTests.theMenuHasItAfterPopAndTicksIt` and passed twice after, with the same code: probably because Tirando was opened during the tests (the test copy counts as the same app). Leave it closed or untouched while tests run.
- A test key for the live checks goes in the Keychain with `out/s96/save-key.sh` (`security … -w` on its own cuts a pasted key off at 128 characters).

### S9.7 — Edits and the comparison (done 2026-12-25)
- The user picked "B, 1a, 2a" (`out/s97/changes-designs.html`, made by Sonnet; https://claude.ai/artifact/56rnkjxw522fnLf2McE962): the changed bars once, in the tab's place, with the changes marked and a Before | After switch.
- Engine: `ChangeMarks` (where each change is marked, and the key) and `ChangeMarksDrawing`; `TabLayout(bars:)` lays out only some bars, with their own numbers; `NoteEditor.replaceSong` is Keep, one undo step ("AI Edit").
- App: `AssistantEditing.swift` (the lock and its notice), `ComparisonView.swift`, `EditCard` in the chat; `AssistantSession` keeps each edit and what became of it.
- The lock: every way to edit asks `refusesEdit()`, which says why. Should one be missed, the editor's `didSet` puts the old song back.
- Decided while building: words being written in the lyrics box are saved when the lock starts, and as the song is then different, the AI is told and has to make its change again. The song can still be changed while the comparison is open (undo, the Bar panel, menus), which greys Keep out. A reply goes on from the edit that waits.
- Left for S9.8, as planned: Play Before and Play After, and "Look again" on an edit in the chat.
- The app code was written before its tests had been seen failing, so they were run with the wiring switched off first: 24 tests failed, as they should (`out/s97/red2.log`). Engine, red first: `out/s97/red1.log`.
- `AskPanelTests.aChangeItMakesIsNotUsed` is gone: it tested that changes are dropped, which was only so until this slice.
- Screenshots: a question in `Fixtures/assistant/` can have several saved answers (`bodies`) and something done after them (`then`), and `--keys` come after the answers. Pictures: `out/s97/app/`. Blue buttons that appear late (Keep, the lyrics box's Done) are grey in such pictures.
- Nothing was asked of a real AI in this slice; all tests use saved answers.
- The user approved the snapshots `changes` and `changes-dark` on 2026-12-25. Full check: `out/s97/check.log`.
- Tests: `ChangeMarksTests` (12), `AssistantEditTests` (15), `ComparisonTests` (9), more in `EditingTests` and `SavedAskTests`.

### A key to the marks (done 2026-12-25, after S9.7)
- Asked for by the user, who picked "A, 1a" (`out/s97-key/key-designs.html`, made by Sonnet; https://claude.ai/artifact/D8KGvVKsr6BHPDKfzXCZLV): Settings › AI explains the six marks under its settings, each on a small piece of tab; a round “?” beside the small key in the comparison opens it.
- Engine: `ChangeExample`, placed by hand but painted by the code that paints the real marks. App: `MarksKeyView`; `ComparisonView.helpButton`.
- The page is 540 points high (308 before). The key follows the settings, so there is no gap before anybody is chosen; the room under it is empty then, because the window never changes its size.
- `SettingsWindowTests.theAIHasAPageOfItsOwn` said the AI page is 200 points shorter than the Tab page. Design A makes that untrue; it now checks for exactly 540 points, and still shorter than the Tab page.
- The user approved the snapshots `change-examples` and `change-examples-dark` on 2026-12-25. Full check: `out/s97-key/check.log`.
- Tests: `ChangeExampleTests` (4), more in `SettingsWindowTests` and `ComparisonTests`. Red first: `out/s97-key/red/`. Pictures: `out/s97-key/app/`.

### S9.8 — Hear, revise, reopen (done 2026-12-25, approved by the user)
- Engine: `PlaybackPerformance(song:track:playing:swing:)` plays exactly the bars it is given, one after the other.
- App: `ComparisonPlayback.swift` (only the changed bars, at the practice tempo, with the metronome if it is on, no count-in); in `ComparisonView` the Play button, the strip that says what is heard, and Close for an edit that is looked at again; "Look again" in `EditCard`; `AssistantSession.look(at:)`.
- Decided while building: switching Before | After while it plays goes on from the same moment in the other version. While a comparison is open, Space and the play bar play the version shown, unless the song itself was already playing. An edit looked at again has Close where Keep and Discard were, and Esc closes it too; a waiting edit goes on waiting meanwhile.
- A reply starting from the waiting edit, and the AI being told of Keep and Discard, were built in S9.4 and S9.7; their tests are `AssistantConversationTests` and `AssistantEditTests.aReplyIsComparedWithTheOriginalAndReplacesTheEdit`.
- Screenshots: `--play` with `--ask` shows a change being played, silently; `then` can be "keep and look again" (`Fixtures/assistant/looked-at-again.json`). A sidebar without a marked section in such pictures is a limit of the pictures.
- Red first: `out/s98/red/`. Pictures: `out/s98/app/`. Sound of bars 2 to 6 of Soft Spot: `out/s98/sound/before.wav`, `after.wav`. Full check: `out/s98/check.log`.
- Nothing was asked of a real AI in this slice.
- Tests: `PlaybackPassageTests` (3), 12 more in `ComparisonTests`, more in `SavedAskTests`.
