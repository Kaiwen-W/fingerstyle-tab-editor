---
name: handoff
description: End the session by writing HANDOFF.md so a fresh session with no memory can continue without asking anything. Records and verifies the real state only; never fixes or starts new work.
disable-model-invocation: true
---

We're ending this session. Write a handoff so a fresh session with NO memory of
this conversation can continue the work without asking the user anything. Don't
fix, refactor or start anything new while doing this. Only record and verify.

## Step 1: Check the real state (don't rely on memory of this session)
- Run `git status` and `git log --oneline -10`, and look at the uncommitted diff
  (`git diff`, plus a look at any untracked files).
- Run the project's checks from AGENTS.md and record the actual results,
  including the names of any failing tests:
  - `scripts/check.sh` (full check: must print `ALL CHECKS PASSED`)
  - `scripts/test-app.sh` if app code changed and `check.sh` doesn't already cover it
- If there are uncommitted changes, tell the user what they are and ask whether
  to commit them as WIP, stash them, or leave them. Don't decide for them.

## Step 2: Write HANDOFF.md in the repo root (replace any old one)
Write for a capable engineer who has never seen this conversation. Be concrete:
file paths, function names, commands, commit hashes. Use these sections:

1. **Goal**: what we're working toward right now (current plan.md slice or
   task) and its acceptance criteria, in 2–3 lines.
2. **Status**: one line: done / in progress / blocked.
3. **Done this session**: what changed, with commit hashes.
4. **In progress**: exactly where the work stopped. Which file, what's half
   finished, and what the next edit would be.
5. **Verification**: the commands you just ran and their results. Mark
   anything you believe works but haven't verified as UNVERIFIED.
6. **Tried and failed**: approaches that didn't work and *why*, so the next
   session doesn't repeat them. This is the most important section, so be
   specific.
7. **Decisions**: choices made this session and the reason for each,
   especially anything that differs from plan.md.
8. **Gotchas**: anything surprising you learned about the codebase, tools or
   environment.
9. **Next steps**: an ordered list. The first item should be startable
   immediately.
10. **Open questions / blockers**: things that need the user's input, phrased
    as questions with options and your recommendation.

Keep it under ~80 lines. No narrative of the session, no filler, no secrets,
tokens or credentials. Refer to env vars by name only.

## Step 3: Update the standing docs
- Update progress.md (current milestone, done, next) so it agrees with
  HANDOFF.md.
- If a decision changed the scope or plan, update plan.md and tell the user
  what changed.
- If you learned something a future agent would plausibly get wrong again,
  PROPOSE one-line additions to AGENTS.md. Don't add them without the user's
  approval.

## Step 4: Report back
Give the user:
- a 3–5 line summary
- anything that needs their decision now
- the exact prompt they should paste to start the next session
