# Tab Editor handoff · 22 December 2026 (S3.4–S3.6 committed; S3.7 waits for the user's design choice)

## 1. Goal
M3 "Edit the tab" (plan.md §3). Current slice: **S3.7 Techniques: left hand and note types**. Acceptance (plan.md): `TechniqueEditingTests` written and shown failing first; each S2.6 technique toggles on/off by shortcut and on screen (every one listed with its key); each is undoable; saved files `MATCH` PyGuitarPro; `scripts/check.sh` prints `ALL CHECKS PASSED`; light and dark screenshots.

## 2. Status
Blocked on the user: they must pick from the S3.7 design page (§10). No S3.7 tests or code exist, and none may be written before they pick.

## 3. Done this session
- `c9772b0` engine-test font hang fixed (fonts load once). `3179500` docs and the handoff skill.
- `b27b69b` S3.4 lengths and beats. `80fcfef` warning when saving a bar that is too long. `bafd69a` S3.5 bars and structure (right-hand panel, Bar menu).
- `cf2cb51` S3.6 second voice: `Editing/VoiceEditing.swift`, `CursorMap` (`Cursor/Cursor.swift`), `App/Sources/VoiceSwitch.swift`, Note menu voice items.
- `main` is 1 ahead of `origin/main` (`cf2cb51` is not pushed). `origin/main` moved to `bafd69a` by a push at 16:42 on 22 Dec that no command of this session made. Never push without the user's OK.

## 4. In progress
- S3.7 design page: `out/s37/technique-designs.html` (made by Sonnet, checked, dead-note rule fixed). Private: https://claude.ai/artifact/PL3RT9jCtu7obKYe5eBMmY (slug `b4d1acab-9773-4b62-a7ea-6f8b33f6ab07`, version `1797960038-675c`). Sources: `out/s37/work/`, rebuilt from `out/s37` with `python3 work/build.py`. `page-*.png` there predate the last small rule fix.
- Uncommitted: `HANDOFF.md`, `progress.md`. Untracked: `references/` (the user's; keep untracked).
- Next edit: once they choose, record the choice in plan.md's S3.7 section, then write `Packages/TabKit/Tests/TabKitTests/TechniqueEditingTests.swift`.

## 5. Verification (22 Dec, code identical to `cf2cb51`)
- `scripts/check.sh` → `ALL CHECKS PASSED` in 68 s: 306 engine tests in 29 suites; fixtures IDENTICAL, MATCH and opened by MuseScore; app 144 passed / 0 failed / 0 skipped. Log `out/handoff/check-s37.log`.
- `gp5-examples/` unchanged (sha256 `2f1a463f` soft-spot, `8dfa3e84` no-punctuation).
- S3.6: files with a new thumb part (new song, copies of both songs) MATCH and open in MuseScore (`out/s36/files.log`).
- UNVERIFIED: real key presses, menu clicks and mouse clicks (tests replay them); the lists are in progress.md "Next". Release build and `scripts/test.sh --release PerformanceTests` not rerun since S2.8.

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
- Bends: points at position 0–60, 25 per semitone (½ = 25, full = 50); the fixture's full bend has `type` 1, `value` 100. Grace `transition`: 1 slide, 3 hammer-on. Tapped harmonics store the tapped fret (12 above a 5 = 17). PyGuitarPro's `techniques.gp5` (`tools/pygp/pygp.py`) has one of each to copy.
- Hammer-ons and slides are stored on the first note; `TechniqueLayout.techniqueLinks` finds the next note on that string and voice, and a held note ends and starts nothing.
- MuseScore refuses files with a bar that is too long. British note names everywhere. Shell: zoxide warning is harmless; unmatched globs abort in zsh.

## 9. Next steps
1. Ask the user for the S3.7 choice (§10); offer to commit HANDOFF.md and progress.md with it.
2. Record it in plan.md; write failing `TechniqueEditingTests` (engine) and app tests for the keys, the Technique menu and the chosen look; save the red logs in `out/s37/red/`.
3. Implement; run `scripts/check.sh`; compare saved copies with `scripts/compare.sh` and `scripts/musescore-check.sh`; light and dark screenshots; explain with risks; commit only on the user's OK; ask before S3.8.

## 10. Open questions / blockers
- **S3.7 look:** A strip under the toolbar, B panel on the right shared with the bar panel (Note | Bar), or C pop-up from a toolbar button? Recommend B.
- **S3.7 behaviour** (recommend a for each): 1 cursor on the first (a) or second (b) note for H and S; 2 B steps ½, full, 1½, off (a) or always full (b); 3 grace note: ⇧G then type the fret (a) or a box asks (b); 4 artificial/tapped harmonic 12 above without asking (a) or asks (b).
- Uncommitted HANDOFF.md and progress.md: commit, stash or leave? Recommend committing.
- Reinstall the app with `scripts/build-app.sh`? It writes outside the repo; the installed copy is older than S2.6.
