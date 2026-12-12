# Coordinating a fresh session

Start with the user's request, `PROGRESS.md`, `git status -sb` and `git log -5`.
Choose one outcome and a test that could contradict it. Verify inherited claims
against evidence; `ctx` is a locator. The November 11 decision counted six
[write-disabled sessions](../audit/stage3/write-denied-2026-10-31.md) as a negative result.

## Divide work

GPT-6.3 Astra coordinates. Prefer scoped Opus and Neon workers when needed;
reserve fresh Astra sessions for difficult subproblems.
Give each worker a disjoint write set or a clean worktree. For a self-contained
second opinion, pipe a sanitized packet to `nix run .#session -- opus` (Claude
Opus 5.5 high) or `nix run .#session -- neon` (Gemini 4 Neon high).
These use the signed-in local CLIs in a temporary directory; don't include
private payloads. A directory is not a security sandbox.

> Objective and why • base revision • allowed inputs and owned paths •
> acceptance probe • budget/stop • return evidence, changes and uncertainty.

Prototype questionable assumptions before specifying them. For consequential
changes ask an independent reviewer for a realistic counterexample affecting
inference, leakage, accounting or data loss. One pass by default, a second
only for a material redesign. Then test, narrow the claim or surface the
unresolved choice. Never make unanimous model agreement the exit condition.

## Leave the next session a small record

- Git owns the diff. In the commit body include **why**, checks and limitations;
  use `Agent:` trailers for actual models and roles. `git log --format=fuller`
  reconstructs authorship. No separate diary for routine edits.
- For a decision changing an experiment, data access, deployment or research
  direction, append a dated entry in [decisions](../audit/decisions.md):
  actor and source of authority, choice, alternative, evidence, uncertainty,
  reversal or reopening trigger. Corrections append. For judged work preserve
  criteria, input identities, model actually served, scores and failures.
- Update the active `PROGRESS.md` row when work starts, evidence changes,
  a blocker appears or the item closes. Track owner, verified revision,
  check or result link, and next decision. Condense closed waves at handoff.
  Label failed machinery, inconclusive evidence and negative results separately.
  Keep disposable prompts, traces and work products outside the repo.
