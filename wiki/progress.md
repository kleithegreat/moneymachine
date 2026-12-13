# Current handoff · 2026-12-13

**Wave 10 integrated after base `57827f0` (`44911ec` Project F, `57827f0` `cli.py` -> `ingest`).**
All code workstreams integrated and verified via Nix; no judged model calls,
no live rollout, and no originals deleted. Start with the
[coordinator notes](coordinator.md) and [research plan](research/agenda.md).
The goal is a reproducible real-world forecast and a fair measure of what an
agent added to discovery. Neither a live edge nor executable profitability has
been established.

## Where to resume

1. **Independent data.** [Wave 10 probes](../audit/context/2026-12-13-wave10-probes.md):
   - **[D](research/weather-markets/index.md):** NBM-based D0 remains stopped.
     `noaa-gefs-pds` returned `148/148` HTTP 200 (pre-`2026-11-01` `.idx`/`.grb2`,
     `TMAX` 6h intervals, `Last-Modified` ~`10:00 CST`, open NODD reuse); needs
     client receipt logging and calibration plan before reopening.
   - **[E](research/funding-dispersion/index.md):** OKX returned HTTP 200 on
     `549` live linear USDT SWAPs (`nextFundingRate=""`, `ts` ~`63–64s` behind
     `Date`), while Binance (`451`) and Bybit (`403`) geo-blocked direct US-host
     REST calls, leaving 3-venue overlap and Tardis mappings open before spend.
   - **[B](research/milestone-delays/index.md):** CT.gov v2 (`2.0.5`, naive
     `dataTimestamp` >2d lag) and SEC EDGAR `getcurrent` Atom (`-05:00` `<updated>`)
     verified; `nix run .#capture-b` (`capture_b.ml`) provides the offline CAS,
     append-only ledger, and Reg S-T Rule 13 eligibility core ready for deployment.
   - **[A](research/payroll-revisions/index.md) & [C](research/panama-canal/index.md):**
     `bls.gov` (`news.release/empsit.htm`, archive, v2 API) returned HTTP 200
     with descriptive `User-Agent` (record site terms in `venue/sources.toml`);
     `payroll-probe` and `panama-probe` pass synthetic PIT and Go/Defer controls.
2. **Agent discovery & F · Learned Discovery.** `readiness` and `discovery-probe`
   hashes remain unchanged; `nix run .#exact-subset` solved the F0 29-subset,
   65,536-draw reference and found `Greedy + 1-swap` is not globally exact
   (counterexamples at `m=5` and `4/220,000` at `m=16`, max regret `0.00010245`).
   Before an [S4b pilot](research/agent-selection/index.md), resolve `agy 1.5.21`
   JSON attestation fields (`--output-format json`) on a budgeted dry run,
   independent seed/digest custody, packet count (`N=120–200`), budget and stop.
3. **Storage, Kernel2 & ops.** Unsharded `b4-local` on `/mnt/shared` is running
   in background (past `N1/gen-69`, zero mismatches/decoder errors); use
   `[SHARD COUNT]` if parallelizing across runs, and establish an independent
   backup before touching `data/stage6/c64-reference*`. `ops/ocaml/mirror.ml`
   passes 63/63 parity checks (`ops/live.py` and `ops/workloads.nix` stay live
   until cutover). Remaining Kernel2 Step 5a work: `Eval.lean` SWAG/Chan &
   linear `Mach.step`, `MachineCore.lean` `quotes` FIFO / `pending` min-heap,
   and B4 v2 reference.

## Verified state and operating limits

- **Evidence:** [Study 1](../audit/control-1/report.md) passed on a hinted synthetic
  plant. The [pilot](research/findings.md) was underpowered for ordinary edges;
  zero reading-agent registrations came from a broken sandbox.
- **Working baseline:** [Offline commands](research/experiments.md) exercise
  synthetic loops (`readiness`, `discovery-probe`, `exact-subset`, `funding-probe`,
  `payroll-probe`, `panama-probe`, `weather`, `milestones`, `capture-b`).
  `Kernel2` is partial (no executable replay or Study 2 result); Step 5a items
  4, 5, and `tickBody` marks reuse (item 2) are integrated with `Laws.lean` unchanged.
- **Verification:** Wave 10 root `nix flake check` (`pod-experiments`, `operations`,
  `mmfabric-tests`, `fabric-ocaml-style`, `ledger-transitions`, `fabric`, `ingest`,
  `ops`, `style`, `mmwiki-tests`, `wiki-style`, `progress-cap`, `workload-boundaries`)
  and `kernel2` `nix flake check` (`engine-proofs`, `engine-proofs-fixtures`,
  `mm2-tests`, `mm2-local-tools`, `mm2-style`) passed on x86_64-linux.
  `readiness` (`6e36a9d5...`), `--diversity` (`63098279...`), and `discovery-probe`
  (`1dc8cf58...`) stdout hashes remain identical. Seven step 5 cases and step 2
  test 5 shared rows await steps 6/7/9. `refs/moneymachine/x4-recipe` (`3d7992e`) is local only.
