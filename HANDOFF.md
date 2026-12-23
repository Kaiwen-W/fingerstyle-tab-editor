# Tab Editor handoff · 22 December 2026 (M4 complete; next is S5.0)

> **Update, later on 22 December:** S4.1–S4.4 are installed. The S5.0 spikes are done: our own player, with the Martin HD-28 and the user's thumps and slaps (plan.md S5.0b, S5.0c). S5.1–S5.3 are committed. S5.4 (B, 1c 2a 3a) is committed and the user has tried it; S5.5 (C, 1a + 1b, 2a, 3a + 3b) is committed. S5.6 (the recordings go into the app when it is built) is committed. It completes M5; next is S6.0, after asking. Sounds are in the git-ignored `SoundBanks/`. Sections 1, 2, 9 and 10 below are older than this.

## 1. Goal
Start M5 Playback with **S5.0 Spike: audio scheduling** (plan.md §3, timebox half a day): play a hard-coded 4-bar event list through `AVAudioUnitSampler` with the built-in bank and GeneralUser GS, comparing `AVAudioSequencer` with our own scheduler on gapless looping, tempo change while playing and position for the cursor.
Accepted when the decision and the measured cursor drift are recorded in plan.md under S5.0.

## 2. Status
S4.4 Lyrics is done, which completes M4. S5.0 is not started: the user hasn't said yes to it, nor to downloading the sound bank.

## 3. Done this session (all on `main`, all pushed)
- `382f825` S3.9 selection, copy, cut and paste. Also the version installed in `~/Applications/Tab Editor.app`.
- `a0a1839` S4.1 wrist thump · `adee067` S4.2 bar text · `8e4003d` S4.3 chord names.
- `8931f4e` S4.4 lyrics (B, 1a 2a 3a). Engine `Editing/LyricsEditing.swift`, lyric search in `Overview/GoTo.swift`; drawing `TabRender/LyricsLayout.swift`; app `LyricsBox.swift`. Tests `LyricsTests`, `LyricsBoxTests`.

## 4. In progress
- No code is half finished. The first S5.0 edit would be a new throwaway spike, once the user agrees.
- `references/` is the user's: leave it untracked.

## 5. Verification (rerun at handoff, on `8931f4e`)
- `scripts/check.sh` → `ALL CHECKS PASSED`: 458 engine tests in 37 suites, 227 app passes, 0 failed or skipped, 7 files IDENTICAL and 7 edited copies MATCH (`out/handoff/check.log`). It includes the app tests.
- Run earlier for S4.4, before small final edits: `scripts/test.sh --release Performance` (relayout 4.36 ms, limit 50); MuseScore puts 60 of 60 test words under the right notes in a copy of each real song (`out/s44/check_words.py`).
- `gp5-examples/` unchanged (sha256 `8dfa3e84…`, `2f1a463f…`).
- UNVERIFIED: everything since S3.1 with a real keyboard and mouse (lists in progress.md "Next"); the lyrics box in a very small window; the app installed with S4.1–S4.4.

## 6. Tried and failed
- MuseScore's lyrics (42 small files, `out/s44/rule/`): a stored starting bar other than 1 is read as a beat, so words land in the wrong place; "- " or a `-` at the very end repeats the word to the end of the song. `LyricText.text(for:)` and `storeLyrics` avoid both. Don't write lyrics any other way.
- Undo in app tests: the test host has no events, so an `UndoManager` never ends its group. Sleeping or running the run loop doesn't help, and ending the group alone crashes the next edit. End it, then begin another (`endOfEvent` in `LyricsBoxTests`).
- S4.1: thumps at different heights on one line looked jarring to the user. Keep marks of one kind level in a row.
- Occasional app-test failures: `theMenuOpensItAndTheArrowsWorkIt`, `theNoteMenuChoosesTheVoiceAndTicksIt`, `theTechniqueMenuHasFingersTuningAndCapo` failed at `validateMenuItem` in 2 of 7 full runs during S3.9, then passed unchanged. Likely cause, inferred: another window of the test app is key, so `isTypingElsewhere` is true.
- Stand-ins that return nothing crash tests that index arrays: `try #require` the count first. A `#require` nested in another doesn't build.
- A menu item with a plain letter key takes that letter everywhere: use `ShowsKeysOnlyMenu` and handle the key in the tab.
- Rests between two moments: use `Beat.rests(from:to:in:)`. Whole ticks fail for 7-tuplets: use `BarCheck.units` / `parts`.

## 7. Decisions
- The user's choices and all rules are in plan.md under each slice.
- S4.4, mine, in plan.md "Built as chosen, plus": pasted notes bring their words; pasted text is tidied; panels, the tuning box and the track list save the words first. The document gets the words as they are typed, so ⌘S, closing and crash recovery can't lose them; ⌘S then Cancel leaves the words in the file until the next save.
- plan.md's old rule "inserting a note earlier shifts later syllables" was replaced by the user's 1a: words stay under their own notes.
- Two older tests changed with S4.4 because the feature now exists: the Note menu list (`DurationViewTests`) and the Go to lyric hint (`GoToTests`). The user was told.

## 8. Gotchas
- Every edit goes through `NoteEditor.record`, which keeps words under their notes. `Beat.word` is only a carrier while editing: never stored, always equal in `==`. `store` skips that step and is for the lyrics themselves.
- Keys: `ScoreViewController.handle(_:)`; ⇧ keys go before its ⇧/⌃ guard; `KeyStroke` lowercases letters. New boxes that take typing belong in `isTypingElsewhere` (`NoteMenu.swift`).
- Set a selection with `select(_:cursor:)`; `songChanged` clears it.
- Storage: strokes have their bytes swapped (up > 0 is a downward strum); bends are 25 per quarter tone; hammer-ons and slides sit on the first note; note kind 2 is a tie, 3 a dead note. MuseScore refuses files with a bar that is too long.
- One app suite: `xcodegen generate --quiet`, then `xcodebuild test -project TabEditor.xcodeproj -scheme TabEditor -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData -only-testing:TabEditorTests/<Suite>`. All engine tests: `swift test --package-path Packages/TabKit`.
- zsh: unmatched globs abort; `ls` is aliased (use `command ls`); the zoxide notice is harmless.

## 9. Next steps
1. Read plan.md S5.0 and plan the spike; this needs no permission.
2. Get the user's answers to section 10, then build the spike and record the decision and the drift in plan.md.
3. S5.1 (`PlaybackEventTests` first), after asking.

## 10. Questions for the user
- Start S5.0, and may GeneralUser GS be downloaded outside the repo? (a) yes to both, (b) start with the built-in sounds only, (c) wait. Recommended: (a). It must never go in git.
- Install S4.1–S4.4 with `scripts/build-app.sh`, replacing the S3.9 app? The user was asked and answered only "do push". Recommended: yes, so they can try the new keys on a copy of a song.
- Whole bars can't be pasted after the song's last bar. Add a way, or leave it? Recommended: leave it unless they miss it.
