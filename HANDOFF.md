# Tab Editor handoff · 21 December 2026

## 1. Goal
S2.8 closes M2. A 100-bar GP5 must decode and lay out in under 1 s, reflow in under 50 ms and scroll smoothly on the user's Mac.
Next is S3.1 in `plan.md`. Deliver a visible cursor, bounded keyboard navigation, click targeting, screenshot keystroke replay and a user-approved shortcut map.

## 2. Status
Done — M2 verified. S3.1 has not started.

## 3. Done this session
- `24482b0` S2.6 added left-hand techniques and note types in `Packages/TabKit/Sources/TabRender/TechniqueLayout.swift` and `TabDrawing.swift`. Eleven snapshots approved.
- `1ae577a` fixed display-dependent screenshot colours in `App/Sources/WindowSnapshot.swift` and added a Display P3 regression.
- `7b61129` S2.7 added right-hand marks, chord diagrams, grey fingering and hit-label preferences, joined slide tips and compact harmonic brackets. All 13 affected snapshots approved.
- `45f7824` S2.8 added `Packages/TabKit/Tests/TabKitTests/PerformanceTests.swift`, fixed Release compiler diagnostics in `ReferenceJSON.optional(_:)` and `TabDocument.read(from:ofType:)`. The user confirmed smooth scrolling in Soft Spot.
- The WIP commit containing this handoff records `progress.md` and the existing `AGENTS.md` model table. No product edits during handoff.

## 4. In progress
- No half-finished code. On `main`, last product commit `45f7824`, local `origin/main` at `7b61129` when checked. No fetch or push.
- Keep `.claude/scheduled_tasks.lock`, `references/artificial-harmonic-reference.png` and `references/notation-reference.pdf` untracked per user.
- First S3.1 deliverable after authorisation is a design page. First planned code after selection is a failing screenshot argument/replay test for `App/Sources/LaunchOptions.swift` and `AppDelegate.saveScreenshot(to:)`.

## 5. Verification
- Ran `git status`, `git log --oneline -10`, `git diff`, `git diff --cached` and `git status --short -uall`. Initially only the model table and three files above, nothing staged.
- `scripts/test.sh --release PerformanceTests` passed. Nine samples, medians 3.92 ms read + layout and 3.84 ms re-layout. First sample 12.16 ms and 3.91 ms. See `out/handoff/performance.log`.
- `scripts/check.sh` printed `ALL CHECKS PASSED`. Strict Swift format lint, reference check, XcodeGen, 167 engine tests in 21 suites, six identical round trips, edited copies matched PyGuitarPro and opened in MuseScore. `scripts/test-app.sh` passed 71 cases, 0 failures, 0 skips. No failing tests. See `out/handoff/check.log`.
- `scripts/build.sh` passed Debug. Release passed via `xcodebuild build -project TabEditor.xcodeproj -scheme TabEditor -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData`. Both compile and typecheck. No separate typecheck command.
- UNVERIFIED this pass — fresh installation, Finder associations, Open Recent, pinch zoom and preference persistence across real launches. No installer run.

## 6. Tried and failed
- `WindowSnapshotTests.snapshotShowsTheWindowContent` failed with the external display primary. Drawing in the display profile clipped red before conversion. `WindowSnapshot.pngData` tags the empty bitmap sRGB before `cacheDisplay`. Keep the raw pixel test and backing scale.
- Bar 5 of `Fixtures/generated/techniques.gp5` deliberately combines opposing slide directions. Independent strokes crossed into Xs. Join only paired endpoints at the string. The final `<5>` is a separate natural harmonic.
- The first compact-bracket test allowed the original Arial signs (5.5 pt wide). The corrected test measures each bracket at 8×, including `<12>` and `<(5)>`. See `out/s27/bar5/compact-red.log`.
- Reserving only the played fret let the next note crowd the touch fret. Reserve the entire pair plus twice the normal gap. Rhythm circles required 3.5 pt inside the pair instead of 2 pt. See `out/s27/ah/rhythm-red.log`.
- A permanent extra AH row shifted the bend release 13.38 pt from its expected position. `ArtificialHarmonicLayout.swift` now checks occupied intervals and adds a row only on collision. Keep `bendsAreArrowsUpToTheirAmount` unchanged.
- Release compilation warned about generic `value.map(number)` and document reads mutating main-actor state. Unwrap the integer directly. Publish song and overview together via `Mutex`, keeping file I/O and window creation outside the lock.

## 7. Decisions
- No speed optimisation needed. `PerformanceTests.opensAndRelaysOutOneHundredBars()` extends 89-bar Soft Spot in memory by repeating 11 bars. It checks both voices at 760 and 500 pt. Debug checks correctness. Release timing excludes disk, launch and drawing.
- View defaults to full words and hidden tab fingering. Optional tab fingers are soft grey. Future S6.3 staff fingering always uses normal ink. P.M. goes below with an upward hook.
- Artificial harmonics use spacing B, smaller touch fret and shared dashed AH range. GP5 stores pitch and octave. Recognised offsets are 12, 7 and 5 frets. Unknown combinations fall back to +12. File bytes stay unchanged.

## 8. Gotchas
- Swift 6, AppKit, macOS 27, Apple Silicon. Keep TabKit headless. Edit `project.yml` for generated project/plist changes. Real songs in `gp5-examples/` are read-only. Local evidence in `out/` is ignored by Git.
- Xcode logged a CoreDevice plug-in failure, outdated iOS simulator and process registry messages. macOS builds and tests still exited 0. Do not install system components without approval.
- `scripts/build-app.sh` replaces the installed app outside the repo. Use `scripts/build.sh` for local builds. Never approve images without explicit permission.

## 9. Next steps
1. Read `AGENTS.md`, `plan.md`, `progress.md` and this handoff. Run `git status --short --branch` and `git log -3 --oneline`. Check whether the new prompt authorises S3.1.
2. Once authorised, inspect `ScoreView.frame(ofBar:)`, `ScoreView.relayout()` and `TabLayout.barFrame(_:)` for zoom and coordinate conversion. Have Sol produce 2–3 cursor options and propose shortcuts. Get the user's choice before tests or code.
3. Start with failing replay tests, then `CursorTests` for arrows across beats, strings, bars and voices, stops at boundaries and clicks mapping to bar/beat/string. Run `scripts/test.sh CursorTests`, inspect light/dark screenshots and record the approved map in `plan.md`.
4. Run `scripts/check.sh`, show output and explain changes and risks in plain language before committing. Leave entry, deletion and undo for S3.2.

## 10. Open questions / blockers
- Start S3.1 or pause at M2? Recommend S3.1 design review if the next prompt authorises it. No technical blocker or outstanding snapshot approvals.
