# Tab Editor handoff · 22 December 2026 (S3.8 pushed; S3.9 committed, not pushed)

## 1. Goal
M3 "Edit the tab" (plan.md §3). Current slice: **S3.9 Selection, copy/cut/paste** (user's choice: C, 1a 2a 3a 4a). Acceptance: tests shown failing first; selecting by keyboard and mouse; copy, cut and paste within and between open songs, undoable; `scripts/check.sh` prints `ALL CHECKS PASSED`; light and dark screenshots shown to the user.

## 2. Status
S3.9 is finished, passing and committed on `main` as "S3.9: selection, copy, cut and paste" (the user's OK, 22 Dec). It is not pushed: `origin/main` = `817f5ff`.

## 3. Done this session
- `5b993ba` S3.7 left-hand techniques, pushed.
- `817f5ff` S3.8 right-hand techniques, fingers, tuning and capo, pushed.
- S3.9, committed, not pushed. Engine: `Editing/TabSelection.swift`, `Editing/ClipboardEditing.swift` (new), helpers in `StructureEditing`, `TrackEditing`, `VoiceEditing`, `Cursor`, `Song`, and `TabDrawing.Highlight`. App: `SelectionEditing.swift` (new), `ScoreViewController`, `ScoreView`, `MainMenu`. Tests: `ClipboardTests`, `SelectionViewTests` (new), `MainMenuTests`, `CursorViewTests`. Docs: plan.md, progress.md, this file.

## 4. In progress
- No code is half finished.
- `references/` is the user's and stays untracked.

## 5. Verification (22 Dec, rerun just before the commit with the same result)
- `scripts/check.sh`: `ALL CHECKS PASSED`. 376 engine tests in 33 suites, 188 app passes, 0 failed; all 7 files IDENTICAL on round trip and edited copies MATCH (`out/s39/handoff-check.log`). It covers `scripts/test-app.sh`.
- `out/s39/written-{soft-spot,no-punctuation}.gp5`, saved after pasting: MATCH and exported to PDF by MuseScore (`out/s39/files.log`).
- Failing first: `out/s39/red/engine-red.log` (56 issues), `out/s39/red/app-red.log` (25 issues). Pictures: `out/s39/{beats,bars,strings}-{light,dark}.png`.
- UNVERIFIED: real keyboard and mouse (above all dragging past the window's edge, which scrolls only while the pointer moves); the S3.1–S3.8 user checks in progress.md "Next"; Release build and performance tests, not rerun since S2.8.

## 6. Tried and failed
- Occasional app-test failures: `theMenuOpensItAndTheArrowsWorkIt`, `theNoteMenuChoosesTheVoiceAndTicksIt` and `theTechniqueMenuHasFingersTuningAndCapo` failed at `validateMenuItem` in 2 of 7 full app runs, then passed unchanged. `isTypingElsewhere` (`NoteMenu.swift`) is true when another window of the app is key, so the likely cause is the test app coming to the front. Logging key-window changes in two runs caught nothing (both passed), so this is inferred, not reproduced. The tests were not changed.
- A `try #require` nested inside another fails to build ("recursive expansion of macro"); use a separate `let`.
- Stand-ins that return nothing crash tests that index arrays, and the test host hangs: `try #require` the count first.
- A menu item with a plain letter key takes that letter everywhere, even greyed out: use `ShowsKeysOnlyMenu` (`BarMenu.swift`) and handle the key in the tab.
- Toolbars with the same identifier share items between windows: each window has its own.
- `NSSegmentedControl` draws its selection grey in our pictures: `VoiceSwitch` draws its own.
- Rests between two moments: longest-first is wrong off the beat; use `Beat.rests(from:to:in:)`. Whole ticks fail for 7-tuplets (959 of 960): use `BarCheck.units` / `parts`.
- `sips --cropOffset 0 …` crops the centre; use offset 1.

## 7. Decisions
- User's choices and all S3.7–S3.9 rules are in plan.md under each slice; plan.md is up to date.
- S3.9, mine, listed in plan.md "Settled while planning": a pasted note crossing a bar line is split and tied; pasting past the end adds bars; cut bars go from every track; pasted bars keep their own time signature; refusals explain why and change nothing. The clipboard is the app's own (`TabClipboard.shared`), lost on quitting.
- `CursorViewTests.everyMoveKeyDoesItsMove` said ⇧→ does nothing until S3.9; it now checks that it selects. The user was told.

## 8. Gotchas
- Editing: `NoteEditor` plus extensions in `Editing/`; use `locate`, `record`, `refuse`. Keys: `ScoreViewController.handle(_:)` → `handleFingerKey`, `handleSelectionKey`, then note, technique and bar keys; ⇧ keys must be handled before its ⇧/⌃ guard. `KeyStroke` lowercases letters.
- Selection: set it with `select(_:cursor:)`. `songChanged` and moving the cursor by hand clear it.
- After undo the cursor is where it was before the edit, so after undoing a cut it is at the selection's moving end.
- Storage (`Model/Measure.swift`): hammer `NoteEffects.flags1` 0x02; staccato `flags2` 0x01, vibrato 0x40; wide vibrato is on the beat (`BeatEffects.flags1` 0x02); slides shift 1, legato 2, out down 4, out up 8, in from below 0x10, from above 0x20; dead = `NoteValue.kind` 3, tie = 2. Strokes are `Stroke(down:up:)` with the bytes swapped (up > 0 is a downward strum). Bends: 25 per quarter tone. Grace `transition`: 1 slide, 3 hammer-on. Tapped harmonics store the tapped fret.
- Hammer-ons and slides are stored on the first note. MuseScore refuses files with a bar that is too long.
- `NSView.visibleRect` isn't clipped here: compare with `documentVisibleRect`.
- One app suite: `xcodegen generate --quiet`, then `xcodebuild test -project TabEditor.xcodeproj -scheme TabEditor -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData -only-testing:TabEditorTests/<Suite>`.
- `TabDocument.swift` lines 112 and 138 give two old warnings that don't fail the build. Unmatched globs abort in zsh.

## 9. Next steps
1. Push S3.9 only if the user says so.
2. Reinstall the app only if the user says so (section 10).
3. Ask before starting S4.1 Wrist thump (plan.md). It starts with a Sonnet design page (2–3 options) and the user's choice, then failing tests.

## 10. Open questions
- Whole bars can't be pasted after the song's last bar (3a puts them before the cursor's bar). Add a way, or leave it? Recommended: leave it unless the user misses it.
- Reinstall the app with `scripts/build-app.sh`? It writes outside the repo; the installed copy is older than S2.6. Recommended: yes, so the user can do the real-app checks.
