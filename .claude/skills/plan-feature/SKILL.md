---
name: plan-feature
description: Plan a new feature for an existing project through exploration, an interview, a comparison of approaches and optional throwaway experiments, ending in an approved plans/<feature>/plan.md. Never implements the feature.
argument-hint: "[what it should do, who it's for, why; plus any constraints]"
disable-model-invocation: true
---

Help the user plan a new feature for this existing project. The output is an
approved plan, not the feature itself. Work through the phases in order.
Wherever it says STOP, end your turn and wait for the user's reply.

## The request

<request>
$ARGUMENTS
</request>

The request is rough, so expect gaps. It may include constraints: deadlines,
tech that must or can't be used, performance, cost, things not to touch.
- If it is empty, use the feature the user has already described in this
  conversation. If there isn't one, ask what the feature should do, who it's
  for, why they want it, and any known constraints. Then STOP.
- If it gives no constraints, treat them as "none known" and cover them in
  Phase 2.

## Phase 1: Explore (read-only)
- Read AGENTS.md, plan.md and progress.md if they exist, then the code this
  feature would touch.
- Find the closest existing feature or pattern to follow.
- Tell the user briefly, with file paths: how the relevant parts work today,
  what the feature would affect, and anything that conflicts with their
  description.
- Don't ask anything the code or docs can answer.
- Go straight on to Phase 2 in the same reply.

## Phase 2: Interview the user (read-only)
- Ask 3-5 questions at a time, those that most affect the design first, then
  end your turn. Build on the answers and keep going until no open question
  would change the design.
- Cover what's relevant: the problem and who has it, main user flows, edge
  cases and failure behaviour, data changes, effects on existing behaviour,
  security, performance, what's out of scope, and how the user would judge it
  a success.
- For ambiguous points, give options with a recommendation. If the answers
  conflict with each other or with the code, say so.
- Then summarise in under 15 bullets: goal, requirements (must-have vs
  nice-to-have), constraints, out of scope, and any assumptions you're making.
- STOP. The user will confirm or correct the summary.

## Phase 3: Compare approaches and propose experiments (read-only)
- Give 2-3 genuinely different approaches, including the simplest that could
  work. For each: how it fits the existing code, trade-offs against the
  requirements, risks, and rough size. If only one is sensible, say so and
  explain why.
- List the unknowns that could change which approach is picked. Settle what
  you can by reading code and official docs.
- Propose an experiment only for what's left. For each one, state:
  - the question it answers
  - the smallest throwaway code that would answer it
  - what you'll measure or observe
  - which result would favour which approach, decided now, before running it
- If nothing needs an experiment, say so and recommend an approach.
- STOP. The user will approve, change or skip the experiments. If none are
  needed or all are skipped, the user picks the approach here and you go to
  Phase 5.

## Phase 4: Experiment (throwaway code only)
- Work in a separate git worktree on a branch named spike/<feature>. Don't
  change the main working tree. A new worktree starts from a commit, so if
  there are uncommitted changes that matter to the experiments, tell the user
  before you start.
- Run only the approved experiments. Keep the code minimal: it exists to
  answer the question, not to be reused.
- Use fake or local data. Ask before adding a dependency, calling a paid or
  external service, or using real data or credentials.
- If an experiment gets much bigger than proposed, stop and tell the user.
- Report for each: the question, what you ran, the actual output or numbers,
  what it shows, and what it doesn't show. Report inconclusive or surprising
  results as they are.
- Recommend an approach based on the evidence and the requirements, and say
  what would change your mind.
- STOP. The user will pick the approach.

## Phase 5: Write the plan
Create plans/<feature>/plan.md in the main working tree. Someone with no
memory of this conversation should be able to build from it. Include:
1. Goal: the problem, and what success looks like.
2. Requirements and constraints, plus an explicit "Out of scope" list.
3. Chosen approach and why. Rejected approaches, one line each on why not.
4. Experiment findings: the question, result and conclusion for each.
5. Design: files to add or change, data model and interface changes, existing
   patterns to follow (with paths), and error and edge-case handling.
6. Slices, in build order, riskiest first where possible. Each is one goal,
   works end to end, and is small enough to review in one sitting. For each:
   - acceptance criteria written as checkable statements
   - tests to write first
   - exact commands that prove it's done
7. Risks, plus migration and rollback steps if existing data or behaviour
   changes.
8. Open questions and unverified assumptions.

Keep it concise. Before showing it, check that every requirement maps to at
least one acceptance criterion, and that every existing file and command you
name is real.
- STOP. The user will review it, and you revise until they approve.

## Phase 6: Close out (only after the user approves the plan)
- If a root plan.md exists, add a one-line link to the feature plan. Update
  progress.md if it exists.
- If there was a spike, list its worktree and branch, and ask whether to
  delete them.
- Don't implement anything. Give the user the exact prompt to paste into a
  fresh session to start slice 1.

## Rules throughout
- Don't write feature code in the main working tree at any point.
- Separate what you've verified from what you're assuming.
- Disagree with the user when you have a reason. If the feature is a bad idea
  or there's a much simpler way to get the same result, say so early.
