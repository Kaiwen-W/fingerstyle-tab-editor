# Tab Editor handoff · 22 December 2026 (S3.1–S3.3 committed; S3.4 not started)

## 1. Goal
M3 "Edit the tab" (plan.md §3). Next slice: **S3.4 Durations and beats**. Acceptance (plan.md): `DurationEditingTests` written and shown failing first; shortcuts set length, dot and tuplet; insert/delete beats; incomplete or overfull bars flagged; all undoable; overfull/incomplete bars highlighted in light and dark screenshots; `scripts/check.sh` prints `ALL CHECKS PASSED`. It is a UI slice: Sonnet mockups first and the user picks.

## 2. Status
Done: S3.3 committed (`83c6d37`). S3.4 is **not started**; the user must say to start it.

## 3. Done this session (nothing pushed; `main` is 5 ahead of `origin/main`)
- `3a3dcda` S3.1: cursor (`TabKit/Cursor/Cursor.swift`: `CursorMap`, `TabCursor`), Go to (`TabKit/Overview/GoTo.swift`, `App/Sources/GoToPanel.swift`), `--keys` replay (`KeyStroke.swift`, `KeyReplay.swift`), status bar.
- `eec56a9` S3.2: `TabKit/Editing/NoteEditor.swift` (type/delete, 0.8 s two-digit join, whole-song undo snapshots), Edit menu.
- `83c6d37` S3.3: `Song.blank()` (`TabKit/Model/NewSong.swift`, equals `Fixtures/generated/new-song.gp5` from `tools/pygp/pygp.py make_new_song_fixture`); `App/Sources/TabDocument.swift` saves (`data(ofType:)`), backs up to `<name>.gp5.bak` in `writeSafely`/`backUp`, tracks edits in `songChanged(to:)`; autosave delay 15 s (`TabDocumentController`); File menu New/Save/Save As; Recent window "New Song"; screenshot `--new`; project.yml role Editor.

