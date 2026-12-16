# Generated adversarial fixtures (`pods/ocaml/adversarial/`, `ingest/ocaml/thirteenf_adversarial/`)

Seeded random inputs that try to break the F3, IBIT and 13F libraries from outside. The suites only call each module's public interface; they change none of it. Every value is invented, so no suite reads archive, market or protected-window data.

## How a suite works

- **Fixed seeds.** `Adv.rng name` seeds one `Random.State` per suite from the suite name, so every case reproduces from the code alone.
- **Metamorphic checks.** Most checks compare a module with itself on an input that should not change the answer: rows permuted, exact copies added, later-known retransmissions, never-known copies, chunked streaming against batch, whole days or weeks translated, signs mirrored, prices rescaled.
- **Hostile values.** Truncated and byte-damaged lines, NaN, infinities, `-0`, subnormals, values past `max_float` or `max_int`, decimal and ISO clock carries, DST and embargo boundaries. A refusal must be a typed error, never an exception.
- **Known defects.** `Adv.known ~pr` marks a confirmed defect owned by another pull request. It prints `XFAIL` and does not fail the build, so a fix shows as `XPASS`. Set `ADV_STRICT=1` to make every open defect fail; the owner then turns the case into an ordinary regression check.

## Suites

| Suite | Module under test | Main properties |
|---|---|---|
| `adv_hl_parse_test` | `Hl_flow_shock` parsers, ISO clock, embargo guard | truncation refused, damaged bytes never raise, embargo by event, receipt and local time |
| `adv_detector_test` | `Hl_flow_shock` detector on 60 random worlds | permutation, copies, retransmissions, chunked flush, day translation, hostile prints |
| `adv_ibit_test` | `Ibit_cost`, `Ibit_quotes`, `Ibit_admit` | exact decimal micros, staleness edges, equal-time feeds, session boundary streams |
| `adv_infer_test` | `Ibit_infer`, `Ibit_support` | permutation, shift, scale, rank deficiency, gate edges |
| `adv_match_test` | `Ibit_match` | aggressor and price mirror symmetry, week translation, exact label thresholds |
| `adv_witness_test` | `Ibit_witness` | permutation of generated legs, planted faults hold, malformed fields |
| `adv_replay_test` | `Ibit_replay` on random worlds written as hour files | streaming equals batch under random interleaving, damaged and duplicated lines, file and clock errors |
| `adv_manifest_test` | `Ibit_manifest` | hostile cells round trip, digest collisions, argument order, exact change naming, every prefix and byte edit, protected and malformed identities |
| `adv_handoff_test` | `Ibit_handoff` | day and hour names against a calendar oracle, fill-line prefixes and damage, protected times in any leg or clock, noisy option files, shuffled file lists, unopened refusals, bytes changed between reads |
| `adv_f3_test` | `F3_input` | permuted and faulted rosters, guarded equals float bit for bit, hostile returns, receipt edges |
| `adv_f3_stress_test` | `F3_stress` | leg and comparison permutation, sign mirror, power-of-two rescaling, padded positions, malformed contracts, extreme legs |
| `adv_f3_pit_test` | `F3_pit` | permuted and copied archives, latest visible revision wins, revision locality, receipt and window edges |
| `adv_13f_ingest_test` | `Thirteenf` | row and accession order, repeated rows, truncation and byte damage, hostile fields, date and Eastern clock oracles, `view_at` order |
| `adv_13f_pairs_test` | `Thirteenf_pairs` | disclosure order, exact copies, mirrored directions, renamed families, `pair` symmetry, brute-force percent check, protected-window second |
| `adv_13f_family_test` | `Thirteenf_family` | fact order, lookup cache against fresh graphs, union-find components, malformed and protected facts |
| `adv_13f_reconcile_test` | `Thirteenf_reconcile` | manager, row and mapping order, rescaled shares, waterfall steps against runs, edge share counts |

Run the pod suites with `nix develop .#mmpods -c bash -c 'cd pods/ocaml && dune build @adversarial/runtest'` (the `pod-experiments` check runs them too) and the 13F suites with `nix develop .#mmingest -c bash -c 'cd ingest/ocaml && dune build @thirteenf_adversarial/runtest'` (the `ingest-ocaml` check runs them). The 13F suites use a small copy of the harness, `Adv13f`, since the ingest code is a separate dune project. Mutation leakage, numerical error bounds, reference oracles and Lean proofs have their own workers and are not repeated here.