- **Operations:** keep [protected data](../AGENTS.md) sealed across copies;
  use Git-filtered Nix references. Reserve `prodesk7` for capture. Dec 13
  desktop snapshot: ~96 GiB available (~4 GiB above 20% reserve). The
  [timer](cluster.md#capacity-guard) is active on Python pending Home Manager
  activation and visible alarm confirmation.

## Wave 10 · F0 exact subset, Study A/B/C/D/E probes, Kernel2 Step 5a & OCaml mirror

Base `57827f0` (`44911ec` Project F, `57827f0` `cli.py` -> `ingest/__main__.py`).
Gemini 4 Neon (High) coordinates and runs all workers (`claude` and Astra usage-limited).

| Scope | Owner / state | Deliverable and gate |
|---|---|---|
| F0 exact subset | Neon (`pro`) | `nix run .#exact-subset` (`pods/ocaml/exact_subset.ml`): 29 subsets, 65,536 draws/driver; `Greedy+1-swap` fails `2` exhaustive `m=1..5` & `4/220k` `m=16` cases; `Screen/Post-2` subopt `35.14%`. |
| Kernel2 Step 5a | Neon (`pro`) | `identifier_test.ml` (`[a-z][a-z0-9_]{0,31}` across 5 sections), streaming `mm2 finish` peak RSS `40.86`/`40.82 MiB` on `245`/`257 MiB` state, `tickBody` `marksArr` reuse (`Laws.lean` untouched). |
| Study B capture | Neon (`pro`) | `nix run .#capture-b` (`fabric/ocaml/src/capture_b.ml`): CT.gov/EDGAR parsers, `Cas` + JSONL ledger, NY EST/EDT Reg S-T Rule 13 checks (8 inline test suites). |
| Ops OCaml mirror | Neon (`pro`) | `ops/ocaml/mirror.ml` + `mirror_test.ml`: `mirror`/`verify` parity with `ocaml_sqlite3` + `digestif` (63/63 checks; `ops/live.py` untouched). |
| Live REST/S3/CLI probes | Neon (`pro`) | [Wave 10 probes](../audit/context/2026-12-13-wave10-probes.md): GEFS `148/148` 200; OKX `549` SWAPs 200 vs Binance `451`/Bybit `403`; CT.gov/EDGAR/BLS 200; `agy 1.5.21` `--output-format json`. |
| Study A & C probes | Neon (`pro`) | `nix run .#payroll-probe` & `.#panama-probe`: PIT lookahead negative controls + *Synthetic Importer X* (`26.7%`, `[15.4%, 57.7%]`) & 60-importer Go/Defer gates. |
| Storage B4 replay | Local Nix | `b4-local` on `/mnt/shared` running in background (past `N1/gen-69`, zero mismatches/decoder errors); full completion & backup still open. |

## Earlier waves (condensed)

- **Wave 9 (`490e5f9`):** [Source checks](../audit/context/2026-12-13-wave9-sources.md) (ALFRED No-Go, KORD `06Z–06Z` stop, B capture spec, E Binance predicted/settled), `funding-probe` (`5a857db`), S4b `--prepare`/`--lock`/`--grade`/`--power`, `ledger-audit` & `feed_health` (`91173e8`), streaming `mm2 finish` (`fb0f092`), `mmwiki` MathML/`.table-wrap` (`49828ee`), Project F paper & `discovery-probe` (`44911ec`).
- **Wave 8 (`06de3d3`):** [Source gaps](research/sources.md), [D0 stop](../audit/context/2026-12-12-wave8-results.md#d0), [B interface stop](../audit/context/2026-12-13-milestone-sources.md), [E fields](../audit/context/2026-12-13-funding-fields.md), S4b dev gates + `e832c03` dummy lock, `4e65d16` PIT index reuse & `feed-health`, SquashFS restore on `/mnt/shared` + [reader probe](../audit/context/2026-12-13-c64-reader.md), Kernel2 shell retirement & `b2ba1c4` proof reuse, single wiki navigation.
- **Wave 7 (`d4d0fa7`):** [Survey receipts](research/literature-receipts.md), [seven papers](research/papers.md), S4a pairs (`70d6c55`, `5cf8b88`), ASOF speedup (`35b1fd7`), Kernel2 protected windows (`b6445ce`), SquashFS fixture.
- **Wave 6 (`8e7c512`):** S3a stopped (`.00472 < .005` threshold, `05e3ea4`).
- **Wave 5 (`8eccf3a`):** S2 closed (24/24 matched posterior, `7fae617`), E3 inventory (`c290a9e`), F3 644 configured / 642 deployed feeds (`d8bbc35`).
- **Wave 4 (`88a2122`):** S1 factorial (`a641060`), 644 feeds, OCaml deployment & ledger parity (`ledger.md`).

For historical qualifications see [findings](research/findings.md),
[criteria](../audit/criteria.md) and [decisions](../audit/decisions.md). Previous
long handoff: `git show ff4aa41:PROGRESS.md`.
