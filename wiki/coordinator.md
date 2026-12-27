# Coordinating a fresh session

Read the user's request, [shared rules](../AGENTS.md) and [current handoff](progress.md). Check `git status -sb` and `git log -5` before editing.

Choose one concrete outcome and a falsifiable check. Verify inherited claims against primary code or `audit/` records; treat summary notes as pointers rather than proof. Keep failed machinery, inconclusive evidence, and negative results separate (for example, the six [write-disabled sessions](../audit/archive/stage3/write-denied-2026-10-31.md) were broken sandbox machinery, not zero signal).

## Divide work and safeguard model routing

Use one-off calls in the requested harness. Choose the worker by task:

- Default: Gemini Helium via `agy` (`gemini-helium-high`).
- For harder, less defined or more autonomous work: Gemini 4 Neon (`gemini-4-neon-high`).
- Use Claude Code `claude-opus-5-6` at `high` only for narrow, low-impact work where independent checks can detect omissions, instruction violations or tampering before any consequence. Keep consequential actions and sensitive inputs out of scope.

Avoid automatic routing. Check the model actually served, stop any route that serves Hydrogen and report any gap in verification.

Scope edits to disjoint paths or clean worktrees; a directory is not a security boundary. Supply only the inputs needed, and never private payloads or holdout data.

> Objective and why · base revision · allowed inputs and owned paths ·
> acceptance probe · budget/stop · return evidence, changes, and uncertainty.

Check a realistic counterexample, then decide on the evidence. Stop when the question is answered; review rounds are not an acceptance criterion.

## Leave the next session a small record

- **Git owns routine history.** Include why, checks run, and limitations in the commit body, with `Agent:` trailers for actual models and roles so `git log --format=fuller` reconstructs authorship. Keep no separate diary for routine edits.
- **`audit/` is append-only for material decisions, freezes, and results** ([audit README](../audit/README.md), [ADR 0010](adrs/0010-three-layer-knowledge-layout.md)). When changing an experiment, data access, deployment, or research direction, append a dated entry in [`audit/decisions.md`](../audit/decisions.md) stating actor, source of authority, choice, alternative, evidence, uncertainty, and reversal or reopening trigger, and record full gate memos in `audit/context/`. For judged work, preserve criteria, input identities, served model, scores, and failures. Corrections append; never overwrite history.
- **Replace the [handoff](progress.md)** when the active task, evidence or blocker changes. Give the owner, checked revision, evidence link, blocker, next test and stopping point. Keep candidate decisions in the [research agenda](research/agenda.md).
- **Keep scratch outside Git.** Never commit disposable prompts, raw transcripts, payloads, or local session notes.
