# Progress

_Last updated: 2026-12-17_

## Current milestone
**M0 — Scaffold: done.** Next: **M1, starting with S1.0** (spike: what's in your files).

## Done
- Phases 1–3: interview, stack choice (AppKit + Swift package + XcodeGen), plan.md approved (draft 3).
- M0: git repo; engine package `TabKit` and an empty app shell (one placeholder window); scripts for bootstrap/run/test/format/check; one trivial test in the engine and two in the app. Verified that a failing test, a compiler warning and bad formatting each make the checks fail. `scripts/check.sh` prints `ALL CHECKS PASSED`.

## Next
- S1.0 needs approval first: create a repo-local Python virtualenv (`tools/pygp/.venv`, git-ignored) and install PyGuitarPro 0.11 into it.

## Open questions
- Commit `gp5-examples/` to git? Currently left untracked; needed before S1.2's tests can run from a fresh clone.
- From plan.md: paper size (M7), M8 hit codes, shortcut map (S3.1), tuning-change behaviour (S3.8), lyrics rule (S4.4), playback scheduling (S5.0).

## Environment notes
- `xcodebuild` prints "CoreSimulator is out of date" warnings: an iOS-simulator component on this Mac is older than Xcode 27.2 expects. Harmless for macOS builds; the scripts hide it. Fixing it means installing system components (ask the user first).
- XcodeGen 2.46.0 is installed (latest is 2.49.1); 2.46.0 works.
