# Coordinating a fresh session

Start with the user's request, `wiki/progress.md`, `git status -sb` and `git log -5`.
Choose one outcome and a test that could contradict it. Verify inherited claims
against evidence; `ctx` is a locator. The November 11 decision counted six
[write-disabled sessions](../audit/stage3/write-denied-2026-10-31.md) as a negative result.

## Divide work

For independent work use one-off commands in the model's own harness:
Claude Code Opus 5.5 at high effort or higher, or agy Gemini 4 Neon high.
Scope edits to disjoint paths or clean worktrees. A directory is not a
security boundary. Supply only the inputs needed, never private payloads.

> Objective and why • base revision • allowed inputs and owned paths •
> acceptance probe • budget/stop • return evidence, changes and uncertainty.

Check a realistic counterexample, then decide on the evidence. Stop when
the question is answered; review rounds are not an acceptance criterion.

## Leave the next session a small record

- Git owns the diff. In the commit body include **why**, checks and limitations;
  use `Agent:` trailers for actual models and roles. `git log --format=fuller`
  reconstructs authorship. No separate diary for routine edits.
- For a decision changing an experiment, data access, deployment or research
  direction, append a dated entry in [decisions](../audit/decisions.md):
  actor and source of authority, choice, alternative, evidence, uncertainty,
  reversal or reopening trigger. Corrections append. For judged work preserve
  criteria, input identities, model actually served, scores and failures.
- Update the active `wiki/progress.md` row when work starts, evidence changes,
  a blocker appears or the item closes. Track owner, verified revision,
  check or result link, and next decision. Condense closed waves at handoff.
  Label failed machinery, inconclusive evidence and negative results separately.
  Keep disposable prompts, traces and work products outside the repo.
