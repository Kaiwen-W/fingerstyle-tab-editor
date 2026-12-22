# Tab Editor handoff · 22 December 2026 (S3.7 pushed; S3.8 committed; S3.9 started, design page first)

## 1. Goal
M3 "Edit the tab" (plan.md §3). Current slice: **S3.8 Right hand, tuning, capo** (user's choice: B, 1a 2a 3a 4a). Acceptance (plan.md): tests written and shown failing first; each right-hand technique and finger toggles by key and on screen and is undoable; tuning and capo edits keep the frets; saved files `MATCH` PyGuitarPro; `scripts/check.sh` prints `ALL CHECKS PASSED`; light and dark screenshots.

## 2. Status
S3.8 is committed; `scripts/check.sh` prints `ALL CHECKS PASSED` (`out/s38/check.log`). S3.9 is started: the user must pick from its design page (`out/s39/`) before any tests or code.

## 3. Done this session
- `c9772b0` engine-test font hang fixed (fonts load once). `3179500` docs and the handoff skill.
- `b27b69b` S3.4 lengths and beats. `80fcfef` warning when saving a bar that is too long. `bafd69a` S3.5 bars and structure (right-hand panel, Bar menu).
- `cf2cb51` S3.6 second voice: `Editing/VoiceEditing.swift`, `CursorMap` (`Cursor/Cursor.swift`), `App/Sources/VoiceSwitch.swift`, Note menu voice items.
- `5b993ba` S3.7 left-hand techniques, pushed with the user's OK. S3.8: see progress.md.

## 4. In progress
- S3.9 design page only. Untracked and to stay so: `references/` (the user's).
- `5b993ba` is pushed; never push without the user's OK.

## 5. Verification (22 Dec, the S3.7 commit)
- `scripts/check.sh`: 333 engine tests in 30 suites, 162 app passes, fixtures IDENTICAL, MATCH and opened by MuseScore. `out/s37/written-*.gp5` MATCH and open in MuseScore with the right bend sizes (`out/s37/files.log`).
- S3.8: `out/s38/check.log`, `out/s38/files.log` (MATCH, MuseScore opens).
- UNVERIFIED: real key presses, real dragging of the panel's edge, resting the pointer on a symbol. Release build and performance tests not rerun since S2.8.

## 6. Tried and failed
- Stand-ins that return nothing crash tests that index arrays (the app test host then hangs): `try #require` counts first.
- A menu item with a plain letter key takes that letter everywhere, even greyed out: use `ShowsKeysOnlyMenu` (`BarMenu.swift`) and handle keys in the tab.
- Toolbars with the same identifier share items between windows: each window has its own identifier.
- `NSSegmentedControl` draws its selection grey in our pictures even with `selectedSegmentBezelColor`: `VoiceSwitch` draws its own.
- Rests between two moments: longest-first is wrong off the beat (6/8, inside triplets); use `Beat.rests(from:to:in:)` in `VoiceEditing.swift` (private to that file).
- Keeping a voice's length by whole ticks fails for 7-tuplets (959 of 960): use `BarCheck.units` / `parts`.
- `sips --cropOffset 0 …` crops the centre; use offset 1.

## 7. Decisions
- User-approved, in plan.md S3.4–S3.6. S3.6: C, 1a 2a 3a 4a (replaces S3.1's follow-the-number rule and S3.2's "crotchet at the bar's start").
- Mine, told to the user: a new note's length carries over from the bar before; typing inside a long rest splits it; I in a free place adds a rest after the last beat.
- Five older tests changed because those choices replaced their rules: three in `CursorTests`, one in `EditingTests`, one in `DurationViewTests`.
- S3.7, stated on the page as "same whichever you pick": one undo step per press; same key takes it off; a dead note has no harmonic, bend or vibrato; vibrato/wide vibrato, accent/heavy accent and the two joining slides replace each other; nothing to join to → a message and no change; T on an empty string holds the note before.

## 8. Gotchas
- Editing: `NoteEditor` (`Editing/NoteEditor.swift`) with extensions `DurationEditing`, `StructureEditing`, `VoiceEditing`; use `locate`, `record`, `refuse`. Keys: `ScoreViewController.handle(_:)` → `handleNoteKey` / `handleBarKey`; ⇧ keys must be handled there, before the ⇧/⌃ guard. `KeyStroke` lowercases letters: ⇧S is `s` + shift.
- S3.7 storage (`Model/Measure.swift`): hammer `NoteEffects.flags1` 0x02; staccato `flags2` 0x01, vibrato `flags2` 0x40; wide vibrato is on the *beat* (`BeatEffects.flags1` 0x02); slide bitmask shift 1, legato 2, out down 4, out up 8, in from below 0x10, in from above 0x20; ghost and accents are on `Note`; dead = `NoteValue.kind` 3, tie = 2.
- Bends: points at position 0–60, 25 per quarter tone (½ = 50, full = 100, as MuseScore reads them); the fixture's full bend has `type` 1, `value` 100. Grace `transition`: 1 slide, 3 hammer-on. Tapped harmonics store the tapped fret (12 above a 5 = 17). PyGuitarPro's `techniques.gp5` (`tools/pygp/pygp.py`) has one of each to copy.
- Hammer-ons and slides are stored on the first note; `TechniqueLayout.techniqueLinks` finds the next note on that string and voice, and a held note ends and starts nothing.
- MuseScore refuses files with a bar that is too long. British note names everywhere. Shell: zoxide warning is harmless; unmatched globs abort in zsh.

- S3.8: strokes are stored as `Stroke(down:up:)` with the bytes swapped (up > 0 is a downward strum). While `waitingHand` is set, `handleFingerKey` takes letters and digits before anything else. `NSView.visibleRect` isn't clipped here: compare frames with `documentVisibleRect`.

## 9. Next steps
1. Record the user's S3.9 choice in plan.md, then write the failing tests (`ClipboardTests`). Ask before committing or pushing.
2. The user's checks for S3.7 and S3.8 in the real app are in progress.md "Next".

## 10. Open questions / blockers
- S3.9: which look, and the questions on its page.
- Reinstall the app with `scripts/build-app.sh`? It writes outside the repo; the installed copy is older than S2.6.
