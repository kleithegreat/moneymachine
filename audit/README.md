# Audit: the evidence layer

Written 2026-12-15 15:30 UTC (10:30 EST). The layout is decided in
[ADR 0010](../wiki/adrs/0010-three-layer-knowledge-layout.md).

The repository keeps knowledge in three layers:

1. **[`wiki/`](../wiki/index.md): what is true now.** Status, plans, contracts and
   how-tos. Pages are edited in place and are the only source of truth for the
   current state.
2. **`audit/`: what was decided, frozen or measured, and when.** Everything here is
   append-only. `guard check` refuses any edit that is not an append, and any
   deletion that is not a byte-identical move into `audit/archive/`.
3. **Local `ctx` notes outside Git:** session scratch, transcripts and model
   context. Never committed.

## What goes where

| Path | Holds | Rule |
|---|---|---|
| [`decisions.md`](decisions.md) | One short entry per decision: date (UTC and Eastern), who decided, the decision, and links to evidence | Short pointers, not reports. Put the long text in `context/` or the wiki and link to it |
| [`criteria.md`](criteria.md) | Pre-registered pass and kill criteria | Frozen before evaluation data is exposed. Corrections are dated appends |
| `context/` | One memo per pre-registered empirical gate (PASS, KILL, HOLD or FLAG) or measurement | `YYYY-MM-DD-slug.md`. Freeze the rule before the fetch, then append the result |
| `reviews/` | Independent reviews of frozen work | Verbatim. Exempt from the time-pairing check |
| `holdout.json`, `data-deletions.json`, `data-deletions/` | The access and deletion records | Append-only. Code and humans cite them |
| `program/` | Kernel2 v2 and Study 2 briefs, ledger and facts | Active: Kernel2 v2 is being built against it |
| `control-1/` | Study 1 evidence | Stays here: `pods/ocaml/report.ml` reads it |
| `stage5/`, `stage8/` | Pilot text-source and macro-scope evidence | Stays here: comments in `venue/sources.toml` cite these paths, and that file is built into the live `mmingest` image |
| `stage6/` | Stage 6 reference-kernel evidence | **Temporarily held here** (see below) |
| [`archive/`](archive/) | The pilot's October–November 2026 assurance folders | Read-only history |

## The archive

On 2026-12-15 these moved byte for byte from `audit/` to `audit/archive/`:
`stage0/`, `stage1/`, `stage2/`, `stage3/`, `stage4/`, `stage7/`, `stage10/`,
`cluster/`, `crossmachine/`, `erasure/`, `gpt-sandbox/` and
`2026-11-04-suite-speed.md`.

Earlier entries in `decisions.md`, `criteria.md`, `data-deletions.json` and
`reviews/` still cite their old paths. They were not rewritten. Read
`audit/<name>/…` as `audit/archive/<name>/…` for any name in the list above.
Relative links inside the moved files that point outside their own folder
(for example `../criteria.md`) are now one level short.

## Pending: `stage6/`

`audit/stage6/` moves to `audit/archive/stage6/` only after Kernel2 v2's
`refreplay verify` finishes. The `refreplay run` job started 2026-12-15 reads it
from `main`, as do `b4-local`, `local_gate` and `x4_reference_local`
(`subprojects/confirmation-wall/kernel2/ocaml/test/`). Update those defaults
and the wiki links to `audit/stage6` in the same commit as the move.
