# Tab Editor handoff · 22 December 2026 (S3.2 committed, S3.3 built)

## 1. Goal
S3.1 "Cursor, Go to and shortcut map" (plan.md §3 M3, rewritten this session). Acceptance: failing-first tests (`--keys` screenshot replay, `CursorTests`, `GoToTests`, app tests) then passing; cursor A visible and moving in light/dark screenshots; ⌘F Go to panel works; `scripts/check.sh` prints `ALL CHECKS PASSED`; map in plan.md §5 (done).

## 2. Status
S3.1 (`3a3dcda`) and S3.2 (`eec56a9`) committed. S3.3 built test-first and checked; not committed yet (the user sees screenshots and the explanation before every commit). Details in progress.md "S3.3". AGENTS.md has an uncommitted model-table edit (5.5 → 5.6) not made by me; left alone.

## 3. Done this session
- No commits. HEAD is `0e480ce` (WIP handoff), last product commit `45f7824`; `main` is 2 ahead of `origin/main` (`7b61129`). Nothing pushed.
- Uncommitted: `plan.md` (S3.1 rewritten with every decision; S4.4 gains "Go to lyric"; open question 4 closed; new §5 shortcut map) and `progress.md` (Next).
- Design pages (git-ignored, in `out/s31/`): `cursor-designs.html` (private https://claude.ai/artifact/7DUJK2hynAqFyDEyc93fws) and `goto-designs.html` (https://claude.ai/artifact/3qYAiXia1SJNXR3X1uSYch), each with a `*-local.html` copy for opening from disk. Data used: `bars-1-8.json` (Soft Spot bars 1–8, from `scripts/tabtool json`). The JS `follow()`/`act()` in `goto-designs.html` is a working reference for the cursor rules.

## 4. In progress
- Nothing half-done. What S3.1 added, the red/green logs and the screenshots are listed in progress.md ("S3.1 — Cursor, Go to and shortcut map").

## 5. Verification (run at handoff)
- `git status`, `git log --oneline -10`, `git diff`: only plan.md and progress.md modified; untracked only `.claude/scheduled_tasks.lock`, `references/artificial-harmonic-reference.png`, `references/notation-reference.pdf` (keep untracked).
- `scripts/check.sh` → `ALL CHECKS PASSED` (strict lint, references, XcodeGen, 167 engine tests in 21 suites, 6 files IDENTICAL + MATCH + MuseScore opened, app 71 passed / 0 failed / 0 skipped). Log: `out/s31/handoff/check.log`.
- `scripts/build.sh` (Debug) → exit 0. Log: `out/s31/handoff/build.log`. No failing tests.
- UNVERIFIED this session: Release build and `scripts/test.sh --release PerformanceTests` (no code changed since they passed at `0e480ce`); both design pages on a phone-width screen; the published pages on claude.ai (only local headless-Chrome screenshots checked: `out/s31/page-check.png`, `goto-check.png`).

## 6. Tried and failed
- No code was attempted. Minor process failures:
- The prompt asked for "Sol" (GPT) designs; Claude Code can only launch Claude models. Used Sonnet per AGENTS.md ("if you are Opus, use Sonnet").
- A page published as an Artifact must have no doctype/html/head/body; opened from disk it renders in quirks mode. Wrap a copy (`*-local.html`) for local viewing and `"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --screenshot=… file://…`.
- In the demo, ⌘←, ⌘[ and ⌘] are browser Back/Forward and ⌘F is browser Find; the pages add on-screen key buttons. Not an app problem.

## 7. Decisions (all user-approved 2026-12-21; recorded in plan.md S3.1/§5)
- Cursor A "Outlined slot" + bottom status bar ("Bar 2 of 89 · Intro · Beat 3 of 7 · Voice 1 (melody) · B string · Eighth note · Fret 5"); grey when window inactive; dashed in an empty bar.
- ←/→ step through every moment (union of both voices' beat starts), stop at song ends, never add beats. Cursor takes the voice of the number it lands on (voice 1 wins a shared string); empty slot keeps voice if it has a beat there, else the voice that does. Applies after ↑/↓ too.
- Tab/⌥↑/⌥↓ switch voice; if that voice's beat started earlier the cursor snaps back to its start (always on an editable beat). Held notes stay hidden. Start: bar 1, first moment, string 1, voice 1.
- Go to is in S3.1 (plan originally had only cursor + map): ⌘F opens a floating panel over the dimmed tab (option 2); plain number = bar only; words match sections; ⌘B/⌘S/⌘L narrow (same key again = All; they never save/select/loop there); Return goes, Esc/click outside closes; ⌘F reopens with last search highlighted; out-of-range says "Soft Spot has 89 bars". Lyric search waits for S4.4.
- Shortcut map: ⌘J dropped (⌘F replaces it), ⌘, added for Settings, Tab kept. Only the "Move" and "Go to" rows are built in S3.1.

## 8. Gotchas
- `TabLayout` skips beats with `status == 0` (`TabLayout.swift:209`), so layout beat order ≠ model beat index; an empty bar has no columns (`BarSpacing.placed` returns no positions) so the cursor needs a fallback x.
- Column x positions are internal (`PlacedBar.positions` in `RhythmLayout.swift:7`, `MeasuredBar.ticks`); `TabLayout.Bar` exposes only notes and left/right. Click mapping needs a public per-bar tick→x (and per-voice beats) added to `TabLayout.Bar`.
- Tied notes aren't drawn; where both voices hit one string at one moment, voice 1's number is shown.
- Both real songs use two voices in every bar; no real file has empty voices or lyrics (`Fixtures/generated/lyrics-thump.gp5` has "one two … eight").
- `RhythmStyle.allCases` order is under, split, numbers (⌘1–⌘3). Page coordinates: `ScoreView.tabOrigin` + layout × `zoom`.
- Shell: `ls` is aliased (ignores `-l`; use `/bin/ls`); every command prints a zoxide warning (harmless); zsh aborts a command on an unmatched glob.
- `scripts/build-app.sh` installs outside the repo (needs the user's OK). `out/` is git-ignored.

## 9. Next steps
1. When the user approves: commit S3.3 (code, tests, fixture + reference, tools/pygp, project.yml, plan.md, progress.md, HANDOFF.md). Not AGENTS.md, `.claude/`, `references/`.
2. Ask before S3.4 (durations and beats; UI slice: mockups by the lower-level model first).

## 10. Open questions / blockers
- Should Go to (⌘F) and the Move keys also appear in a menu (e.g. a Go menu)? Not in the approved mockups, so not built.
- Still pending from M2 (user's own checks): Finder double-click and Open Recent after `scripts/build-app.sh`, pinch zoom, preference persistence across launches.
