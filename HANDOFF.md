# Tirando handoff · 24 December 2026 (after S8.3)

## 1. Goal
No slice is open. Every slice in plan.md (M0–M8) is built. What comes next is the user's choice: their own checks of the app, fixes from those, or a new feature.

## 2. Status
Done: everything is committed, pushed (`main`, `f101783`) and installed. The rename to Tirando came after that: committed and installed in `~/Applications/Tirando.app`, not pushed. Nothing is blocked.

## 3. Done this session
- `1877e07` S8.1 dynamics: one letter per passage (`Dynamic.swift`, `DynamicsEditing.swift`, `DynamicsLayout.swift`; app `DynamicKeys.swift`).
- `0d18a6c` S8.2 swing: set per bar and heard in playback (`Feel.swift`, `PlaybackSwing.swift`, `FeelSign.swift`; app `FeelButton.swift`, the slider in `PracticeStripView`).
- `085f8c8` S8.3 knock, golpe and nail snare in three looks (`HitEditing.swift`, was ThumpEditing; `HitLayout.swift`, was ThumpLayout; app `HitKeys.swift`, was ThumpKey; `WaitingKey` in `FingerKeys.swift`; `TechniqueSetting.hitLook`; `scripts/make-stand-in-hits.py`).
- `944face` the user's `plan-feature` skill · `f101783` progress note.

## 4. In progress
Nothing is half finished. This file and progress.md were rewritten after `f101783`; `git status` shows whether they have been committed.

## 5. Verification
- `scripts/check.sh` at handoff, on `f101783` → `ALL CHECKS PASSED`. Engine: 717 tests in 53 suites. App: 366 passed, 0 failed, 0 skipped (362 tests). Log: `out/s83/handoff-check.log`.
- `scripts/build-app.sh`: installed, 35 recordings, signature valid, identical to the build; it opened a song with hits and drew them.
- PyGuitarPro (MATCH) and MuseScore open copies of both real songs with hits added. `gp5-examples/` unchanged in git.
- UNVERIFIED, needs the user: how the three stand-in sounds and the swing sound (timing was checked by numbers only); ⇧W then K/G/N, ⇧, and ⇧. on the real keyboard; the Settings window by hand. Older hand checks are in progress.md "Next".

## 6. Tried and failed
- Sound clips as `.m4a`: the user can't play them in VS Code. Hand over `.wav`.
- Thumb slap was planned, then dropped by the user: too close to Slap. Don't add it back unasked.
- Settings sample (`Song.sample()`): hits on neighbouring beats, or "Thump" on the first quaver, made the Verse too wide in the words look, so "run on" no longer fitted. Hits sit in pairs on beats 2 and 4 of the list (0-based). `SampleSongTests.newSectionsAlwaysShow` guards it; the last bar must stay the widest.
- `TabStyle.hitLook` as letters in the engine would change the approved `thumps` pictures. The engine starts on shapes and the app on letters, as `showDynamics` does (off / on).
- Computer-made thumps and Apple's sampler were rejected in M5. Hits come from recordings, notes from `GuitarMixer`.
- Hiding a note in Settings made the window jump; the stacks keep the space (`detachesHiddenViews = false`).

## 7. Decisions (details in plan.md under each slice)
- S8.1: A, 1a 2a 3b, and Show Dynamics in Settings. S8.2: B, 1a 2b; the Swing slider is for listening only and never saved.
- S8.3: words in the file, `(knock)` `(golpe)` `(nail)` after `(T)`, before any other text; several hits per beat, stacked; stand-in sounds kept. It differs from the first plan: no thumb slap, and a setting for the look instead of one look.
- The wrist thump follows that setting too, at the user's request: ○, W or "Thump". W is its key; T would clash with the boxed T for Tap. Starting on letters means old thumps show as a ringed W; the user was told.
- The hits' look is in Settings only, not in the View menu.

## 8. Gotchas
- The app was called Tab Editor until 2026-12-24 (see plan.md, Key decisions). `~/Applications/Tab Editor.app` is the old copy: remove it only when the user says so. The GitHub repository is still `fingerstyle-tab-editor`; renaming it needs their word too.
- The user doesn't read Swift: plain English, and design options (made by Sonnet) before UI work. New pictures need their word before `scripts/review.sh --approve`.
- `references/` and `.vscode/` are the user's and stay untracked. The repository is public: `SoundBanks/` never goes in it.
- `SoundBanks/My-guitar-hits` needs 20 files. On a fresh clone the 8 thumps and slaps come from the user, then `scripts/make-stand-in-hits.py` makes the other 12; it refuses to replace any file. The app won't play if one is missing.
- `PlaybackEvents` times are as heard (swung); `Place.tick` and `seconds(ofBar:tick:)` are as written.
- Quick app loop in `out/handoff/` (git-ignored): `b.sh` formats and builds, `apptest.sh <name> <Suite>…` runs suites, `rounds.sh 1` runs all app suites in three groups. If `b.sh` fails, `apptest.sh` still runs the old build. Never run two xcodebuild builds at once.
- `scripts/test.sh` needs a suite name; everything: `swift test --package-path Packages/TabKit`. For release: `scripts/test.sh --release <Suite>`, in that order.
- `-only-testing` with a single function matches 0 tests and still passes: run whole suites.
- Settings use `AppSettings.store`, never `UserDefaults.standard`: tests once read the user's real settings.
- `build-app.sh` replaces the installed app even while it is open: check that it is closed first.
- Settings pictures come from `SettingsWindowTests` (`out/s75/`); open menus can't be photographed.
- The audio thread (`GuitarMixer.render`) must never wait or allocate.
- App tests leave empty `TabEditorTests-*.plist` files in `~/Library/Preferences`; ask before deleting any.
- zsh: unmatched globs abort; `ls` is aliased (`command ls`); the zoxide notice is harmless.

## 9. Next steps
1. Ask the user what they found when trying the app, and what they want next (first question below).
2. Fix anything they report, starting with a failing test.
3. For a new feature, they can type `/plan-feature` (only the user can start it); it ends in an approved plan in `plans/<feature>/plan.md`.

## 10. Questions for the user
- What next? (a) try the app and report problems, (b) plan a new feature, (c) stop here. Recommended: (a), as many hand checks are still open.
- The stand-in sounds: (a) keep them, (b) record four takes each of knock, golpe and nail snare. Recommended: listen first, then decide.
- Are `SoundBanks/` and `references/` backed up? They exist only on this Mac. (a) copy them elsewhere, (b) a private repository, (c) leave it. Recommended: (a).
- Should the tests tidy up their empty settings files? (a) yes, a small change, (b) leave it. Recommended: (a).