## 4. In progress
- Nothing half-done. Uncommitted and **not mine** (left alone; see §10): `AGENTS.md` (model table 5.5 → 5.6), `.claude/skills/handoff/SKILL.md`, `.claude/scheduled_tasks.lock`, `references/` (2 files, keep untracked).
- This handoff also edits HANDOFF.md, progress.md and plan.md (S3.2's two boxes ticked); uncommitted.

## 5. Verification (run 2026-12-22, tree identical to `83c6d37`)
- `scripts/check.sh` → `ALL CHECKS PASSED` in 53 s: lint, XcodeGen, 220 engine tests in 25 suites, 7 files IDENTICAL + PyGuitarPro MATCH + MuseScore opened (incl. new-song.gp5), app 110 passed / 0 failed / 0 skipped (106 tests). Log `out/s33/check-commit3.log`.
- The two runs before it hung (see §6); no test had failed (`out/s33/check-commit.log`, `check-commit2.log`).
- `gp5-examples/` unchanged (sha256 prefixes `2f1a463f` soft-spot, `8dfa3e84` no-punctuation).
- UNVERIFIED (user's checks in the real app, `scripts/run.sh`, on a copy): real ⌘S and the .bak message, the "Do you want to save…" sheet, ⌘N, crash recovery (edit, wait 15 s, force-quit, reopen), the save panel. Release build and `scripts/test.sh --release PerformanceTests` not rerun since S2.8.

## 6. Tried and failed
- **Engine tests hang (2 of 3 check runs today; twice in S2.6).** `swift test` sits at 0% CPU with no new output; 19 threads in `TabFonts.init` → `XTCopyFontWithName` → `_dispatch_mach_send_and_wait_for_reply` (fontd never answers). Waiting is useless (one run sat 11.5 h). A fresh process gets fonts at once (`osascript` NSFont probe), so fontd is alive. Workaround: `kill <pid of swiftpm-testing-helper>`, rerun `scripts/check.sh`. Likely cure: create the fonts once instead of per test thread (needs a regression test first; not attempted).
- Filling `dirtyRect` paints over the whole page (views aren't clipped to bounds): fill `dirtyRect.intersection(bounds)`.
- Using NSDocument's undo manager: typing in the Go to field marked the song Edited. Fixed with `hasUndoManager` false; edits report through `ScoreViewController.onSongChange`.
- Red run without `data(ofType:)` crashes the test host (NSDocument "subclass responsibility"): give new overrides a placeholder that throws.
- A mutating call inside `#require` doesn't compile; indexing an empty array crashes the app-test host and `xcodebuild test` hangs: `try #require` first.
- The Sonnet design agent can stop at a usage limit after finishing: check its file before rerunning.

## 7. Decisions (user-approved; all in plan.md S3.1–S3.3)
- S3.1 cursor A + status bar, follow-the-number voice rule, ⌘F floating Go to panel, shortcut map §5. S3.2 typing "straight in", empty bar gets a quarter note.
- S3.3: backup notice in the status bar for 5 s; new song = whole rest, ♩ = 120, C major, GP 5.10; standard Mac crash recovery; no other changes to Mac behaviour.
- Mine while building (told the user): new song has no tempo name (design shows "♩ = 120", not "Moderate"); sidebar keeps "No sections in this song"; S3.2's `editsAreNeverSavedAndClosingLeavesTheFileAlone` replaced by `SaveTests` (its Go to and closing checks kept); an existing .bak is never replaced; a failed backup stops the save; unstorable text is refused before the backup.

## 8. Gotchas
- Model: `Beat.status` nil normal / 0 empty / 2 rest; duration -2 whole … 0 quarter, 1 eighth; quarter = 960 ticks; notes must be in ascending string order; made-up bars need `lineBreak: 0`; `TabLayout` skips status-0 beats.
- Keys: `ScoreViewController.handle(_:)` refuses every ⇧/⌃ key before the move switch; S3.4's ⇧⌫ must be handled above that guard. `KeyStroke(name:)` takes one character (`[`, `]`, `.`) but can't name `+`; real events use `charactersIgnoringModifiers`, so ⌥1 arrives as `1` + option.
- `KeyReplay` never consults the menu bar, so screenshot mode can't save; test menu items by calling their actions.
- Save tests set `autosavedContentsFileURL` to a temp file; backups happen only for `.saveOperation`/`.saveAsOperation`.
- Window pictures are 1× (1040×680). Shell: `ls` is aliased (use `/bin/ls`), zoxide warning is harmless, zsh aborts on an unmatched glob. `scripts/build-app.sh` installs outside the repo (ask first).

## 9. Next steps
1. Ask the user: start S3.4? Commit the handoff docs, AGENTS.md and the skill (§10)?
2. On a yes: Sonnet makes `out/s34/duration-designs.html` with 2–3 options (how lengths are set and shown, the overfull/incomplete bar highlight, insert/delete beat, the tuplet menu); publish; the user picks.
3. `DurationEditingTests` (engine, next to `EditingTests`) failing first; app tests for ⌥1–⌥7, `[`, `]`, `.`, ⌥T, R, I, ⇧⌫; then implement (extend `NoteEditor` or add a sibling); `scripts/check.sh`; light/dark screenshots; plain-language explanation; commit on approval.

## 10. Open questions / blockers
- Uncommitted AGENTS.md model-table edit and `.claude/skills/handoff/SKILL.md`: commit, stash or leave? Recommend committing both with the handoff docs; keep `scheduled_tasks.lock` and `references/` untracked.
- Fix the engine-test font hang before S3.4 (regression test, then load fonts once)? Recommend yes, as a small separate fix: it makes `scripts/check.sh` unreliable.
- Should ⌘F and the Move keys also appear in a menu (a Go menu)? Not in the approved mockups, so not built.
- Pending user checks from M2: Finder double-click and Open Recent after `scripts/build-app.sh`, pinch zoom, preferences surviving a relaunch.
