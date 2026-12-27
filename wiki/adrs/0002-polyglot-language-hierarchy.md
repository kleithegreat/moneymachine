# ADR-0002: Polyglot Language Hierarchy

- **Status:** Revised 2026-12-11 by user direction. Supersedes the November
  default of Python for analytics and agent experiments.

## Context

Keep the research logic independently testable with explicit inputs and outputs.
Preserve published experiments and recorder identities during migration.

## Decision

Use functional languages by default:

1. **OCaml 5 (programs and experiments):**
   - Owns daemons, collectors, CAS/storage primitives, CLI utilities, and the offline documentation server (`services/capture/`, `services/storage/` `mmfabric`, `tools/wiki/` `mmwiki`).
   - Enforces `ocamlformat` (`janestreet` profile), `ppx_js_style`, `-warn-error +a`, and explicit exception handling (no catch-all `with _`).
2. **Lean 4 (Critical Proofs Without Rabbit Holes):**
   - Owns concise, self-contained formal proofs of high-leverage invariants: PIT non-resurrecting retractions, causal bounds, ASOF join causal safety, and `PodView` monotonicity (`services/proofs/Fabric/Causal.lean`), plus verified A18 execution accounting (`subprojects/confirmation-wall/`).
   - No Mathlib bloat or adversarial local-compiler theater; builds offline with `warningAsError = true` and rejects `sorry`/`admit`/`axiom`/`native_decide`.
3. **Nix:** define packages, dependencies, checks, configuration and file
   selection declaratively. Keep only necessary process glue in build phases.
4. **Exceptions:** Python or shell scripts only where strictly needed. Record
   the reason, e.g. replaying an exact Python RNG stream or testing an existing
   Python interface. Use `ty check` and Ruff for retained Python. The deployed
   recorder modules stay frozen until coordinated image replacement.

## Consequences

- Replace one boundary at a time. Compare outputs, rejection behavior and
  recovery on synthetic fixtures or released records before removing a path.
  Preserve old protocols in Git and audit evidence in place.
