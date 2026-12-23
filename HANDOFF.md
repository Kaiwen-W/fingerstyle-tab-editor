# Tab Editor handoff · 23 December 2026 (M5 Playback is built; M6 Standard notation is built; M7 PDF export is built)

## 1. Goal
**S7.2 Export PDF in the app** (plan.md §3): built (A, 1a 2a 3b; where it is saved: A, 1b), approved and committed. Engine `PDFExport.swift` (names, never replaces); app `ExportBox.swift` (the box), `ExportPDF.swift` (the command, the message), `ExportSetting.swift`. Sheets have a Return key only while they are the front window, so tests call `becomeKey()`. Then ask before M8.

## 2. Status
M5 (S5.0–S5.6) is done, pushed and installed. S6.0 is done: staff and tab share one spacing, and the staff ignores the capo (both in plan.md S6.0). S6.1 is done (the staff's pitches, only in `tabtool render --notation` and snapshots). S6.2 is done (rhythm on the staff, same places). S6.3 is done: techniques on the staff, and the Tab / Staff + Tab switch (⇧⌘N).

## 3. Done this session (all on `main`, all pushed)
- `adb8099` S5.0 spikes · `aabd2f0` S5.1 events · `87894d7` S5.2 bar order · `a279a82` S5.3 how the hands play.
- `93a2e5e` S5.4 play/pause with a following cursor · `023a8fb` a slap silences only the low E and A.
- `20c92a3` S5.5 practice controls. Engine `Playback/PlaybackClicks.swift`, `Sound/GuitarMixer.swift`; app `PracticeControls.swift`, `PracticeStripView.swift`, `LoopMarks.swift`, `PlaybackController.swift`.
- `5c00181` S5.6 recordings copied into the app at build time (`project.yml`, `scripts/build-app.sh`, `SoundLoadingTests`). `~/Applications/Tab Editor.app` is this version.

## 4. In progress
- No code is half finished. S6.3's code: engine `StaffTechniques.swift`, `StaffTechniqueMeasuring.swift`, `StaffTechniqueLayout.swift`; app `TechniqueSetting.showStaff`, `DocumentWindowController.staffControl`. The S6.0 spike is throwaway code in `out/s60/` (not in git).
- `references/` is the user's: leave it untracked.

## 5. Verification (rerun at handoff, code as in `5c00181`)
- `scripts/check.sh` → `ALL CHECKS PASSED`: 558 engine tests in 44 suites, 292 app passes, 0 failed or skipped, 7 files IDENTICAL and 7 edited copies MATCH (`out/s56/handoff-check.log`). It includes the app tests.
- Run for S5.6: `scripts/build-app.sh --check` (23 recordings, signature valid); a copy without `SoundBanks/` builds; the installed app draws a song window in screenshot mode.
- `gp5-examples/` unchanged (sha256 `8dfa3e84…`, `2f1a463f…`).
- UNVERIFIED: S5.5 and S5.6 by ear (loop seam, 50–70 % tempo, click sound and loudness, dragging a bracket while playing, sound from the installed app). The user tried S5.4 ("it all works") but has not reported on S5.5 or S5.6.
- UNVERIFIED: audio workload was measured in S5.4 (at most 0.2 of 10.7 ms), not again after S5.5 changed the mixer; Bluetooth delay; the ⌥ practice keys on a real keyboard. Older hand checks are listed in progress.md "Next".

## 6. Tried and failed
- Apple's sampler + `AVAudioSequencer`: a slide bends every note on that sampler, and the cursor ran 1–11 ms ahead. Replaced by our own mixer (S5.0c). Don't go back.
- Computer-made thumps and slaps sounded wrong to the user; their own recordings are used.
- S5.5: the hand's few ms of unevenness were stored in song time, so half speed doubled them. They are real time now (`SoundCue.late`, `stopsLate`). Anything about the hand or the room belongs in real time, not song time.
- S5.5: `carryOn` during a count-in played the notes before the start. `State.from` is now carried over, and the app restarts the count-in instead.
- Finding notes in rendered sound by looking for silence fails when they are close: strings take about 0.4 s to die away. Space test notes 0.5 s apart.
- Checking recordings one by one while also processing them took over a second to notice a missing file. `GuitarRecordings` reads all first.
- S5.4: restarting in the same window interrupted itself, hence the `owner` parameter in `SoundPlaying.play`.

## 7. Decisions
- The user's choices and all rules are in plan.md under each slice.
- S5.5, mine, recorded in plan.md "Built as chosen, plus": Back to Start goes to the loop's start; ⌘L with other bars selected loops those; the loop follows its music when bars are inserted or deleted; practice settings belong to a window and aren't saved.
- S5.6: the GitHub repository is public, so the recordings stay out of git and the build copies them in. The `.sf2` chooser was dropped with the user's agreement.
- An older test changed because the feature now exists: the Play menu list (`thePlayMenuShowsItsKeys`). The user was told.

## 8. Gotchas
- `SoundBanks/` and `references/` exist only on this Mac. The user was asked to back them up; not confirmed.
- Audio thread (`GuitarMixer.render`): never wait or allocate. Commands go through `Mutex.withLockIfAvailable`, the position through atomics. `kept` keeps a performance alive while the audio thread may use it.
- With a loop on, `playedEvents` has its own times starting at 0; `events` is always the whole song. The time shown is the song's.
- macOS 27: `engine.connectNode(_:to:format:)`, not `connect`. `swift format lint` crashes on `private var (a, b): (T, T)` in a type with its own `init`.
- The two warnings in `TabDocument.swift` (lines 123 and 149) show in the xcodebuild log, also before S5.5's code was added; the build passes.
- Quick app loop: `xcodegen generate --quiet`, then `bash out/s54/apptest.sh Suite1 Suite2` (git-ignored; log `out/s54/apptest.log`, read it with `grep -a`). Don't run two xcodebuilds on `build/DerivedData` at once.
- Screenshots of practice: `scripts/app-screenshot.sh out/x.png light gp5-examples/soft-spot.gp5 --practice --keys "cmd+l opt+["`; with a loop, `--play` counts from the loop's start.
- Tests that index a list first need `try #require` on the count: a crash hangs the app-test host. GP5 stores 7 tuning slots: use `track.stringCount`.
- MuseScore reads lyrics oddly (starting bar as a beat, trailing `-`): only write lyrics through `LyricText.text(for:)` / `storeLyrics`.
- zsh: unmatched globs abort; `ls` is aliased (`command ls`); the zoxide notice is harmless.

## 9. Next steps
1. S7.3 (View › New Sections), S7.4 (View › Appearance) and S7.5 (Settings…, ⌘,) are approved and committed. S7.1 and S7.2 are done, pushed and installed: ask before M8. The user still has to try a real export and Other Folder…. 
2. Fix anything the user reports by ear about S5.5 or S5.6 first, starting with a failing test.

## 10. Questions for the user
- How do loops, slow tempo and the clicks sound? Any song and bar where something is off.
- Are `SoundBanks/` and `references/` backed up? (a) copied elsewhere, (b) a private repository, (c) leave it. Recommended: (a).
