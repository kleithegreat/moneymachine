# Runnable offline experiments

All commands below run from the repository root with no API keys, network access, or live recordings required:

## Data fabric & capture mechanics

| Command | What it tests |
|---|---|
| `nix run .#fabric-smoke` | Synthetic 4-frame WebSocket smoke test (as-of view, late-frame cutoff, CAS hashes, OCaml ledger); paired with `fabric/tests/test_smoke.py`. |
| `nix run .#fabric-bench` | Writes 512 deterministic 8 KiB objects to a temporary CAS and benchmarks/checks PIT and ASOF retrieval ([details](../operations.md#synthetic-retrieval)). |
| `nix run .#registration` | Synthetic document-reading vs. baseline forecast registration in a disposable OCaml ledger (must abstain on late-only packets). |
| `nix run .#ledger-audit -- <db>` | Read-only SQLite forecast ledger verification (timestamps, `-0.0` check, UTF-16 surrogates, ordering, hash chains). |
| `nix run .#capture-b -- --help` | Study B (ClinicalTrials.gov v2 + SEC EDGAR) offline CAS, JSONL ledger, and Reg S-T Rule 13 eligibility CLI. |
| `nix run .#gefs-capture -- simulate --out <dir>` | Study D GEFS `TMAX` byte-range capture against a synthetic S3 server: client receipt times, `Date`-header clock-skew bounds, `If-Match` pinning, CAS, hash-chained JSONL receipts; `verify` and `manifest` re-check them ([`gefs_capture.ml`](../../subprojects/weather-markets/gefs_capture.ml)). |
| `nix develop -c pytest -n 2 -q fabric/tests` | Python data fabric unit/differential tests. |

## Agent selection & formula discovery

| Command | What it tests |
|---|---|
| `nix run .#selection` | Descriptive selection diagnostics over committed Study 1 logs and `G100` leader changes ([`selection.ml`](../../subprojects/agent-selection/selection.ml)). |
| `nix run .#calibrate` | Unscreened synthetic calibration (6,000 markets) comparing training-leader vs. simplicity penalty with abstention. |
| `nix run .#factorial` | Crossed $2 \times 2$ factorial (6,000 fresh markets) separating entry-threshold vs. candidate-ranking effects. |
| `nix run .#probe -- packet 1` / `grade B A B` | 3-market disagreement probe where leader, penalty, and agents diverge on training data. |
| `nix run .#pilot -- packet main` / `grade ...` | Replays the 24-market S2 frozen pilot packets and locked grades ([`2026-12-12-selector.md`](../../audit/context/2026-12-12-selector.md)). |
| `nix run .#shift` | Evaluates fixed, training-estimated, and true mixture weights across 3,000 synthetic packets without model calls (S3a). |
| `nix run .#proposer` | Replays 6,000 synthetic markets comparing fixed vs. screened candidate expansion on missing pairs (S4a; `--test` runs hand controls). |
| `nix run .#readiness` | 5,000-packet S4b development calibration; `--test` checks packet generation, reply parsing, and the [offline proposal lock](agent-selection/index.md#offline-proposal-lock); `--diversity` runs the non-redundant screening control. |
| `nix run .#discovery-probe` | Replays 5,000 F0 development tasks comparing screening, driver-support filtering, and prior weighting (`--test` verifies the rank-92 majority identity). |
| `nix run .#exact-subset` | Enumerates all 65,536 selection draws across 29 subsets on a tiny 3-sign grammar to test whether `Greedy + 1-swap` is globally exact (`--test` runs unit checks). |
| `nix run .#exact-subset-ext` | Extends exact analysis to a 4-sign grammar across $k \in \{2,3,4\}$ via multiset SOS DP ([`exact_subset_ext.ml`](../../subprojects/learned-discovery/exact_subset_ext.ml)). |
| `nix run .#exact-subset-gen -- --test` | General exact `V[S][d]` solver for $n \le 6$ signs via truncated Möbius transform ([`exact_subset_gen.ml`](../../subprojects/learned-discovery/exact_subset_gen.ml)). |
| `nix run .#discovery-gen -- --test` | Generates split-controlled Learned Discovery training-task JSONL datasets ([`discovery_gen.ml`](../../subprojects/learned-discovery/discovery_gen.ml)). |
| `nix run .#selector-trial -- --calibrate` / `1 --grade D D` | Selector packet v1 replay ([`selector_trial.ml`](../../subprojects/agent-selection/selector_trial.ml)): mirrors CPython 3.13 `random`, `fsum`, `pstdev` and float formatting to reproduce the frozen packet hashes and grades ([`2026-12-11-selector.md`](../../audit/context/2026-12-11-selector.md)); `--test` checks them. |

## Empirical study synthetic probes

| Command | What it tests |
|---|---|
| `nix run .#payroll-probe -- --test` | Study A synthetic point-in-time release/quote timeline and lookahead negative controls ([`payroll_probe.ml`](../../subprojects/payroll-revisions/payroll_probe.ml)). |
| `nix run .#milestones` | Study B synthetic clock over 27 invented disclosure histories (postings, receipts, withdrawals, coverage gaps). |
| `nix run .#panama-probe -- --test` / `nix run .#panama-probe` | Study C *Synthetic Importer X* 4-mechanism exposure bounds and 60-importer Go/Defer gates ([`panama_probe.ml`](../../subprojects/panama-canal/panama_probe.ml)). |
| `nix run .#weather` | Study D invented station-day lock, correction, retraction, and fallback controls ([`weather.ml`](../../subprojects/weather-markets/weather.ml)). |
| `nix run .#gefs-probe -- --test` | Study D offline GEFS `.idx` parsing, receipt-vs-`Last-Modified` separation, and synthetic 31-member EMOS calibration ([`gefs_probe.ml`](../../subprojects/weather-markets/gefs_probe.ml)). |
| `nix run .#funding-probe` | Study E 23 gate checks, synthetic stale-feed counterexamples, decoupled delays, and causal outage rules ([`funding.ml`](../../subprojects/funding-dispersion/funding.ml)). |
| `nix run .#book-probe` (`--control noise`, `--lag-ms 6000`) | Synthetic 32-day 60-second order-book imbalance probe vs. constant, lagged, size-noise, and freshness-timeout controls ([`imbalance.ml`](../../subprojects/order-book/imbalance.ml)). |

## Synthetic clock & control notes

- **Milestone label clock ([`milestones.ml`](../../subprojects/milestone-delays/milestones.ml)):** A record is visible on day $k$ when both posting and receipt precede `10:00` (same for withdrawals). The origin $o$ is the first Monday in $[0, 364]$ whose latest live timetable has deadline $d$ with $30 \le d - o \le 45$ and no prior change, delivery, exit, or earlier deadline; grace ends at $d + 45 \le o + 90$. Earliest visible event in $(o, \text{grace}]$ decides (`change > exit > delivery` on ties); silent misses require zero events and full coverage in $[o, \text{grace}]$. Out of scope: entity linking, DST, text extraction, and forecasting.
- **Weather lock ([`weather.ml`](../../subprojects/weather-markets/weather.ml)):** Revisions order by issuer sequence within station and target (real feeds may need issue time and correction tags); retracting a correction re-exposes the highest live earlier version; late superseded revisions log as stale without locking; bins, $10^{-3}$ floor, and $0.3$ shift are fixed. No real market quote is scored.
- **New experiment rules:** Scope reads with [`PodView`](../../fabric/views.py) and pin [`CausalFabricService`](../../fabric/mcp_server.py) to decision time; use a separate SQLite database for injected clocks. A content hash identifies raw bytes, not knowledge time—verify outcomes independently against the registered target.
