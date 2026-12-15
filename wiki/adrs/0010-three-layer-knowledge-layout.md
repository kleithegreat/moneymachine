# ADR-0010: Three-Layer Knowledge Layout; Model Policy

- **Status:** Accepted 2026-12-15 15:30 UTC (10:30 EST). The human approved the repository, wiki and audit cleanup (W16).

## Context

Current state was spread across the wiki, a 2,000-line decision log and dozens of pilot-era folders at the top of `audit/`. System pages mixed live contracts with archived v1 specifications under upper-case names. Agents could not tell which page was current.

## Decision

1. **Three layers.**
   - **`wiki/`** is the single source of truth for what is true now: status, plans, contracts and how-tos, edited in place.
   - **`audit/`** is the append-only evidence layer. `decisions.md` holds short dated pointers. `context/` holds pre-registered PASS/KILL memos and measurements. `reviews/` holds independent reviews and `criteria.md` the frozen criteria. `archive/` holds history ([audit README](../../audit/README.md)).
   - **Local `ctx` notes outside Git** hold session context and transcripts. They are never committed.
2. **Archive migration.** The pilot's October–November folders moved byte for byte to `audit/archive/`. `guard check` allows a deleted `audit/X` only when `audit/archive/X` has the same mode and blob. Everything under `audit/`, the archive included, stays append-only. `stage5/`, `stage8/`, `control-1/` and `program/` stay where code or the live image cites them. `stage6/` moves after Kernel2 v2's `refreplay verify` finishes.
3. **Names.** Wiki files use lowercase kebab-case. `wiki/systems/` holds live contracts only: `KERNEL.md` became [`kernel2.md`](../systems/kernel2.md). The archived v1 specifications (`dsl.md`, `canonical.md`, `invariants.md`, `semantics.md`, `derived.md`) moved under [`research/confirmation-wall/`](../research/confirmation-wall/index.md) with their text unchanged.
4. **Model policy.** Never use Gemini Hydrogen ([`AGENTS.md`](../../AGENTS.md)). Other model routing lives in the [coordinator handoff](../coordinator.md).

## Consequences

- Old audit entries and source comments keep their old paths. The [audit README](../../audit/README.md) and [system contracts](../systems/index.md) give the mapping.
- `mmwiki` lists the live audit ledger and the archive separately.
- **Reverse:** `git mv` the folders back (a byte-identical move out of the archive is still a deletion under `audit/archive/`, so it needs a guard change and a new ADR).
