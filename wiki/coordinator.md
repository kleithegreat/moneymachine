# Coordinating a fresh session

Start with the user's request, [current progress](progress.md), `git status -sb`, and `git log -5`.
Choose one concrete outcome and a check that could contradict it. Verify inherited claims against primary files or `audit/` records; treat summary notes as pointers, not proof. Update the wiki for current state; append evidence to `audit/` as its [README](../audit/README.md) describes ([ADR 0010](adrs/0010-three-layer-knowledge-layout.md)). The November 11 decision counted six [write-disabled sessions](../audit/archive/stage3/write-denied-2026-10-31.md) as a negative result (broken sandbox machinery, not zero signal).

## Divide work

For independent work use one-off commands in the model's own harness (Claude Code Opus 5.5 at high effort or higher, or `agy` Gemini 4 Neon high). **Never use Gemini Hydrogen**, including for coordination. Avoid inherited or automatic routing that can select it. Check the served model as well as the requested model; stop any route that serves Hydrogen.
Scope edits to disjoint paths or clean worktrees; a directory is not a security boundary. Supply only the inputs needed, never private payloads or holdout data.

> Objective and why · base revision · allowed inputs and owned paths ·
> acceptance probe · budget/stop · return evidence, changes, and uncertainty.

Check a realistic counterexample, then decide on the evidence. Stop when the question is answered; review rounds are not an acceptance criterion.

## Leave the next session a small record

- Git owns the diff. In the commit body include **why**, checks run, and limitations; use `Agent:` trailers for actual models and roles so `git log --format=fuller` reconstructs authorship. No separate diary for routine edits.
- For a decision changing an experiment, data access, deployment, or research direction, append a dated entry in [decisions](../audit/decisions.md) stating actor and source of authority, choice, alternative, evidence, uncertainty, and reversal/reopening trigger. Corrections append; never overwrite history. For judged work, preserve criteria, input identities, model actually served, scores, and failures.
- Update the active `wiki/progress.md` entry when work starts, evidence changes, a blocker appears, or an item closes (owner, verified revision, check or result link, and next decision). Condense closed waves at handoff, and keep failed machinery, inconclusive evidence, and negative results clearly separated. Keep disposable prompts, traces, and scratch work outside the repo.
