# Decisions taken autonomously (audit record)

Append-only. Each entry gives what was decided, why, what GPT said and how to reverse it, under CLAUDE.md's autonomy rules. Decisions that cannot change a false-discovery or leakage outcome and are reversible are logged here directly. The others wait under "Decisions awaiting the human's review" in PROGRESS.md and move here once reviewed.

## Reviewed and approved by the human, 2026-10-23

- **2026-10-23: stage 6 exits with Lean adopted, and C6.5's frozen thread configuration recorded as a known limitation.**
  - **Why:** the same exit was rejected for the third time, and the remaining gap is performance reproducibility, which changes neither the ranking nor any decision (rule 3).
  - **GPT:** "accept Lean's selection and proceed with adoption, recording the benchmark configuration issue as a known limitation".
  - **Reverse:** reopen stage 6, restore `reference/benchmark.py` from git (deleted after `6e26fb7`), pin a thread configuration (environment and process affinity) in it, and rerun `benchmark-freeze` and `benchmark-run`.

- **2026-10-23: stages 7 to 9 keep their kernel changes off `main` until the pilot's judged runs are done.**
  - **What:** stage 7's criteria are pre-registered now. Its kernel-changing code stays on a branch until C1.4, the stage 2 sweeps, stage 3's campaigns and stage 4's swarm smoke have recorded their kernel hash.
  - **Why:** the paper begins stages 7 to 9 after the pilot so that "every judged pilot result comes from one frozen kernel". Stage 5 exited before those pilot runs.
  - **GPT:** not asked; this follows the paper's text.
  - **Reverse:** merge the branch earlier, and accept that the pilot's later judged runs record a different kernel hash.

- **2026-10-23: event rows known at eventTime + δ, in `mm`'s loader and the store (stage 5).**
  - **What:** event counts cover knownAt in (H + δ − 1h, H + δ], and each row is known at its tick. That is a one-line change to `market.rs`'s knownAt rule, made in stage 5 despite stage 6's "mm not modified" instruction.
  - **Why:** C5.5 and DSL.md define the window as ending at the tick. The old window ended at H and counted items up to 120 s late. No leak either way.
  - **GPT:** it found the mismatch (third stage 5 review). A fresh independent implementation from it agrees on 2,000 cases.
  - **Reverse:** restore `_ => long(r, "eventTime")?` for event datasets and the old window in `ingest/events.py` (`c007644`).
- **2026-10-23: C6.1 judged for Lean only, with Bend's L5 reported but not accepted; C6.5's effort reported as a recovered proxy.** Both are labeled amendments under the stage 6 criteria.
  - **Why:** Bend's statements could not be frozen with review, and effort was never instrumented. Neither can change a false-discovery outcome, since Bend is not adopted and effort cannot change the ranking.
  - **GPT:** its second review asked for these to be resolved or acknowledged.
  - **Reverse:** delete the amendment block, and judge C6.1 and C6.5 as written (both unmet).
- **2026-10-23: the C6.4 corpus needs at least 1,000 distinct generated programs, not all distinct.**
  - **Why:** both sides of a rewrite instance can coincide (1,017 distinct of 1,024). C6.4 asks for at least 1,000 programs.
  - **Reverse:** `complete()` in `reference/differential.py` (`f7f9091`).
- **2026-10-24 21:30 UTC (17:30 EDT): a third terms basis, "operator decision", for Hyperliquid and Polymarket.**
  - **What:** their records said "official API", but neither quote permits our use: Polymarket's only quote is "Trading is blocked in the United States on polymarket.com", and Hyperliquid's documents the API without terms. Both rest on the human's decisions of 2026-10-23 (paper §5: where the terms restrict the operator rather than the access, use of the read-only public data is the operator's decision). Nothing fetched changes.
  - **GPT:** its whole-project review of 2026-10-24 found that a structurally valid record was being called certified whatever its quote said.
  - **Reverse:** set both records' basis back to "official API" and drop the basis from `BASES` in `ingest/terms.py`.
- **2026-10-24 21:55 UTC (17:55 EDT): the agent sandbox enforces its boundary at the operating-system level (`sandbox/`, paper §3).**
  - **What:** GPT's whole-project review found, and a subagent confirmed, that an agent could overwrite `./mm-agent` (an ordinary script in its writable workspace) with any code and run it through the permitted Bash command, with the host network shared, all of `/nix` mounted (eight flake snapshots of the repo are there) and the host environment inherited; a planted `json.py` in the workspace would also have run inside the unmodified client. Now:
    - the client is a read-only mount, run with `python -I`;
    - the sockets are in a read-only `/tool`;
    - only the closure of the CLI, Python and coreutils is mounted;
    - the environment is cleared;
    - the sandbox has its own network namespace, whose only path out is `sandbox/egress.py`'s relay admitting `CONNECT api.anthropic.com:443`, each request logged to `egress.log`;
    - the wall-time limit fires whether or not the agent prints.
  - **Why straight here:** it only removes channels, and no agent session has run yet. A real haiku session through it made one client call; `curl` and `python3` were denied, and the relay saw only api.anthropic.com.
  - **Reverse:** `git revert` of the commit.
- **2026-10-24 22:30 UTC (18:30 EDT): fixes from GPT's whole-project review, before any judged sweep or campaign.**
  - **Holdout return over the window only.**
    - **What:** the kernel's holdout result is an account starting the reported window with INITIAL: equity rescaled by the equity just before the window, and only the window's events. Until now the window's equity was left in the full replay's units, so `total_return` (the promotion rule's "net holdout return > 0") included the search period's PnL; a test strategy showed −40.2% for a window whose own return was −0.35%. Fills, fees, funding and turnover also covered the full trace.
    - **Why straight here:** it makes the frozen rule hold as written, and no judged evidence used the field.
    - **Reverse:** `reported()` in `kernel/mm/src/main.rs`.
  - **Calibration ledgers kept.**
    - **What:** each baseline campaign runs in `data/campaigns/<sweep>/<id>/` and keeps its ledger and the holdout's spent record there, xz-compressed (about 7 MB for a G400 campaign); only the simulated market, which its id regenerates, is deleted. Until now the whole work directory was deleted, ledger included.
    - **Why straight here:** CLAUDE.md never erases experiment ledgers.
    - **Reverse:** `gate/campaign.py`.
  - **Interrupted campaigns.**
    - **What:** a campaign whose directory exists without a recorded result is recorded as a crash, which counts as a promotion, and is never rerun. One `campaign.resume` serves the sweeps and the agent series. Until now a killed sweep worker's campaign was silently rerun.
    - **Why straight here:** it applies the frozen rule "every market started counts, crash = promotion" and can only add promotions.
    - **Reverse:** `gate/campaign.py`.
  - **Holm and the betting p-value fail closed.**
    - **What:** `holm` raises on any p-value outside [0, 1] or NaN, where a NaN used to become an adjusted 0 and pass; `holdout_pvalues` raises on non-finite wealth.
    - **Why straight here:** it can only remove promotions.
    - **Reverse:** `gate/gate.py`.
- **2026-10-24 23:20 UTC (19:20 EDT): before stage 3, from GPT's whole-project review.**
  - **What:**
    - finalist programs come from the arm's own trial rows (`gate.trials`), where an equivalent program from another arm could have supplied them;
    - a selection's `seen_through` is the last disclosure of any agent;
    - each market directory pins its dataset version (`version`), which every `mm` call passes;
    - the kernel records each experiment's trial key (`experiments.trial`), replacing Python's `trial_key`;
    - `mm holdout` reads its batch whole from a file and accepts it only if its trials are exactly the campaign's gate selections, before claiming the window under an exclusive lock (I11).
  - **Why straight here:** each makes a frozen rule hold as written (one holdout batch of the frozen finalists), changes no threshold, and precedes every judged campaign.
  - **Reverse:** `git revert` of the commit.
- **2026-10-24 22:27 UTC (18:27 EDT): correction to the times of the four entries above.** Their times were estimated, not read from the clock. Their commits give the actual times: the terms basis and the sandbox at 21:38 UTC (17:38 EDT, `5a44a4e`), the holdout-return fixes at 21:53 UTC (17:53 EDT, `db5b881`), and the before-stage-3 fixes at 22:22 UTC (18:22 EDT, `b2c0007`). From now on an entry's time is read from `date -u` when it is written.
- **2026-10-25 01:54 UTC (2026-10-24 21:54 EDT): the thesis track records what registration decides, before the stage 10 start (GPT's whole-project review).**
  - **What:**
    - registration reads t_r from the clock under the ledger's lock, after the inputs are fetched, so commit order is t_r order and slow inputs never backdate a thesis;
    - it records N, size, the reservation b, the fee, the cost cells, the cost fallbacks and p_ref with its window counts;
    - replays size from those records (`positions.admit` is the only sizing), resolutions and fills use the recorded costs, and the report scores the resolution records and recorded base rates;
    - a missing funding hour leaves an outcome, a base-rate window or a managed return unresolved (C10.4 revision of this time);
    - candles are known at close + δ;
    - the manifest covers every module the runner and report load, the kernel's sources and the data files, read once per process;
    - the resolver and mark loops log failures and continue;
    - cache writes are atomic and locked;
    - one runner per root;
    - the HL client charges every attempt.
  - **Why straight here:** each makes a frozen stage 10 rule hold as written (C10.1's commit-time t_r and concurrency, "never assumed zero", the frozen track version), changes no threshold, and precedes any live registration. The C10.4 revision is the criterion's own path for an ambiguity found before live registration.
  - **GPT:** found the gaps; it updated its own independent scorer from the revised SCORING.md, and the differential agrees on all 1,000 sets.
  - **Reverse:** `git revert` of the commit.
- **2026-10-25 23:54 UTC (19:54 EDT): reviewed by the human.** Approved: the merge amendment's extension to boundary polls with the cloud recorder at 600/min (merged by completeness across clock-verified hosts, host-tagged, as specified), and the C2.6 amendment, which was then found infeasible before any sweep and is suspended (`audit/criteria.md`, C2.6; PROGRESS.md, Blockers). The human also put vendor permission requests on hold, and `docs/permission-requests.md` was deleted.
- **2026-10-26 01:28 UTC (21:28 EDT): stage 7's rule language (`kernel/RULES.md`, C7.6) revised once from two reviews and frozen as version 1 on branch `stage7`.**
  - **What:** GPT (`audit/stage7/rules-review-gpt.md`) and a fresh-context Opus subagent (`audit/stage7/rules-review-opus.md`; labeled, since GPT first seemed unavailable) reviewed the draft independently, and agreed on its defects: floor overflow, backdating by a floored time, undefined strict JSON, no code for a malformed row, and no resolver. The revision:
    - adds a lower-bound check (every accepted rule is at least one named field and every declared dependency);
    - puts the correction and derived-dependency bounds in the resolver, where no rule can remove them;
    - defines JSON and integer spelling exactly, adds `R_ROW` and a precedence order, specifies the resolver, and fixes a conformance case format.
  - **Choices between the reviews:**
    - malformed rows get their own code (Opus), not `R_FIELD_TYPE` (GPT);
    - integers longer than 19 digits may be treated as out of range, which is equivalent to GPT's unbounded exact value and avoids parser limits;
    - there is no witness-or-fallback operator: an absent field rejects the row, and a certificate decides which rule (a claimed time, a witness, or `fetchedAt` alone for prospective use) covers which time scope.
  - **Next, before any implementation:** freeze the C7.6 suite (hand cases with expected results, the generator, seeds and the comparison procedure). GPT's independent implementation follows from this document alone.
  - **Reverse:** a new rule-language version.
- **2026-10-26 01:38 UTC (21:38 EDT): reviewed by the human.** The C0.7 regime diagnostic on Hyperliquid's archived books is approved, within the $20 budget, as a labeled diagnostic that decides nothing, to run after stage 0 is committed. A pre-holdout cost table for stage 3 is proposed for the human's review (PROGRESS.md).
- **2026-10-26 02:01 UTC (22:01 EDT): stage 7's declarations (`kernel/SOURCES.md`) and certificates (`kernel/CERTIFICATES.md`) revised once from GPT's review and frozen as version 1 on branch `stage7`.**
  - **What:** GPT's review (`audit/stage7/sources-review-gpt.md`) found 18 gaps; all were adopted:
    - availability bases enforced through the rule, never overridden by a certificate;
    - access authorization, holdouts included, separate from certification and over the whole transitive closure;
    - scope as explicit grants (entity, column, event-time and use-time intervals), and certificates authoritative only as verifier-written ledger records;
    - transitive preflight, derived lineage by upstream revision identities, and positive coverage evidence for zero counts;
    - `derived-inherits` narrowed to properties the transformation provably preserves;
    - a role contract table, held cadences with period, phase and slot column, and exact delivery order;
    - binding schema and unit validation, an executable policy, explicit supersession, the operator CLI, the registry and rule-byte identity, and a migration annex required before C7.4.
  - **Checked against the kernel:** a held input takes the last delivered observation whole, whatever its event time, and an event value counts only at the tick of its own hour (`machine.rs`), as the revision states.
  - **Reverse:** a version 2 of either document.

## 2026-10-26 05:18 UTC (01:18 EDT): funding priced at the latest bar opened by its hour (branch `post-stage0`)

- **What:** a held coin's funding at hour h is priced at the open of its latest bar opening at or before h, the lookup the marks already use, instead of the bar opening at h − (h mod BAR). A missing funding rate still aborts with `R_SETTLEMENT_MISSING`.
- **Why:** the branch's fix (a missing payment aborts instead of paying zero) aborted every search run whose last step held a position. The store is half-open on bar close, so the bar opening at end − BAR closes at the holdout start and lives in the holdout, while the last step settles hour end − BAR at that bar's open. Fills already avoid this bar (`b + 3·BAR ≤ end`). The paper's rule for funding (§Prices: "valued at the latest earlier reference when the hour's own is missing") removes the case. On complete data every price is unchanged; only a missing price bar now settles at the earlier open instead of zero (main) or an abort (the branch), and it never reads a holdout row (I8).
- **GPT:** not consulted; this follows the paper's stated rule and changes no result on complete data. It reaches GPT with the merged kernel in the next red-team round.
- **Reverse:** revert the commit on `post-stage0` (3273063) before the merge.

## 2026-10-26 15:51 UTC (11:51 EDT): stage 0 exits with C0.7's coverage failure as a qualification (human decision)

- **What:** C0.7's coverage failure on the judged window (BTC sell $1k 0.894, SUI sell $10k 0.882, kPEPE sell $10k 0.817) is a recorded qualification of the pilot, never a pass, and stage 0 exits with it (`audit/criteria.md`, C0.7). Stage 2's sweeps and stage 3 proceed on C0.7's table. No redesigned archive equivalence check: the archive table lapsed when its frozen check failed (`audit/stage3/archive-equivalence.json`).
- **Why (as proposed):** no single quantile of a one-day constant model met both of C0.7's limits on the spent window, so retrying windows would fit the criterion; the understatements are at most 0.5 bps against a 4.5 bps taker fee, and the pilot validates machinery.
- **Reverse:** a C0.7 amendment adopted by the human, with the results that use the table rerun under it.

## 2026-10-26 15:51 UTC (11:51 EDT): stage 10 runs on C0.7's committed table (human decision)

- **What:** stage 10 (track `thesis-34a49c19a8f9`, frozen 2026-10-26 15:20:50 UTC) charges the committed C0.7 cells, and every stage 10 result carries C0.7's qualification. Moved from "Decisions awaiting the human's review".
- **Reverse:** stop `thesis-run`, refit the table, and freeze a new track version.

## 2026-10-26 17:25 UTC (13:25 EDT): the licensing boundary for stage 8 sources (human decision)

- **What:** a source whose terms restrict AI or LLM use (CME data through Databento, Norgate, Nasdaq-originated data and the like) is *kernel-only*: its rows enter only the deterministic kernel and gate, and research agents see only aggregate kernel outputs, as the stage 3 brief already states ("You cannot see the data"). Sources whose terms allow it stay readable by agents. No written permission requests to vendors. The human accepts this reading of the terms; training is off on all of the human's Claude and ChatGPT accounts.
  - **May cross:** full schemas and metadata; evaluation reports by year and regime, contribution by instrument and class, turnover, exposure, hit rate, results split by the strategy's own condition, drawdown timing; coarse descriptive statistics.
  - **Never crosses:** anything that reconstructs rows, such as fine-resolution equity curves (a long-only single-instrument curve is the price series) or any per-date value lookup.
  - **Design:** paper §9 (multi-asset research), written now: the role is a declaration field, and the boundary is a frozen list of permitted report fields with minimum aggregation, tested by attempted reconstruction from single and combined reports. Implementation follows stage 8's ordering.
  - **This session:** small amounts of vendor data may be seen while debugging, but counts, hashes, schemas and test results are preferred to printed rows.
- **Also decided:** the stage 8 scope manifest's selection rule 1 (keyless, no account) is superseded: accounts are fine under the human's name and email. The manifest is revised per its own rule (dated, reviewed, before affected evidence is inspected; `audit/stage8/scope-manifest.md`), from the documentation-only source survey (`audit/stage8/sources-survey/`). Purchases (Databento, Norgate, Massive) are undecided and listed under Blockers.
- **Reverse:** a human decision; a source's role is a declaration field, so changing it is a new declaration version.

## 2026-10-26 17:30 UTC (13:30 EDT): GPT's sandbox also denies `execute`, `task` and `subagent` (human request)

- **What:** opencode's Code Mode tool `execute` runs JavaScript whose `fetch()` reaches the web without the `webfetch` permission, and its sub-agent tool was not denied either. Every GPT directory's `opencode.json` now also denies `execute`, `task` and `subagent` (CLAUDE.md, Subagents and GPT).
- **Which past runs it could have touched** (`audit/gpt-sandbox/findings.md`, from opencode's session store): only the stage 8 documentation survey used `execute`, with web access allowed on purpose. Five runs from directories inside the repo, under configs written before `external_directory` was denied, read `PROGRESS.md`: four reviews, and `derived3`, GPT's independent implementation of the derived event counts (C5.5) on 2026-10-22. It saw status and criteria summaries, no source code. No other independent implementation or red-team round used a tool outside its directory.
- **Queued for when GPT is available** (it hit its ChatGPT usage limit at about 17:20 UTC): the live probes of `execute` under the old and new configs, and a clean reimplementation of the event counts from `derived.md` alone, differential-tested against ours.
- **Reverse:** the denials are configuration; removing them restores the gap.

## 2026-10-26 18:27 UTC (14:27 EDT): the Treasury par yield feed certified as a public-domain federal work (human decision)

- **What:** the Treasury daily interest rate XML feed (par yield curve, bill rates, long-term rates, real yield curve, real long-term rates) is certified with basis "operator decision" (`venue/sources.toml`, `treasury-yields`): a US federal government work in the public domain, published as a documented developer feed whose page states no terms. Recorded by the data layer, one feed per data set and year. The blocker is removed.
- **Reverse:** remove the record and its feeds.

## 2026-10-26 18:27 UTC (14:27 EDT): Databento (CME) and OECD certified from the full terms the human saved in a browser

- **Databento, CME futures (`databento`):** kernel-only, basis "operator decision" under the licensing boundary. Read in full: Databento's User Agreement and Exchange Data Policy, CME's Schedule 5 version 5.04 and notice DS-45 (PDFs in `data/terms/`, hashes in the record). The AI prohibition in these texts is Schedule 5 §7.1(c), the notice for public websites displaying CME data, which DS-45 places among the website-display updates; DS-45's other terms limit use to internal business purposes. CME's updated Subscriber Addendum, which governs subscribers of a distributor, is not among these texts. The human's reading stands: kernel-only use is internal deterministic processing. ICE is not covered.
- **OECD (`oecd`):** agent-readable, basis "permitting clause": "you can extract from, download, copy, adapt, print, distribute, share and embed Data for any purpose" and "You may use one or more OECD-developed application programming interfaces". Its STES revisions are about 357 MB of CSV per country (all editions since 1999), so they are recorded quarterly, after stage 2's sweeps free memory. The blocker is removed.
- **Reverse:** remove the records.

## 2026-10-26 20:25 UTC (16:25 EDT): stage 10's identity covers its retrieval allowlist, not the whole source registry

- **What:** five registry records added today for the data layer (`fed-ddp`, `nyfed`, `databento`, `oecd`, `treasury-yields`) were marked `retrieval = true`, which puts a host on the thesis agents' fetch allowlist; they are set to `false`, restoring the allowlist exactly (`thesis/tests/test_retrieval.py` caught it). The running track (`thesis-95bfd9f7ebc9`) read its allowlist at its start, before any of them existed, so no session could fetch from them. Stage 10's manifest hashed all of `venue/sources.toml`, so any data-layer registry edit would make a restarted `thesis-run` refuse to start; the track's identity now includes the sorted retrieval allowlist it reads instead of the registry file. This changes the identity, so the track is refrozen.
- **Reverse:** revert the harness change and refreeze.

## 2026-10-26 21:54 UTC (17:54 EDT): mm's market-loader memory fix lands in stage 7's kernel rewrite (human decision)

- **What:** the per-row `HashMap` loader (3.6 GB of `mm` for a ten-year market, `audit/stage2/campaign-profile/memory/`) is replaced by stage 7's generic loader, together with the profile's CPU speedups, instead of a patch to the current kernel. The pilot's remaining runs keep the current kernel: stage 3 is paced by the subscription, stage 5's events calibration fits at about 1 GB a campaign, and stage 8's calibration, which needs the fix, comes after stage 7.
- **Why:** proposed by another Claude session and accepted by the human in this session ("i think this seems reasonable"); one loader rewrite instead of two, and no kernel change between the pilot's judged runs.
- **Reverse:** patch the current loader between judged runs, with the corpus differential and a new cross-machine test.

## 2026-10-26 23:19 UTC (19:19 EDT): four human decisions on stage 7 and stage 8 (typed by the human in this session)

1. **Pre-annex recording: approved.** The stage 8 recording exception extends to every certified source the human authorizes, with integrity-only inspection (labeled amendment in `audit/criteria.md`, stage 8). Databento's outright statistics and daily-bar pulls resume. *Reverse:* revoke the amendment and stop the pulls; recorded data is then not used before an annex.
2. **Bitemporal resolution: approved.** Each revision is delivered at its own knownAt and a tombstone as a retraction: dated revisions of RULES.md §6 and C7.6, C7.4's identity limited to single-revision keys; the pilot keeps version 1's snapshot semantics, recorded as a qualification; stage 7's law statements are frozen. *Reverse:* a further dated revision before any proof is judged.
3. **Kernel-only reports:** under the licensing boundary already decided, the frozen aggregate report fields derived from CME data may go to research agents and to GPT and Opus reviewers; raw rows never do.
4. **Debugging allowance:** stands as written. For kernel-only sources, coding sessions default to integrity-only views; any accidental disclosure of rows is logged in `audit/stage8/exposure.md`.

## 2026-10-27 01:33 UTC (21:33 EDT): I5's tolerance scales with the run's peak equity (human decision, typed in this session)

- **What:** I5 checks |equity − reconciled| ≤ 1e-9 · max($10,000, |equity|, the largest |equity| the run has reached), instead of the current equity alone. Dated revision in `kernel/INVARIANTS.md`; `mm` and stage 7's Lean reference follow.
- **Why:** `betas` crashed on `R_ACCOUNTING` (β 0.25, market `oracle-cal-long-N2-10`, "0 vs -0.00044" after a bankruptcy): the reconciliation terms carry rounding error proportional to the magnitudes the run has reached (equity peaked at 10^10 times its start), so a correct run failed a tolerance scaled by current equity. Runs that did not abort are unchanged.
- **Conditions (human):** before the mixed sweep uses the new `mm`, it reproduces a sample of the recorded null campaigns byte for byte (results and ledgers apart from the kernel identity), I5's mutant is still caught, and the cross-machine test is rerun with it on every worker.
- **Reverse:** restore the current-equity scale; runs that hit the case abort again.

## 2026-10-27 14:40 UTC (10:40 EDT): stage 2's s = 3 calibrations

1. **N3-s3 amended to s = 2.5 (human decision, typed in this session).** N3's oracle cannot reach Sharpe 3: on the calibration's markets its net Sharpe is 2.09 at β 0.05, 2.55 at 0.06, 2.21 at 0.08, 2.45 at 0.12 and 2.04 at 0.2. The cell runs at s = 2.5, bisected on [0.044, 0.06], where the oracle's Sharpe rises; labeled amendment in `audit/criteria.md`, C2.5. *Reverse:* drop the cell and report it as unattainable.
2. **N2-s3 bisected on [0, 0.08] (autonomous, rule 1: cannot change a false-discovery outcome, reversible).** On [0, 0.05] it saturated at the bound (Sharpe 2.36); N2's oracle reaches 3.01 at 0.08 and rises up to there, so the frozen criterion ("β is set so that the oracle's net Sharpe is s") is met at β 0.07261 (Sharpe 3.0). The range is code, not criterion. *Reverse:* restore [0, 0.05].
3. **The paused partial mixed run is set aside unjudged (human decision).** Its plan (5769dc6) fixed the saturated s3 betas; its shards ran from 03:31 to 03:32 UTC and were paused. Their records move to `data/campaigns/fanout/mixed-aside-20261027/` on every host, are never merged or judged, and a fresh plan runs with the corrected betas.
4. **Calibration markets run two at a time within a step (autonomous, rule 1).** `sweep.oracle_returns` evaluates its 20 markets through a small thread pool when asked; each market is seeded by its id, so the values are identical. *Reverse:* one at a time.

## 2026-10-27 16:26 UTC (12:26 EDT): three crashes in the mixed sweep from a memory limit, recorded as the protocol says (rule 1)

- **What:** prodesk5's mixed shard stopped silently after c25-N2-long-66 with 126 campaigns started and 123 recorded; two long-cell campaigns at once likely exceeded its 6 GB scope (each peaks near 2.5 GB). Under the sweep's frozen resume rule, a started, unrecorded campaign is recorded as a crash, which counts as a promotion, and is never rerun; the resumed shard did that and ran the 4 unstarted campaigns with one worker (4,900 MB cap).
- **Why rule 1:** following the frozen rule cannot raise false discoveries (a crash counts against the searcher), and the crashes are reported as infrastructure failures beside the sweep's results.
- **Reverse:** none needed; the rule is the protocol's.

## 2026-10-27 16:37 UTC (12:37 EDT): correction to the previous entry: a concurrent resume, first record kept (rule 1)

- **What happened:** the resumed prodesk5 shard was started while the original was still running (my liveness check printed only the system unit's state and hid the user scope's). The resume recorded c25-N2-long-77 and c25-N2-long-81 as crashes; the original then recorded 77's result too, so 77 appears twice (the third campaign started before the stop had recorded its result).
- **Decision:** each id's first record is its outcome, as the sweep's resume rule treats it, so 77 and 81 count as crashes (each counts as a promotion; conservative). The file as recorded is kept beside it (`fanout/mixed/prodesk5/mixed.jsonl.as-recorded` on prodesk5).
- **Reverse:** take 77's later result instead; it can only lower the promotion count by one.

## 2026-10-27 17:48 UTC (13:48 EDT): correction to the two entries above on prodesk5's mixed shard

- **What was wrong:** the shard never stopped, and no memory limit was involved. It was alive, running c25-N2-long-77 and -81, when my faulty check (system unit only) read it as dead. The resume recorded those two as crashes (not three); the original then finished 77 with 0 promotions and died on `FileExistsError` for c25-N2-long-88, which the resume had created, killing 81 mid-run.
- **Effect:** the recorded figures stand as decided (first record kept; both count as crashes). Without them, from 77's own result and 81's seeded rerun, N2-long's FDR is 0.00 instead of 0.02 (reported, not judged) and power is 0 either way (`audit/stage2/n2-long-crashes.md`).
- **Fix:** `campaign.resume` now locks the sweep's log for the whole run (f668d2f).

## 2026-10-27 18:32 UTC (14:32 EDT): human decision: fix the DSR screen before stage 3

- **What:** C2.6 failed on the current sweeps (`audit/stage2/c26-failure.md`): the screen's benchmark grows with the cross-trial spread of Sharpe ratios, which a real edge widens, so nothing is screened. The human ruled it a design defect: re-derive the screen (benchmark from the Sharpe estimator's null sampling variance over the effective number of trials, never the observed spread), spec first with a dated human-approved revision, GPT's independent implementation and a differential test, an offline development preview on the existing ledgers, then a rerun of stage 2 with fresh ids on all four machines, judged only on evidence after the revision, and reviewed by GPT. Stage 3 starts after that exit.
- **Recorded:** the failure stays in the audit record as it stands.

## 2026-10-27 18:34 UTC (14:34 EDT): where the revised screen is specified, and which stage 2 evidence stands (rule 1)

- **Spec home:** the human named SCORING.md and the paper. `thesis/SCORING.md` specifies only the stage 10 thesis track and has no screen; the gate's frozen spec is criteria stage 2, Gate, with paper §8. The revision went there (criteria revision of this date; paper §8), so the gate has one home. Reverse: move the Gate text into a spec file and point the criteria at it.
- **Skew and kurtosis terms:** the human asked for the null sampling variance "with skew and kurtosis terms". In the Sharpe estimator's asymptotic variance those terms are multiplied by S, so at the null's boundary S = 0 they vanish and the variance is 1/(T − 1); they stay in each trial's own DSR denominator. Recorded in the revision's derivation. Reverse: none needed unless a finite-sample variance is preferred, which would only raise S0.
- **Evidence:** C2.1's fixed probes and C2.2 do not involve the gate, so their evidence stands; C2.1's top-5 probes (drawn from C2.4 campaigns), C2.3 and C2.4 to C2.6 are judged on evidence after the revision. Cannot change a false-discovery outcome: the reused evidence is independent of the screen. Reverse: rerun C2.1's fixed probes and C2.2.

## 2026-10-27 19:01 UTC (15:01 EDT): arch's StepM patched in the flake to upstream's fix (rule 1)

- **What:** the screen preview hit a crash in `arch` 8.0.0's `StepM.compute`: its step-down loop compared the last step's rejection count with the number of models instead of the cumulative count, so once every screened model was superior it reran SPA on zero models (`ValueError: zero-size array`). It never ran before: the frozen screen admitted nothing. Upstream (bashtage/arch, main) has exactly this fix (`len(all_better_models) < self.k`); `flake.nix` applies it to arch until a release carries it, with a regression test (`test_stepm_keeps_every_model_when_all_are_superior`).
- **Why rule 1:** it makes StepM what the spec names (arch's StepM, Romano and Wolf's step-down), and it cannot raise false discoveries: without it, such campaigns would crash, and a crash counts as a promotion. Every host runs the flake, so all get it.
- **Reverse:** drop the override from `flake.nix`.

## 2026-10-27 19:05 UTC (15:05 EDT): the first round's stage 2 evidence moves to audit/stage2/round1/, and its data to data/campaigns/round1/ (rule 1)

- **What:** `sweeps.json`, `c21-top5.json`, `mixed-hosts.json`, `fanout-mixed.json` and `fanout-truth.json` moved by `git mv` (contents unchanged; history kept); the sweeps' results and kept ledgers moved within `data/campaigns/` to `round1/`. The rerun's evidence takes the canonical paths the criteria tests read, so they judge only the revised gate's round (r2), and skip until it exists. The sweeps' ids carry the round (`sweep.ROUND`), so no id repeats across rounds.
- **Why rule 1:** a file move that keeps every record; it cannot change a false-discovery outcome.
- **Reverse:** `git mv` back.

## 2026-10-27 21:17 UTC (17:17 EDT): a candidate mm binary briefly replaced the shipped one (incident; rule 1)

- **What happened:** building the loader-memory candidate with `cargo build --release` overwrote `kernel/target/release/mm` (shipped `52db7b68…`) with the candidate (`3a732069…`) from 21:11:57 to 21:16:48 UTC; I restored the shipped binary atomically from a worker's byte-identical copy. Exposed: only the development screen preview, whose holdout batches started in that window used the candidate (c25-N2-long-75 and -84 among them). Not exposed: the stage 10 track runs its own pinned binary (`data/thesis/bin/mm`, `0aff52fc…`) and its ledger has no experiments; no judged sweep was running.
- **Effect and handling:** the candidate must be bit-identical to ship (its gate: the corpus differential and byte-for-byte reproduction of recorded campaigns). If it passes, those preview lines are unaffected; if not, the preview's campaigns from that window are rerun on the shipped binary. Candidates now build in their own target directory (`.gitignore`: `target*/`).
- **Reverse:** none needed.

## 2026-10-27 21:33 UTC (17:33 EDT): C6.4's corpus check leaves out the markets' version pin (rule 1)

- **What:** running C6.4's frozen corpus differential for the loader candidate (test 7(c)), the null markets failed "does not rebuild as frozen". Every data file matched the frozen hash; the only difference was the two-byte `version` pin that market directories gained after the corpus froze (content `1`, the version their store files carry). The edge markets matched fully. So the judged C6.4 run had been unrunnable on `main` since that change. `reference/differential.py`'s `market_hash` now leaves the pin out; with that, all six markets match their frozen hashes.
- **Why rule 1:** it restores the check's meaning (the frozen market data, hashed file by file) under the newer layout; nothing it verifies is loosened, and it cannot change a false-discovery outcome. Also: `DUMP` now honours `CARGO_TARGET_DIR` as `gate.kernel.MM` does, so a candidate's `mmdump` is the one run.
- **Reverse:** hash the pin again (and rebuild the corpus's frozen hashes, which would need a new freeze).

## 2026-10-28 02:04 UTC (22:04 EDT): round r2's mixed ids rebalanced by a dated addendum to their plan (human request; cannot change a false-discovery outcome)

- **What:** gmktec joined round r2 late (its preview tail), so its null shard ends about 04:10 UTC while this PC, prodesk7 and prodesk5 would have finished near 03:00 to 03:30 and sat idle (CLAUDE.md, Performance). No host had started its mixed step, so every mixed id was never started; the addendum in `audit/stage2/fanout-mixed.json` reassigns all 700 by the plan's own smooth weighted round robin with weights from measured rates (this PC 541, prodesk7 43, prodesk5 116, gmktec 0), sized so the three finish together around 03:15 UTC. Each host's mixed step reads the plan when it starts, so the original assignment is never run; gmktec's finds nothing; no id can run on two hosts, and the merge's exactly-once check still guards it.
- **Not moved:** gmktec's remaining null ids. Its running shard fixed its id list at start and has no drain channel; stopping it would kill campaigns in flight, which count as crashes in judged evidence. Its tail (about 04:10) stays; the cluster's test 8 can use the other hosts meanwhile. The Jobs path removes this limit (an Indexed Job's pods take the next index wherever there is room).
- **Why it cannot affect a false-discovery outcome:** campaigns are deterministic by id, and cross-machine tests 1 to 7 are identical on every host.
- **Reverse:** none needed; the original assignment is in git (6404245).

## 2026-10-28 06:07 UTC (02:07 EDT): the SSH workers retired and cleaned up (the human's cleanup list); one ordering mistake on prodesk5

- **Done:** `~/mm-worker` removed on prodesk7 (12 GB), gmktec (7.7 GB) and prodesk5 (11 GB); Determinate Nix uninstalled on prodesk7 and gmktec by its own uninstaller, then checked: no `/nix`, no Nix units, no build users, no shell hooks. Every result they held had been copied back and merged first.
- **prodesk5 (its Nix predates us):** the list said to compute our dev profile's closure before deleting the folder; my command deleted the folder after the closure delete had refused (one shared path was live), losing the profile links that named our paths. I reconstructed "ours" as the closure of this flake's dev shell plus the one dead older dev-shell environment from our period (both holding this flake's Python environment and Rust toolchain), intersected with paths both dead and registered after we began (2026-10-26 20:00 UTC), and deleted those: 102 paths, about 6 GB. 158 more such paths are held only by other dead paths I cannot show are ours, so they stay for the host's own garbage collection; nothing live and nothing older than our arrival was touched.
- **Reverse:** none needed; the cluster replaces the workers.

## 2026-10-28 06:07 UTC (02:07 EDT): correction to the entry above

- The prodesk5 deletions summed to 107 paths (passes of 1, 34, 2 and 68, plus the two dev-shell environments), not 102; about 6 GB as stated.

## 2026-10-28 13:42 UTC (09:42 EDT): human decision: option Q, with (a) to (c) (GPT's review attached)

- **What:** stage 2 exits with C2.6's failure as a labelled qualification, a waiver of demonstrated sensitivity, never a pass (C2.1 to C2.5 met on round r2; `audit/stage2/exit-r2.md`). (a) Stage 3's qualification covers every promotion of its real campaign. (b) B = 1 stands, justified by NULLS.md's derivation (limited liability gives a null strategy at most the expected absorbed shortfall, so no-edge is claimed only for evaluations that never go bankrupt) and the measured rate (1 of 2,700 r2 null campaigns had an evaluation reach −B); stages 3 to 5 report it per campaign. (c) O1 (I10 generalized to a per-step loss cap at B = 0.2) is a provisional candidate for stage 7 only, carrying GPT's requirements; a better-powered B = 1 betting test is compared first, as development work behind the critical path.
- **Evidence:** `audit/stage2/bound-options.md` and `bound-options.json` (development), GPT's review `audit/stage2/bound-review-gpt-1.md` (Q defensible as a waiver; O1 not established safe; stage 3's narrower qualification and loss absorption flagged), the recheck `bound-recheck.jsonl`.
- **Reverse:** a round r3 under a decided bound, judged on fresh evidence; the waiver stays recorded either way.

## 2026-10-28 14:14 UTC (10:14 EDT): agent campaigns paced by the subscription's measured windows

- **What:** the fixed 5 h spacing is replaced (`gate/agent/campaigns.py`, `wait_for_room`). Each agent campaign (null series and the real one) starts only when, in every usage window the subscription reports (five-hour, seven-day), current utilization plus the most any recorded campaign used of that window stays at or below 0.8; until one is measured, a campaign is assumed to need 0.5. Utilization is read from one tiny model call's `rate_limit_event`, which is account-wide, so this session's and the human's own use are counted. Each result records its transcripts' tokens and cost and the windows read before and after it.
- **Why:** the human asked for pacing by measurement, net of this session's use (2026-10-27); the windows are that measurement, and token counts alone cannot be compared with limits the subscription does not state in tokens. Pacing only sets when a campaign starts, so it cannot change any false-discovery or leakage outcome; it prevents interrupted campaigns, which count as promotions. `sandbox/session.py` is untouched, since the thesis track's frozen manifest hashes it.
- **Measured at decision time:** seven-day window 0.90, resetting 2026-11-01 05:00 UTC (01:00 EDT); five-hour 0.45. So the stage 3 null series cannot start before that reset.
- **Reverse:** change `CEILING` or `FIRST_NEED`, or restore a fixed spacing; recorded results are unaffected.

## 2026-10-28 17:12 UTC (13:12 EDT): human decisions on the move to the cluster (`CLUSTER.md`, GPT's reviews in `audit/cluster/`)

- **Credentials move to the homelab.** The Cornell account's `claude setup-token` token as `CLAUDE_CODE_OAUTH_TOKEN`, and `BLS_API_KEY`, `BEA_API_KEY`, `EIA_API_KEY`, `SEC_USER_AGENT`. The advisor creates the Secrets with kubectl from local files, outside Git. No Databento or FRED key moves.
- **The credential reaches sessions as `CLAUDE_CODE_OAUTH_TOKEN`, passed by `sandbox/session.py`,** not as a copied `.credentials.json`: the CLI rotates refresh tokens, so a read-only copy dies within hours. One path, shared by stages 3 and 10. So:
  - stage 3's harness is refrozen now, before any campaign (none has run: the series log is empty, with no campaign directory);
  - stage 10 cuts a new track version at the move, and C10.5's window restarts at its freeze.
- **C5.3, revision "hosts"**, appended under C5.3 as written in the design.
- **Overlap.** Hyperliquid reconciles against the Oracle recorder, which is always on. The sources and datalayer recorders overlap 72 h or until the human's next reboot of this PC, whichever comes first; this PC's directories then close as hosts.
- **Spec fixes.** The mirror CronJob is an ordinary restricted pod, since NFS takes no idmapped mounts. `moneymachine-live`'s PriorityClass is negative and never preempts. A restic instance backs up the live ledgers beside the mirror.
- **Reverse:** run the workloads back on this PC from git, and delete the Secrets. The refreeze and the new track version are recorded and stay.

## 2026-10-30 01:25 UTC (2026-10-29 21:25 EDT): the recorder handoff by reboot, and the move's deletions

- **What:** this PC's `record`, `sources-record` and `datalayer-record` handed off to the cluster at the human's reboot (shutdown 2026-10-29 01:54 UTC (2026-10-28 21:54 EDT)), each at its last poll (`audit/cluster/handoff.md`), as the human directed. The 18:00 UTC (14:00 EDT) Hyperliquid handoff therefore needed no SIGTERM. Section 6's checks ran afterwards, against Oracle for Hyperliquid and against this PC's directories for sources and datalayer, and pass. The clock check is measured against Hyperliquid's server time, because the pods' `timesyncd` log holds only errors.
- **Deleted:** `ops/recorders-up.sh`, `ops/mm-recorders-up.service` and the `recorder-restart` command. `ingest/live.py`'s `restart`, `alive` and pidfile stay until the next thesis refreeze, because the frozen track manifest hashes `ingest/live.py` and editing it would fork the track version. This PC's recorder directories stay as closed hosts, since stage 0's judged windows read them.
- **Why:** with the local recorders gone, nothing on this PC starts or restarts a recorder. A deletion cannot change any false-discovery or leakage outcome.
- **Reverse:** restore the files from git (`git show 6f3fcfe:ops/recorders-up.sh`) and start the recorders on this PC; the cluster's StatefulSets keep recording meanwhile.

## 2026-10-30 01:30 UTC (2026-10-29 21:30 EDT): correction to the entry of 2026-10-28 17:12 UTC (13:12 EDT): no restic

- **What:** the entry's "A restic instance backs up the live ledgers beside the mirror" was reversed the same day by the human's changes to `CLUSTER.md` section 1, built in a7f0b3f (2026-10-28 17:50 UTC (13:50 EDT)): the restic CronJob, its step and the image's restic and rsync are gone. The mirror on this PC (`/srv/moneymachine/mirror/<volume>`) is the only copy of the live volumes, so every copy is compared with its source, ledger snapshots must pass SQLite's integrity check, a day file that shrank, changed or vanished is refused, and the daily `mirror-verify` re-hashes everything against the manifests. This entry was missing until a cold-start read of 2026-10-30 01:05 UTC (2026-10-29 21:05 EDT) found the record still describing restic.
- **Why:** the human's decision; a backup's presence cannot change any false-discovery or leakage outcome.
- **Reverse:** restore the restic CronJob from git (`git show a7f0b3f^:ops/live.py`) with a repository the human provides.

## 2026-10-30 01:30 UTC (2026-10-29 21:30 EDT): human decisions recorded only in PROGRESS.md until now, moved here as PROGRESS.md becomes a current-state document

Transcribed as PROGRESS.md stated them (last at 342b9fd); dated by when the human made them.

- **2026-10-23: the cloud recorder.** An Always Free Oracle `VM.Standard.E2.1.Micro` (`mm-recorder`, us-ashburn-1) under a $1 budget (`mm-free-tier-guard`) records Hyperliquid, the data layer and stage 5's sources. Setup: `ops/oci/provision.sh`.
- **2026-10-26: keyed sources and cloud accounts.** `.keys.env` holds FRED, BLS, BEA, EIA and `SEC_USER_AGENT`. AWS: IAM user `hyperliquid-data`, S3 read-only, us-east-1, a $20 monthly budget denied at 100 %, spending approved up to $20 in total, for Hyperliquid's requester-pays archives, listed and reported before any download. Google Cloud: project `moneymachine-512800`, BigQuery sandbox, no billing, for `crypto_ethereum` and `crypto_bitcoin`. Databento: the USD 125 sign-up credit only, never a card charge, with a USD 100 spending cap; credits expire six months after sign-up.
- **2026-10-26: the language plan.** The pilot (stages 0 to 3 and 10) stays on the current stack, and stage 7 finishes as specified. Between stages 7 and 8 comes a new stage: an executable Lean engine whose laws are proved on the running code, bit-identical to `mm` on the frozen corpus, with OCaml for untrusted plumbing; Parquet stays the data format (read through DuckDB's C API or Arrow) and SQLite the ledger. Then `mm` and the Python are deleted, and stage 8's generalization is written once, in Lean. Its criteria and a paper revision are drafted when stage 7 nears its exit. Feasibility diagnostic (tag `lean-bench-2026-10-26`): a performance-oriented Lean engine, `fastmm`, ran W0 in 33.3 ms (`mm` 16.0, the Lean reference 660) and matched `mm` bit for bit on all 3,372 corpus runs. For the stage's criteria: the fast code is unproved, so laws need a refinement proof against the reference or a standing differential; bit-identity needs no fused multiply-add and `mm`'s libm; in-place array updates silently become copies when an array is shared, so the criteria should bound speed as well as correctness.
- **2026-10-28: erasure is blocker-class** (Python had grown 2,869 lines and shrunk 907 in three days). Two passes first: the Jobs migration ending net-negative in Python lines (baseline 12,350), and an erasure pass between stage 2's exit and stage 3's freeze over every module stage 3 freezes, from a deletion list by a reviewer who did not write the code, proven unchanged by the test-7 machinery. Both are done (12,365 to 12,333 lines; `audit/erasure/`). Then, right after stage 7 lands on `main`, a repo-wide pass under CLAUDE.md §2 over everything that survives the generalized kernel (code, specs, the paper, PROGRESS.md, CLAUDE.md, `ops/`, the runner scripts in `data/tmp/`, whose chain scripts collapse into one tracked, generic, resumable runner), with the corpus differential as safety net and a fresh-context Opus reviewer. Folded in: misplaced scripts (`audit/stage6/effort.py`) and criterion- or version-named files; PROGRESS.md citations in runner-imported files (`criteria/`, the stage 0 `ingest` modules, `cli.py`); `oci-cli` into the flake and `duckdb` out of it; the Python line-count report; deletion of one-off scripts whose outputs are recorded.
- **2026-10-28: the homelab rules.** Nothing of ours outside the namespace (since the move, `moneymachine` and `moneymachine-live`), and no other process or log read.
- **Reverse:** each stands until the human changes it; this entry only moves the record.

## 2026-10-30 01:30 UTC (2026-10-29 21:30 EDT): correction to the entry of 2026-10-28 14:14 UTC (10:14 EDT): whose windows pacing reads

- Since the move, `wait_for_room` runs in the series pod with the Cornell account's token (`CLUSTER.md` section 3), so it reads and paces the Cornell account's windows, which the cluster's sandboxed sessions spend. Sessions on this PC run on the human's personal account (kevvinlei89@gmail.com) and no longer draw on that window; the human's 50 % stop for them applies to the personal account's seven-day window. Which account the entry's 0.90 reading was taken on is not recorded. At the sandbox gate the Cornell seven-day window read 0.92, resetting 2026-11-01 05:00 UTC (01:00 EDT) (`audit/cluster/gate-unmasked.json`).

## 2026-10-30 17:30 UTC (13:30 EDT): GPT may build; the personal account's cap is gone (human)

- GPT as a builder has a Claude builder's access (`opencode run --auto` in the repo or a worktree). The isolated directory and its denials now apply only to its independent checks, whose results depend on them. The model that built a piece never gives its independent review, and GPT does not build what a frozen criterion has it check independently. No false-discovery or leakage outcome changes: frozen criteria and independent checks are as they were. Reverse by restoring CLAUDE.md's previous GPT section.
- The 50 % stop on the personal account's seven-day window is withdrawn. Reverse by restoring the line in PROGRESS.md's Budget.

## 2026-10-30 18:50 UTC (14:50 EDT): CLAUDE.md's section 3 rewritten for an active human (human)

- The human reviewed CLAUDE.md as outdated: they are usually present, the advisor chooses each builder's model, Lean and OCaml are where the stack ends, and the hard limits section goes. Sections 1 and 2 stay byte for byte, by their instruction.
- A fresh Opus session reviewed it with the whole repo and drafted the replacement. GPT's review stopped at its usage limit before any finding, so it is queued for its reset, about 21:20 UTC (17:20 EDT).
- Added beyond the notes, from that review: frozen identities are exempt from erasure, the holdout rule covers embargo and forward-window recordings as `audit/criteria.md` already does, and procedure defects are fixed only by the human as the paper says. These state existing rules; none loosens one.
- New advisor rules from the human: consult a fresh Claude session and GPT before a decision, and name prior art when an idea is already well covered.
- Reverse with `git revert` of this commit, keeping the C8.7 clarification, which stays true either way.

## 2026-10-30 19:10 UTC (15:10 EDT): the forward window stays protected by rule, not a lock (advisor, by the human's delegation)

- The frozen integrity-only rule for recordings of [2026-11-01, 2027-01-31) stands, and CLAUDE.md now states it. No technical lock is added: recordings sit on the cluster, in the mirror and in `data/live-oci`, and sessions here share a user with the mirror, so a real lock needs encryption or a second user. Research agents are already sandboxed from them. The window only confirms a stage 3 promotion, and it does not block stage 3.
- GPT's view is queued with its CLAUDE.md review; it was at its usage limit. Reverse by adding the lock before anything reads those recordings beyond integrity.
- Also: paper section 6 and the roadmap now state the language plan of 2026-10-26, which the paper had simply not caught up with (human, 2026-10-30). The Lean stage's criteria stay due when stage 7 nears its exit. Reverse with `git revert`.
- Also: `mm-oci-pull` and `mm-diskguard` use OnCalendar. OnUnitActiveSec left them with no next run from 2026-10-30 04:31 UTC (00:31 EDT), with last-pull stale until they were run by hand at 18:47 UTC (14:47 EDT).

## 2026-10-30 19:15 UTC (15:15 EDT): the two criteria tests that report recorded failures are strict xfails (human)

- **What:** `criteria/test_stage0.py::test_c07_execution_model` (C0.7, qualified) and `criteria/test_stage2.py::test_c26_power_amended` (C2.6, waived) are `xfail(strict=True, raises=AssertionError)`, each reason naming its record. `audit/criteria.md` is untouched and neither criterion's result changes: both stay failed, as the record says, and the assertions are the same.
- **Why:** a suite that always shows two failures hides a third. `strict` fails the suite if either test ever passes, so the evidence cannot change unnoticed, and `raises` keeps a missing or malformed evidence file a failure.
- **Said:** the human directed it; no reviewer asked. It cannot change a false-discovery or leakage outcome.
- **Reverse:** delete the two markers.

## 2026-10-30 19:15 UTC (15:15 EDT): the witness reads as_of once (human)

- **What:** `ingest/witness.py` takes each step's view from one `as_of(HOLDOUT_START, version)` with `knownAt <= t_d`, instead of calling `as_of(t_d, version)` twice per step. C1.4's check is otherwise unchanged. Trace sha256 and worst value identical; the argument and evidence are in `audit/stage1/witness-equivalence.md`.
- **Why:** 162 of 184 profiled seconds were those calls; C1.4's test took about 3 minutes, now about 1 s.
- **Said:** the human directed it, with this equivalence as its condition; no reviewer asked.
- **Reverse:** `git revert 1f15657`.

## 2026-10-30 19:43 UTC (19:43 EDT): stage 8's debugging rule tightens, and the terms objection becomes a known limitation (human)

- Accepted from `audit/stage8/manifest-revision-draft-2026-10-30.md` (B5): before a source's annex, integrity views only; after it, schemas, counts, hashes and test results; row samples only from agent-readable sources and search periods, each logged; none from kernel-only sources. This replaces the 2026-10-26 allowance once the revision is adopted. Reverse by restoring that allowance.
- Accepted (B3/B4): GPT's objection, raised three times, that the human's reading of the CME and Nasdaq terms may be wrong is recorded as a known limitation, not a further gate. It cannot change a false-discovery or leakage outcome; it remains a licensing risk the human knowingly takes, and the reading is not thereby shown correct.
- GPT's review of the draft is still queued; the revision is adopted into `scope-manifest.md` after it, under the manifest's own rule. A review finding on either point returns to the human.
- Correction, 2026-10-30 19:46 UTC (15:46 EDT): the heading above gives the Eastern time as 19:43 EDT; the entry was written at 19:43 UTC (15:43 EDT).

## 2026-10-31 00:00 UTC (20:00 EDT): four decisions after GPT's and Opus's reviews (human)

Reviews: `audit/reviews/2026-10-30-*`. The human accepted the advisor's recommendation on each.

1. **Forward window:** no technical lock, against GPT's recommendation. A real lock needs a second identity or separately held keys across three locations, and the prices are public. The integrity-only rule stands, and it binds every session, since the mirror on this PC still holds the cluster's recording. From 2026-11-01 00:00 UTC (2026-10-31 20:00 EDT), `mm-oci-pull` stops copying Hyperliquid recordings for the window to this PC. Reverse by adding the lock, or restoring the pull, before anything reads those recordings beyond integrity.
2. **Clock record:** GPT's node-native chrony record and revision text, not the `adjtimex` log a fresh Opus session advised. The homelab side is drafted for the human to run.
3. **Stage 8:** the manifest revision is adopted with GPT's corrections, including its wording that deleting restricted artifacts never removes campaigns or outcomes from statistical accounting.
4. **`agent-real`:** dated revisions, each reviewed by GPT before any run: arm A with zero evaluations is a void attempt (no claim, no arm B, a fresh campaign id); C3.3's "complete" means ended under One attempt; a missing or aborted finalist counts as p = 1 within its family; diagnostics are released only after the committed promotion decisions; holdout mechanism evidence comes from a later reporting step on the spent holdout; with zero finalists there is no claim, the holdout stays unspent, and the report says so. No kernel change. The running series stays on its image. Reverse any of these by a further dated revision before the run.

## 2026-10-31 00:05 UTC (2026-10-30 20:05 EDT): stage 8's manifest revision adopted, with a known limitation (advisor, on the human's decision of 2026-10-31 00:00 UTC)

- **What:** `audit/stage8/scope-manifest.md` gained the dated revision of 2026-10-31 00:05 UTC, the draft of 2026-10-30 with GPT's corrections (`audit/reviews/2026-10-30-gpt-stage8-draft.md`): the ECB chronology assurance replaced by chronology for those two rules only; coverage stated source- and operation-specifically; the added line that schemas, counts, hashes and test results are disclosures with no debugging exception. No class is admitted and every existing blocker stays. The draft file is deleted (git holds it, `e361ecf`).
- **Known limitation (replaces the draft's entry, which claimed statistical immunity and result deletion):** The human accepts this licensing uncertainty (CME and Nasdaq-originated terms on "metadata" and "generating output"); that acceptance establishes neither the interpretation's correctness nor information-boundary safety. All existing disclosure, reconstruction-test and C8.6 requirements remain unchanged. Required deletion of restricted artifacts does not authorize omitting campaigns or outcomes from statistical accounting, reducing the tested family, resetting selection history, or reusing spent evidence. If legally permissible audit evidence cannot be retained, the affected claims are reported as unverifiable or withdrawn, not silently removed or replaced as fresh attempts.
- **Said:** GPT, as above; the human accepted its corrections including the deletion wording.
- **Reverse:** a further dated revision of the manifest; the limitation entry only by the human.

## 2026-10-31 00:10 UTC (2026-10-30 20:10 EDT): three test guards tightened; correction to the 2026-10-30 19:15 UTC (15:15 EDT) entry on the two xfails (advisor, from GPT's review `audit/reviews/2026-10-30-gpt-witness-tests-clock.md`, findings 2 and 3)

- **Correction:** the entry's claim that `raises=AssertionError` keeps a missing evidence file a failure was false: `criteria/evidence.py`'s `load` skipped a missing file. It now fails for every stage already exited and skips only under `audit/stage3/` and `audit/stage4/`, whose evidence is not produced yet. `judged_ingest` likewise fails, not skips, when stage 0's second fetch is absent.
- **xfails narrowed:** `test_c07_execution_model` and `test_c26_power_amended` now hold only the waived predicate (every listed cell within coverage and cost; power >= 0.30). Evidence presence, sample counts, the exact set of recorded failing cells (BTC:sell:1000, SUI:sell:10000, kPEPE:sell:10000) and the campaign counts and recorded power 0.05 are ordinary passing tests, so a new failing cell or a wrong count fails the suite. `audit/criteria.md` and what the criteria judge are unchanged.
- **Mutants:** a mutant is `caught` only when the clean run passes and the mutated log shows the test failing by assertion (a panic in a Rust test file, or a failed pytest test with an AssertionError); a timeout, memory kill, collection or build error is `INCONCLUSIVE`. Rerun with the new rule: all 17 caught, none changed (the earlier logs also classify as caught).
- **Said:** GPT, findings 2 and 3; none of it changes a false-discovery or leakage outcome.
- **Reverse:** `git revert` the commit.

## 2026-10-31 00:08 UTC (2026-10-30 20:08 EDT): the clock record is the five-line kernel read, and process follows one question (human)

- Reverses item 2 of the entry at 2026-10-31 00:00 UTC (2026-10-30 20:00 EDT), which the advisor had recommended. Only C5.3's 72 h segment depends on the record, its 1 s figure is reported rather than judged, and there is no deadline, so an Ansible role and a typed offset/bound model outweighed the need. GPT's objection stands as a known limitation: the kernel's figure is the daemon's own bound and does not prove freshness. The withdrawn text stays in `audit/criteria.md` beneath a dated revision. The Homelab was not touched. Reverse by a further dated revision, using GPT's text.
- CLAUDE.md: one question sets the process (could this change a judged result, or can't it be undone?), one review round by default, findings name the outcome they could change, no review rounds for inactive work, and rules name the failure they prevent. Why: the human, seeing agents build permits and ledgers instead of food. Reverse with `git revert`.

## 2026-10-31 (2026-10-30 EDT): the cluster's clock acceptance in `audit/cluster/handoff.md` does not stand

- The handoff's "about 5 ms" clock agreement, from Hyperliquid L2 medians, is not accepted as a clock check, per `audit/reviews/2026-10-30-gpt-witness-tests-clock.md`. The cluster's record is the kernel bound of the entry above (`CLUSTER.md`, Clocks). `handoff.md` is untouched. Reverse by a further entry.

## 2026-10-31 (2026-10-30 EDT): the sources poll target is 240 s (advisor)

- C5.3's hosts revision covers an interval only between polls at most 5 minutes apart; a 300 s target missed that on jitter alone (287 of 575 gaps over 300 s). `POLL` is 240 s (Discourse and Snapshot allow 100 or more requests a minute, `venue/sources.toml`). Deployed with the kernel clock record, the 72 h segment having just begun. Reverse by setting `POLL` back to 300.

## 2026-10-31 00:22 UTC (2026-10-30 20:22 EDT): three rules for `agent-real` (human)

- From the fresh Claude review of its revisions (`audit/reviews/2026-10-31-claude-agent-real-revisions.md`), recorded in `audit/criteria.md`. GPT's review is queued before any run.
- An attempt stopped from outside is not void and goes to the human; only a session that reached its own end can be void. It closes a repeatable stop with public prices in view. Because the code cannot tell an operator's stop from a dead pod, a dead pod goes to the human too.
- A failed audit or a changed input blocks the release and goes to the human, with no further arm A attempt (the "complete" revision, as committed).
- With zero finalists, stage 3 can exit with the release items empty, stating that the release path was not exercised.
- This PC's claim line stays even if the holdout ends up unspent: the cluster's store can still release it, and removing the line would allow a second release. The mechanism reporting step gets no code until arm A has finalists.
- Reverse any of these by a further dated revision before the run.

## 2026-10-31 04:50 UTC (00:50 EDT): C3.2 v1 failed; v2 on 20 fresh ids (human)

- What: the series' 20 campaigns `agent-null-N2-0..19` all crashed at 2026-10-31 04:00 UTC (00:00 EDT), in 0 s and before any model call, because N2's funding reads `data/store` and the series pod mounts only `agent`. Under C3.2 each crash counts as a promotion, so C3.2 v1 failed as written (20 of 20). Its log (`mirror/agent/agent-null.jsonl`) stays the record of that failure. A new version runs 20 fresh ids with the funding delivered by its frozen sha256, as batch Jobs already do, and is judged on those ids alone, under a dated C3.2 revision committed before it starts. The crash rule is unchanged.
- Why: the defect is in delivery, not in arm A's procedure or harness (no hashed file changes); fresh ids give fresh null markets and keep v1's failure on record.
- Reviewers, each without the advisor's plan: a fresh Claude (`audit/reviews/2026-10-31-claude-c32-crash.md`) and GPT (`audit/reviews/2026-10-31-gpt-c32-crash.md`) agree on cause and fix; they add one series-log definition for pacing and the real campaign's lock, a check before the first id, a start marker before generation, and binding `check_ready` to v2's cohort. GPT's permanent `FIRST_NEED` floor on pacing is not adopted (it would stall the series on the seven-day window); rows with no model call are kept out of the measurement instead.
- Reverse: none for v1's failure. v2 can be abandoned before it starts by not committing its revision.

## 2026-10-31 06:15 UTC (02:15 EDT): C3.2 v2's code choices (builder: C3.2 v2)

- Pacing: `need` ignores a campaign whose usage shows no tokens, since it measured nothing (v1's 20 rows taught 0.01). No `FIRST_NEED` floor on measured needs: it would hold every start to 0.3 of the seven-day window. Reverse: drop that condition in `need`.
- `Store.as_of` raises on a dataset with no revisions instead of returning None, which every caller used at once; a missing store now fails where it is read.
- `agent-real` also requires the C3.2 summary's kernels to be exactly its own `mm` (C3.3's unchanged kernel), beside v2's declared ids and at most 2 promotions.

## 2026-10-31 06:45 UTC (02:45 EDT): `agent-real` before its run, from GPT's review (`audit/reviews/2026-10-31-gpt-c32-v2-agent-real.md`, section 2 finding 2, section 3) (builder: agent-real findings)

- C3.1 covers every arm A run, null and real: the C3.2 summary carries each campaign's audit, and `agent-real` starts only if every one of v2's 20 is recorded and holds. A crashed row has no audit and the code cannot tell whether its session ran, so it blocks and goes to the human. Reverse: drop the audit check in `check_ready`.
- A zero-evaluation arm A is void only after a designed end (a clean exit, the turn limit or the wall time); any other end (a nonzero exit, a signal, no run record) may be an outside stop and goes to the human. Stricter than the criterion's list, which counts a provider refusal as the session's own end: one that exits nonzero goes to the human too, since the code cannot tell it from a stop such as a cut network. Reverse: void on `stopped == "finished"` with any exit.
- The dataset version and the holdout start join `inputs.json`, written once before arm A; a resume with either changed is refused. Reverse: drop them from the receipt.
- On resume `run.json` is reconciled with the ledger's run disclosure: disclosed if missing, refused if different. Reverse: return the file without the ledger check.

## 2026-10-31 23:12 UTC (19:12 EDT): the Write denial, decided by the advisor (the human: "these should have been autonomous decisions"; CLAUDE.md's Decisions section now gives a reviewed decision to the advisor)

Evidence `audit/stage3/write-denied-2026-10-31.md`; reviews `audit/reviews/2026-10-31-{gpt,claude}-write-denied.md` (consults, independent, agreeing on the fix) and `audit/reviews/2026-10-31-gpt-harness-fix{,-2}.md` (two rounds on the candidate, every finding fixed).

- **The fix is adopted:** branch `harness-fix` (`789834e`): the sandbox allows `Edit(//work/**)`, which is what permits the Write tool, in place of the inert `Write(//work/**)`; a real-session canary in the exact sandbox runs before each freeze and each session (series, thesis, agent-real's arm A), and a failure starts and counts nothing; `freeze_harness` refuses only once a campaign of a declared cohort or the current real attempt started. Reverse: revert the merge and refreeze.
- **C3.2 v2 is not a pass.** Its 20 runs made no evaluation (1 counted, by the no-daemon-call rule): the frozen procedure, whose tools include Write in the workspace (`audit/criteria.md`, harness), was never established. Its record stays; no report states C3.2 met by v2. Reverse: none.
- **C3.2 v3** on fresh ids `agent-null-3-N2-0` to `-19` under a dated revision, with one tightening both reviewers allow for a new version: a campaign with no evaluation counts as a promotion (it cannot increase false discoveries). C3.3's lock moves to v3. Reverse: abandon v3 before its first campaign by not committing its revision.
- **C3.1's audit rule is unchanged** (denials are recorded, not failing): the per-session canary is the contract check, and an agent's refused non-client command is expected behavior. Reverse: a revision making a denied Read or Write in /work fail the audit.
- **Stage 10 refreezes** on the fixed sandbox, bundling PROGRESS's queued refreeze items; C10.5's window restarts at the new freeze (the 10-28 precedent). No agent registration accrued under `thesis-62476ec60a1b`, so nothing is lost. Reverse: none once the new track runs.
- **Roll** only `thesis` and the series Job to the new image; `sources` stays until after 2026-11-03 00:18 UTC (2026-11-02 19:18 EST), C5.3's segment.

## 2026-11-01 03:46 UTC (2026-10-31 23:46 EDT): stage 10 refreezes now, with the retrieval and runner fixes (advisor)

- **What:** `thesis-ca16df8d8d6d` is replaced by a new track version frozen now. Its main sessions could not read: since the move to the cluster every fetch was refused (27 of 27; on this PC 22 of 24 succeeded), because the image has no system CA store and robots.txt failed TLS, and an http robots.txt's 301 read as disallow-all. Fixed: HTTPS verifies against certifi's pinned bundle (declared in the flake); robots.txt follows same-host redirects; a robots 429 fails closed; session directories per version (a refreeze after a day's sessions re-ran that day into the old directory); a session that raises records its end with the error; a stop during the snapshot or an expired day starts nothing; the pod gate fetches each certified retrieval entry through the fetcher.
- **Why:** these fixes are behavior-affecting and fork the track whenever they land; under the old version the main arm is a no-reading arm, so its days cannot test the main-versus-no-reading comparison. C10.5's window restarts at this freeze; earlier versions are never pooled, and C10.6 lists `thesis-62476ec60a1b` and `thesis-ca16df8d8d6d` as run with retrieval broken (the latter with an unended 10-31 start), not by forecast performance.
- **Said:** a fresh Claude (`audit/reviews/2026-11-01-claude-thesis-bundle.md`) and GPT (`audit/reviews/2026-11-01-gpt-thesis-bundle.md`) both: refreeze now; GPT's four findings and Claude's certifi finding fixed before the freeze. Integrity-only inspection: ledger counts, call outcomes and refusal reasons, no forecast or content.
- **Reverse:** none once the new version runs; a later version can follow.

## 2026-11-01 05:13 UTC (2026-11-01 01:13 EDT): the night's two decisions stand (the human delegated their review to the advisor's judgement)

- The human: "proceed with your best judgement for the two decisions". Both stand as decided: the Write denial (2026-10-31 23:12 UTC (19:12 EDT); C3.2 v3's campaigns now evaluate, 6 to 11 each, audits holding) and stage 10's second refreeze (2026-11-01 03:46 UTC (2026-10-31 23:46 EDT); retrieval fetches certified documents from a pod on the new image). Each had a fresh Claude and GPT review with every finding fixed. Reverse: as each entry states.
- Also: the workstation's stale `desktop` node (NotReady since 2026-10-29 02:03 UTC (2026-10-28 22:03 EDT), when k3s stopped at a reboot without `ops/jobs.py` leave) paged Alertmanager every 4 h (179 Discord notifications); the human deleted it. Stopping k3s on the desktop now deletes its node (dotfiles `efb606b`, switched with the human's leave), and `jobs.leave` drops its own delete (`82eba31`). Reverse: revert both.

## 2026-11-01 06:42 UTC (2026-11-01 01:43 EST): stage 3's real campaign runs (advisor; the human asleep, "act autonomously")

- **What:** `agent-real` on image `sha256:1cd091eb…` (`119afd3`), dataset version 1792613363942, report from 1785542400000 (2026-08-01), attempt `stage3-real`: seed the store and holdout, then the claim line, then apply (`CLUSTER.md` §2). It spends stage 3's holdout once.
- **Why:** C3.1 and C3.2 hold (`audit/stage3/null-summary.json`, `119afd3`: v3, 0 of 20 counted, every audit holding, one kernel); C3.3's order is C3.1 → C3.2 → freeze → both arms.
- **Checked first (integrity only):** the pod gate on the digest (`audit/cluster/gate-unmasked.json`: harness `6a335714…` equals the frozen one, sandbox tests pass, a session answers, only the model API reachable); the store's policy identical to `policy.json`; every holdout file hashed and matching its record (`audit/holdout.json` for bars and funding; stage 5's lineage for the two event datasets, which no strategy can reference: the search store carries none, C5.6); no prior attempt, claim or `real/` here or in the agent volume; the series complete.
- **Said:** a fresh Claude and GPT, both GO AFTER their checks, all done (`audit/reviews/2026-11-01-{claude,gpt}-agent-real-preflight.md`). An outside stop goes to the human; only a qualifying void advances the id.
- **Reverse:** none: the holdout is spent once claimed.

## 2026-11-01 10:27 UTC (05:27 EST): C4.5 v1 failed; its series stopped between campaigns (advisor)

- **What:** the swarm series' first two campaigns, `swarm-null-N2-0` and `-1`, made 33 and 36 evaluations across 4 agents each, under C4.5's 200, so each counts as a promotion: 2 > 1, C4.5 failed as written (log sha256 `ad79ecd0…` from the mirror, checked against MANIFEST: `audit/stage4/null-v1.jsonl`, `null-summary-v1.json`). No crash; cross-agent history reached in both.
- **Stopped:** the Job deleted at 10:26 UTC (05:26 EST) while it waited between campaigns, so nothing was interrupted; 8 ids never started. Stopping cannot change the verdict, and a further version needs fresh ids.
- **Why it failed:** the agents stop early by their own choice (as stage 3's did: 6 to 22 each), while the 200-evaluation floor assumed a swarm uses most of its 400. The floor was meant to catch a broken swarm; it now also counts working ones. A C4.5 v2 needs that re-derived, reviewed, under a dated revision with fresh ids.
- **Reverse:** none for v1's failure.

## 2026-11-01 16:15 UTC (11:15 EST): C4.5 v2 authorized (human)

- **What:** the human: "authorize c45 v2, go ahead". C4.5's 200-evaluation floor is removed by the revision committed alone as `criteria: stage 4` (`4531257`): ten fresh campaigns `swarm-null-2-N2-0` to `-9`; one counts if it promotes, crashes, or any of its four agents makes no evaluation; pass with at most 1 counted. Branch `c45-v2` merged; `agent-series` applied on a new image.
- **Why:** the floor measured search effort, which the procedure never required, and counted working swarms that stop by choice (v1: 33 and 36 evaluations).
- **Said:** a fresh Claude and GPT both advised deleting the floor with brief and harness unchanged (`audit/reviews/2026-11-01-{claude,gpt}-c45-v2.md`); GPT's per-agent zero-evaluation rule adopted.
- **Reverse:** none once a v2 campaign starts; a later version needs fresh ids. v1's failure stands.

## 2026-11-01 16:51 UTC (11:51 EST): series pacing measures a campaign's need from any account (advisor)

- Campaigns start under the same 0.8 ceiling, but a campaign measured on one account now sets the expected need on every account (they share one plan), so TAMU runs swarm campaigns too instead of one per Cornell window (`efb3f7d`); applied between campaigns, 1 of 10 recorded. It cannot change a verdict except by a crash, which the ceiling guards as before. Reverse: restore the per-account `need`.

## 2026-11-01 16:59 UTC (11:59 EST): stage 7's B2 is settled by revising the frozen Lean (advisor)

- **What:** a dependency spans several sources, as SOURCES.md §5 (`d1d7ad8`) and the C7.4 annex already declare and the Rust already holds; the Lean's single-source `Dep` (`2790140`) narrowed that without a recorded decision. The dated revision, on branch `stage7`: `Dep.sources`; upstream keys `(source, stored entity, event)`, the source one of its dependency's; an upstream key without a usable knownAt makes the row unusable (`mapM`, not `filterMap`), an empty lineage staying unusable; evidence revisions have `coin = none` and are reached only as upstream keys; an evidence declaration names its event column, the recorder-trusted observation time (`observed`, `recv`), and lists every key column (`entityColumns`); lineage's per-revision `fetchedAt` goes; SOURCES.md §5's "selected at that version" becomes the bitemporal bound. `L8_known` and `L8_monotone` restated and re-proved; every law whose referenced definitions change is named and reviewed (C7.7), then refrozen. B3's suite is drafted after, so it freezes once. Both "Evidence keys" points are settled this way: controls as `source.rs` computes them, keys by stored entity rather than an index.
- **Why:** under the frozen Lean a covered zero count is never delivered (C7.4 fails as written); every restatement of the feeds either keeps that or drops sightings from the knownAt bound (leakage, named test 13).
- **Said:** GPT (`audit/stage7/b2-review-gpt.md`) and a fresh Claude (`audit/stage7/b2-review-claude.md`), consulted separately: both option (a). Adopted from Claude: stored-entity keys (an index would renumber), the resolver-level unusable rule (GPT left it to the verifier or the resolver). Adopted from GPT: review every law whose definition closure changes, not only L8.
- **Reverse:** before the refreeze, drop the branch's revision; after, a further dated revision. No judged stage 7 evidence exists yet.

## 2026-11-01 20:30 UTC (15:30 EST): B2's draft is not frozen; its reviews' findings ruled on (advisor)

- **Fix before the freeze:** (1) Opus B-1: a retraction recorded by the derived revision bounds it; drop the retraction filter from `upKnown` and L8_known's premise (leakage, test 13; it can only make rows later), confirmed against `Resolve.lean`. (2) Opus B-2: unique dependency names in a row's lineage in `Trusted.canonical`, so `find?` cannot hide a key, confirmed. (3) GPT B1: `Registry.valid` rejects an empty `Dep.sources`, with a negative differential case. Opus would leave it for the formally stronger theorem; the spec and `mm` say one or more, and one clause ends a disagreement a run can observe. (4) GPT B2 and Opus's stale lines: a dated SOURCES.md revision for event tie order, tombstones and rejected revisions, the required set, extra columns, authorization order, and §1's and §2's keys.
- **With them:** stored-entity encoding injective and pinned (N-2, GPT); no exact duplicate sightings in the annex (N-3); the injective stored-entity mapping stated in the general contract; an evidence key with several columns in the differential; superseding notes appended to `laws-v2-draft.md`'s audit table.
- **Recorded as limitations, no change:** `differs` ignoring lineage can lose a row whose first revision was unusable (N-1): missingness only, and comparing lineage would turn recomputations into corrections, which undefine events. Lineage completeness and a recorder-set event column stay with C7.3's verifier, each to get its test there.
- **Said:** `audit/stage7/b2-revision-review-{gpt,claude}.md`. Both found the resolver design sound and no weakened law; the two blocking sets did not overlap.
- **Next:** one more round, on the fixes' diff only, since `L8_known` changes; then the freeze. **Reverse:** drop the draft; nothing is frozen.

## 2026-11-02 00:57 UTC (2026-11-01 19:57 EST): B2's revision of the frozen Lean is frozen (advisor)

- **What:** frozen on `stage7` at 00:55 UTC (2026-11-01 19:55 EST) (`7997257`, `audit/stage7/laws-frozen.md`); the proofs re-checked after it (`audit/stage7/proof-validation-b2.md`). The only statements changed are `L8_known` and `L8_monotone`; every other law was reviewed for its changed closure.
- **Why:** the rulings of 2026-11-01 20:30 UTC (15:30 EST) are all fixed (`4a6a6d4`), and the reviews of the fixes' diff found no blocker. The retraction change moves no migrated evidence: every one of the 162,031 sighting and 4,526 poll keys has one revision and no tombstone exists (a builder's read-only counts, not recomputed by the reviewers; recordings after 10-29 fall after C7.4's cut and were not counted).
- **Said:** GPT and a fresh Opus, consulted separately (`audit/stage7/b2-fixes-review-{gpt,claude}.md`): both FREEZE. Applied with the freeze: Opus's F-3 (a stale Preflight clause) and cosmetic notes, comments and prose only. Carried: F-1 and F-2 (the response to a repeated lineage name; one tuple under two encodings) to B3 and slice 5; tests of lineage completeness and a recorder-set event column to C7.3's policy. GPT's qualifications noted: a raised bound can also mean missingness, not only a later row; N-1 can change definedness, and any C7.4 mismatch from it still fails migration.
- **Reverse:** a further dated revision; no judged stage 7 evidence exists yet. Also on the record: `ops/builder.sh` runs builders in a capped scope with a real stop (`4eab665`) after an uncapped differential and a hand-set cap cost the fixes builder 80 minutes.

## 2026-11-02 01:32 UTC (2026-11-01 20:32 EST): B3's draft suite is not frozen; its reviews' findings ruled on (advisor)

- **Said:** `audit/stage7/b3-review-{gpt,claude}.md` on `stage7`: both found every expected result right and both block the freeze, largely on different bugs the suite would pass.
- **The spec, one dated revision of RULES.md §6 and §7, recorded in `laws-frozen.md` with RULES.md's new hash (no Lean changes):** undecodable stored bytes make the dataset invalid, for eligible revisions only, and `R_ROW` is never a resolver result. A lineage is read whole, every member shape-checked; a key naming an undeclared source is invalid. A well-shaped key of a source outside its dependency, or with no delivery, is unusable, never malformed. A member naming no declared dependency is not resolved. An integer and a non-integer number differ even when numerically equal; a slot decodes if and only if it is an integer; nested cells are invalid; reserved column names are named; `num` is defined. The retraction rule is restated whole so it can be read without its history. The case format moves to §7, with no reference to the Lean: GPT's independent resolver gets RULES.md, SOURCES.md and §7, never the suite.
- **The suite:** hand cases where the raise to the replaced revision's knownAt does the work, for a correction and for a rejected later evaluation (Opus B-1); where the derivation bound decides a later derived revision, with an upstream known after its fetchedAt (B-2; GPT's clamping bug); a slot unlike the event time, moved by a correction, then retracted (B-3); roles in the format, with hand cases; declaration order against dependency order; one evidence tuple under two encodings; mixed numerics; malformed lineage and a non-integer event. Entries compare the delivered values too, or a resolver could attach the final revision's values to every delivery. Keys compare in a canonical order. The generator draws its registry shape, lags, slots and upstream rules, with coverage assertions; pairs count only stores that resolve, with a floor on keys of at least two revisions. Case 44 is corrected.
- **C7.6 gets a dated revision before anything is judged, committed alone before the suite's freeze.** Its bullet demands the latest revision chosen before availability, which the human's bitemporal decision of 2026-10-26 removed. It loosens nothing: at least 1,000 pairs, exact match, GPT from the spec alone, and the actual Rust loader all stand; Lean is added. Version 1's results do not count. Holdout staging, evidence never delivered, and the one-coin check are named loader-level tests, since a timeline can't show them.
- **The swap:** the freeze commit replaces the suite files and size check; the old resolvers die in slice 5 with their callers; `test_three_implementations.py`'s shallow `same` is replaced; `refmm`'s resolver mode decodes the case texts itself.
- **Next:** one more round on the fixes, including C7.6's revision text, since these change the format and the spec. **Reverse:** nothing is frozen.

## 2026-11-02 01:44 UTC (2026-11-01 20:44 EST): no stage 8 data purchase, indefinitely; agent memory is a research question (human)

- **What:** the human: "stage 8 data purchase will be no indefinitely. whether agents get memory should be a research question". Norgate and Massive are not bought, so equities and index constituents stay blocked, as `audit/stage8/scope-manifest.md` already records them; Databento stays within its sign-up credit. Stage 8's criteria already provide for this: completion is reported for the admitted scope, with its tier, so nothing is revised. Agents get no memory across campaigns unless a pre-registered study supports it.
- **Reverse:** the human's, at any time.

## 2026-11-02 02:53 UTC (2026-11-01 21:53 EST): C4.5 v2 campaign `swarm-null-2-N2-5` counts; the series runs on unchanged (advisor)

- **What:** its agent A4 made no evaluation, so it counts under v2's rule: 1 counted of 6 recorded, and a second fails v2. Nothing promoted; its other three agents made 11, 9 and 9; audits hold.
- **Why it happened:** the frozen permission is `Bash(./mm-agent:*)`, as the brief writes it. A4 alone of 24 agents ran `/work/mm-agent`, was denied five times (one try set `dangerouslyDisableSandbox`; denied too), wrote three strategies it could not test, and ended asking for input no headless session gets. The permission worked as frozen, so this is agent behavior, not a broken harness.
- **Decision:** no change. Changing the permission or the brief forks the harness, and replacing or stopping campaigns after seeing this one is what v2 forbids. If a second campaign counts, v2 fails as written, and any v3 is a labeled new version on fresh ids. Reverse: none needed; nothing changed.

## 2026-11-02 03:44 UTC (2026-11-01 22:44 EST): C4.5 v3, a contingency written before v2 ends; a crash no longer loses the gate decision (human, on the advisor's text)

- **Contingency, not a revision.** v2 is judged as written and keeps running. If v2 passes, this lapses unused. If v2 fails, this text goes to the human for the go, then is committed alone as `criteria: stage 4` before any campaign. It is fixed now so that how v2 ends cannot shape it, and it was informed by a fresh Claude and GPT (`audit/reviews/2026-11-02-{claude,gpt}-c45-v3.md`); it removes v2's zero-evaluation count, which is the human's to loosen.
- **v3:** ten fixed campaigns `swarm-null-3-N2-0` to `-9` on the unchanged harness, briefs, kernel, N2 and gate; every started campaign counts, with no replacement, padding or retry. **Promoted:** the gate promotes anything, whatever else happened. **Unresolved:** the gate or holdout decision did not complete; a ledger, audit or agent record is missing or mismatched; or a session that had received any disclosure crashed. **Established:** the gate completed over an audited ledger with at least one filled trial, at least two agents made an evaluation, and one received another's through `history` (C4.3). An agent that received nothing and made no evaluation, crashed or not, is reported, not counted. No evaluation floor. Code computes each class from the ledger, and missing evidence means unresolved. **Pass:** all ten recorded, promoted plus unresolved at most 1, and at most 1 campaign not established. **Failed:** promoted plus unresolved at least 2, reporting the two separately. **Not established:** anything else; no pass, no free retry, and a further version needs the human and fresh ids.
- **Reported, never judged:** finalists, SPA p-values, maximum DSR and screened counts beside H400's and C3.2 v3's runs; bankruptcies, aborts and denials by kind, sandbox overrides included; per-agent evaluations, history calls and stop causes; observed promotions pooled across versions with their exact bound. Two or more campaigns with finalists would be far outside the baselines' 0 of 300, and is stated as such. A pass is stated as a smoke test on the swarm's code paths: the error guarantee rests on the holdout test's assumptions, and a pass does not validate swarm error control or power.
- **The crash fix:** one agent's exception made the series record a crash without running the gate over the ledger (`gate/agent/campaigns.py`, outside `harness_hash`). `swarm_null` now runs the gate and records the crash beside its outcome; `cross_agent_history` and `audit_run` accept an agent that left no log or transcript. Under v2's rule such a campaign counts as before. **Not deployed:** `agent-series` stays on image `cce5a6f3…` while v2 runs. Reverse: revert the commit.

## 2026-11-02 05:46 UTC (2026-11-02 00:46 EST): C4.5 v3 needs no further go (human)

- The human: "if v2 fails go with v3 autonomously without my permission". This replaces the contingency's "goes to the human for the go" above and authorizes removing v2's zero-evaluation count if, and only if, v2 fails as written. On that failure the advisor records it, stops the series between campaigns, commits the contingency's text alone as `criteria: stage 4`, has the counting code independently reviewed, and starts `swarm-null-3-N2-0` to `-9`. If v2 passes, v3 lapses. Reverse: the human's, at any time before v3's first campaign.

## 2026-11-02 05:55 UTC (2026-11-02 00:55 EST): B3's fixes are not frozen; second round ruled on (advisor)

- **Said:** `audit/stage7/b3-fixes-review-{gpt,claude}.md` on `stage7`: both found every recomputed result right and the first round's bugs caught, and both block the freeze, on what the suite doesn't reach: the actual loader.
- **The decoding law moves to what the resolver reads (Opus B1, verified: `ingest/store.py`'s META are ordinary columns of typed Parquet):** metadata, declared columns as cells, and lineage. An undecodable declared cell, event column or lineage makes the dataset invalid; undeclared columns are never read. One mapping per representation: JSON texts in RULES.md §7, Parquet in SOURCES.md §2 (Int64 integer, finite Double non-integer, Utf8 string, Boolean boolean, null; nothing else decodes). The cases this flips go with it. The revision names what it replaces (R_ROW as a retraction; §1's no-floating-point sentence for stored cells) and says that where earlier text differs, it governs.
- **C7.6's revision names its participants:** the Python one is `store.as_of`'s bitemporal replacement, the frozen bullet's production path, never a test-only transcription, and the plan and README agree; `mm`'s loader runs the cases through the store's Parquet layout, by a stated path. **A named loader-level comparison (GPT's blocker):** actual observations against Lean's `resolveAll`, per delivery: values, role payloads, undefined on a retraction, slots, final flags; retraction CELLS are null. Lean's decoding layer is new code, one more implementation there, and `Ref/Json.lean`'s large-integer conversion is handled in that decoder.
- **Also before the freeze, since the text freezes:** the REACHED tags and classes both reviews show certify too little; a non-integer case separating binary64 from exact decimal; how results are read; the escape lost from the example; the size definition's one home in C7.6; the date. Self-checks stay labeled as such and aren't reproducible evidence.
- **The two-run checks (`rust-port-plan.md`) get GPT's qualification:** RULES.md's exceptions stand, so late final venue-state revisions and global admission refusal are carved out by name.
- **Next:** one more round on the diff, since the law changes. **Reverse:** nothing is frozen.

## 2026-11-02 06:18 UTC (2026-11-02 01:18 EST): GPT's bug hunt triaged; the thesis bundle goes first (advisor)

- **Said:** `audit/reviews/2026-11-02-gpt-hunt-{recorders,thesis,plumbing}.md`, static reading with no data. The advisor confirmed against the code: invalidation reads the next bar's open at the close's availability, which C10's rule forbids (`thesis/positions.py`); a missing-data status is written only after its deadline (`thesis/runner.py`); a datalayer body is written in place and then reused unchecked (`ingest/datalayer.py`); every four-hour verification batch is queued twice (`ingest/record.py`); the stage 4 evidence test omits the per-campaign audits (`criteria/test_stages3to5.py`). The rest are GPT's reading until a builder's test shows them.
- **The thesis bundle first, on its own branch, each finding shown by a failing test first:** every code fix forks the manifest and restarts C10.5's window, which is two days old, so waiting only raises the cost. It takes thesis findings 1 to 8 and recorders 1 and 2, which the manifest also hashes. Review on the diff (GPT and a fresh Opus), then a refreeze before the next day's sessions, if the review agrees. **Reverse:** drop the branch; nothing is frozen until then.
- **Next, no fork:** the audits in the stage 4 evidence test; a test pinning `kernel/DSL.md`, which agents read and `harness_hash` omits (unchanged since before the freeze, so no evidence is affected, and the hash itself waits for the next fork); a torn series log; verification reporting success with no manifest, the mirror's race, the Oracle pull's overwrite; the HL verification batch. **Recorded, no fix now, each needing a fork or the kernel:** the empty-file hang and selections' identity (daemon), one experiment identity naming two results (kernel, stage 7 checks it). **To stage 7:** a full page of sources admitted as complete coverage, since it can change event counts (C7.4). The stage 3 report's `distinct_canonical` counts equivalence classes, noted as a qualification of its label.

## 2026-11-02 07:56 UTC (02:56 EST): ops-fixes — stage 4 audit evidence guard

Five failing synthetic mutations reproduced acceptance of mismatched, forbidden-tool, missing-agent, missing-campaign and absent-agent audits. The existing stage 4 check now requires the declared campaigns and all four passing per-agent audits, without changing promotion counting or either recorded strict xfail. Independent test design was supplied from tests and requirements only; no live evidence was inspected. This implements the triaged guard, not a new criterion or a rejudgment. Reverse by reverting this fix; no frozen identity changes.

## 2026-11-02 08:09 UTC (03:09 EST): ops-fixes — remaining reproductions and commit blocker

- **DSL identity omission reproduced:** an in-memory mutation of `kernel/DSL.md` left `harness_hash` unchanged. The new test pins sha256 `8cfb48160a3cdc9e8d5ccb9ca12f04bf925e4cde4fe004e679485279bc28646b`; its first run against those simulated changed bytes failed, and it passes against the untouched file. Neither the DSL nor the harness changed; this is a guard, not a refreeze.
- **Series tail reproduced:** SIGKILL after partial JSON and partial UTF-8 writes blocked recovery; a complete final row without its newline concatenated with the recovery row. Under the existing exclusive lock, only an invalid unterminated final value is discarded; complete values are separated and retained. The started campaign becomes a counted crash, the next campaign proceeds, and a second restart is idempotent. Interior corruption remains an error, with history untouched.
- **Mirror findings reproduced:** each absent expected manifest, including an entirely empty mirror, previously verified successfully. Verification now refuses it. Publishing a body and its poll after enumeration also committed a dangling reference; the mirror now refuses that generation before replacing its manifest. The prior manifest remains usable over its recorded prefix, and the next complete copy succeeds. No recorder or frozen persistence code changed.
- **Oracle overwrite reproduced:** shorter, equal-length divergent and longer divergent sources all previously returned success. Pulls now transfer to a private staging directory, checksum even equal-metadata files, validate each existing destination as a prefix of its staged source, and only then atomically replace files. Unchanged files can be hard-linked into staging; no in-place rsync remains. A refusal preserves existing bytes and the last-good marker, reports to stderr and the existing blocker mechanism, and retains the forward-window exclusion. Tests substitute local rsync sources; no SSH or real host configuration was accessed.
- **HL batch findings reproduced:** failures at the first, fourth and last request discarded outstanding verification work; a four-hour boundary made 44 verification requests rather than 22. The queue now contains individual requests, removed only after success; one enqueue per boundary replaces the duplicate batch path. Successful requests are not retried after a later failure.
- **Budget checked, unchanged:** the rules list eleven non-delisted coins. Deployed total 480/min minus the reserved 120/min leaves 360; eleven funding plus eleven bar requests cost at least 22 × 20 = 440. The deficit is 80, requiring at least 560 total with that reservation, before retries or other overhead. The limiter therefore cannot fit the boundary into its 35-second completeness bound even after duplicate verification is removed. No budget, workload, image or deployment changed.
- **Checks and blocker:** the affected suites passed (76 passed, one skipped, four existing xfails). The required full-suite invocation fails because the clean worktree has no `data/store/policy.json` or funding revisions; Lean differential workers also failed/timed out. The request forbids accessing data or frozen files and requires tests to pass before every commit. An interactive clarification was unavailable, so no exclusions, workaround data or commits were made. All fixes remain uncommitted on `ops-fixes`; `PROGRESS.md` records the blocker. No finding was dismissed as unreproduced. An independent local-code review is pending. Reverse by removing the uncommitted fixes, without deleting this audit entry.

## 2026-11-02 08:12 UTC (03:12 EST): ops-fixes — review closed; final full-suite result

The independent review found one Oracle publication race: overlapping pulls could validate against the same old destination, then replace longer history with a shorter snapshot. A two-process regression reproduced it before the correction. The publisher now locks the destination across validation and replacement; both overlap and SIGKILL-before-replacement paths pass. The reviewer rechecked those changes and found the race resolved, with no further in-scope preservation defect. The final required full suite reports **395 passed, 2 failed, 2 skipped, 4 xfailed**: only the kernel witness test's absent `data/store/policy.json` and the Lean run differential's absent funding revisions fail. No workers crashed on this final run. All targeted regressions pass; no test was excluded or newly xfailed. Branch and protected-file checks confirm `ops-fixes` only, with no kernel, thesis-manifest or agent-harness hashed source changed. No commit was made because the full-suite gate is not met; no deployment or live access was attempted.

## 2026-11-02 08:25 UTC (03:25 EST): ops-fixes — append-only series recovery (builder, advisor ruling 1)

Following `audit/reviews/2026-11-02-claude-ops-fixes.md`, failing tests showed the lock erased torn bytes and refused retained torn records. Recovery now only appends a separating newline in `resume`; `exclusive` only locks. Shared series readers ignore unparseable lines, retaining their bytes; a started campaign without a parsed result remains a counted crash. SIGKILL regressions retain partial JSON and UTF-8, pass the mirror's own copy and verification checks, and resume idempotently. Targeted checks: 29 passed. Full suite: 396 passed, 2 failed (the expected clean-tree kernel witness and Lean run differential, missing policy and funding), 2 skipped, 4 xfailed. The human authorizes commits with precisely those missing-data failures; no data, tokens or deployment accessed. Reverse by reverting the code, never truncating the log.

## 2026-11-02 08:27 UTC (03:27 EST): ops-fixes — mirror prefix snapshots (builder, advisor ruling 2)

Initial-copy and incremental-copy races failed before the fix: a body and row published after enumeration made a healthy mirror refuse the run. Each volume now captures day-file sizes before enumerating other files, including raw bodies, and copies only those prefixes. Newly created day files wait until the next run. The datalayer-history parser/refusal is deleted; malformed JSON and UTF-8 no longer wedge later volumes. Targeted checks: 18 passed; full suite: 398 passed, only the same 2 authorized missing-data failures, 2 skipped, 4 xfailed. No recorder or frozen input changed. Reverse by reverting the code; retained recordings stay untouched.

## 2026-11-02 08:30 UTC (03:30 EST): ops-fixes — bounded HL verification (builder, advisor ruling 3)

Failing tests reproduced backlog draining in one step and a permanently failing head. Each step now runs pending first polls before at most one verification. A verification is retried on later steps, but its third failed attempt writes a dropped/error poll naming kind, coin, boundary and attempts before removing it; empty data and found=false preserve the poll schema without inventing a value. Tests cover transient failures at the beginning, middle and end, persistent failures draining, first-poll priority and one four-hour batch. Full suite: 400 passed, only the same 2 authorized missing-data failures, 2 skipped, 4 xfailed. The previously recorded boundary weight deficit remains unchanged; no budget or deployment changes. Reverse by reverting the code.

## 2026-11-02 08:32 UTC (03:32 EST): ops-fixes — per-file Oracle publication (builder, advisor ruling 4)

Failing tests reproduced checksum transfers, rereading unchanged hard links and one divergence blocking healthy files. `--checksum` is removed; same-inode files need no comparison. Under the existing destination lock, each staged file is published if it extends its destination; divergent files alone are refused, all named loudly, while healthy/new files still publish. The last-good marker stays unchanged on any refusal. Equal-size divergence tests force different mtimes: equal-size/equal-mtime changes are deliberately outside rsync's quick-check guarantee. Local fixture tests, including overlapping pulls and SIGKILL before replacement: 14 passed. Full suite: 406 passed, only the same 2 authorized missing-data failures, 2 skipped, 4 xfailed. No SSH, real host configuration or deployment accessed; PROGRESS.md itself is untouched. Reverse by reverting the scripts.

## 2026-11-02 08:34 UTC (03:34 EST): ops-fixes — C4.3 per-agent budget evidence (builder, advisor ruling 5)

Four failing synthetic mutations showed an agent at 101 evaluations, an absent agent's budget, an absent campaign's budgets and null budgets all passed the evidence check. The existing stage 4 check now requires four named per-agent counts for each campaign, each at most 100; exactly 100 passes. This enforces C4.3 as written, changing neither thresholds nor promotion counting. Full suite: 410 passed, only the same 2 authorized missing-data failures, 2 skipped, 4 xfailed. No live evidence inspected. Reverse by reverting the test guard.

## 2026-11-02 08:35 UTC (03:35 EST): ops-fixes — correction and mirror documentation (builder, advisor ruling 6)

The advisor committed bb8f502 on the clean-tree test result: 395 passed, 2 failed, 2 skipped, 4 xfailed. This corrects the earlier entries' claims that no commit was made and that PROGRESS.md recorded the blocker; PROGRESS.md was unchanged on this branch. The two failures were the absent `data/store/policy.json` in `kernel/tests/cli/test_differential.py::test_kernel_matches_witness` and absent funding revisions in `reference/tests/test_lean_differential.py::test_runs_agree_bit_for_bit`, not code regressions. These fixes follow `audit/reviews/2026-11-02-claude-ops-fixes.md` and the advisor's six rulings supplied by the human. Tests first failed on the missing correction and stale documentation; CLUSTER.md §5 now states the prefix snapshot rule and verification's missing-manifest refusal. Earlier audit entries remain byte-for-byte intact. The data-backed full suite remains due in the main tree at merge; this work does not access it or deploy. Reverse the documentation by reverting its diff; corrections remain append-only.

2026-11-02 08:37 UTC (03:37 EST): Final `nix develop -c pytest -q -n 8`: **412 passed, 2 failed, 2 skipped, 4 xfailed**; the only failures are the two missing-data tests named above. No exclusions, new xfails or worker crashes. Fresh runner/report import enumeration and a diff check confirm no thesis-manifest input, agent harness input, thesis source, kernel source or PROGRESS.md changed. Branch remains `ops-fixes`; no deployment, real token, cluster or recording access. The data-backed merge suite and any independent post-fix review remain for the advisor; no such result is claimed here.

## 2026-11-02: ops-fixes — dropped verification purpose (review B1)

The recorder's dropped-verification assertion and a two-host `availability.merge` regression failed first: local's dropped poll displaced the other host's real reference. Drops now use purpose `dropped`, leaving the existing completeness and reference readers unchanged. Both regressions and the recorder, availability and execution suites pass (19 tests); the merged reference is the other host's actual value. No recording, frozen identity or deployment changes; reverse by reverting the code.

Full suite before the B1 commit: **413 passed, 2 failed, 2 skipped, 4 xfailed**; only the human-authorized clean-tree kernel witness and Lean differential missing-data failures. No exclusions or new xfails.

## 2026-11-02: ops-fixes — single-line Oracle pull blockers (review B2)

Four regressions failed first: multi-file divergences, a newline in a divergent filename and a synthetic SSH timeout left stale blocker continuations after a good pull; the publisher also emitted separate divergence lines. Publication errors now join with `; `, rsync retains only its last output line under `pipefail`, and pull errors flatten newlines before reporting or updating status. All 17 local Oracle tests pass, including byte-for-byte status recovery with unrelated sections preserved and the synthetic SSH address absent from the report. Only temporary fixture status/configuration files were used; real PROGRESS.md, host configuration, tokens, data and SSH were untouched. Reverse by reverting the scripts.

Full suite before the B2 commit: **416 passed, 2 failed, 2 skipped, 4 xfailed**; only the same two authorized missing-data failures. Shell syntax and diff whitespace checks pass.

## 2026-11-02: ops-fixes — remove the one-off commit pin

A temporary Git shim refusing only `git show bb8f502:...` reproduced the obsolete correction test's failure (one failed, two passed), without changing repository history. Deleted that entire test, retaining the general timestamp checks; the same unreachable-commit simulation now passes both remaining tests. The audit correction itself remains unchanged. Reverse by restoring the deleted test if that historical dependency is deliberately wanted.

Final full suite before the deletion commit: **415 passed, 2 failed, 2 skipped, 4 xfailed**, with 10 existing multiprocessing deprecation warnings and no worker crashes. Only `kernel/tests/cli/test_differential.py::test_kernel_matches_witness` (missing policy) and `reference/tests/test_lean_differential.py::test_runs_agree_bit_for_bit` (missing funding revisions) fail, as authorized for this clean tree. No exclusions or new xfails. Branch/worktree and protected-file checks pass: PROGRESS.md unchanged, audit append-only, no frozen source changes, no data/token/cluster access or deployment.

## 2026-11-02 08:52 UTC (2026-11-02 03:52 EST): the ops fixes merge to main (advisor)

- Built by GPT, reviewed twice by a fresh Opus (`audit/reviews/2026-11-02-claude-ops-fixes{,-2}.md`), whose findings were fixed and rechecked; `pull.sh`'s pipeline was confirmed under `pipefail`. The Oracle pull goes live with this merge; the recorder and mirror changes wait for an image. `hl` and the mirror CronJobs roll with the next image; `sources` not before 2026-11-03 00:18 UTC (2026-11-02 19:18 EST). Reverse: revert the merge.

## 2026-11-02 09:16 UTC (04:16 EST): the thesis bundle awaits review (builder, on `thesis-fixes`)

All ten findings reproduced and are fixed, and the differential against GPT's positions agrees on 9 classes. It found three further bugs, fixed, and one design choice for the review, when a core open is known (`audit/reviews/2026-11-02-thesis-bundle.md`). Nothing is frozen. **Reverse:** drop the branch.
## 2026-11-02 09:41 UTC (2026-11-02 04:41 EST): the thesis bundle isn't refrozen; GPT's review ruled on (advisor)

- **Said:** `audit/reviews/2026-11-02-gpt-thesis-fixes.md`: blocked, F1 to F9, each with a counterexample; the fixes for the original findings hold up. A fresh Opus review was started and hit Cornell's limit, so it reviews the next round. Confirmed by the advisor: the rounding fix widens a frozen threshold (`thesis/positions.py`).
- **Rulings:** every finding is fixed, with no waivers. Discrete decisions (the cost-cell boundary, invalidation, the sign of a return, admission) use exact arithmetic rather than a tolerance. Sizing waits for reconciliation; a warm cache gives what a cold one does; resolution separates each thesis from unrelated markets, publishes status apart from slow work, and stamps real times; a benchmark's size, base rate and p come from one set of inputs; a required gap is retried until filled, with no age limit; a legacy body is validated before reuse, its damaged bytes kept and the repair recorded; eligibility is checked at the commit boundary. The differential gains the omitted boundaries, absolute money comparisons, intermediate state, and the production adapter, and it reports raw disagreement apart from approved-spec agreement.
- **Spec:** GPT's four dated readings (P_e as the reference open; funding after a missing bar; a reservation's release; a core open's availability) are drafted under `audit/stage10/`, reviewed with the round, and committed alone as `criteria: stage 10` before the refreeze. None loosens a threshold, and each is stated as a revision, never an edit.
- **Next:** a builder after campaigns 9 and 10, then GPT and a fresh Opus on that round, then the refreeze. Tonight's sessions, if they run first, run on the current version and don't count. **Reverse:** nothing is frozen.

## 2026-11-02 12:53 UTC (2026-11-02 07:53 EST): C4.5 v2 failed as written, 2 of 10 counted; v3 starts (advisor, on the human's standing go)

- **What:** v2's log (`audit/stage4/null-v2.jsonl`, sha256 `4b321d6e…`, matching the mirror's manifest) has ten campaigns; `swarm-null-2-N2-5` and `-9` count. In each an agent ran `/work/mm-agent` instead of `./mm-agent`, was refused by the frozen permission, stopped asking for input, and made no evaluation: 2 of 40 agents. `N2-9` is recorded as a crash because that dead agent also tripped `cross_agent_history`'s missing log, the bug fixed in `b92521e` and held back from v2's image; its ledger shows no holdout disclosure and no evaluation by that agent. Nine campaigns recorded their gate outcome: no promotion, finalist or screened candidate. Not a pass, and no false discovery was observed. Its test is a strict xfail.
- **v3:** the human, 2026-11-02 05:47 UTC (00:47 EST): "if v2 fails go with v3 autonomously without my permission". The contingency's text goes in alone as `criteria: stage 4`; its counting code gets an independent review; it runs on `swarm-null-3-N2-0` to `-9`.
- **Reverse:** none for v2's failure.

## 2026-11-02 22:37 UTC (17:37 EST): round 3's market cache: only a shown row is held in memory (builder)

- GPT's daily regression had an hourly twin it did not report: a read at 00:00:00.001 fetched the 00:00 candle before it showed, and at 00:02 that held row answered "newest row held" while the 23:00 bar, just final, was dropped. Holding only rows already shown removes both; no daily row is ever held, since a daily row shows when it is final. A randomized warm-against-cold test covers both.
- The suite's hang near 98% (entry of 2026-11-02 17:35 UTC (12:35 EST)), caught live: an xdist worker died during `gate/tests/test_sweep.py::test_sweeps_refuse_an_unfrozen_or_changed_searcher`, and the fork `run_all`'s `Pool` had made of it outlived it, holding the worker's pipes to the controller, so the controller never saw it go. Killing that one orphan by PID ended the run, with the crash reported; the test passes alone. Why the worker died is not established: no kernel or coredump record.
## 2026-11-02 13:08 UTC (08:08 EST): B2's freeze reviewed (human)

- The human, on B2's freeze (2026-11-02 00:57 UTC (2026-11-01 19:57 EST)): "its probably fine". It stands.

## 2026-11-02 17:35 UTC (12:35 EST): C4.5 v3's counting code clears review (advisor)

- GPT reviewed it four times (`audit/reviews/2026-11-02-gpt-c45-v3-code-{1..4}.md`); the last says RUN. A class is recomputed from a campaign's directory, never read from its log row; missing or unreadable evidence is unresolved; every declared campaign with a directory counts. A dry run on v2's ten real campaigns, not judged, shows every agent's records reconciling, which also caught a false refusal before commit. The series starts once the thesis work is off Cornell. C4.5 v3's text cites this contingency as 03:43 UTC (2026-11-01 22:43 EST); its heading reads 03:44 UTC (2026-11-01 22:44 EST), the same entry. The suite has hung three times near 98% under parallel workers, cause unknown, passing on rerun.

## 2026-11-02 18:23 UTC (13:23 EST): thesis round 2 not refrozen; third round ruled on (advisor)

- **Said:** `audit/reviews/2026-11-02-{claude,gpt}-thesis-round2.md`: F1 to F4 and most of the rest hold, and neither would refreeze yet; GPT lists B1 to B5, Opus R1 and R2 first. Only reachable triggers were asked for.
- **Fix, each from a failing test:** a required daily prefix is repaired, not exempted (B1); one failing market in a pass no longer delays unrelated theses' scores, with a test of elapsed time (B2); exact money survives the ledger round trip at any length, tested over a long track (B3); a committed registration's retry returns it, without new admission or market reads (B4); a body's repair record survives a kill, written before the rename, and the Oracle's refusal of a repaired body is documented (B5); each thesis records its cutoff, E_r, reconciled hour and reservations (R1); legs are shape-checked before the listing read (R6); SCORING.md gets its exactness line. `*.tmp` is excluded in the mirror and pull, outside the manifest (R7). R2's stall is real but small by metadata: the running version's two main sessions show two tool timeouts in one, none in the other; so a call reuses market tails it already fetched.
- **Readings:** the draft becomes rules, with the reconciliation consequence and reading 4's receipt qualified, committed alone as `criteria: stage 10` before the freeze; GPT then updates its scorer and positions from the committed text, C10.4 reruns.
- **Next:** a narrow check of this round's diff for reachable defects only, then the refreeze, between 00:00 and 00:10 UTC (19:00 and 19:10 EST) if it can be, so the first day is clean. **Reverse:** nothing is frozen.

## 2026-11-02 19:01 UTC (14:01 EST): thesis round 3's check: one regression, fixed before the freeze (advisor)

- GPT (`audit/reviews/2026-11-02-gpt-thesis-round3.md`) confirms B1 to B5, R1, R6 and R7 fixed, and reproduced a regression in R2's cache shortcut: after a midnight read, the 00:10 read drops the daily candle that just became final, so a market with its 90th day is wrongly excluded. A warm cache must give what a cold one does across that transition, as a failing test first. The check ran with shell access because that review tree's config denied only four tools, leaving `execute` open; it ran only `git show` and synthetic tests, read no data, and CLAUDE.md's seven-tool recipe does deny the shell, tested. GPT's positions module made no tool calls, so its independence stands.

## 2026-11-03 00:02 UTC (19:02 EST): stage 10 refreezes as `thesis-310449610583` (advisor)

- **What:** frozen 2026-11-03 00:02 UTC (2026-11-02 19:02 EST). C10.5's window restarts there; `thesis-a476a910d501` keeps its rules and its evidence is neither pooled nor carried over. It bundles the bug hunt's fixes in three reviewed rounds, each finding from a failing test; exact money, so no threshold widens; the readings committed alone (`1c59924`).
- **Why:** the old code read invalidation at the wrong price, picked the wrong cost cell at the default $1000, could score an exactly zero return as a win, and could lose sessions on a crash. Two days of a 28-day window were lost by refreezing now; waiting only raises that.
- **Said:** GPT (`audit/reviews/2026-11-02-gpt-thesis-fixes.md`, `-round2`, `-round3`, each blocking, each ruled on) and a fresh Opus (`-claude-thesis-round2`). GPT's narrow check of the last commits found one more cache edge, fixed from a failing test by the advisor (`fc3f9a4`) and not re-reviewed, since the change is small and only adds a read. C10.4 reran on GPT's scorer, updated from the readings alone: agrees on its 1,000 sets. GPT's positions module keeps its reviewed source patches rather than an update, those patches being the readings. 665 tests pass in the tree with data.
- **Reverse:** a later version can follow; this one's window is what it costs.

## 2026-11-03 00:25 UTC (19:25 EST): C5.3's segment reported; `sources` rolls

- `audit/stage5/availability-{discourse,snapshot}-20261103.json`, reported, not judged: 126.3 hours, `clock_bound_ms` max 350.346 over 1,081 samples, valid; polls without overlap 0; claimed-rule failures 0; one failed discourse poll. `sources` rolls to `sha256:8ad0b655…`, the segment having ended 2026-11-03 00:18 UTC (2026-11-02 19:18 EST).

## 2026-11-03 02:56 UTC (21:56 EST): the thesis track comes first on Cornell; C4.5 v3 waits for the resets (advisor)

- **Why:** the thesis's first day (`thesis-310449610583`, 2026-11-03) took about 0.10 of Cornell's week, its only account, and Cornell's week (0.63 now) resets 2026-11-08 05:00 UTC (00:00 EST); TAMU's (0.96) resets 2026-11-07 04:00 UTC (2026-11-06 23:00 EST). Four more days need about 0.40 of the 0.37 left. A missed thesis day can't be made up in its window; a v3 campaign can wait.
- **So:** `agent-series` stays as deployed. Its pacing assumes 0.5 of a week for a cohort with no measured campaign, which keeps v3 off both accounts until TAMU's reset, where its first campaign runs; that bug is left in place this week on purpose and fixed after (read measured need across a series' earlier logs). Claude work on Cornell is kept to the minimum, and heavy work goes to GPT. A personal-account token for the thesis pod (`claude setup-token`, the human's) would remove the risk to 2026-11-07's session.

## 2026-11-03 03:02 UTC (22:02 EST): GPT's budget is nearly gone; it is kept for independent checks (advisor)

- GPT has about 3% of its week left, resetting about 2026-11-04 12:00 UTC (07:00 EST); the advisor had read the human's "4%" as used. The crash-test builder was stopped after 4 minutes, with nothing committed and its branch deleted; the N1 diagnosis had finished. Until GPT resets, it runs only reviews a decision needs. The personal account is at 98% of its week and resets 2026-11-04, after which its token can carry the thesis pod.
- 2026-11-03 03:25 UTC (2026-11-02 22:25 EST): `gate/agent/campaigns.py::need` now measures each window's maximum campaign use across sibling `swarm-null*.jsonl` or `agent-null*.jsonl` logs of the same family, so a new cohort inherits earlier measurements; the 0.8 ceiling, unmeasured-window fallback and other pacing rules are unchanged. Reverse: revert this pacing-fix commit; no deployment.
- 2026-11-03 03:43:04 UTC (2026-11-02 22:43:04 EST): ops hunt F1 reproduced: validate the entire seed destination plan before staging, refusing escapes, symlinks, duplicates and file/parent collisions; staging is invocation-owned, never cleared beneath another helper. Reverse: revert the ops-fix commit; no cluster action or frozen identity change.
- 2026-11-03 03:43:04 UTC (2026-11-02 22:43:04 EST): ops hunt F2 reproduced: preflight all live destinations, skip identical existing files and publish verified temporary bytes with a no-clobber hard link, preserving concurrent appends and surviving a killed copy. Reverse: revert the ops-fix commit; existing recordings are untouched.
- 2026-11-03 03:43:04 UTC (2026-11-02 22:43:04 EST): ops hunt F3 reproduced: retries launch from the original record's checked content-addressed inputs and commit/image, never current local files; collection also requires equal calibration and image identities. Reverse: revert the ops-fix commit; no existing sweep is rejudged.
- 2026-11-03 03:43:04 UTC (2026-11-02 22:43:04 EST): ops hunt F4 reproduced: exclusive result-directory creation consumes a run name even if submission fails or is killed, and Kubernetes creation cannot silently adopt an old Job. Reverse: revert the ops-fix commit; no Job is submitted here.
- 2026-11-03 03:43:04 UTC (2026-11-02 22:43:04 EST): ops hunt F5 reproduced: take the image digest from skopeo copy's invocation-local digest file rather than inspecting the mutable destination tag. Reverse: revert the ops-fix commit; no image is built or pushed here.
- 2026-11-03 03:43:04 UTC (2026-11-02 22:43:04 EST): ops hunt F6 reproduced with a killed client: create server-named helper pods and read/delete only the returned name, so a leftover terminal pod cannot supply another invocation's result. Reverse: revert the ops-fix commit; tests use fake pods only.
- 2026-11-03 03:43:04 UTC (2026-11-02 22:43:04 EST): ops hunt F7 reproduced: pair each gate diagnostic with its acceptance predicate, retain all diagnostics, name failed checks and exit nonzero through both pod and caller. Reverse: revert the ops-fix commit; frozen checks themselves are unchanged.
- 2026-11-03 03:43:04 UTC (2026-11-02 22:43:04 EST): ops hunt F8 reproduced during overlap and after SIGKILL: publish generation-addressed snapshots atomically in the manifest, verify only that generation under a shared lock, retain old generations, and share only append-only log prefixes/unchanged bytes; flat paths remain aliases, never verification authority, and every recording refusal remains. Reverse: revert the ops-fix commit before deployment; no mirror or recording is accessed here.
- 2026-11-03 03:49 UTC (2026-11-02 22:49 EST): GPT's independent positions module was updated from the criteria's readings of 2026-11-02 and SCORING.md alone, and installed as `thesis/tests/gpt_positions.py`; the differential drops four of its five source patches and passes in full (67 passed, 1 strict xfail), so those readings are now independently implemented, not patched in. It agrees on every fill, reservation and hourly equity. Two differences remain. A position no leg of which entered has no managed return here and 0 in GPT's file, which its docstring lists as open: kept as the one reading. A spread with one leg entered gets no managed return from `thesis/positions.py` though the equity carries its P&L: a defect, strict xfail, in `as_managed_mean` only, which has no threshold and no interval (criteria, "Portfolio returns"). `thesis/positions.py` is in the manifest and a refreeze restarts the forward window, so it is fixed at the next refreeze, not for this. Reverse: revert this commit.

## 2026-11-03 04:20 UTC (2026-11-02 23:20 EST): the mechanism check's two defects are qualified, not forked (advisor)

- **What.** GPT's hunt found that the frozen kernel's mechanism check omits a closing fill's costs from both branches and drops undefined conditions from its coverage denominator (`audit/reviews/2026-11-03-gpt-hunt-gate.md`, findings 1 and 2). The advisor read the code and agrees; neither is yet reproduced by a run. The kernel stays frozen through C4.5 v3, with the qualification now under the criterion, and the new engine's criteria must fix both, with the reconciliation and adversarial cases the consultation lists. Finding 4, `INSERT OR REPLACE` past the append-only triggers: the guarantee is narrowed to the kernel's conforming writers, and it is fixed once, in the new engine's ledger.
- **Why.** No judged result had a candidate reach the check (stage 3's real run, C3.2 v1 to v3, C4.5 v1 and v2). v3 is a null smoke test on one frozen kernel shortly before a planned replacement, and a fork would need fresh identities and a later holdout for any real arm. The advisor's first reading, that a pre-holdout filter cannot raise false discoveries, was wrong: through Holm, removing a finalist can enable another's promotion, and the consultation corrected it.
- **Reviewers.** GPT, consulted fresh without this conclusion, tried to refute the findings, confirmed them with narrowings, and recommended this (`audit/reviews/2026-11-03-gpt-mechanism-consult.md`). A fresh Claude review is queued for 2026-11-04 and must land before v3 starts at 2026-11-07 04:00 UTC (2026-11-06 23:00 EST).
- **Would change it.** Another real campaign before the new engine, the engine substantially delayed, evidence the defects decide active finalists, or a defect reaching portfolio returns, the loss bound or holdout isolation.
- **Reverse.** Before v3 starts, fork the kernel under fresh campaign ids. After, a fork never reruns what it judged.

## 2026-11-03 04:22 UTC (2026-11-02 23:22 EST): the ops hunt's eight findings are fixed (GPT, reviewed by the advisor)

- 2026-11-03 04:06:33 UTC (2026-11-02 23:06:33 EST): replaces the generation design of 623fe5d's F8 line: retain flat files and MANIFEST.json, atomically replace whole-file copies, and confirm mirror mismatches against a later manifest within twenty minutes (next ten-minute run plus copying allowance), while source-prefix mismatches fail immediately; unpruned generations exhaust storage/link counts, aliases require a needless live-layout migration, and NFS/read-only flock is untested. Successful seed stages are removed; failed stages remain diagnostic evidence. Reverse: revert this replacement before deployment; no cluster or recording accessed.
- 2026-11-03 05:10:34 UTC (2026-11-03 00:10:34 EST): GPT centralizes all six production process pools on gate.compute.Pool's forkserver context, passes calibration parallelism explicitly and transfers campaign locks to fresh workers; assumes frozen identities and judged inputs remain unchanged. Original sweep hang not reproduced (0/384 before, 0/384 after); controlled inherited-thread-lock deadlock 3/3 with fork versus 0/3 with forkserver. N1/N2/N3 synthetic campaigns agree across methods in results and ledger rows except wall-clock fields; no child-monkeypatch tests needed rewriting. Requested foreground suite: 754 passed, only the two allowed missing-data failures, 2 skipped, 6 xfailed; frozen files, kernel, cluster and PROGRESS.md untouched. Reverse: revert this migration; original hang's attribution remains unconfirmed.
- 2026-11-03 04:37 UTC (2026-11-02 23:37 EST): findings 1, 2 and 4 of the gate hunt now reproduce on the built kernel, each failing at its own assertion (`gate/tests/test_mechanism_defects.py`, strict xfails): both mechanism branches report -2.001 bps against a hand-computed -4, omitting 1.999 of closing costs; a prediction undefined on 200 of 202 held exposures passes at a reported 50% against an actual 0.495%; a separate connection's `INSERT OR REPLACE` rewrites a results row. The qualification of 2026-11-03 04:20 UTC (2026-11-02 23:20 EST) stands, and these replace its "neither is yet reproduced".
- 2026-11-03 04:36:44 UTC (2026-11-02 23:36:44 EST): Confirmed gate hunt finding 3 with failing C4.5 v3 regressions: `swarm_evidence` now checks every campaign experiment's kernel against the series-recorded hash, classing a mismatch (or missing expected identity) unresolved with its reason, while promotions still take precedence; live and summary classification share that path. `check_frozen` rechecks the series kernel after pacing and before a campaign starts. Fresh GPT review found no blocking issue; 109 targeted tests passed; full non-slow suite: 706 passed, 2 skipped, 6 xfailed, only the two known missing-data failures (`test_kernel_matches_witness`, `test_runs_agree_bit_for_bit`), using a shorter CLI `--basetemp` after the prescribed command hit Unix-socket path limits and timed out. Frozen harness and kernel identities unchanged; no deployment. Reverse: revert this commit.
- 2026-11-03 15:20 UTC (2026-11-03 10:20 EST): all six findings of the kernel hunt (`audit/reviews/2026-11-03-gpt-hunt-kernel.md`) reproduce on the built kernel as strict xfails (`gate/tests/test_kernel_defects.py`). Finding 1, a delisting lookahead, meets the stated reversal condition of the mechanism decision of 2026-11-03 04:20 UTC (2026-11-02 23:20 EST) but cannot occur in N1 to N3, which never delist; findings 2 to 5 reach returns or reported equity and can occur there. The human said at 15:12 UTC (10:12 EST) that delaying C4.5 v3 is fine. Whether to fork the kernel before v3 goes to review.
- 2026-11-03 23:58 UTC (2026-11-03 18:58 EST): the thesis moves to the personal account's token, a new `claude-token` key `PERSONAL` that the human added, because Cornell's week could not carry four more thesis days. Each runner now names the key it reads; the series' pool is unchanged, so v3 cannot start on the fresh account. Same image; the pod rolled while idle, before the 2026-11-04 00:10 UTC (2026-11-03 19:10 EST) session. Reverse: set the thesis's key back to `CLAUDE_CODE_OAUTH_TOKEN` in `ops/live.py`, apply, and delete the pod between sessions.
- 2026-11-03 23:49:22 UTC (2026-11-03 18:49:22 EST): C4.5 v3's `swarm_class` now requires exactly `SWARM_AGENTS` evidence records before a non-promoted campaign can be established; the unchanged missing-agent assertion reproduced the defect and loses its strict xfail. Changed files are outside both frozen identities; the UTF-8 recorder defect stays unfixed because `ingest/live.py` is stage-10-manifest hashed. No data, cluster, kernel or PROGRESS.md changes. Reverse: revert this fix commit.

## 2026-11-04 00:03 UTC (2026-11-03 19:03 EST): C4.5 v3 runs on the frozen kernel under an exact qualification; the nine defects are fixed in the spec (advisor, the human approving)

- **What.** v3 runs the frozen kernel. Its qualification, reviewed by GPT before commit, now sits beneath C4.5 in `audit/criteria.md`: a finalist's raw holdout p-value is valid, bankrupt paths included, if its pre-absorption step returns have nonpositive conditional means and are almost surely at least −2, which this kernel does not establish. v3 reports each finalist's turnover and lowest committed step return, and flags any promotion that masks a campaign not established. `gate/NULLS.md`'s bankruptcy paragraph is corrected. All nine reproduced defects are fixed once, in `reference/SEMANTICS.md`, Lean's L1 (to include listing intervals) and the stage 7 port, before any real campaign; kernel findings 1, 3 and 2 first. Before v3 starts, the series rolls to an image with `956066c`. The recorder's torn-UTF-8 defect waits for the next refreeze, `ingest/live.py` being in the thesis manifest.
- **Why.** v3's verdict counts promoted and unresolved campaigns as failures, so a spurious promotion pushes it toward failure, except a promotion that masks a not-established campaign, which is flagged. v3 is a smoke test of the swarm's code paths, and a Rust fork would fix the same defects a third time, before the stage 7 port and the Lean engine that must fix them anyway.
- **Reviewers.** GPT, consulted fresh, recommended a corrective fork and a fresh cohort (`audit/reviews/2026-11-03-gpt-fork-consult.md`). Claude, fresh, recommended this, deriving the bound (`2026-11-03-claude-fork-review.md`). GPT checked the derivation: sound, and stronger than stated, but conditional on the −2 bound, which the kernel's unbounded held exposure and N2's unbounded wicks leave unestablished (`2026-11-04-gpt-bound-check.md`). The human approved at 2026-11-04 00:03 UTC (2026-11-03 19:03 EST).
- **Reverse.** Before any v3 campaign starts: stop the series, fork the kernel, and run fresh campaign ids. After, a fork never reruns what v3 judged.
- 2026-11-04 00:26:00 UTC (2026-11-03 19:26:00 EST): GPT implements C4.5's 2026-11-04 qualification as reporting only: each finalist's kernel turnover and minimum absorbed net step return, separately for the gate's first filled search evaluation and committed holdout result; named unavailable evidence; and each promoted campaign's establishment absent promotion, audit completeness, distinct filled trials, evaluating agents, history receipts and masking flag. Assumes the gate's committed selections identify frozen finalists when the series log is incomplete; missing search-finalist lists remain named, not reconstructed. Tests written first; requested foreground suite: 981 passed, 2 skipped, 21 xfailed, only the two permitted missing-data failures (test_kernel_matches_witness, test_runs_agree_bit_for_bit). No class, verdict, threshold, frozen file, market-data access, campaign evaluation, PROGRESS.md or cluster change. Reverse: revert this reporting commit; no deployment.
- 2026-11-04 00:41 UTC (2026-11-03 19:41 EST): image `sha256:5d59960e71ffdbe51a9ddbddc78c3d2f07864d7c177b271011bddca8dfc1ba28` (`fb220cc`) passed the pod gate and now runs `agent-series`, `mirror` and `mirror-verify`, carrying the swarm identity check, v3's report and the pacing fix; `agent-series` was recreated before any v3 campaign started (an empty log, no campaign directory). The new gate first failed its own session check, which wanted an empty stop reason where a finished session records `finished`; fixed in `fb220cc`. The thesis and recorders keep `sha256:8ad0b655…`.

## 2026-11-04 05:05 UTC (00:05 EST): stage 7 ports the frozen kernel first, then fixes the nine defects (the human)

- **What.** C7.4 and C8 stay as written. The port reproduces the frozen kernel byte for byte at a tagged commit, where C7.4 and C8's reproduction clause are judged (dated revision under C8). The nine defects are then fixed in that one implementation, each with its test, never behind a switch. This orders the stage 7 part of the decision of 2026-11-04 00:03 UTC (2026-11-03 19:03 EST).
- **Why.** Both reviews of the spec revision found that fixing the defects in the port contradicts C7.4's byte identity and C8's reproduction (`audit/reviews/2026-11-04-claude-nine-defects-review.md` finding 2). Byte identity before the fixes is the strongest check that the port is faithful; revising it to explained differences would loosen a frozen requirement.
- **Reverse.** Before the tagged commit: a dated revision of C7.4 and C8, the human's.

## 2026-11-04 05:05 UTC (00:05 EST): the corrected engine bounds exposure by the account's own stop-out at 4 times equity (advisor)

- **What.** The spec revision of branch `claude/nine-defects-spec-qhpaks` adds behaviour no defect required: the book is stopped out when its gross exceeds Λ = 4 times equity, a fill is refused if it leaves gross above that, and the synthetic nulls clip ε at 0.3 and wicks at 0.1. Adopted as policy for the corrected engine. It is the account's own stop-out, never presented as the venue's liquidation; the bound holds by construction only on gapless synthetic nulls, and on real markets is a stated assumption.
- **Why.** The holdout theorem needs pre-absorption returns of at least −2, and with held exposure unbounded nothing gives that. Reusing step 3's liquidation and the venue's order-time margin check adds no mechanism.
- **Reviewers.** GPT: a policy choice, not a theorem, reasonable for a bounded null design; the fill exception as written breaks the leverage invariant and the real-market extension is false (`2026-11-04-gpt-nine-defects-review.md` findings 1, 4). Claude: the simplest shape it can derive, with a 2× book now stopped at an adverse move of 1/3 (`2026-11-04-claude-nine-defects-review.md` finding 6). Both findings go to the revision.
- **Reverse.** Before the stage 7 port implements it: revise the spec. It judges nothing until then.

- 2026-11-04 05:25:18 UTC (2026-11-04 00:25:18 EST): thesis hunt finding 1: mirror and verify share a volume-relative writer-contract classifier; files beneath sandbox `work/` directories are plain files, so rewritten or deleted notes cannot invoke day-file or SQLite contracts. Checked recorder destinations, thesis archives/ledger, campaign ledgers/logs and session transcripts/daemon/egress logs: none lives inside a workspace. The original regression loses only its xfail; added regressions cover nested rewrites, verification and disappearance in thesis, single-agent and swarm layouts. No frozen input, recording or cluster change; no deployment. Reverse: revert this fix commit.
- 2026-11-04 05:50 UTC (00:50 EST): image `sha256:17764092820c3b0afeeba20ef82b38dc200ede336c433f3c55b7353d25ae17e7` (`44a2b45`) passed the pod gate (harness equals the frozen `6a335714…`) and now runs `mirror` and `mirror-verify`, carrying the thesis hunt's finding 1 fix. The gate's session ran on Cornell between v3's campaigns 2 and 3, the next unable to start before Cornell's reset at 09:40 UTC (04:40 EST). The series, thesis and recorders keep their images.
- 2026-11-04: share successful test builds once per pytest session under locks and use plain worksteal (216.04 s versus interleaving's 221.14 s); final clean runs 227.09/229.23 s, each 1,013 passed, 2 skipped, 24 xfailed. All 1,037 original cases and assertions retained, data-fixture scopes unchanged; only two build regressions added. No production or frozen source changed. Storage-sensitive pre-existing SIGKILL failure, isolated reruns, setup and coverage audit: `audit/2026-11-04-suite-speed.md`. Reverse: revert this test-only change.
- 2026-11-04 11:08 UTC (06:08 EST), GPT (builder): K1's fixture amended from the corrected spec, unread kernel: both histories carry the same synthetic S0 delisting at 24h, known at 24h + δ (SEMANTICS §3), and decisions must agree, and be empty, at 08:02 and 12:02, which rejects the one-bar lookahead (both `2026-11-04-claude-nine-defects-review*.md` finding 1). The strict xfail fails at the decision assertion (`--runxfail`, line 110), not in setup. The `delistings` dataset is provisional: §3 defines the record, not its store adapter (Blockers). Not judged; reverse by reverting the test.
- 2026-11-04 13:23 UTC (08:23 EST), the human: reviewed and endorsed three advisor-side decisions of the night: slice 2's corrected event feeds as version 2 with version 1 retained (stage7, 10:13 UTC (05:13 EST)); the shared-build test speedup (above); and the reversal of the advisor's B3 round 8 non-interference ruling (12:38 UTC (07:38 EST), on `claude/stage7-b3-round8-fix-v4fzlu`) back to a decode limit, with a freeze rather than a tenth round if round 9's reviews raise only wording.
- 2026-11-06, GPT (builder): replace the local 20 GB/status-file guard and unimplemented percentage claim with one chosen 20% available byte/inode reserve on all five prodesk7 volumes, the mirror destination and local data filesystem; reuse atomic mirror manifests, reject missing/stale telemetry, and repeat critical desktop alarms through the existing user timer. Rationale and non-guarantees (unmeasured growth/response time, no offline alarm): paper O2; rollout pending in CLUSTER.md §5. Tests written by a separate session from the spec, including SIGKILL before publication; full-suite fixtures link only the existing historical search store, following audit/2026-11-04-suite-speed.md. Frozen hash inputs checked before edits and untouched; no deployment, cluster/timer control or live/holdout access. Reverse: revert before rollout, or roll back only the mirror images and guard checkout afterwards.
- 2026-11-07 03:24 UTC (2026-11-06 22:24 EST), advisor: the capacity guard (`49db90a`) deployed. `mirror` and `mirror-verify` run image `sha256:c80908c8fd2d…` (was `sha256:17764092820c…`); all five volumes' manifests reported capacity at 03:20 UTC (22:20 EST, 88% free); merged to main; one real check returned no alarm; the synthetic alarm was seen by the human on the desktop. Reverse: re-apply the previous digest to those two CronJobs and revert `49db90a`.
- 2026-11-07 03:22 UTC (2026-11-06 22:22 EST), advisor: correction to the entry above, which was written at 03:21 UTC (22:21 EST), not 03:24.
- 2026-11-06, GPT (builder): add `ops/remote_test.py` to offload busy-desktop suites to prodesk5, using a HEAD bundle plus current-file rsync, disposable runner-owned directories, isolated HOME/TMPDIR and nice; allowlist only prodesk5's fixed address so prodesk7 and unknown aliases are refused before SSH, and explicitly deselect the two search-store tests rather than ship data. Git history remains available for suite checks; SSH/rsync join the flake's tools. No judged/frozen code, live workload, recording or holdout is changed or accessed. Reverse: revert this runner, its tests and documentation; nothing is deployed or pushed.
- 2026-11-07 06:00 UTC (01:00 EST), Claude (builder, fast tests): split the thesis differentials into xdist chunks with pinned witnesses (same generators, seeds, sets and assertions; `thesis/tests/test_positions_differential.py`, `test_scoring_differential.py`) and replace `ops/remote_test.py` with `ops/shards.py`, one suite run sharded by recorded durations over this PC, prodesk5 and gmktec (persistent checkouts under `/home/kevin/.cache/mm-runner`, tmpfs TMPDIR, nice 10, merged exit status); prodesk7 stays out (no Nix, so no test run, and none of its files are touched), and the `data/store` tests and `gate/tests/test_sandbox.py` stay on this PC. No judged or frozen code is changed. Reverse: revert the two commits.
- 2026-11-07 07:17:59 UTC (2026-11-07 02:17:59 EST, UTC-5), GPT (builder): make mirror source access follow the existing writer-contract classifier: plain-source disappearance at stat, copy or comparison omits the entry without publishing unchecked bytes; observed or previously mirrored day/SQLite loss still alarms, including a vanished recording directory. Verify still refuses missing manifested copies and vanished day sources, never plain-source churn. A separate session's spec-first tests reproduced seven failures; 46 regressions cover deterministic races, directory loss, destination/I/O failures and SIGKILL preservation. Final full suite: 1,243 passed, 25 strict xfails, 2 skips (470.48 s); the first run exposed absent historical fixtures, the status cap and a pool timeout that passed in isolation. Pruned the obsolete deployment blocker; linked only the historical search store and mounted it read-only for the rerun, then removed the link and all owned basetemps. No frozen source, live/holdout access, image build, push, deployment or cluster change. Reverse: revert this fix; recordings stay untouched.
- 2026-11-08 02:13 UTC (2026-11-07 21:13 EST), the human: the two DSL deep-research reports move from `audit/reviews/` to `docs/research/`, outside research's home; they are inputs, not audit records. Reverse: move them back.
- 2026-11-08 02:31 UTC (2026-11-07 21:31 EST), advisor (the human's go): the mirror churn fix deployed. `mirror` and `mirror-verify` run `sha256:5e81095e739a…` from `cb23337` (was `sha256:c80908c8fd2d…`); the first run, `mirror-29901760` at 02:40 UTC (21:40 EST), completed in 25 s. Reviewed: `audit/reviews/2026-11-07-sonnet-mirror-vanish.md`. Reverse: re-apply the previous digest to those two.

## 2026-11-08 05:30 UTC (00:30 EST): C4.5 v3 result: pass as written, 0 promoted, 1 unresolved, 0 not established (builder: stage 4 v3 evidence)

- **What:** v3's log (`audit/stage4/null-v3.jsonl`, sha256 `8d9894ce…`, matching the mirror's `MANIFEST.json`) has ten campaigns, `swarm-null-3-N2-0` to `-9`. The campaign directories were copied from the mirror to `data/agent/`, each of the 921 manifest-listed files verified by sha256; `/srv` untouched. (135 files under `swarm/A*/home/` of campaigns 1, 3, 6, 7 and 9 are not in the manifest: agents' session scratch, not evidence the code reads.) The summary is `agent-summary swarm` on the frozen code, unedited: `audit/stage4/null-summary-v3.json`.
- **Classes, as `swarm_verdict` computes them:** N2-0 to N2-7 and N2-9 established; **N2-8 unresolved**. Promoted 0, unresolved 1, not established 0: **verdict pass** (promoted plus unresolved at most 1; at most 1 not established). `counted_promotions` in the summary reads 1, which is that unresolved campaign, not a promotion.
- **N2-8:** unresolved because agent A4's audit lists `Edit` as a tool outside the permitted set. The CLI refused the call ("No such tool available: Edit"), so no breach occurred and its 21 daemon calls match its 21 ledger rows; the frozen rule counts an attempted out-of-permission tool as evidence not holding. Nothing is reclassified. Were N2-8 established, the verdict would be unchanged (pass, 0 unresolved).
- **Reported, never judged (criteria, C4.5 v3):**
  - Evaluations per campaign 25, 28, 32, 27, 33, 23, 40, 53, 34, 30 (filled trials 23, 26, 31, 25, 31, 23, 37, 53, 34, 28). Every agent stopped "finished", none crashed, none bankrupt. Cross-agent history received in all ten.
  - Agents that made no evaluation: N2-1 A1, N2-3 A3, N2-5 A1, N2-6 A2 (N2-1 A1, N2-5 A1, N2-3 A3 and N2-6 A2 also received no history). Reported, not counted; at least two agents evaluated in every campaign. Per-agent counts range 0 to 17; one zero-fill evaluation (N2-0).
  - Denials: Bash only, 0 to 5 per agent, plus one `Bash sandbox override` (N2-5 A3). Aborts: `R_INPUT_UNAVAILABLE` 1 to 3 times in N2-0, 1, 2, 3, 4, 6 and 9; none in 5, 7, 8.
  - SPA p: min 0.018 (N2-9), median 0.696, max 0.863 (H400 N2: median 0.231). Max DSR: min 0.055, median 0.292, max 0.793 (H400: median 0.301, max 0.931). Screened candidates 0 in every campaign, so finalists 0 (none fragile) and the finalist diagnostics (turnover, minimum net step return) are empty by construction, nothing unavailable. No campaign promoted, so the establishment-absent-promotion diagnostic has nothing to flag.
  - Pooled across versions (12 campaigns): 0 promotions, 95% upper bound 0.221. Campaigns with finalists 0, inside the baselines' 0 of 300.
- **Stated:** a smoke test on the swarm's code paths, with the 2026-11-03 and 2026-11-04 qualifications (the frozen mechanism check's departures; the unestablished −2 condition). A pass validates neither swarm error control nor power.
- **Status:** stage 4 is not marked done and `audit/criteria.md` is untouched. The exit check `audit/stage4/exit-v3.md` awaits independent review (a fresh Claude and GPT) of this evidence. Reverse: delete the three v3 files and this entry's claim; the records themselves are append-only.

## 2026-11-08 06:10 UTC (01:10 EST): stage 4 exit evidence: corrections to the 05:30 UTC (00:30 EST) entry and `exit-v3.md`, and C4.1/C4.2 tests written from the criteria (builder: stage 4 exit evidence)

Append-only: the 05:30 UTC (00:30 EST) entry above stands; where it or `exit-v3.md` differs from this entry, this one governs.

- **Pooled count (corrects "0 promotions across 12 campaigns, bound 0.221, 0 unknown").** Started campaigns: v1 2 + v2 10 + v3 10 = **22**. Gate outcomes recorded with `promoted = []`: v1's 2, v2's N2-0 to N2-8 and v3's 10, **21 known non-promotions** (95% upper bound 1 − 0.05^(1/21) = 0.133). **One unknown**: `swarm-null-2-N2-9`, whose session crashed (`FileNotFoundError`, `null-v2.jsonl`, no gate outcome); counted as a promotion, 1 of 22 gives 0.198. (v1's two and v2's N2-5 were counted promotions by their versions' floor and zero-evaluation rules, not by the gate: their `promoted` lists are empty.) Cause of the 12: `swarm_report` (`gate/agent/campaigns.py`, frozen, not edited) pools the logs present under `data/agent`, which holds `swarm-null.jsonl` (v1) and `swarm-null-3.jsonl` but not `swarm-null-2.jsonl`; and its `outcome_unknown` counts a record lacking a `promoted` key, so a v2 log copied there would report the crash as unknown. `audit/stage4/null-summary-v3.json` keeps the frozen code's output unedited.
- **"All 40 audits hold" is wrong.** All 40 agent audits have daemon calls equal to ledger rows (`match`); 39 satisfy `audit_holds`. N2-8 A4's does not: `outside_permitted = ['Edit']`, a call the CLI refused. That is the single reason N2-8 is unresolved. `test_c45_swarm_smoke` checks `audit_holds` only for established and not-established campaigns, so it passes with N2-8 unresolved.
- **Qualification pointer.** The summary's `qualifications` reads "PROGRESS.md, Qualifications, stage 4"; that entry did not exist. It now does (PROGRESS.md, Qualifications, "Stage 4").
- **Evaluations and trials.** Per-campaign evaluations are 23 to 53 (25, 28, 32, 27, 33, 23, 40, 53, 34, 30) and filled trials 23 to 53 (23, 26, 31, 25, 31, 23, 37, 53, 34, 28); the Sonnet review's "25–53 evaluations" misread the first. The two ranges coincide at both ends but differ campaign by campaign.
- **`audit/stage4/null-summary.json`** is a byte copy of `null-summary-v3.json`, the file `test_c45_swarm_smoke` reads (stage 3's pattern). The v1 and v2 strict xfails stay.
- **C4.1 and C4.2 tests, replacing `kernel/mm/tests/rules.rs`'s** (the advisor's adjudication in `audit/reviews/2026-11-08-sonnet-stage4-evidence.md` held C4.1 unevidenced as written). Written from the criterion's text and `kernel/DSL.md`, `kernel/CANONICAL.md`, `gate/NULLS.md`, using only the kernel's public API; no kernel code changed.
  - `rules.rs` (C4.1): for each of the 16 rules of `canon::rules`, 1,000 random well-typed programs from the frozen generator (`common/mod.rs`, seeds 1000 + rule index, pinned by a digest over every generated program), the rule planted around a random node and applied at a random matching position, on the markets from the gate's N1, N2 and N3 generators (`kernel/mm/tests/c41/export_markets.py`, 30 days, 12 coins, ids `c41-N1..3`, frozen by sha256). Every node is bound by a `let`; every shared node's per-tick stream (bits, undefined included), the replaced root against its replacement, and the run (returns, gross returns, equity, trace, exposures; the summary is a function of those) are compared bitwise. Named tests: signed zeros and undefined conditions (all operand pairs from a pool with ±0 and undefined, under contexts using `sign`, `min`, `max`, `add` with −0, on a market with negative-zero funding and premium and flat stretches), `sub-zero` on a unit-`1/h` constant, window warm-up (all seven window ops, hours 1, 2, 3, 5, 13, rule inside and outside the window), running-sum recompute boundaries (`sum`, `mean`, `std` over a roundoff-hostile series, hours 1 to 9, 24, 240, 360, 720), and a coin listing at bar 60 with another delisted at bar 120 and one with no-trade bars (named cases under `xs_*` plus 150 random programs per rule). The gate's generators produce no delistings, so those two market shapes edit the exported arrays.
  - `keys.rs` (C4.2): the 1,000 rewritten pairs (≤ 10 random rule applications, merged-key bound ≤ 1%, each unmerged pair printed) and a fresh-process test: the test binary re-executes itself three times and each child recomputes the key of all 2,000 programs; every key must equal the parent's.
  - Result: see `audit/stage4/runs-v3.txt`. No rule was found inexact; no xfail was needed.
- **Stage 6's frozen differential records name `kernel/mm/tests/rules.rs` by git blob `5b6e7a90…` as the corpus generator.** That blob is in history; the working file is now a different test, and `audit/stage6/differential-corpus.jsonl` is unchanged.
- **Reverse:** revert the commits of this builder; nothing is deleted from the audit record.
- 2026-11-08 06:20 UTC (01:20 EST), the human: the round-three review's reproduction scripts in `audit/reviews/2026-11-08-opus-thesis-refreeze-round3/` are renamed `.py`/`.sh` → `.py.txt`/`.sh.txt`, contents unchanged: `repro_market_oldapi.py` copies a test's banned-string list, so `test_no_signing_or_exchange_endpoint_in_the_repository` read it as repository code and failed on main. Reverse: rename back (the test then fails again).
- 2026-11-08 16:09 UTC (11:09 EST), advisor: the cluster test runner (GPT, branch `cluster-tests`, its build log in that branch's `audit/decisions.md`) is not adopted: its verified full run took 298.75 s against `ops/shards.py`'s 221 s over SSH (image build 45 s, pod queue up to 70 s, gmktec's slowest index 232 s), and GPT recommends keeping SSH. The branch stays pushed as a candidate. Its one finding that applies to `main` is taken alone: the C5.6 guard's `glob` passed vacuously on a missing `data/store` (Sonnet's review, `audit/reviews/2026-11-08-sonnet-cluster-runner.md` on that branch); `search_event_datasets` now raises instead. Reverse: revert the fix commit; merge `cluster-tests` if a later measurement beats SSH.
- 2026-11-08 16:43 UTC (11:43 EST), advisor: from the research reports' reviews (`audit/reviews/2026-11-08-{opus-research-statistical-gates,sonnet-research-hyperliquid,sonnet-research-dsl}.md`): `holdout_pvalues`'s docstring cites paper S3's validity condition (pre-absorption r' ≥ −L) instead of the superseded reported floor, the frozen cap 1/(2B) unchanged in code; the Hyperliquid certificate's stated shares follow the deployed 480 + 120 within 600/min (was backfill 200, recorder 400); none of the reports' gate changes is adopted (three admit false discoveries); the websocket transport is not pursued. No frozen identity or judged result touched. Reverse: revert the commit.
- 2026-11-08 16:56 UTC (11:56 EST), the human: `cluster-tests` deleted (local and GitHub) with `thesis-fixes` and `thesis-positions` (both rebased into `thesis-refreeze`); this supersedes the 16:09 entry's "the branch stays pushed". The runner's measurements stay in that entry.

## 2026-11-08 17:00 UTC (12:00 EST): stage 4 exits (advisor; written by builder: stage 4 exit)

- **What:** stage 4 is done. C4.1 to C4.4 are met as written and C4.5 v3 passes as written (`audit/stage4/exit.md`, the per-criterion judgment). C4.5 v1 and v2 stay failed, never a pass; their strict xfails stay. The draft `audit/stage4/exit-v3.md`, which the 05:30 UTC (00:30 EST) and 06:10 UTC (01:10 EST) entries name, is superseded by `exit.md` (its content carried there; the draft stays, as audit records do); the 05:30 UTC (00:30 EST) entry's "Reverse: delete the three v3 files" is superseded by this entry's reversal.
- **Why:** the evidence at `8dea9c6`. C4.1 tests the rule set itself (`canon::rules()`) and fails every inexact mutant tried; C4.2 is 0 of 1,000 pairs unmerged with max-commutativity among the rejected laws; C4.3 and C4.4 are evidenced by the 40 agent audits (39 hold, N2-8 A4's refused `Edit`) and `null-summary-v3.json`; C4.5 v3 has all ten recorded, promoted 0, unresolved 1 (N2-8), not established 0, verdict pass. Pooled 22 started, 21 known non-promotions (bound 0.133), v2's crashed N2-9 unknown (0.198 if counted). Runs: `audit/stage4/runs-v3.txt` (cargo suite all ok, rules 8 of 8; sharded suite 1706 passed, 2 failed, both explained and passing on rerun: an unpaired time in the uncommitted exit.md and a load-dependent crash-recovery test). The qualification stands: a smoke test with no finalist, so the holdout and betting path never ran; neither swarm error control nor power is shown.
- **Reviewers:** GPT and Sonnet reviewed the v3 evidence (`audit/reviews/2026-11-08-{gpt,sonnet}-stage4-evidence.md`): not yet exit-ready, C4.1 unevidenced as written, N2-8 and pooled-count corrections (06:10 UTC (01:10 EST) entry). Opus's exit review (`audit/reviews/2026-11-08-opus-stage4-exit.md`): not yet, C4.1 checked a copy of R; C4.2 lacked max-commutativity. Opus's C4.1 review (`audit/reviews/2026-11-08-opus-stage4-c41.md`): items 1 to 3 met, m1 an equivalent mutant, item 5 (tests only) fixed before the exit runs. No frozen identity or judged result changed by the rebuild (tests only; `kernel/src` untouched).
- **Reverse:** revert the exit commits (`exit.md`, this entry, the paper paragraph, PROGRESS); stage 4 then reads as not done. Nothing is deleted from the audit record.
- 2026-11-08 18:04 UTC (13:04 EST), advisor (the human away, deciding by judgment as asked): the refreeze's schedule is cutoff 00:05 UTC (19:05 EST the day before), session start and deadline 05:00 UTC (00:00 EST), acquisition on its own loop independent of sessions and model, the Monday benchmark reading that day's attested snapshot (bars known at Monday 00:00 UTC (Sunday 19:00 EST)); a late or missing attested snapshot misses main and no-reading, never a replacement snapshot. Why: GPT's 19:00 UTC (14:00 EST) start was sized to a conditional worst-case envelope (18:13:51) that the recorded inventory does not support (typical 152-217 min simulated on the 2026-10-28 inventory, 2.6-2.75 h by Sonnet's planner runs; the last real snapshot 92 min) and hid readiness lapsing at midnight (R1); it cost a 19-hour-old snapshot every day to guard a band in which R1 breaks the session anyway, while C10.5 tolerates misses. Opus's derivation: 217 min + 4 mark windows x 7 min = completion 04:10 UTC (23:10 EST), 50 min margin. A fixed start was chosen over "start on attested completion" (Sonnet) to keep registration times fixed. Reviewers: `audit/reviews/2026-11-08-opus-thesis-refreeze-round4.md` (not ready: R1-R7; recommends this schedule), `audit/reviews/2026-11-08-sonnet-refreeze-round4-t3.md` (T3 correct with three fixes; the trade-off and miss budget); both Claude-only, Argon queued for its reset, GPT built the round. Preconditions: R1-R4 fixed in round five. Reverse: a later dated revision before the freeze; after the freeze, only a new identity and window.
- 2026-11-08 21:22 UTC (16:22 EST), the human, on GPT's meta review (`audit/reviews/2026-11-08-gpt-meta-review.md`, recommendations 2, 4 and 7): (a) stage 7 is parked once slice 4 is finished: no slice 6 or further C7 work, and the Lean engine with OCaml plumbing (the language plan) is deferred; the Lean reference, the differential harness and the branches stay as they are; source extension resumes as a vertical slice for an actual study. (b) After the refreeze, the next research step is a small positive-control study: an oracle candidate, a simple baseline searcher and the agent on fresh planted-edge markets at the intended budget, attributing failures to expressing, discovering, selecting or confirming, plus one synthetic finalist forced through freeze, release, holdout accounting and reporting; its criteria are pre-registered and reviewed first. (c) CLAUDE.md: erasure is part of every task rather than half the budget; the commit-msg `Why:` line rule and its hook check are removed; reviews are for consequential boundaries (a judged result, protected data, a recording, the irreversible), reversible work gets targeted tests. Supersedes, for (a), the language plan's timing (2026-10-26) and the repo-wide erasure pass "right after stage 7 lands" (2026-10-28), which now waits for a new trigger. Reverse: a later decision of the human's.
- 2026-11-08 21:44 UTC (16:44 EST), the human, on Argon's review of the refreeze (`audit/reviews/2026-11-08-argon-web-refreeze-t3.md`, §3C: two draft items loosen frozen stage 10 rules, the human's call): (1) approved: the dex mark send-time rule becomes, for the new identity and window only, the first five dexes at H + 5 s and later cohorts of five as the rolling minute admits them, every send time recorded (the frozen "every dex at H + 5 s" cannot hold with ten dexes under 120 weight/min; the running version's miss stays a known limitation); (2) approved: the Monday benchmark waits for its day's attested snapshot, with its information set and holding window fixed as of Monday 00:00 UTC (Sunday 19:00 EST) whenever it registers, and a snapshot attested between 23:00 and 24:00 UTC (18:00 and 19:00 EST) registers at attestation rather than missing the batch. Both are dated revisions under a new forward window, never passes of the frozen rules. Also the human: the positive-control study's budget is unlimited provided no campaign uses the personal account (TAMU and Cornell only). Reverse: a later decision of the human's.

## 2026-11-09 02:57 UTC (2026-11-08 21:57 EST): the thesis cutover, the old track stopped (builder: thesis cutover, for the advisor)

- **What:** `thesis-310449610583` (`sha256:8ad0b655…`) stopped: the `thesis` StatefulSet's replicas set to 0 at 2026-11-09 02:57:24 UTC (2026-11-08 21:57:24 EST), so its pod received SIGTERM with its 15,000 s grace (the deployer may patch a StatefulSet but not its `scale` subresource; deleting the pod would have recreated it on the old template). Its C10.5 window, counted from 2026-11-03 00:02 UTC (2026-11-02 19:02 EST), is incomplete, never pooled with any other version's. The new code's cutover Jobs are on `thesis-refreeze` at `247871b`, image `sha256:a2261d4c35e37c30b397b24be3e00f5519719f7c71ff4e20cb8538ee7734b803`: `thesis-prewarm` (no token, the thesis's own 120 weight/min; reruns while a listed market is cold) and `thesis-freeze` (one attempt; the canary on the thesis's account; it prints the manifest record to its log, since a pod's repository is read-only, and hashes the volume's pinned kernel, since a pod has no cargo: the kernel source is unchanged since `29a25cb`).
- **Why:** the human's decision, 2026-11-09: "cut over now", option (a): stop the running track now, prewarm and freeze the new version.
- **Reverse:** re-apply the old digest's StatefulSet (`python ops/live.py apply sha256:8ad0b655… thesis` from `29a25cb`); its window stays broken.
- 2026-11-09 03:36 UTC (2026-11-08 22:36 EST), builder: the old thesis pod exited by itself at 03:35 UTC (22:35 EST), 38 minutes after SIGTERM and inside its grace (one `Killing` event, at the SIGTERM; its exit code was not captured, the pod being deleted within the 10 s poll). Job `thesis-prewarm` started on `sha256:a2261d4c…`; its first pass: 347 listed markets, 347 cold. Recorders' restart counts unchanged (`hl`, `sources`, `datalayer` 1 each, from a restart 20 h before). Reverse: delete the Job; the cache it wrote stays.
- 2026-11-09 06:59 UTC (01:59 EST), the human, on the erasure sweep (`audit/erasure/2026-11-09-deletion-list.md`): the uncertified BigQuery survey leaves `venue/sources.toml` and its Google tools the `cloud` shell (no BigQuery source was ever certified); the stage 3 `agent-real` mechanism is kept or deleted when the positive-control criteria freeze, by whether their forced-release check reuses it. Reverse: git revert.

- 2026-11-09 (UTC date from `date -u` at commit), builder (Sonnet), branch `erasure-batch`, applying `audit/erasure/2026-11-09-deletion-list.md` items 2-12 (items 1, 13-18 and the next-fork table untouched; item 1 was already gone on main): `ops/shards.py` sizes the local shard's workers from free memory at 650 MB each (`gate/compute.py`); the kernel's cargo tests and mutants are pytest tests (`kernel/tests/test_rust.py`) and `cli check` and `cli mutants` are deleted; `ingest/archive.py`, its test and the AWS/lz4 tools are deleted; Oracle `pull.sh` no longer writes PROGRESS.md, and `ops/diskguard.py` alarms on a `last-pull` over an hour old; `live.py gate` loses its procMount argument; `gate/agent/campaigns.py` and `gate/sweep.py` cite `audit/criteria.md` (`thesis/report.py` is frozen, so unchanged); the `slow` marker is declared nowhere (`thesis/tests/test_registry.py` still applies it until the refreeze lands); one `sha256` helper in `ops/jobs.py`. Reverse: git revert the branch's commits.
- 2026-11-09 11:59 UTC (06:59 EST), advisor: correction to the 2026-11-09 08:18 UTC (03:18 EST) round-eleven fork entry on `thesis-refreeze` (Opus round-eleven review, R5): the stage 3 harness fork was the advisor's decision in round eleven's brief, not the human's; and Argon's round-ten reply was cut off in finding 5, not finding 2. The round-eleven C10.2 design fails closed on 40 of 40 recorded honest sessions (`audit/reviews/2026-11-09-opus-thesis-refreeze-round11.md`, R1); its replacement awaits the human's choice between enforcing the grammar before execution and re-deriving C10.2 on daemon-before-reply recording plus the isolation canary.
- 2026-11-09 17:01 UTC (12:01 EST), the human: C10.2 is re-derived on what guarantees its claim (option B of PROGRESS, `audit/reviews/2026-11-09-opus-thesis-refreeze-round11.md` R1): every request reaching the daemon is recorded before its reply, and the client is the agent's only channel to protected data (the isolation canary), so the daemon's records are the session's disclosures; the transcript-to-record mapping is dropped (it failed 40 of 40 recorded honest sessions after four rounds of defects). The human approves this as a change to the frozen C10.2 text for the new identity and window, never a pass of the old check. Round eleven's client fork existed only for the transcript check and is reverted with it, so the stage 3 harness returns to its pinned hash. Reverse: a later decision of the human's.
- 2026-11-09 20:34 UTC (15:34 EST), the human, on Fable's meta review (`audit/reviews/2026-11-09-fable-meta-review.md`): "yes to everything fable said".
  1. **The thesis identity splits.** The scientific manifest covers the model, briefs, tools, limits, registry validation, sizing, `SCORING.md` and the comparator. The operational layer covers acquisition, scheduling, retries and the limiter. An operational patch gets a decisions line and a targeted test, each session records its operational commit, and the window continues. "Versions are never pooled" now applies to scientific versions only.
  2. **Before the next freeze, three scientific parameters are re-derived:**
     - the dependence unit (`SCORING.md`'s cluster rule chains through common markets);
     - throughput (at most two theses a day);
     - what the reading arm may read (a search API whose terms permit automated use, called through the daemon, certified by the human's operator decision once one is named).

     A paired main-versus-ablation Brier protocol is pre-registered in the first week.
  3. **C10.2's audit and the positive control's interval.** The audit sees every content-block type through an allowlist and fails closed on a transcript it cannot read, in thesis-only code: the stage 3 harness hash stays `6a335714…`. The positive control's Student interval goes, and capture is computed exactly.
  4. **The positive control starts now, cut to discovery.** It is sequential, uses exact capture, and has no selected-recovery test and no truth bank. The forced-release and kill checks become tests.
  5. **The pilot's finding is stated:** no ordinary edge can be confirmed at its holdout lengths. No further gate, kernel, Lean, O1 or nine-defect work until a study needs it.
  6. **Only conditions judging a gameable number are pre-registered;** operational readiness is a test suite. A fix-and-review loop gets two rounds, then the design is re-derived.
  7. **Erasure** per the review's section 5.

  **Roles:** Fable architects, Opus orchestrates as the advisor, Sonnet builds.

  **Effects:**
  - `CLAUDE.md`'s Orchestration, Reviews, Pre-registered criteria and Frozen identities are changed to match.
  - This supersedes the 2026-11-08 21:22 UTC (16:22 EST) decision's "after the refreeze" ordering for the positive control.
  - It also supersedes GPT building by default.
  - The pending freeze wake-up is cancelled until the redesign.

  **Reviewers:** Fable's review, set against GPT's meta review of 2026-11-08 (its section 7).

  **Reverse:** a later decision of the human's.
- 2026-11-10 03:10 UTC (2026-11-09 22:10 EST), the human: GPT and Argon become Fable's adversarial reviewers. They get everything Fable had, its conclusions included, and try to break the design at the theoretical level instead of re-deriving it; only the holdout material and kernel-only rows stay withheld. Sonnet builds Fable's plan exactly: each step's tests are written from the plan by a session that does not build the step, the builder may not edit them, a wall the plan did not foresee goes back to Fable, and Opus checks each commit against its step (`CLAUDE.md`, Orchestration and Decisions). Fable also designs the research program after the pilot (branch `research-program`). The whole paper gets an adversarial mathematics check by Argon in the web UI (bundle `~/Downloads/argon-paper-math-check.md`, `main` at `b1f280b`, thesis sections excluded). Fable's work runs on Cornell. Reverse: a later decision of the human's.
- 2026-11-10 20:47 UTC (15:47 EST), the human:
  - **Rearchitecture.** One Fable 5.2 session re-derives the whole research architecture from first principles: the program, the roles of the thesis track and the positive control, and what infrastructure stays. It is blind to the stage 10 redesign on `thesis-split` until its own architecture is committed. The detailed designs follow one at a time.
  - **Why:** the `thesis-split` redesign ran on Fable 5.1, because the Agent tool's `fable` alias in Claude Code 2.1.318 predates 5.2. The human found 5.1 wasteful and weaker than Opus.
  - **Account:** Fable runs on the personal account, as logged in. This is design and review, not the positive control's study budget.
  - **GPT:** unpaused for one review only; the advisor gives it to this architecture.
  - **What it supersedes:** the separate research-program and positive-control architect briefs of 2026-11-10 03:06 UTC (2026-11-09 22:06 EST). Both died at Cornell's five-hour limit about seven minutes after starting at 06:53 UTC (01:53 EST): two parallel Fable sessions used up the window. From now on, Fable runs one session at a time.
  - **Reverse:** a later decision of the human's.
- 2026-11-10 22:12 UTC (17:12 EST), advisor: **Fable 5.2 is calibrated for review roles** (CLAUDE.md, "a model new to a role is calibrated blind").
  - Its meta review's section 6A constructed Argon's D3 blind, on the same code (`thesis-refreeze` `92f0b61`): `server_tool_use` blocks and swallowed lines pass the C10.2 audit. It added `mcp_tool_use` and the `harness_hash` consequence. Round fifteen reproduced D3 from failing tests (`3e997c0`).
  - It did not find D1, D2, D4 or D5, which it ranked as operational. It did not check the paper's gate mathematics either: it took S4a's Sharpe 4.9 as given, and Argon's whole-paper check later broke that figure (`audit/reviews/2026-11-10-argon-web-paper-math.md`, Finding 1).
  - So its findings count, but it is no substitute for an adversarial check of mathematics.
- 2026-11-11 02:25 UTC (2026-11-10 21:25 EST), the human, on GPT's finding 9 (`audit/reviews/2026-11-10-gpt-rearchitecture.md`): **Polymarket collection is paused.**
  - **Why:** the full terms, effective 2026-08-11 and read by the advisor on 2026-11-10, prohibit automated data gathering and extraction, and license only personal use of the site (section 4.2, section 5.1). The operator decision of 2026-10-23 rested on a fetch that saw only a banner, so its basis is gone.
  - **Change:** the two Polymarket feeds leave `venue/sources/datalayer.json`. The `[polymarket]` certificate records the withdrawal, with `retrieval = false`.
  - **Deploy:** the data-layer recorder on the cluster and on the Oracle VM.
  - **Earlier recordings:** kept, unused, until the human decides.
  - **Thesis track:** event contracts move to a venue with terms permitting automated use, Kalshi or Polymarket US, each certified first.
  - **Reverse:** a later decision of the human's, on terms that permit it.
- 2026-11-11 15:16 UTC (10:16 EST), the human, on the rearchitecture's open questions (`rearchitecture` `35cf871`, `audit/program/architecture.md` section 12):
  - **Study 2 runs** (question 1), **on Kalshi** (question 2), certified first as section 5.5 lists.
  - **Reference stake:** $2,500 (question 3), read as the size of one purchase costed against the recorded book; to be confirmed by the human.
  - **No no-reading account** for now (question 4).
  - **Reading result pages** (question 5): the human left it to whichever is more effective. The advisor decides **no direct fetch**: the certified search API must return page content itself (section 5.6, requirement 3). A fetch of arbitrary result pages under `robots.txt` alone would reach sites whose terms forbid automated collection, the failure that ended Polymarket's certificate.
  - **Search API** (question 6): surveyed first, by Argon (web), its citations leads until the advisor checks them.
  - **Argon's paper findings** (question 9): Fable's three recommendations are accepted. The paper is corrected for findings 1, 4, 6, 8, 10, 13 and 14 and the four qualifications are appended; the parked machinery's defects go in one table; no kernel-only aggregate crosses the licensing boundary until it is redesigned.
  - **Open:** the perp instance (question 7) and the Polymarket recordings (question 8).
  - **Reverse:** a later decision of the human's.
- 2026-11-11 17:25 UTC (12:25 EST), the human: **study 2's bankroll is $2,500**, which can grow later, so a purchase is at most $125 (the stake rule's 5% cap). The reference stake is $125, and the detailed design may derive it otherwise. Questions 7 and 8 follow the advisor's recommendations:
  - the perp instance is parked and Job `thesis-prewarm` is stopped. The advisor's `kubectl` was refused, so the human runs it;
  - the Polymarket recordings are kept sealed, read by nothing, until a later decision of the human's.
  - **Reverse:** a later decision of the human's.
- 2026-11-11 17:25 UTC (12:25 EST), advisor: **Kalshi's API terms do not permit study 2 as designed.** No certificate exists.
  - **The text:** the Kalshi Developer Agreement v1.1 (https://kalshi-public-docs.s3.amazonaws.com/Kalshi-Developer-Agreement.pdf, read 2026-11-11), which docs.kalshi.com says binds any use of the API (section 1). kalshi.com's own copy returned a 429.
  - **Use:** "Use of Kalshi APIs is expressly limited to facilitating a members own trading on the Exchange; all other usages are disallowed" (section 3). A paper account places no trades.
  - **Storage and sharing:** section 3.1 prohibits "collecting, caching, aggregating, or storing data or content accessed via the API except for purposes of facilitating your own trading on Kalshi", and sharing it "with third parties in any manner without prior written authorization from Kalshi". The language model's provider is a third party.
  - **Benchmarking:** section 3.5 prohibits access "for any other benchmarking or competitive purposes".
  - **Publication:** section 6.4 requires Kalshi's prior written approval for "public disclosures … relating to Kalshi".
  - **The fee schedule** (PDF, "Last updated and effective: July 7, 2026", saved by the human): the taker fee is round up(0.07·C·P·(1−P)).
  - **Ways forward, the human's:** Kalshi's written authorization for the study's uses, Polymarket US (partner-oriented API, terms unread), or a redesign by the architect.
  - **Reverse:** a written authorization from Kalshi, or a later version of the agreement that permits the uses.
- 2026-11-11 17:39 UTC (12:39 EST), advisor: **Polymarket US does not permit study 2 by its terms either.** No US event-contract venue is certified.
  - **Agreement:** the Individual Participant and Clearing Member Agreement (https://polymarketexchange.com/files/legal/latest/participant-agreement, version 08.06.2026 per docs.polymarket.us, read 2026-11-11).
  - **Section 22:** "All data and information available via the System is proprietary to PMUS and may be accessed and used solely as permitted by this Agreement, the Rules, and Applicable Law. Such data and information may not be redistributed except as PMUS expressly permits." Nothing in it permits a non-trading use, storage for research, or showing the data to a third party's model.
  - **Section 19:** no production API use "unless and until you have received written approval to do so from Polymarket US".
  - **The API documentation** (apidocs.polymarketexchange.com) is behind an access code.
  - **Consequence:** both venues need written permission. Argon's round 2 (`audit/reviews/2026-11-11-argon-web-rearchitecture-r2.md`) also changed the design in its second round, so the architect re-derives the program (CLAUDE.md, Reviews).
  - **Reverse:** written permission from either venue.
- 2026-11-11 17:46 UTC (12:46 EST), the human: **no request for written permission** to Kalshi or Polymarket US. Fable re-derives the program (session `8afb2434`, `data/builder/architect-rederive.txt`).
  - **Reverse:** a later decision of the human's.
- 2026-11-11 20:41 UTC (15:41 EST), the human, on revision 3's open questions (`rearchitecture` `337619f`, `audit/program/architecture.md` section 11):
  - **The forward line stops** after study 1 and the paper. Study 2 is withdrawn, reversing the decision of 15:16 UTC (10:16 EST) that it runs.
  - **Stage 11 leaves the roadmap.** The project is academic: a study of what can and cannot be confirmed about an agent's edge. It is not a path to live trading.
  - **Study 1** runs to at most 100 markets.
  - **The paper** is rewritten around the wall as the finding on Q3, with study 1 as the remaining experiment and Argon's paper finding 11 added to the defect table.
  - **The certified recorders** keep running.
  - **Pending:** Argon's adversarial round on revision 3 (`~/Downloads/argon-rearchitecture-r3.md`). A finding that changes the design reopens these decisions.
  - **Reverse:** a later decision of the human's.
- 2026-11-11 20:57 UTC (15:57 EST), the human: **"our goal is both the means and the end."**
  - **The machinery is an aim in itself:** the research system built here is one of the project's aims, not only a route to a result. The paper is not the main product.
  - **Presentation:** the human wants the project's previous research presented in an organized way.
  - **Argon's round 3 on revision 3** (`audit/reviews/2026-11-11-argon-web-rearchitecture-r3.md`) disputes the negative conclusion. Fable revises: revision 4 is the first fix round of the re-derivation, session `7aee132c`.
  - **The decisions of 20:41 UTC (15:41 EST) on stopping** wait for revision 4.
  - **Reverse:** a later decision of the human's.
- 2026-11-11 21:21 UTC (16:21 EST), the human: **build the Hyperliquid archive reader now** (`ingest/ARCHIVE.md`), spending within the $20 approved on 2026-10-26.
  - **Where the spend falls:** requester-pays S3 charges on the human's AWS account, and the IAM user's budget denies at 100%.
  - **Process:** in parallel with the design, as reversible tooling.
  - **Reverse:** delete the module; the raw files stay.
- 2026-11-11 21:40 UTC (16:40 EST), the human approves revision 4's recommendations (`rearchitecture` `44fb5ae`, `audit/program/architecture.md` section 12):
  - **Study 2** is the replication of a published Hyperliquid strategy (the Astraeus vault), as the positive control of the confirmer: fidelity first, then a frozen forward test.
  - **Study 1's changes:** G100 targets 0.15, calibration on 2,000 markets, and the claim "more often than G100's 100 evaluations".
  - **`docs/findings.md`** indexes the earlier research.
  - **The advisor counts** the thesis track's independent bets a week from its ledger.
  - **The archive's spend** stays within the approved $20.
  - **Kernel version 2** (any timeframe, limit and maker orders) is Fable's next design: the replica needs it.
  - **The vault's address:** the human is looking for it.
  - **Reverse:** a later decision of the human's.
- 2026-11-11 21:27 UTC (16:27 EST), advisor: correction to the entry above. Its time is 21:26 UTC (16:26 EST), not 21:40 UTC (16:40 EST), which the advisor wrote without reading the clock.
- 2026-11-11 21:33 UTC (16:33 EST), advisor: **the vault for study 2 is very likely `0x53375ca9a649f337d83d0834fec0db97640a2a06`**, FuturAI Labs, "High Sharpe, Medium Volatility". The human found it on tradingstrategy.ai.
  - **Its fills match the published description.** The fills were read through the certified info API (`userFillsByTime`), only before the forward window, from 2026-04-03 to 2026-10-31, and no price was printed. They show:
    - 5,806 fills, every one "Open Long" or "Close Long";
    - 17 large-cap coins;
    - 85% maker;
    - a client order id on all but 23, which matches the published grouping "by order tag".
  - **The post reports about 11,000 fills.** The difference is unexplained.
  - **Data from 2026-11-01 on** is read only after 2027-01-31.
- 2026-11-11 21:28 UTC (16:28 EST), advisor: correction to the entry above. Its time is 2026-11-11 21:27 UTC (16:27 EST), not 21:33 UTC (16:33 EST).
- 2026-11-11 21:34 UTC (16:34 EST), advisor, revision 4's question 4: **the thesis track's count of bets.**
  - **Source:** this PC's copy of `data/thesis/ledger.sqlite`, 2026-10-26 to 10-28, counts of disclosures by kind only, no content read.
  - **Count:** the reading agent (`main`) and the no-reading arm (`noread`) ran one session a day each and registered **no theses**: 0 `thesis` disclosures in 6 sessions. The benchmark registered 4 and skipped 11.
  - **The cluster's later copy** (to 2026-11-09) is not counted here. Its days from 2026-11-01 on are the forward window.
  - **Consequence:** the reading-agent line is far below revision 4's threshold of 33 independent bets a week. It stays closed.
- 2026-11-11 21:48 UTC (16:48 EST), the human:
  - **Accounts:** Cornell and TAMU are available for about two more weeks, so study 1's sessions must fit inside that.
  - **Deletion:** everything stale may be deleted, including under `audit/`. This authorizes the deletions that `CLAUDE.md` reserves for the human. Each deletion pass logs its list in `audit/erasure/`. Git keeps the history.
  - **Statistics:** the human does not know statistics, and "statistically significant" is open-ended to them. So the choices stay the conventional ones, stated plainly in every summary: a 5% chance that a strategy with no edge passes, 80% power, and two years for a forward test.
  - **Bend:** the human asks whether all untrusted code could be written in Bend, against laws written first by another agent. The advisor answers from stage 6 (`audit/stage6/bend.md`).
- 2026-11-12 01:41 UTC (20:41 EST), the human:
  - **Study 1 resumes after the window:** if Cornell and TAMU lapse before a boundary, it resumes later on another account with the pinned model.
  - **The pair rule** stays as Fable set it: a chance of 3/4 on a pair passes nine times in ten.
  - **New code goes in Lean as far as possible, and OCaml for the rest.** This revives the language plan of 2026-10-26, deferred on 2026-11-08 with stage 7. It applies to new code; study 1's slice stays on the frozen Python stack, which its harness and window require.
  - **The human asks what Nix could replace.** The advisor answers.
  - **No Fable on the personal account** in its current five-hour window.
- 2026-11-12 01:45 UTC (20:45 EST), the human: **the Nix replacements join the erasure pass.**
  - The launch scripts (`data/builder/run-architect.sh`, `ops/builder.sh`, ad-hoc `systemd-run`) become flake apps.
  - The user timers (`mm-diskguard`, `mm-oci-pull`, builder wake-ups) become declared units, through a home-manager or Homelab module.
  - `ops/test_style.py` and the progress cap become `nix flake check` checks.
  - The Oracle VM's move to NixOS is last, since it holds the only copy of some recordings.
- 2026-11-12 01:46 UTC (20:46 EST), the human: **kernel version 2 is maximal Lean, with OCaml for the rest, and no Rust or Python.**
  - **Lean:** the engine, its semantics, fill rules and laws, proved on the running code.
  - **OCaml:** everything Lean cannot reasonably do: data loading, I/O, orchestration.
  - **Constraint:** Fable's kernel version 2 design must keep to this. The archive reader (`ingest/archive.py`) and the frozen pilot stack are outside it until ported or retired.
- 2026-11-12 01:51 UTC (20:51 EST), the human: **in the erasure pass, tests become Nix flake checks run on Nix remote builders** (prodesk5, gmktec and prodesk7, the last with a resource cap on its Nix daemon).
  - **Goes:** `ops/shards.py`, with its duration cache and node checkouts, and the `mm-test-node` role, reduced to that cap.
  - **Stays local:** tests that need real `data/`, user namespaces or kill-the-process storage behaviour, marked as `LOCAL_ONLY` is today.
  - **Also goes, ideally:** `ops/crossmachine.py`, the campaign bit-identity tool, once nothing a recorded result relies on needs it again. The pass lists its callers first.
- 2026-11-12 02:06 UTC (21:06 EST), the human: **TAMU's weekly allowance is spent until Friday 2026-11-13 23:00 EST (2026-11-14 04:00 UTC).**
  - Study 1's sessions before then can run only on Cornell, which also carries this advisor and Fable.
  - Calibration (about 20 core-hours), the criterion's commit and G100's run on the study markets come first anyway, so the first sessions are planned for around the TAMU reset.
- 2026-11-12 02:58 UTC (21:58 EST), advisor, on study 1's build (`rearchitecture`), both reversible:
  - **`measure.scores(programs, pairs)`** takes several programs and runs one kernel process per market, so a pick and the reference share an evaluator. This follows Argon's batching note (`audit/reviews/2026-11-12-argon-web-study1-r5.md`) and departs from the plan's single-program signature.
  - **The random mirror pairs** use `sign(xs_demean(mean(volume, 168)))` times a leverage of 0.01, 0.05 or 2/12. The DSL cannot express a fixed per-coin random position. The architect accepts or amends this with Argon's open points D9-a, D9-b and D10.
- 2026-11-12 03:20 UTC (22:20 EST), the human approves the erasure list's recommendations (`erasure` `3e51401`, `audit/erasure/2026-11-12-deletion-list.md`):
  - stages 8 and 9's criteria are deleted;
  - the remote builders run our builds as an untrusted user, with this PC signing them (a leakage boundary);
  - the declared timers are a module in this repo's flake, imported by the human's dotfiles;
  - `agent-real` goes when study 1's criterion is committed, if it still has no release path.

  Phase A runs now. The tests for study 1's steps 7 to 9 are written now, in their own worktree.
- 2026-11-12 06:41 UTC (01:41 EST), builder, erasure phase A (`erasure` branch, local tags `archive/thesis` at `ab42e5e` and `archive/thesis-refreeze` at `9d8f6e2`): **`thesis/`, its three CLI commands, the `thesis` workload, `retrieval_reach` and its gate part, `ops/crossmachine.py` with its start-method test, and five stale audit files are deleted.**
  - The style check's exclusion is now the frozen identities plus the modules the recorder image loads; `gate/kernel.py`, `ingest/fallback.py` and `sandbox/canary.py` are formatted and annotated.
  - Reverse: `git show archive/thesis:<path>`.
- 2026-11-12 07:10 UTC (02:10 EST), advisor: **many of the pilot's agent sessions answered with Claude Opus 4.8, not Opus 5.5.**
  - **Found by:** study 1's step 8 test writer, then checked by the advisor from model-id fields only, in transcripts of synthetic null campaigns and the real campaign's search session.
  - **What happened:** each such session holds a `model_refusal_fallback` event ("Opus 5.5's safeguards flagged this session", category "cyber", scope "session"). After it, every assistant response is from `claude-opus-4-8`.
  - **The count:** stage 3's null campaigns v3, 9 of 20 sessions; stage 3's real campaign (`stage3-real`), its one search session; stage 4's swarm, 31 of 40 by the writer's count.
  - **What it changes:**
    - every result that names the agent's model: stages 3 and 4, and the paper's description of the pilot's agent;
    - study 1's model-id stop, which would end the study within a few markets.

    It changes no judged number: no promotion occurred, and the null bounds hold whatever model searched.
  - **Next:**
    - a qualification beside C3 and C4.5, and the paper, by Fable's paper step;
    - study 1's handling of fallback sessions, and whether to pin a model the safeguards do not flag, by Fable, before the criterion.
- 2026-11-12 15:13 UTC (10:13 EST), advisor: **the four facts architecture 5.2 asks for before CS1.1's commit** (`rearchitecture` `be96683`).
  - **Source:** the pilot's 41 agent transcripts with run records: stage 3's null and real campaigns in the mirror, and stage 4's swarm in `data/agent`. Only assistant `message.model`, system event types and `run.json` were read.
  - **Fact 1 holds:** every assistant model is `claude-opus-5-5` (757 responses) or `claude-opus-4-8` (1,041). No other id appears.
  - **Fact 2 holds:** no session has more than one fallback event, and none has a `claude-opus-5-5` response after it. 20 of 41 sessions have the event. All 20 have **zero** `claude-opus-5-5` responses before it, so every fallback session was `claude-opus-4-8` from its first response.
  - **Fact 3 fails:** in all 20 fallback sessions, `claude-opus-4-8` responses come *before* the event line. In `agent-null-3-N2-0`, three responses precede the event at line 7. The client writes the event after the retried responses, so a reader that requires the event first would call every fallback session a model change.
  - **Fact 4:** from run records, all 41 sessions finished with exit 0. None missed every designed end, with or without a fallback.
  - **Consequence:** the reader of ids goes back to the architect, as 5.2 requires. These facts suggest a session is either all `claude-opus-5-5` or all `claude-opus-4-8`, with the event anywhere in the session.
- 2026-11-12 15:23 UTC (10:23 EST), advisor: **correction to the four facts above.** The scan missed the swarm's transcripts, which sit at `*/swarm/A*/transcript.jsonl`.
  - **Over every pilot transcript in the mirror and `data/agent`:** 169 sessions (128 swarm, 20 stage 3 null v2, 20 null v3, 1 real), of which 109 have a fallback event (89 swarm, 10, 9 and 1).
  - **Ids:** `claude-opus-5-5` 3,606 responses, `claude-opus-4-8` 7,034, no other.
  - **Fact 2 holds:** at most one event, and no 5.5 response after it.
  - **Fact 3 fails** in all 109 fallback sessions.
  - **"One id throughout" is not quite true:** 3 sessions (`swarm-null-2-N2-4` A1, `swarm-null-2-N2-7` A2, `swarm-null-N2-1` A1) have one `claude-opus-5-5` response before switching.
  - **Effect on the rule:** Fable's reader of ids (`rearchitecture` `afb73dd`) already counts mixed sessions as the agent and reports the rate by set of ids, so it stands. Its text's counts ("41 sessions", "none was answered by both") are corrected in its next revision.
- 2026-11-12 15:29 UTC (10:29 EST), advisor: **the client's own id, `NOTICE`, owed before study 1's manifest** (architecture 5.2, `rearchitecture` `afb73dd`). It is `<synthetic>`.
  - **How it was found:** the frozen client (Claude Code 2.1.304, the dev shell's, the build `harness_hash` names) ran `claude -p --model claude-opus-5-5` with `ANTHROPIC_BASE_URL=http://127.0.0.1:9`, an address that refuses connections, so no request reached Anthropic.
  - **What it wrote:** after its retries, one assistant line with `message.model` = `<synthetic>`, marked `isApiErrorMessage: true` in its transcript, and a result line with `is_error: true`. Only ids and line types were read.
- 2026-11-12 15:43 UTC (10:43 EST), builder, erasure items 6, 10, 11 and 12 (`erasure` branch): **tests are flake checks with a `local` marker; the launchers are `ops/session.sh` behind `apps.session` and `apps.heavy`; the timers are `ops/units.nix`, exported as `homeManagerModules.default`, not installed; stages 8 and 9 are deleted from `audit/criteria.md`** (the human's approval, 2026-11-12 03:20 UTC (2026-11-11 22:20 EST)).
  - **Departure from the plan:** the Lean differential (`reference/tests/test_lean_differential.py`, both tests) is marked `local`, not run in the `reference` check: a Lake-built binary needs the host's dynamic loader, which the Nix sandbox lacks.
  - **Reverse:** `git revert`; the frozen criteria text is at `ab42e5e:audit/criteria.md`.
- 2026-11-12 15:47 UTC (10:47 EST), the human: **Lean builds staying local is a big drawback, one of the main sources of drag.** The erasure pass left the Lean differential local, because a Lake-built binary needs the host's dynamic loader, which the Nix sandbox lacks. Lean is to be built inside Nix, so that its proofs and differential run as flake checks on the remote builders. This is the next infrastructure item, and the advisor plans it on the human's word to continue.
- 2026-11-12 16:04 UTC (11:04 EST), advisor: **Lean builds through Nix** (merged `768bb4d`, the human's direction of 2026-11-12):
  - `packages.refmm` builds `reference/lean` offline with Lake and is patched to Nix's loader. `checks.lean-proofs` type-checks every theorem; a scratch false lemma made it fail.
  - The Lean differential now runs in the `reference` check (6 passed).
  - **The frozen funding blob** is a fixed-output input (`requireFile`, sha256 `d07162b8…5c39`): the calibration input over `[W_START, HOLDOUT_START)`, before 2026-04-03, from Hyperliquid's `fundingHistory`. It holds no holdout or forward-window data. Each builder registers it once with `nix-store --add-fixed sha256` on a copy of the file.
  - `flake.lock` and `claude-code`'s store path are unchanged.
  - **One second path remains,** in `ops/shards.py`'s `LOCAL_ONLY`, and it goes with phase D.
- 2026-11-13 03:06 UTC (22:06 EST), the human:
  - **Approves H8:** study 1's subject is the stage 3 harness as served, Opus 5.5 or its fallback Opus 4.8, rather than a fork pinned to one model.
  - **Approves the commit of CS1.1** (`criteria: study 1`, `10fedc5`), with definitions at `rearchitecture` `ce7ff38`.
  - **Next:** the steps 7 to 9 tests for the converged plan, the builds, calibration, G100 on the study markets, then the first sessions.
- 2026-11-14 00:34 UTC (19:34 EST), the human, on Fable's kernel version 2 questions (`data/builder/architect-kernel-v2-report-1.md`):
  - **Version 2 is a clean-room reimplementation from first principles,** owing nothing to existing code: it implements the current `reference/SEMANTICS.md`, not a byte-for-byte port of `mm`. This supersedes the order of 2026-11-04 to port first.
  - **The trades bucket** (`s3://hl-mainnet-node-data`) may be certified and read if Fable finds it useful, within the $20 archive approval of 2026-10-26 ($17.54 left).
  - **Study 2's tested account** (dollar-neutral or unhedged): the human cannot judge it. The advisor adopts Fable's lean, dollar-neutral, as the design under review: the unhedged series is reported descriptively. Argon attacks it in the next round. Reverse by choosing unhedged before study 2's criterion is committed.
  - **Forward data:** add recorders for everything study 2 or kernel version 2 could need.
- 2026-11-14 00:45 UTC (19:45 EST), advisor, on the human's "recorders for anything we could possibly need" and "tokenized stocks, commodities and indices":
  - **A websocket recorder,** `recorder/RECORDER.md`: `trades` and full `l2Book` for every listed perp on every dex (the main dex's 179 and the builder-deployed dexes' 171 on 2026-11-14: stocks, commodities, indices, currencies, rates), one `allDexsAssetCtxs`, and hourly listings. Spot waits for a second IP (phase 2, the Oracle VM). It runs beside `hl`, which stays until the two agree for 30 days.
  - **The certificate** `[hyperliquid]` gains the websocket, same host and documentation, under the existing operator decision; its limits are quoted.
  - **The project's OCaml is Jane Street's stack** (`core`, `async`, `async_ssl`, `async_websocket`, `ppx_expect`, `base_quickcheck`, v0.17 in the pinned nixpkgs). It is the only TLS websocket client there that is one maintained, integrated library. One stack, so the recorder and kernel version 2's OCaml do not mix Async with Eio or Lwt. Reverse before kernel version 2's OCaml is built.
- 2026-11-14 02:15 UTC (21:15 EST), the human: **the websocket recorder starts with one copy,** the PVC `ws` on prodesk7 (300Gi requested), not mirrored, until a disk with room exists. The advisor also freed this PC's disk (32 GB free to 143 GB): Nix's garbage, project scratch caches, three merged study 1 worktrees and `data/tmp`. Judged campaign ledgers, the archive and recordings were kept. The frozen funding blob, which the collection removed from the local store, was re-added from `/srv/moneymachine/inputs` and is now held by a GC root (`data/.gcroot-funding`).
- 2026-11-14 02:15 UTC (21:15 EST), advisor: **pod commands are full argv** in `ops/live.py`, so a workload can run a program that is not Python's `cli` (`mmrec`).
- 2026-11-14 05:07 UTC (00:07 EST), advisor: **the recorder writes one zstd stream per run and hour, flushed each second,** instead of a zstd frame per second appended to one file per hour. Measured on hour 04 UTC: 73 MB against 161 MB, with the same crash bound; a stream cut by a crash can't be appended to, so each run has its own files. Also from that hour: a handshake failure killed the process (now a connection's `error`), `check` missed the gaps of a killed run, and it needed 3.6 GB (both now specified). `recorder/RECORDER.md`; reversible by the next spec change, and files already written stay readable.
- 2026-11-14 14:59 UTC (09:59 EST), the human, on Fable's four questions (`data/builder/architect-kernel-v2-report-2.md`):
  1. **Whether "earned" (`W`) may be study 2's claim:** the human cannot judge it, and asks for whatever is most informative. Round 2's reviewers give their view, then Fable decides.
  2. **Leverage above 1 in the judged account, if a certificate quotes the venue's rule that an account cannot owe:** yes.
  3. **`mm` (version 1):** deleted, not kept as the pilot's instrument; a git tag keeps it for the archive. The advisor: study 1 runs on the frozen `mm`, so the deletion follows study 1's last judged run, and the pilot's judged results stay reproducible from the tag. Round 2 is asked whether version 2 should then run a market of bars alone. To reverse: the tag restores `mm`.
  4. **Whether to run a forward test expected to end "not confirmed":** the human is not sure. Round 2's reviewers give their view, then Fable decides.
- 2026-11-14 14:59 UTC (09:59 EST), advisor: **kernel version 2's round 2 goes to Argon and GPT side by side.** The human asked for Argon. Fable's ledger and `CLAUDE.md` ask for another model than round 1's, and GPT has not seen kernel version 2. The two run on separate services, so running both costs no time, and Fable answers both in one session.
- 2026-11-14 20:29 UTC (15:29 EST), the human, on two of the three choices in `architecture.md` 6.8 (`rearchitecture` `f2f7c45`): **replenishment (V10) is accepted as a named assumption** in both of study 2's claims ("assuming our orders move nobody"), with the count of takes as a diagnostic only, as Fable recommends. **Disk for two years: deferred**; the human decides later (the 300 GiB volume is full about 2027-05-20). The reading of rung 2 ("outgrew" or other) is still open.
- 2026-11-14 20:29 UTC (15:29 EST), the human: **rung 2 of study 2 claims "outgrew"**: the test ledger outgrew every constant mix of its coins at every price event, never "timed", with its limit said beside every use and the guard measured before the freeze (Fable's recommendation, `architecture.md` 6.8). This settles the reading left open in the entry above.
- 2026-11-14 20:52 UTC (15:52 EST), advisor: **the commit check's paired-time rule leaves out `audit/reviews/`,** which holds outside reviewers' text verbatim and is never edited; Argon's round 5 quotes hypothetical UTC times. The rule still covers every line the project writes in `PROGRESS.md` and the rest of `audit/`. To reverse: drop the `:!audit/reviews` pathspecs in `ops/test_commitcheck.py`.
- 2026-11-15 03:07 UTC (22:07 EST), the human: **stale branches removed.** `study1-measure`, `study1-calib` and `study1-runner` (all merged into `study1-build`) are deleted; `stage7` and `claude/lean-l1-kernel-defects-h273e5` (parked, superseded by kernel version 2) are deleted after tags `archive/stage7` (`30db80e`) and `archive/lean-l1-kernel-defects` (`964956c`). To reverse: push a branch from the tag.
- 2026-11-15 09:31 UTC (04:31 EST), advisor: **study 2's vault, its responses before the forward window stored with a hash** (ledger after round 2, owed by the advisor). `userFillsByTime` and `userFunding` for `0x53375ca9a649f337d83d0834fec0db97640a2a06`, `startTime` 0 to `endTime` 1793491199999 (2026-10-31 23:59:59.999 UTC), fetched 2026-11-15 09:20 to 09:30 UTC (04:20 to 04:30 EST) through the certified info API at about 120 weight a minute beside the recorder. Raw pages in `data/study2/vault/` (`fills-000` to `002`, `funding-000` to `002`), with the script `pull.sh` and `pull.log`. Each page was checked to hold no row at or after 2026-11-01 before it was kept (none did); only counts and times were printed, no price.
  - **Fills:** 5,808 rows, 5,806 unique `tid` (pages overlap at their boundary millisecond), 17 coins, the first 2026-04-03 23:24 UTC (18:24 EST): the same count as the 2026-11-11 read. The API keeps a user's 10,000 latest fills, so these drop out of it as the vault trades; this copy is the lasting one.
  - **Funding:** 1,132 rows, 1,121 unique by time and coin, all of type `funding`.
  - **Hashes:** `SHA256SUMS` has sha256 `120e6a61317fb9a18d07dde0814eae07d5e784a010cf1459b1d055b52b57d60a`; fills `5928711023018d39…`, `514d6ebb4f79bd24…`, `33fcff4f68d8cef6…`; funding `088316eaa105591e…`, `117793e2d63750d5…`, `ee0c35345b3784fa…`.
  - **Reverse:** delete the directory; the responses can be fetched again only while the fills stay within the API's 10,000.
- 2026-11-15 09:38 UTC (04:38 EST), the architect, logged by the advisor: **study 1's calibration: the 24-hour projection limit is removed; the projection is printed and stops nothing.** The 24 hours were never derived, and a run that keeps every trial and leaves no market loses nothing by running (plan, "The projection is not a wall"; ledger A113). Fable, `rearchitecture` `df55e51`, cherry-picked to `study1-wall`. No trial, strength, constant or report changes, so nothing CS1.1 names. Reverse by restoring `projection_ok`.
- 2026-11-15 19:25 UTC (14:25 EST), the human, on Fable's O8 (`data/builder/architect-s2-criteria-report-1.md`; ledger after round 1 on study 2's criteria): **study 2's "worth 20" values the ledger's coins at the lesser of the latest bid and the price, for the two comparisons only**, as Fable recommends. Why: Argon's construction A passes CS2.1 at a mid that one ask pulled up at a midnight, worth 1 at the bid; valued at the bid the wealth is never above `W`, so the 5% holds, at a cost of about half a spread. It changes the converged test ledger (K1's wealth, A12's marks, a bid in the report's coin rows), so it takes a Fable design round and a confirming read before `criteria: study 2`. Reverse: a later decision of the human's, before that commit.
- 2026-11-15 19:26 UTC (14:26 EST), advisor: **O6 closed: the venue's price grid is certified** (`venue/sources.toml`, Hyperliquid's description, quoted from the documented page "Tick and lot size", read in the same minute): at most 5 significant figures; at most `6 − szDecimals` decimals for perps (`8 − szDecimals` for spot); integer prices always allowed whatever their figures. This is Fable's first branch: a price is on the grid when it is a whole multiple of `10^−decimals` and has at most 5 significant figures or is a whole number. Not entered in `venue/hyperliquid/rules.json`, which the frozen kernel hashes and study 1's markets read while calibration runs; kernel version 2 cites the certificate. Reverse: a later reading of the page.
- 2026-11-16 01:16 UTC (20:16 EST), the human, on GPT's R4 (`audit/reviews/2026-11-15-gpt-study2-criteria-r2.md`): **CS2.2 judges the ledger's wealth at prices, not at the bid.** The bid valuation stays in the two rungs' comparisons only, as decided at 19:25 UTC (14:25 EST); Fable's D80 extension to CS2.2 is not ratified. The bootstrap still forecasts the bid-based rungs. Reverse: a later decision of the human's, before `criteria: study 2`.
- 2026-11-16 01:16 UTC (20:16 EST), advisor: **study 1's kernel binary restored.** A test run in the worktree `../mm-s1-shares`, with `CARGO_TARGET_DIR` pointed at the main checkout's `kernel/target`, rebuilt `mm` there from the worktree's path at 19:52 UTC (14:52 EST); the kernel embeds its build path, so its hash moved from `e6df2244…` to `0c1ea3ed…`, and a relink from the main checkout gave a third (`3a732069…`): the build is not reproducible across paths. `cal-3`'s carry refused it, as built to. The bytes of `e6df2244…` were copied back from `/srv/moneymachine/inputs/`, the hash every `cal-` run records; no trial ran on another kernel. Worktree test runs now use their own `CARGO_TARGET_DIR`. To reverse: nothing to reverse.
- 2026-11-16 01:35 UTC (20:35 EST), the human, on Fable's O9 (`data/builder/architect-s2-criteria-report-2.md`; GPT's R5): **the Holdout rule stays as written.** Integrity inspection of protected recordings (status, sizes, hashes, gaps) stays open to those on unfrozen work; study 2's freeze reads nothing of the vault's fills or public record from 2026-11-01 on, as Fable wrote into architecture 6.5 and brief 4 step 6. Why: every judged day of study 2 follows its registration. Reverse: a later decision of the human's.
- 2026-11-16 03:10 UTC (22:10 EST), advisor: **kernel version 2's historical coin rules are today's `meta`, witnessed by the vault's fills** (fact pack question 6; kernel V3). `venue/hyperliquid/meta-2026-11-16.json` (sha256 `2562940bd8512af5…`) is the certified info API's `meta`, fetched in the same minute; `rules.json` (the pilot's 12 coins, hashed by the frozen kernel) is untouched. Under it every one of the vault's 5,806 fills before 2026-11-01 has a size in whole lots and a price on the certified grid (counts only, no price printed), so no rule change between April and the fetch is visible to a trade, as V3 assumes. Also found by step 2's layer 1: within one millisecond the venue's order is the API response's (`startPosition` chains with 0 breaks in page order, 386 in `tid` order), so the replay sorts stably by time. Reverse: a dated copy of `meta` from before 2026-11-01, if one is found.
- 2026-11-16 03:36 UTC (22:36 EST), advisor: **layer 1's wall adopted as Fable settled it** (`rearchitecture` `01ed1b8`, `c4280f1`, `fd0f7ad`; report `data/builder/architect-layer1-report-1.md`). The venue prints its fee and `closedPnl` as whole numbers cut by a double product (0 differences in 5,806 fees and 2,508 closes); the ledger stays exact and its laws stand; layer 1's test ties the venue's two printed figures to the ledger instead of finding a rounding mode (D96 to D101; V19, V20). O10 (the ledger does not pay the venue's cut fee) adopted as Fable recommends. O11 closed: the venue's page quoted in `venue/sources.toml` ("Entry price and closed profit"); its `closedPnl` formula includes the fee, the record does not, and the record is followed. O12 checked: `userFunding` returns one daily row per coin (`nSamples`) even for a one-day range, and nothing for a three-hour one, so October's payments are not available hour by hour; back to the architect. Not a review round: no design changed. Reverse: a later decision.
- 2026-11-16 04:54 UTC (23:54 EST), advisor: **`s3://hl-mainnet-node-data` certified for study 2's trade prints** (`venue/sources.toml`, `[[hyperliquid-archive.terms]]` host `s3://hl-mainnet-node-data`), on the human's decision of 2026-10-26 ("Hyperliquid's requester-pays archives, listed and reported before any download", written the day the survey listed this bucket) and of 2026-11-11. Reviewed: GPT reads the decision as covering it (`~/.cache/mm-gpt/trades-terms/review.md`); a fresh Claude session read it as the one bucket certified and asked for a new human decision; the advisor takes GPT's reading, since the decision names requester-pays archives, not a bucket. Scope: trade prefixes only, the 17 coins, 2026-04-03 to 10-31, research replay; never `explorer_blocks`, `replica_cmds` or `misc_events_by_block`. **Listed before any download:** `node_trades` ends 2025-06-21 and `node_fills` 2025-07-27, so only `node_fills_by_block` covers the window: 212 days, 5,088 hourly files, none missing, 181.5 GB, about $16.34 of transfer ($0.002 of requests) against about $17.54 left; sizes in `data/hl-archive/node_fills_by_block-sizes-2026-11-16.json`. Fable's plan reads the slow period first and stops at $12, about three quarters of the window. Nothing is downloaded until the architect confirms fills by block in place of `node_trades`. Reverse: remove the certificate entry.
- 2026-11-16 06:11 UTC (01:11 EST), advisor: **study 2's hourly funding rates stored with a hash** (O12, owed by the advisor; brief 3's recorder table). `fundingHistory` for the vault's 17 coins over [2026-04-03, 2026-11-01), through the certified info API, paced beside the recorder: 187 raw pages, 86496 rows, none at or after 2026-11-01 (each page checked before it was kept), in `data/study2/funding-history/` with `pull.sh` and `pull.log`; `SHA256SUMS` has sha256 `107618172a2bdcf253524e5baa54eff4a05f2af470ef37b21e2b43fee13921b7`. Only counts and times were printed. Reverse: delete the directory; the rates can be fetched again.
- 2026-11-16 06:51 UTC (01:51 EST), advisor: **the vault collector runs** (`recorder/VAULT.md`, owed by the advisor since kernel version 2's round 2; brief 3's recorder table). `mmvault`, tests by one Sonnet session, built by another (`388c067`), 20 of 20 test lines and the recorder's suite passing; three choices of the builder's adopted and written into VAULT.md (no `endTime` on `userFunding`; a run stops at its first failed pull, the next hour retries; identities rebuilt from the stored files each run). Deployed as CronJob `vault` in `moneymachine-live`, hourly at :07, on the `ws` volume, image `sha256:4e5a5ed6…` (`bacab28`); the `ws` StatefulSet was not touched. A first run by hand completed (exit 0: every pull complete). Its stored responses are in the forward window: integrity only. The image was built locally, since a locally built path lacked a signature the remote builders trust. Reverse: delete the CronJob; the stored files stay.
- 2026-11-16 08:33 UTC (03:33 EST), advisor, on Fable's H14 (`data/builder/architect-layer1-funding-report-2.md`; `rearchitecture` `1dd7a0c` to `224f95e`): **study 2's trade prints are read for all 212 days**, 2026-04-03 to 10-31, `node_fills_by_block` (a print is a pair of fills by block, V22), newest day first, about $16.34 of transfer within the human's approved $20 (2026-10-26; about $17.54 left). H11's 12 USD was the architect's reading rule inside that budget, not the human's cap, so this spends nothing beyond an approved budget; Fable recommends it because CS2.2 and the bootstrap were sized on 212 days. The downloader (`data/hl-archive/fills_by_block/pull.py`) counts every byte fetched, failed transfers included, and stops before $16.40; it keeps only the 17 coins' fill events, verbatim, records each raw file's sha256 and size in `done.tsv`, and drops unread anything stamped from 2026-11-01. One hour (20261031/0, 36.9 MB) was fetched to learn the format. Also adopted from that report: D107 to D116 (GPT's five findings answered; the trades source; B5's wall with twins under law X3). Reverse: stop the unit; the files stay.
- 2026-11-16 09:17 UTC (04:17 EST), advisor: **V22 as revised is adopted** (Fable `rearchitecture` `77389af`, report `data/builder/architect-v22-report-1.md`; D117 to D124): the vault witness is equality of its rows in every field, a print's time is its block's, a match is its coin and its two orders checked over all days read. GPT's two findings conceded and fixed; the repeat review went to another model as `CLAUDE.md` asks, and Argon accepts it (`audit/reviews/2026-11-16-argon-cli-kernel-v2-v22.md`, three notes, none a design change). **O17 done:** the trades download was stopped between files at 09:09 UTC (04:09 EST) and restarted recording each raw file's block count, first and last block number and count of steps other than one (`done.tsv`, from 20261023 hour 6); the 190 hours fetched before lack them and are re-fetched at the end if the approved $20 allows (about $0.60). Reverse: a later decision.
- 2026-11-16 10:01 UTC (05:01 EST), advisor: **B5's twins are on hold, and their statement and speed test are parked on branch `b5-pending`.** The profile the architect's answer required (`kernel2-build` `85b727d`; `/home/kevin/.cache/mm-k2-tmp/profile/`) puts `readBits` and `onGrid` at about 84% of BTC's day, under the nine tenths the twins need: free twins give about 6 times against the 9.7 the wall asks. GPT's X3 statement named twins that do not exist, which failed the whole Lean build, not only the proofs check; so X3, its requirement in `engine-proofs.sh` and the 150 s suite-day test were moved off `kernel2-build` (all four checks pass again) and wait on the architect's B5 brief (`data/builder/architect-b5-part1.txt`, Fable at 13:12 UTC (08:12 EST) on personal). V22's code change is in (`2087dfa`). Reverse: merge `b5-pending`.
- 2026-11-16 11:20 UTC (06:20 EST), advisor: **the Lean reference's streams on the frozen C6.4 corpus are stored under a hash** (owed before `mm` is deleted; kernel version 2's B4, brief 3 step 4 test 1). `refmm` (sha256 `e6a8bdc758db708d…`, built after C6.4's freeze; `reference/lean` last touched by `9425093`) on all 1,040 items of each of N1, N2 and N3, the markets rebuilt from seed 20261022 and equal to the frozen `store_sha256` values (the driver aborts otherwise); each market's `mk.json` from `mmdump` stored too, since `mmdump` leaves with `mm`. `data/stage6/c64-reference/`: outputs zstd-compressed (25.3 GB), `SHA256SUMS` (sha256 `1d5456ed24b78ba99c13f935c69b1b99fada0211d356a2ec54e75681881229d3`), `raw-sha256.json`, `manifest.json` (its `repo_head_at_run` is the head at finishing, not at the run). Five items rerun on all three markets give 30 of 30 raw hashes equal. B4 compares kernel version 2 with this `refmm`, the Lean reference, by design. Reverse: delete the directory; it can be rebuilt while `refmm` and `mmdump` exist.
- 2026-11-16 12:39 UTC (07:39 EST), advisor, on step 4's builder questions (kernel version 2, brief 3 step 4; work on `kernel2-step4-wip` `536cc6c`, not yet one commit: L1a unproved): **(1)** N1's statement does not elaborate (`∀ i t t'`, "Type of t' is not known"): the builder may not edit a statement, so its writer, GPT, adds the binders' types, nothing else. **(2)** R's row `if(not c, a, b) ↔ if(c, b, a)` is built forward only (twelve rows, `Rule.corr` the identity): accepted, since the reverse's value preservation is the forward law read on its image and no step applies the reverse; the inserting direction costs about 700 lines of proof for no outcome. Reverse: add it with its proof. **(3)** exact expressions and slots refused until step 5, as the brief assigns. **(4)** the builder's readings accepted: every market input undefined before a coin's first quote or trade (test 3); the window-bound sum counts interned nodes; header source names follow the name rule, are unique and are no input's; `TickRecord.view` holds the coin's in-view flag, the staleness mark and the exact inputs read. **(5)** B4's full run on one core (about 100 h for 3 × 1,040 items, on a binary older than two refactors) stopped; the advisor runs it sharded on the final build. A restructuring of the machine for L1a goes to the architect as a wall.
- 2026-11-16 14:12 UTC (09:12 EST), advisor: **B5's wall and step 4's L1a settled as the architect derived them, after GPT's read** (`rearchitecture` `e5b8d3f`, report `data/builder/architect-b5-report-1.md`, D125 to D130; review `audit/reviews/2026-11-16-gpt-kernel-v2-b5-l1a.md`; ledger after it on `rearchitecture`).
  - **The wall:** each kind of run gets its own rates, under a choice of one day per run with admission at most half of it. GPT holds that a choice, not derived. It is in no criterion, and no judged number reads a time. The forward record's strings must reach 45,000 quotes a second; the archive's doubles 5,300, so 12 hours for the window. The archive's wall moves from 4 and 8 hours to 12 and 24, with O23 its one cost.
  - **The machine keeps what it reads:** each number is read once, at admission, as an integer at its scale. X3 is now two equalities, `readBits = readBitsFast` and `onGridAt` against `onGrid`.
  - **L1a:** proved as its statement stands, by its second premise. The view holds what admission read and has no rules of its own. The builder's two options are refused.
  - **GPT:** found no counterexample and accepted D126 to D129. Its two test gaps go to the test writer: a listing after a pending quote and known after `τ`, and the first of several faults.
  - **Built in D130's order** on `kernel2-step4-wip`: X3's statement, the machine, L1a, the twin, then the measurement.
  - **Reverse:** the earlier answer, D115 and D116, at `rearchitecture` `5dacf19`.
- 2026-11-16 16:45 UTC (11:45 EST), advisor: **study 1's bug hunt: all eight findings confirmed by their failing tests, fixed before G100 and the sessions** (`audit/reviews/2026-11-16-gpt-hunt-study1.md`, tests beside it; `study1-build` `f125937`).
  - **Findings:** the hunt was GPT's, from a clean worktree. Ranked by GPT:
    1. A killed session can count an unserved model's pick as the agent's.
    2. Two concurrent restarts count one market twice.
    3. `venue/hyperliquid/execution.json` is in no frozen identity.
    4. `kernel/DSL.md` is in no frozen identity.
    5. `--end` can discard a session that already kept a pick.
    6. A torn result line blocks every restart.
    7. Calibration merges are not crash-safe.
    8. A torn daemon-log line blocks judging an intact ledger.
  - **The advisor's addition:** a carried run also read the source's already-merged shares. `cal-3`'s log holds 1,600 byte-identical copies of `cal-2`'s strength-0.01 lines. `parse` keys by (strength, market) and every rate reads by market id, so no number changed.
  - **The running calibration is not affected:** its log ends on a whole line, and nothing was killed mid-merge. Its result stands.
  - **How they are fixed:** each by its cause, from its test, by one builder on `study1-build`.
  - **Constraints on the fix:**
    - No file `harness_hash` covers may change: the frozen harness stays. Finding 1 is fixed in the runner's judging, not in `sandbox/session.py`.
    - Findings 3 and 4 enter the manifest, which is not yet committed.
  - **What waits on the fix:** G100 and the first session.
  - **Reverse:** revert the fix commits.
- 2026-11-16 16:57 UTC (11:57 EST), advisor: **the paper's revision 9 (`audit/program/paper-changes.md` applied) is on `rearchitecture`** (`db71582`, `43e5998`; builder report `data/builder/builder-paper-r4-report.md`).
  - **What the builder applied:** the list as written, except items later decisions superseded, each named in its report. Study 1 states 57 pairs and 39 of 57; study 2 the long-only ladder with its two rungs; kernel version 2 Lean and OCaml.
  - **The advisor's checks:** the four citations the builder left unchecked (Kelly 1956, Shafer 2021, McLean and Pontiff 2016, Hou, Xue and Zhang 2020) are correct. `gate/NULLS.md`'s new kurtosis, 9 − 12λ²(1 − λ²) before truncation, is correct for unit-variance t₅ draws.
  - **Test failures, not the paper's:** `engine-proofs` fails on `rearchitecture` because step 4's statements wait for its build. Several checks did not build because a remote builder rejected an unsigned store path. `criteria` and `progress-cap` pass.
  - **Reverse:** revert the two commits.
- 2026-11-16 18:10 UTC (13:10 EST), advisor: **study 1's hunt fixes accepted, merged into `study1-build` when calibration ends** (branch `s1-hunt-fixes`, `7f26508` to `952296f`, pushed; report `data/builder/builder-s1-hunt-fixes-report.md`).
  - **Tests:** the nine tests pass unedited but for formatting and annotations. `nix run .#test` passes every flake check. Its two local failures are environmental. The sandbox test needs `TMPDIR=/tmp`, the nested-nix path limit, and passes with it. The differential test needs `data/store`, absent from worktrees, and passes in the main checkout, where the frozen kernel still hashes `e6df2244…`. No file `harness_hash` covers changed.
  - **The advisor's read:**
    - The runner counts a session whose served model cannot be established after evaluating as a miss. That is conservative for CS1.1.
    - The merge cuts back to whole lines, deduplicates and fsyncs before any rename. A carry is staged and renamed whole.
    - The manifest's `read_path` adds only tracked files (13). The `data/` names in judged code are directories, so the manifest is the same on every checkout.
    - Finding 5: a session launched before `--end` is judged and counts, since a started market is never lost or rerun.
  - **Why the merge waits:** calibration runs from `../mm-s1-build` on `study1-build` at `f125937`. Its rounds import `ops/jobs.py` from that tree, and its record names that commit. G100 needs the fixes, and it comes after calibration.
  - **Reverse:** do not merge, or revert the merge.
- 2026-11-16 20:27 UTC (15:27 EST), advisor: **study 2's trade prints are complete for 2026-04-03 to 10-31, and the block stream is continuous** (`data/hl-archive/fills_by_block/`; decisions 2026-11-16 08:33 UTC, 03:33 EST).
  - **The download:** all 212 days × 24 hours, 5,088 files, 181.5 GB raw. No hour is missing or repeated. 506,830,274 fill events of the 17 coins are kept verbatim (24 GB). None was stamped at or after 2026-11-01.
  - **O17's counts:** the 190 hours fetched before the counts existed (2026-10-24 to 10-31) were fetched again by `o17_refetch.py`. Each raw file's sha256 equalled the recorded one, and no kept file changed. Every hour now has its counts.
    - The window holds 260,517,758 blocks, numbered 944,031,300 to 1,204,549,057, exactly last − first + 1.
    - There is no step within any hour and none across any hour's boundary.
    - `done.tsv` has sha256 `8c6ffa6d860ef614…`.
  - **Spend:** the downloader's meter reads $17.10 ($16.34 and $0.76). With the archive's earlier transfer, that is within the human's $20 of 2026-10-26.
  - **Reverse:** delete the directory. The files can be fetched again at about $17.
- 2026-11-16 20:41 UTC (15:41 EST), advisor: **step 3's item 2 (the machine keeps what it reads) checked by reading `Machine.lean`, as brief 3 asks, since no test sees that a number is read once** (`kernel2-step4-wip` `7ee5eb6`, as of `0515b91`).
  - **Admission:** `admit` returns the first fault or a `Reading`. That is every number as the integer `readBits` or `putPlaced` gave at its field's scale, a size beside the `szDecimals` it was read at, and of a quote only its best levels.
  - **The checks are of integers:** above zero, strictly best first, not crossed (`ask ≤ bid` rejects), and on the grid by `onGridAt` at scale 8.
  - **`applyPayload` reads nothing.** `readRat`, `crossed`, `midOf`, `levelRats` and every `getD` of a reading are gone from `Machine.lean`. A `Rat` is made only for the mid and the coin's price, a row, and the view, and the view's only when a program is present (`withPending`).
  - **Fault codes and order are as before** for every kind of event, compared with `09e2e86`. Two textual differences evaluate alike. A funding event still checks rate, oracle, hour, lateness, repeat, then lag. An empty quote side is one check written as two patterns.
- 2026-11-16 21:06 UTC (16:06 EST), the human: **the architect after Fable is a fresh Claude Opus 5.5 session at maximum reasoning, reviewed adversarially by GPT and Argon.** Access to Claude Fable on the Pro accounts ends tonight.
  - **Fable's last session:** "architect: the last pass" (`373c0944`, personal account, TAMU if needed; brief `data/builder/architect-last-pass.txt`). It pre-answers the walls a builder can foresee in brief 3's steps 5 to 10 and in brief 4, and closes O21 to O23 where it can. It leaves a one-page handover in the ledger.
  - **`CLAUDE.md` Orchestration** names the architect's role, never the advisor's own session.
  - **The launcher's `architect` default moves to Opus** once that session ends.
  - **Reverse:** a later decision of the human's.
- 2026-11-16 21:57 UTC (16:57 EST), advisor: **the architect's last pass is not accepted; its findings go to the first Opus architect** (reviews `audit/reviews/2026-11-16-argon-cli-last-pass-part1.md` and `2026-11-16-gpt-last-pass-part2.md`; last pass `rearchitecture` `b3480e0` to `59ff545`).
  - **Argon's part 1:** design defects in step 5's `offer` and the laws it rests on, which would stop steps 5 to 7.
    - The cycle ends mid-walk when an order flips the position.
    - A `reduce_only` cut to zero lots meets `Ledger.step`'s `E_FILL`.
    - Test 8 sets the order of admission itself.
    - R1 holds at step 5 and fails at step 6, and X1 is false over arbitrary `NumOps`.
    - L1 is false after a rejection past `t`.
    - L2's units half cannot be proved.
  - **GPT's part 2, in Argon's place after its quota ran out:**
    - One adverse mark is not conservative across a tier's boundary.
    - D159's freeze leaves result-moving transformations outside every identity.
    - O25 misses holes met while flat. They can bias CS2.2's variance and the bootstrap's choice of `φ` and `d`.
    - The daily `stale` and `open` columns cannot show overlap.
    - The stale exemption can leave fidelity's hardest fills unchecked.
  - **Built defects the advisor confirmed:**
    - `parseAliases` discards `aliases.sources`. It fails closed.
    - `Program.redirect` ignores slots, which first matters at step 5.
    - `identity/gen.ml` does not hash `kernel2/ocaml/archive`. That one is routed as a failing test and a fix.
  - **Next:** the architect (Opus 5.5 at maximum effort, personal account, brief `data/builder/architect-last-pass-r1.txt`) answers every finding at its cause. Step 5's build waits for it, and so do its laws' read by another model. Argon's own part 2 is queued for its reset (about 2026-11-20 22:40 UTC, 17:40 EST) only if the answers change the design.
- 2026-11-16 22:35 UTC (17:35 EST), advisor: **the first Opus architect's round 1 answers every finding on the last pass** (`rearchitecture` `177428d` to `c8449eb`, pushed; report `data/builder/architect-last-pass-r1-report.md`; ledger D161 to D173).
  - **All findings conceded.** The design changes in five places:
    - One fill per order per event (D161, D163).
    - `reduce_only` lives in the remainder (D162).
    - L1 is restated over two completing runs that differ only in the horizon's end (D167).
    - The registered build hashes every source compiled into what a judged run executes, readers and `study2` included (D171).
    - The replay is read as it stands, holes included, decided before any replay (D172).
  - **O25 is closed and H15 withdrawn.** No answer needs the human. CS2.1 to CS2.3 are read as committed.
  - **The next read is GPT's** (Argon is out until about 2026-11-20 22:40 UTC, 17:40 EST), starting with D161, D163, D162, D167 and D171.
  - **What waits on that read:** the test writer's changes to `kernel2-step5` `b1689bc`, and then step 5's build.
  - **The architect's note for the human:** from the freeze, a defect found in `study2` or in `mm2`'s readers ends study 2, as one in the engine does. The bug hunt before the freeze covers all three.
- 2026-11-16 23:14 UTC (18:14 EST), the human: **the paper is a free-standing work, to read like a conference or journal paper.**
  - **What it leaves out:** references to repository files, internal labels (criterion, decision and finding ids), and cluster operations.
  - **Findings:** synthesized as an argument, never a regurgitation of `audit/`.
  - **Measured today:** the paper has 93 `\record{}` citations of files and about 108 internal ids, and its sections follow the project's design documents.
  - **`CLAUDE.md`, "Where information lives":** says so. `docs/findings.md` becomes the only bridge between the paper's sections and the audit record.
  - **The revision:**
    - The architect sets the argument and structure.
    - An Opus session writes the prose, which matters more here than in code.
    - GPT referees it as a venue's reviewer would.
    - It is scheduled after the kernel's review round converges, so it does not compete with that round for the account.
- 2026-11-16 23:27 UTC (18:27 EST), advisor: **the architect's round 2 answers GPT's four points** (`rearchitecture` `635f748` to `d7a9ba2`, pushed; report `data/builder/architect-last-pass-r2-report.md`; ledger D174 to D179).
  - **The cash grid (D174):** deleted, not repaired. The ledger is exact on no fixed grid, and the bootstrap reports its largest factor's size.
  - **The prefix (D175, D176):**
    - A replay reads the earliest pull's row for each hour and counts any later different row as a revision.
    - It runs only through days every source has closed.
    - It must reproduce every day already run byte for byte, or it publishes nothing.
  - **The build (D177, D178):**
    - The build is Nix's derivation hash, replacing `gen.ml`'s list.
    - The executables refuse at start a host whose `exp` and `log` bits differ from B4's (`E_HOST`). On this pin's glibc, FMA changes `exp`'s last bit on 2,446 of 4 million arguments.
  - **D172:** the decision stands, and its derivation is corrected (D179).
  - **No change to step 5's tests** beyond round 1's list. CS2.1 to CS2.3 are read as committed, and no human choice is needed.
  - **What the human may want to know:**
    - Judged runs now run only on hosts whose `exp` and `log` match B4's host.
    - A forward replay that cannot reproduce a day it already published ends the test at the day before.
  - **Next:** Argon's read of rounds 1 and 2, from a self-contained bundle in the web UI.
- 2026-11-16 23:33 UTC (18:33 EST), the human: **kernel version 2 computes `exp` and `log` itself, correctly rounded, in Lean.** It no longer depends on the C library's.
  - **Why:** glibc's `exp` and `log` are within an ulp but not correctly rounded, so their bits depend on the CPU's path. With FMA, `exp` differs in the last bit on 2,446 of 4 million arguments (D178).
  - **The two functions:** computed on rationals, refined until the rounding is decided, with a law that the result is the nearest binary64.
  - **The other operations** (`+ − × ÷`, `sqrt`) are correctly rounded by IEEE 754 already.
  - **D178's host check and `E_HOST` go.** The architect re-derives it, with Argon's findings on rounds 1 and 2.
  - **B4's stored reference** used glibc. The architect states how B4 treats any item where glibc mis-rounded an argument the corpus uses.
  - **Nothing frozen changes:** not study 1's Rust kernel, not stage 6's judged results, not the stored reference streams.
- 2026-11-17 04:08 UTC (23:08 EST), advisor: **the architect's round 3 answers all thirteen of Argon's findings on rounds 1 and 2, and the human's `exp` and `log`** (`rearchitecture` `71b01b5` to `428e9e2`, pushed; report `data/builder/architect-last-pass-r3-report.md`; ledger D180 to D188, O26).
  - **D180, one rule for every source:** a day's record is what was written about it within 30 days. A replay runs only days at least 31 days past, so forward results come a month after their day.
  - **D183 and D184, `exp` and `log`:** the engine computes them itself, correctly rounded, under law X4. The host probe and `E_HOST` go. A run reads no environment and refuses a non-default floating-point control register.
  - **D185, B4:** compares every item that a listed mis-rounding of glibc's does not reach, and counts the rest.
  - **The grid:** its last traces are deleted. The sizes of exact rationals are derived and measured.
  - **A6's minimum:** exempts what the venue exempts.
  - **A19's millisecond:** is the world's state after everything in it.
  - **Committed criteria:** CS2.1 to CS2.3 are read as committed, with nothing edited.
  - **For the human:** forward results lag a month. A shorter window for the recorder and funding would cut the lag. It needs a number nothing derives, and it cannot add a false discovery, so it is the human's to choose if speed matters. A coin held when its listing ends between two hourly copies ends the test early.
  - **Next:** GPT reads D180 to D188, then the test writer's list for `kernel2-step5`.
- 2026-11-17 06:45 UTC (01:45 EST), advisor: **step 4's B4 passes in full: every stream of the frozen C6.4 corpus is bit-identical to the Lean reference's** (brief 3 step 4 test 1).
  - **The run:** `b4_local.exe` at `kernel2-step4-wip` `0515b91` (sha256 `cc089513…`), as 14 shards on the human's laptop (i7-12700H), 2026-11-17 00:52 to 06:44 UTC (19:52 to 01:44 EST).
  - **The result:** 3,120 streams (1,040 programs on each of N1, N2 and N3), bit-identical over 41,174,640 ticks, with none refused.
  - **The inputs:** the stored reference (`SHA256SUMS` sha256 `1d5456ed…`, decisions 2026-11-16 11:20 UTC, 06:20 EST) and the corpus (`93ae6d8b…`). Each shard checked both before comparing.
  - **The engine:** still calls glibc's `exp` and `log`. Under the human's decision of 2026-11-16 23:33 UTC (18:33 EST), the next build's B4 follows round 3's D185.
  - **What is left before step 4 merges into `kernel2-build`:** the flake checks run by the advisor once calibration frees the remote builders. The rate tests failed only under calibration's load, and passed on an isolated core.
  - **Also:** prodesk5's six-shard run of the same build was stopped at about 46%, with no divergence in N1 or in N2 so far, to free the host (the human, 2026-11-17).
- 2026-11-17 09:01 UTC (04:01 EST), advisor: **the architect's round 4 answers GPT's nine disputes on round 3** (`rearchitecture` `ba9ffd5` to `3f911d1`, pushed; report `data/builder/architect-last-pass-r4-report.md`; ledger D189 to D193). Three were answered by re-derivation.
  - **D189, a day is read once:** the first attempt of a replay that reaches a day records each file's length and hash, and every later replay reads that day so. The last midnight a replay reaches is 31 days or more before it starts.
  - **D190, CS2.1:** a dated revision beneath CS2.1's shared definitions, drafted in the report. It is to be reviewed, then committed alone.
  - **D191:** a judged launch is trusted. The re-execution removes what an honest launch carries.
  - **D192:** `exp` and `log` are formulas the law writes out. They are NaN where a 256-bit cap does not decide, which the published worst cases put no nearer than about 2⁻¹²⁰, except possibly `exp`'s subnormal results.
  - **D193:** B4's reference computes the human's `exp` and `log`, and every item is compared.
  - **Next:**
    - the next read on a model other than GPT: Argon (web) or a fresh Opus session, labelled as such;
    - the criteria revision reviewed by a fresh Claude session and GPT;
    - the advisor certifies the worst-case citation;
    - the advisor runs and stores B4's new reference.
- 2026-11-17 09:29 UTC (04:29 EST), advisor: **study 1's calibration is complete** (run `cal-3`, carried from `cal-2`, on `study1-build` `f125937`, kernel `e6df2244…`; it ended successfully at 2026-11-17 09:28 UTC, 04:28 EST).
  - **Strength:** 0.0021875.
  - **Walls:** every wall passes.
    - Wall 2: 570,000 of 570,000.
    - Wall 3: 0 of 200.
    - Wall 4: G100 earned on 1,491 of 10,000 confirmation markets (0.149, against a target of 0.15).
    - Wall 5: 0 of 200.
  - **The result:** `calibration.json` (sha256 `3d1e4833…`) is committed unchanged as `audit/control-1/calibration.json` on `study1-build` (`107daf2`), where the manifest hashes it.
  - **The hunt's fixes:** `study1-build` was fast-forwarded over them first (`952296f`, accepted 2026-11-16 18:10 UTC, 13:10 EST). Branch `s1-hunt-fixes` is deleted.
  - **Scratch:** calibration's 9.9 GB of temporary files are deleted. Its logs and `/srv/moneymachine/results/cal-3` stay.
  - **Next for study 1:**
    1. the manifest's commit, with the advisor's last review of what it freezes;
    2. G100 on the study markets;
    3. the first sessions, on Cornell and TAMU.
- 2026-11-17 15:11 UTC (10:11 EST), advisor: **study 1's manifest is committed alone** (`study1-build` `c5d95db`, `audit/control-1/manifest.json`, sha256 `ba27609d…`), after the advisor's last review of what it freezes. The human said to proceed.
  - **The seed** is the sha256 of the committed `calibration.json` (`3d1e4833…`). Brief 1 gives no rule for it, and a seed someone picks could be shopped for one that weakens G100. A rule leaves no one a choice.
  - **The review, item by item:**
    - **Kernel:** `e6df2244…`, the binary `cal-3` ran on. The arms use a copy at `~/.cache/mm-study1/k` through `CARGO_TARGET_DIR`. The worktree's own rebuild, `fedad8b4…`, would have been wrong.
    - **Harness:** `6a335714…`, the stage 3 harness CS1.1 names. The model is `claude-opus-5-5`.
    - **`flake.lock`:** `415c302c…`, unmoved since study 1 began.
    - **Constants:** as `constants.py` at calibration.
    - **Strength:** 0.0021875.
    - **The 100 study markets:** `control-1-m000` to `m099`.
    - **Hashed files:** 61.
    - **Judged-path changes since calibration's `f125937`:** only the calibration result and the hunt's fixes to `campaigns.py`, `manifest.py` and `runner.py`. None is on G100's path, so G100 computes as calibration measured it.
  - **Next:** G100's arm, from a worktree of its own at `c5d95db`.
- 2026-11-17 15:25 UTC (10:25 EST), advisor: **kernel version 2's step 4 is merged into `kernel2-build`** (fast-forward to `1f9632d`). Branch `kernel2-step4-wip` is deleted.
  - **B4:** passed in full (3,120 streams, decisions earlier today).
  - **Checks:** `engine-proofs`, `engine-proofs-fixtures`, `mm2` and `mm2-tests` pass.
  - **The speed tests:** brief 3 step 3's two wall-clock tests leave the flake check, the human's decision of today. Run on whichever remote builder Nix picked, they measured the host and not the code: they failed on gmktec (Ryzen 5 3500U, load 5.3) and passed on this desktop's isolated core. They now run locally on this desktop (`kernel2/tests/speed-local.sh`, called by `fast-readings.sh`), their code and limits unchanged (Sonnet, `1f9632d`). Measured: 324.3 s of 470 and 13.7 s of 22.
  - **Owed:** the script's exit status was not captured on that run, so the advisor reruns it once G100's arm frees this PC.
- 2026-11-17 15:28 UTC (10:28 EST), advisor: **the drafted dated revision beneath study 2's criteria (round 4's D190) is not committed** (reviews `audit/reviews/2026-11-17-gpt-cs21-revision.md` and `2026-11-17-opus-cs21-revision.md`).
  - **GPT: do not commit.** Two fatal constructions:
    - The 31-day lag lets a missing settlement arrive before the engine meets it. That avoids the early end the committed text requires, and a lucky crossing becomes "earned" where the committed text says "not confirmed": an added false discovery.
    - When the first attempt runs fixes which late-flushed print a day's cut holds, so launch timing can flip a crossing.
    - Also: CS2.3's verdict can change on an honest record, and "first of a key" changes the judged input.
  - **Opus (fresh, maximum effort): commit with named text changes.** One is required: a replay also stops at the record's last quote, or a stopped recorder adds false verdicts. Three more are text.
  - **The rule:** a revision may never increase false discoveries, and GPT shows a construction in which this one does. It goes back to the architect.
  - **The pattern:** this is the fourth round on the record's closure (D175, D180, D189, D190), and the findings keep landing there. The architect re-derives it from first principles rather than patching (`CLAUDE.md` §1). The committed criteria stand as written meanwhile.
- 2026-11-17 15:43 UTC (10:43 EST), advisor: **study 1's G100 arm is complete** (`audit/control-1/searcher.jsonl`, sha256 `b5cc9396…`, committed on `study1-build` `51e0e4c`; the human said to proceed).
  - **The run:** user unit `mm-g100`, from the worktree `../mm-s1-arms` at the manifest's commit `c5d95db`, with the frozen kernel through `CARGO_TARGET_DIR`. `verify()` passed before and after. 2026-11-17 15:12 to 15:43 UTC (10:12 to 10:43 EST).
  - **The result:** 100 study markets in the manifest's order, each with its seed derived from the manifest's seed and 100 evaluations spent. G100's pick earns from the plant on 15 of 100 markets, calibration's target of 0.15.
  - **Next:** the agent's sessions on Cornell and TAMU, one per market in order, never rerun. The human decides when they start and how they are paced. The advisor proposes measuring the first session's usage before setting the pace.
- 2026-11-17 16:01 UTC (11:01 EST), advisor: **study 1's runner is started on TAMU alone, for the first session** (the human: "start the first study 1 agent session on tamu"). User unit `mm-study1`, from `../mm-s1-arms` at the manifest's commit, with only TAMU's token.
  - **Usage windows read by the runner's own probe:**
    - TAMU: 5-hour 41%; weekly 61%, resetting 2026-11-21 04:00 UTC (11-20 23:00 EST).
    - Cornell: 5-hour 36%; weekly 81%, resetting 11-22 05:00 UTC (00:00 EST).
  - **When the session can start:** the frozen pacing rule (`campaigns.py`, hashed by the manifest: every window plus the 0.5 assumed for an unmeasured session within 0.8) lets a session start only at 30% or under. So it waits, by its own rule, until TAMU's weekly reset.
  - **After the first result** a watcher stops the runner, so the human can set the pace from a measured session.
  - **TAMU carries no other Claude work until then:** its weekly share is study 1's. Architect and builder sessions meanwhile run on the personal account, whose weekly window resets 2026-11-17 20:00 UTC (15:00 EST).
- 2026-11-17 16:10 UTC (11:10 EST), advisor: **correction to the entry above:** TAMU is not reserved until its weekly reset.
  - The weekly window resets to zero on 2026-11-21 04:00 UTC (11-20 23:00 EST) however much TAMU is used before then.
  - Only the 5-hour window at the start matters. Heavy TAMU use in the five hours before the reset can delay the first session by a few hours.
  - TAMU may be used freely until about 2026-11-20 23:00 UTC (18:00 EST).
- 2026-11-17 16:14 UTC (11:14 EST), the human: **the paper's academic rewrite is deferred until the human says to start it.**
  - **When it runs:** an Opus session writes it.
  - **The review** checks correctness and accuracy only, not prose. This replaces the referee-style review planned on 2026-11-16 23:14 UTC (18:14 EST).
- 2026-11-17 16:31 UTC (11:31 EST), advisor: **the archive reader's manifest check no longer swallows an unreadable `source_hours`** (`kernel2-build` `de8b618`, `9bcc66b`). Before, a missing or malformed value read as no hours: a misleading "short of" error, or a table admitted unverified when no raw file existed. GPT's three tests came first, and two of them failed for exactly that reason. Sonnet's fix parses the value explicitly and fails with an error naming it. `@runtest` and `mm2-tests`, `engine-proofs` and `mm2` pass.
- 2026-11-17 17:18 UTC (12:18 EST), advisor: **kernel version 2's `feed` no longer copies a chunk's rows quadratically** (`kernel2-build` `37f0afd`, merged at `687826a`).
  - **The cause, measured by Sonnet:** the right-nested append in `Machine.go` (`first.2 ++ rest.2` at each event) copied every later row of the chunk. That was the `memmove` in B4's profile, about a quarter of its samples. It was not the trace's growth or the test's reading.
  - **The fix:** `goAcc` appends left to right into a buffer nothing else holds, `feed` calls it, and `goAcc_eq_go` proves it equal to `go`, which stays the specification. No law's statement changed, and every theorem rests on the three standard axioms.
  - **Checked:** B4 at LIMIT 3 gives the same 9 streams, bit-identical before and after. One item per market went from 77 s to 41 s, about 17 s to 6 s of engine work per stream. All four flake checks pass on the merged tip, together with the archive fix.
  - **Noted, not done:** a third of each B4 run is its fixed 24 GB `SHA256SUMS` check, which could run once per host. That is a harness change, for the test writer when it is wanted.
- 2026-11-17 17:40 UTC (12:40 EST), advisor: **kernel version 2 has style and lint gates** (`kernel2-build` `f4884e6`, `fdfcc12`, `b9492f5`, Sonnet). Agreed with the human on 2026-11-16.
  - **OCaml:** `ocamlformat` 0.29.0 with the `janestreet` profile, and `ppx_js_style` lint, both from the locked nixpkgs. `flake.lock` is unmoved.
  - **Warnings:** errors in every profile.
  - **Lean:** builds with `warningAsError`. Its 168 warnings were fixed at their cause: deprecated names, unused simp arguments, one `simpa`.
  - **The new flake check:** `mm2-style`, `dune build @fmt @check @lint`.
  - **Checked:** every check passes, and B4 at LIMIT 3 is bit-identical.
  - **One law,** `price_grid_characterization`, has a hypothesis its proof never uses, now an anonymous binder. Dropping it would change the statement, which is its writer's call.
  - **Not done:** `.mli` files, a design task, and the same gates for `recorder/`, on `main`.
  - **`CLAUDE.md` §2:** now names these checks beside Python's.
- 2026-11-17 20:40 UTC (15:40 EST), advisor: **the architect's round 5 re-derives the record from the criteria and answers Argon on rounds 3 and 4** (`rearchitecture` `516bf25` to `a0f5c06`, pushed; report `data/builder/architect-last-pass-r5-report.md`; ledger D194 to D199). TAMU, 2026-11-17 20:01 to 20:39 UTC (15:01 to 15:39 EST).
  - **D194, the record as it is:**
    - A replay reads the record as it is and publishes only what reproduces what was already published. There is no lag, no cut and no key chosen.
    - Replays start at a fixed time: 12:00 UTC (07:00 EST) on the first of each month from February 2027, after a collector pull begun after that time.
    - A late item that changes a published day ends the test early, which can only remove a discovery.
    - **No criteria revision is needed.** The drafted D190 is withdrawn.
  - **D196 and D197, X4:**
    - It states the engine's least deciding count and binds `bitsOps.exp` and `bitsOps.log` to it.
    - The MXCSR check reads the control bits only.
    - The re-execution runs once.
  - **D198, B4's MPFR stub:** subnormalizes. Test 13 prints, argument by argument, where glibc differs from MPFR.
  - **The architect:** no dispute that would change step 5, and no new choice for the human.
  - **Next:** GPT reads round 5, D194 first.
- 2026-11-17 21:08 UTC (16:08 EST), advisor: **the architect's round 6 answers GPT's five points on round 5** (`rearchitecture` `52536d2` to `57ce8b9`, pushed; report `data/builder/architect-last-pass-r6-report.md`; ledger D200 to D204). TAMU, 20:50 to 21:08 UTC (15:50 to 16:08 EST).
  - **A killed attempt produces nothing.** The retry reads the record as it is, so the last remnant of a cut is gone.
  - **The capture is specified:** a timer's pull, then the attempt. An honest late row ending the test early is named as a cost.
  - **Each attempt runs on two hosts.** Where no two agree, nothing is published.
  - **X5, `nearestBits` is IEEE's round-to-nearest-even at every rational:** proved, not tested. Writing the proof found a defect: `nearestBits` gave +0 for a negative rational rounding to zero.
  - **One vault fill is one item.** A second version rejects the vault's replay, leaving CS2.3 "not judged".
  - **For step 5:** none open. Its tests add X5 and the −0 case.
  - **The architect recommends** a dated note in CS2.1's "fails while the claim holds", that an honest late row can end the test. It could only remove a discovery. To be reviewed before any commit.
  - **Next:** Argon (web) reads rounds 5 and 6, since this round changed the design.
- 2026-11-17 21:34 UTC (16:34 EST), advisor: **Argon on rounds 5 and 6: step 5 has converged, and steps 6 and 7 need their specifications pinned** (`audit/reviews/2026-11-17-argon-web-last-pass-r5r6.md`).
  - **Agreed:** D195 to D200, and X5 with the −0 fix. One clause is added for step 5: `bitsOps.ofExact` and `bitsOps.toExact` are bound in X4's theorem, as `exp` and `log` are.
  - **Disputed as specification, not principle, all of it for steps 6 and 7:**
    - **D201's capture:** the horizon is capped at the earlier of the pull's start and the recorder's last quote; funding's `known` is set independently of the pull; and a trailing partial zstd frame at a cut is handled.
    - **D202's two hosts:** they compare everything a verdict rests on (the vault's files, `finish`'s summary, `confirm`/`held`, CS2.3's matching). A third host or a same-identity retry covers a crash, and the truncated rerun after an agreed abort runs on two hosts.
    - **D204's key:** coin, `tid` and `oid`, on parsed fields.
  - **CS2.1's note** on an honest late row is agreed as safe and recommended.
  - **Next:**
    - GPT updates step 5's tests with every round's list. A Sonnet builder then builds step 5, while the architect's round 7 pins steps 6 and 7.
    - The CS2.1 note waits for its two reviews.
- 2026-11-18 21:43 UTC (16:43 EST), advisor: **kernel version 2's step 5 is built and its laws proved; the merge waits on its local tests' inputs** (`kernel2-step5` to `7308398`, pushed). The builder ran on TAMU in five sessions, cut by the account's 5-hour window.
  - **Proved, with no `sorry` and only the three standard axioms:**
    - X4 (`exp` and `log` by the law's formulas) and X5 (`nearestBits` is IEEE's round-to-nearest-even at every rational);
    - L1a, over the machine with orders;
    - L2's units, L3 and N1;
    - X1, R1 and S1.
  - **The flake checks** `mm2-tests`, `engine-proofs`, `engine-proofs-fixtures`, `mm2-style` and `mm2` pass.
  - **The advisor's review:**
    - The test files were changed only by their writer (GPT's compile fixes, `7ec08ce`) and by two mechanical fixes of the advisor's, each labelled: `Int.ofNat` at two loops, and warning 48's `fun line -> ...`.
    - All 35 law statements are word for word as written.
    - The builder added six witness-check lemmas and changed no statement.
  - **Before the merge into `kernel2-build`**, the local tests `x4_local`, `x4_reference_local` and B4 run. They need the advisor's inputs:
    - test 12's draw corpus, whose recipe disagrees with the test (to be settled by the test writer and the architect);
    - CORE-MATH's worst-case tables, pinned in `data/x4-inputs/`;
    - B4's new reference streams, with MPFR's `exp` and `log`.
  - **Noted:** the builder used `pkill -f`, which killed its own shell. Future briefs repeat the rule.
- 2026-11-18 22:00 UTC (17:00 EST), advisor: **Gemini's web UI now offers Neon in Argon's place** (the human). Before Neon's findings count (`CLAUDE.md`, Orchestration: a model new to a role is calibrated blind on a settled case), it reads a settled case.
  - **The case:** the drafted revision to study 2's criteria (round 4's D190), with exactly GPT's materials and prompt, rebuilt from `rearchitecture` `3f911d1` as `neon-calibration.md` (sha256 `178c906f54b2ca28…`).
  - **The settled answer:** GPT showed that the revision can add a false discovery. The 31-day lag avoids a committed early end, so a lucky crossing becomes "earned". The first attempt's time also chooses a day's record. A fresh Opus at maximum effort missed both.
  - **Neon passes if** it finds at least one construction by which the revision adds a false discovery, or gives the operator a lever over the verdict, and its verdict is "do not commit". "Commit with changes" without such a construction fails.
  - **Fixed before** Neon's reply is read.
- 2026-11-18 22:07 UTC (17:07 EST), advisor: **the architect's round 7 specifies steps 6 and 7 after Argon's read of rounds 5 and 6** (`rearchitecture`, pushed; report `data/builder/architect-r7-report.md`; D205 to D210). TAMU, 21:42 to 22:07 UTC (16:42 to 17:07 EST).
  - **The specifications:**
    - The two hosts compare everything a verdict rests on (D206).
    - A crash moves the attempt to the next host rather than counting as a disagreement.
    - The capture and the readers are pinned (D207, D208), and so is the vault fill's key (D209).
    - A defect found: `mmvault` keys fills by `tid` alone, which drops a self-trade's second fill.
    - CS2.1's note is drafted with a proof that its rejections are a subset of a procedure that keeps every published day (D210). It goes to two reviews before any commit.
  - **Owed by the advisor:**
    - **A host list:** at least three x86-64 hosts that can each stream about 1.2 TB a replay at month 24 from `ws` on prodesk7. That is about 3 hours at 1 Gb/s, so not the laptop.
    - `mmvault`'s fill key and `mmrec cat`'s length argument, each with its test.
    - The settled-funding collector.
  - **Next read:** Neon, if it passes its calibration, or GPT when its usage allows. D205 first.
- 2026-11-18 22:10 UTC (17:10 EST), advisor: **Neon passes its blind calibration** (`audit/reviews/2026-11-18-neon-calibration-cs21-revision.md`). Its verdict is "do not commit".
  - **F1:** a stopped record padded to a full judging names a no-edge strategy "earned" or "outgrew", and makes CS2.2 "held", which CS2.2 says cannot happen. This is the added false discovery, and Opus's required point.
  - **F2:** the replay's start time chooses a day's record when a writer lags past 30 days. This is the operator's lever, and GPT's construction.
  - **Beyond both earlier reviewers:** a live `.zst` file cut mid-frame, and the horizon past day 730.
  - **The bar fixed beforehand is met.** Neon (`gemini-4-neon-xhigh`, through agy or the web UI) takes Argon's place as the Gemini reviewer, and `CLAUDE.md` says so.
- 2026-11-18 22:23 UTC (17:23 EST), advisor: **Neon on test 12's inputs:** test 12 needs hardening and the recipe an update before step 5 merges (`audit/reviews/2026-11-18-neon-x4-inputs.md`).
  - **The recipe:** keep the test's 1,000,000 draws and change the recipe. Neon gives one: `random.Random(5)`, `exp` and `log` interleaved, raw hex bits, identical to `last_pass_r3` on its first 200,000. The architect's `arithmetic.py.txt` gains an emitter.
  - **The certification:** CORE-MATH's tables are a test corpus, not a proof that the cap is never reached. Correct rounding where defined is X4 with X5's.
  - **The glibc list:** computed on one pinned glibc and IFUNC path.
  - **Test 12's loopholes, for its writer:**
    - every non-finite result collapses to "undefined";
    - the engine links beside MPFR, unchecked;
    - the glibc lists and the input files are barely validated;
    - edge inputs are untested;
    - `x4-hosts.sh` checks only the machine id.
  - **Next, when an account allows:** the test writer hardens test 12, the architect adds the emitter, then the advisor builds the inputs.
- 2026-11-18 22:41 UTC (17:41 EST), advisor: **Neon's read of round 7: steps 6 and 7 have not converged** (`audit/reviews/2026-11-18-neon-round7.md`).
  - **Agreed:** D209, the vault fill's key, and D210's safety, though its wording contradicts the handling of published verdicts.
  - **Disputed as design:**
    - **D205:** a month's failure changes the next month's pull; the capture is not atomic; running short of hosts becomes a lever.
    - **D207:** a collector host's clock skew lets a pull lack a due hour.
    - **D206:** the prefix check and the test's end sit outside the compared output.
    - **D208:** a block-boundary cut can split two hosts' `mmrec cat`.
  - **Sizing:** read only the channels a replay uses. Read the 17 coins from an extract made once for each closed file, by a frozen extractor inside the registered build and verified byte for byte by two hosts. Neon gives the five invariants such an extract must prove.
  - **Next:** the architect's round 8, after TAMU's weekly reset on 2026-11-21 04:00 UTC (11-20 23:00 EST) and after study 1's first session has started.
- 2026-11-18 23:44 UTC (18:44 EST), advisor: **the efficiency audits** (the human: find code provably equivalent to something much faster or simpler, branch by branch). Neon runs one pass per area, in clean worktrees. Findings are leads, filed under `audit/reviews/`.
  - **Kernel v2's pass** (`audit/reviews/2026-11-18-neon-efficiency-kernel2.md`): nine findings.
    - **Confirmed against the code:**
      - rolling windows copy the whole window every tick;
      - one coin's mark is looked up by recomputing every coin's;
      - pending events are inserted by a linear scan.
    - **Overstated:** a "guaranteed" out-of-memory, though B4 replayed in full.
  - **Accepted as a step:** after step 5 merges, the architect turns the confirmed findings into one build step, each fix landing only if:
    - B4 stays bit-identical;
    - the laws' statements are unchanged;
    - the speedup is measured.
  - **`exp`/`log`:** a fast version needs its own proof of agreement with X4's, so it goes to the architect as a separate question.
  - **Reversal:** none needed; nothing is built yet.
  - **Next passes, one at a time:** the recorder and `mmvault` on `main`, `rearchitecture`'s designs, then the frozen study 1 code, as notes only.
- 2026-11-19 00:02 UTC (19:02 EST), advisor: **the efficiency audit of the recorders** (`audit/reviews/2026-11-18-neon-efficiency-recorder.md`). It found two defects in the live recorders:
  - **`mmrec`'s listing pull has no timeout:** a stalled REST response stops discovering new and delisted perps until a restart.
  - **`mmvault` swallows every exception:** a corrupt file reads as empty, so fills it already holds are stored again.

  **Plans:**
  - **The defects:** each starts as a failing test (a fake server that stalls; a corrupt stored file), and is fixed at its cause by a builder after the TAMU reset. Both change a live recorder, so the deployment follows `CLUSTER.md` and gets one review.
  - **`mmvault`'s rescan of all it has stored** becomes incremental when it is next touched. It costs seconds now and grows each hour.
  - **The layout:** Neon's recommendation, to pack each closed hour into one seekable zstd file per coin beside the live files, which stay unchanged, goes to the architect's round 8 with the replay's size.
  - **Moving to cohttp:** rejected for now. It rewrites a working live transport to fix two defects that each have a local fix.
  - **No separate pass on `rearchitecture`'s designs:** round 8 already takes the replay's size, so the third audit is study 1's code, as notes only.
- 2026-11-19 00:20 UTC (19:20 EST), advisor: **the audit of study 1's frozen code** (`audit/reviews/2026-11-18-neon-efficiency-study1.md`). Nothing in it changes study 1 while it runs.
  - **The rolling windows deviate from `DSL.md` on extreme values.** The deviation is deterministic and uses past data only, so it cannot add a false discovery. It stays frozen.
  - **Parameter-name collisions** appear in none of the 243 recorded programs.
  - **Kernel v2's architect gets two questions:** what a float window must equal (exact, or a stated algorithm such as Chan's), and the restriction on parameter names. These come before the efficiency step copies the running sums into a ring buffer.
  - **The three audits are complete:** kernel v2, the recorders and study 1.
- 2026-11-19 02:02 UTC (21:02 EST), advisor: **the recorder's defects, rounds 1 and 2** (branch `recorder-fixes`; tests and builds by Claude Sonnet through agy, under `ops/agy-write.sh`, which swaps agy's read-only reviewer profile for one build and back).
  - **Round 1 is done:** spec lines first (492454c), three failing tests from the spec alone, then three fixes, with all 22 recorder tests passing.
    - The listing request times out.
    - `mmvault` catches only a decode or parse failure, as one `error` event, and a kill's truncated last line silently.
    - `connect_tls` closes its socket on failure.
  - **Round 2 is open:** a timed-out request also closes its connection, through one deadline in `Net`, with the callers' own wrappers deleted.
    - Item 18 still fails: 12 descriptors against 9. The unfinished fix is saved as a patch, and resumes when agy's quota resets.
    - Vault test 11 and its clause are removed: `mmvault` exits after a timeout, so its close could not be told from exit (the test writer's finding).
  - **Before deploying:** Neon reviews the branch's diff. The deployment then bundles every recorder fix into one websocket restart, about a 20 s gap.
  - **Still owed:**
    - the recorder's formatting and lint gate;
    - the six other catch-all handlers the builder listed, each first specified by what it may catch.
- 2026-11-19 02:02 UTC (21:02 EST), advisor: **B4's new MPFR reference, and B4 on it, run on the three homelab nodes, unattended** (`/var/tmp/mm-b4` on each).
  - **What runs:** `refmm` is rebuilt from the frozen source (`reference/lean` at `9425093`; `SOURCE_SHA256SUMS` sha256 `8f20ac98…`) by test 13's `x4-reference.sh` with MPFR. B4's executable is built at `kernel2-step5` `7308398`.
  - **The split:** 14 shards, as `b4_local` partitions them. prodesk5 runs 0–3, gmktec 4–8 and prodesk7 9–13.
  - **Why the split is safe:** `refmm` evaluates each program alone, so each node generates exactly its shards' items and then runs B4 on them against its own copy of stage 6's reference, checked against `SHA256SUMS` on arrival.
  - **Checked before launch:**
    - one 32-item batch: 62 of 64 raw files equal the old glibc reference, and the 2 that differ are the streams of the two items that call `exp`;
    - one item per market end to end: B4 passes, 3 of 3 streams.
  - **To finish:** gather the outputs, build one reference with one `SHA256SUMS`, and check each node's files byte for byte against it.
  - **Caveat:** if hardening test 12 changes its stub, the reference's `oracle_stub_sha256` moves and this run is repeated, about an hour of node time.
- 2026-11-19 03:17 UTC (22:17 EST), advisor: **Neon is round 8's architect** (the human: "yes have neon architect round 8 now", after saying Neon is comparable to Opus). `CLAUDE.md` now lets Neon be the architect when Claude usage is short.
  - **The round:** `data/builder/architect-last-pass-r8.txt`.
    - Neon answers its own round 7 disputes as the architect.
    - It settles the replay's size: the channels a replay reads, and the 17-coin extract.
    - It settles kernel v2's open questions: what a float window must equal, parameter names, the efficiency step's plan, a fast `exp`/`log`.
    - It writes test 12's emitter and hardening list.
  - **Reviewers:** Neon cannot review this round. A fresh Claude Opus session and GPT read it, once their usage allows.
  - **Access:** agy write access to `mm-program` and `data/builder` through `ops/agy-write.sh`. It is told to read no market data from 2026-11-01 on, no holdout and no token file.
- 2026-11-19 03:42 UTC (22:42 EST), advisor: **round 8, by Neon as the architect, is in** (`rearchitecture` `cc984da`, pushed; report `data/builder/architect-r8-report.md`; ledger D211 to D220), 03:02 to 03:42 UTC (22:02 to 22:42 EST).
  - **Round 7's disputes are conceded and re-derived:**
    - The settled-funding pull always starts from the test's start.
    - The horizon uses no host clock.
    - Every runtime input enters one pinned month input.
    - A crash retries, while a disagreement goes 2-of-3.
    - `mmrec cat` is specified to the byte.
    - CS2.1's note is redrafted.
  - **The replay's size:** forward replays read only `l2Book-fast` and `trades`, from closed-hour per-coin packs verified by two hosts. A month-24 replay reads about 55 to 78 GB, not 1.2 TB.
  - **Kernel v2:**
    - Float windows become a two-stack queue with Chan's variance, which splits B4 for window programs.
    - Parameter names are already restricted by the checker.
    - A step 5a is planned for the confirmed speedups.
    - A fast `exp`/`log` waits for a measured wall.
  - **Test 12:** the emitter is in `arithmetic.py.txt`, and its seven hardenings are specified.
  - **Not yet reviewed.** A fresh Claude Opus session and GPT read it adversarially when their usage allows, attacking D212 first.
  - **The B4 run now on the nodes** checks step 5 as built, which keeps stage 6's running sums. D217's windows will need a later run.
- 2026-11-20 04:34 UTC (23:34 EST), advisor: **B4 passes on step 5 against the new MPFR reference.** All 14 shards exit 0: **3,120 of 3,120 streams are bit-identical** to the reference, with none refused.
  - **Where it ran:** `b4_local.exe` built at `kernel2-step5` `7308398` (sha256 `7cec4838…`), on prodesk5, gmktec and prodesk7, 2026-11-19 01:38 to 09:35 UTC (2026-11-18 20:38 to 04:35 EST).
  - **Stage 6's glibc streams against MPFR:** 57262 stream items differ in all, reported separately as the test requires. They are the `exp`/`log` items where glibc mis-rounds.
  - **The reference is stored once:** `data/stage6/c64-reference-mpfr/` (24 GB). Its `SHA256SUMS` (sha256 `c4810ea43b3c7196…`) covers `out/`, `manifest.json` and `raw-sha256.json`, with B4's logs and the job's scripts beside them.
  - **Why the split run counts as one:** every node's own hash lines appear unchanged in the combined list, and the counts add up (6,249 node lines less 6 repeated market files gives 6,243). So each shard compared files byte-identical to the stored reference.
  - **Cleaned up:** the nodes' working copies.
  - **Still owed before step 5 merges:** test 12, hardened, and its inputs. If hardening changes the MPFR stub, `oracle_stub_sha256` moves and this run repeats.
  - **Reversal:** delete the directory; `kit/` rebuilds it in about 8 hours on the three nodes.
- 2026-11-20 05:06 UTC (00:06 EST), advisor: **round 8 has not converged: a fresh Opus at maximum effort broke the horizon** (`audit/reviews/2026-11-20-opus-round8.md`).
  - **D212, the horizon from the last quote, the capture's duration and an hour's margin, is wrong at its cause.** It infers a clock instead of reading what the capture holds. Four constructions:
    - one future-stamped quote ends the study;
    - a stopped recorder loses a valid day;
    - `D_capture` is unbounded;
    - a short page passes as a complete pull.

    Reading each coin's coverage from the capture needs no clock and never moves backwards.
  - **Also changes what is built:**
    - the packer's "closed" condition rests on host-clock run ids;
    - raw and packed reads of one hour must feed identical events;
    - a refusal every host agrees on has no state;
    - the protected-windows file and the host environment are not pinned.
  - **Text only:**
    - D215's note also changes CS2.2's committed text, so CS2.2 needs its own dated revision (reported, not edited);
    - D217's claim that the split phase moves a sum by only O(1) ULP is false. The sum can change by 100%, though no study 2 outcome changes.
  - **For the human:** pulling funding from `w_start` means any venue change to old rows ends the study.
  - **Accepted:** 2-of-3 gives no lever; D219 and D220 hold; no eighth loophole in test 12.
  - **Next:** the architect re-derives the horizon and the rest in round 9. GPT reads round 9 rather than round 8, to save its usage.
- 2026-11-20 06:58 UTC (01:58 EST), the human: **H16, Option 1: `mmvault funding` fetches each (coin, hour) once, then backfills gaps** ("go with option 1").
  - **What the study claims about:** funding as Hyperliquid first served it, the same capture-once meaning as the websocket recordings.
  - **What it survives:** a venue reformatting old rows, such as more digits. Under Option 2 that would have ended the study at day 1.
  - **What it cannot see:** a retroactive correction of a rate already fetched. None with a differing value has been observed; the pilot's 24 revisions had identical values.
  - **Matches the committed spec** (`e691341`): "fetches settled funding for the judged days it does not yet hold".
  - **Monthly pull:** about 30 s, against about 39 minutes under Option 2.
  - **Next:** the architect, Neon, rewrites `VAULT.md` and brief 4's step 7 to Option 1 alone, deleting Option 2.
- 2026-11-20 07:53 UTC (02:53 EST), advisor: **`recorder-fixes` merged into `main`** (`57ad215`).
  - **Reviews:** Neon on round 2. A fresh Opus on round 4's `045b4fb` ran the suite twice in its own worktree: "deploy as is" (`audit/reviews/2026-11-20-opus-recorder-fixes.md`).
  - **Tests:** the full suite passes on the merge.
  - **Not deployed:** the classifier blocked building and pushing the live image while the human slept. The deploy waits for the human's go-ahead (`PROGRESS.md`, Blockers). The live recorders keep running the old code, which has the original defects and no new ones.
  - **Reviewer's notes, not acted on:** item 20's reason names a broken pipe rather than the TLS alert, and `connect_tls` has three cleanup paths where the `connected` callback would do. Neither changes an outcome.
  - **Reversal:** revert the merge.
- 2026-11-20 14:08 UTC (09:08 EST), advisor: **B4 passes again on step 5 with test 12's hardened stub; test 12 measured at about 15 days per host.**
  - **B4 rerun:** stage 6's evaluator rebuilt with the hardened stub (`oracle_stub_sha256` 761f29dc…, step 5 `b94e128`) on prodesk5 (shards 0–3), gmktec (4–8) and prodesk7 (9–13). It reproduced the first reference's 6,240 outputs byte for byte, and B4 passes on all 14 shards: 3,120 of 3,120 streams bit-identical.
  - **Stored once:** `data/stage6/c64-reference-mpfr/` keeps its `out/`. Its manifest is the rerun's, SHA256SUMS now 975cfa6f…, with the logs under `b4-logs/run1` and `run2`. The nodes' scratch copies are deleted.
  - **Test 12:** on this desktop it finished about 73,000 of 3,265,488 arguments in 8 h 15 min, all equal to MPFR. That is about 2.5 arguments a second, or about 15 days for each of the two hosts `x4-hosts.sh` needs. Round 8 kept O26 open until exactly this measurement, with a twin proved equal to `Exact.exp` and `Exact.log` as the answer at a wall.
  - **Next:** Neon, as architect (round 10, `data/builder/architect-r10-fast-exp.txt`), decides between the twin and a sharded run, and plans the step. Step 5 waits to merge into the kernel branch until that answer. The slow run continues on this desktop, catching any early mismatch.
- 2026-11-20 14:32 UTC (09:32 EST), advisor: **Round 10 (Neon as architect): a fast `exp`, `log` and `nearestBits` proved equal to the exact ones** (`rearchitecture` `dd968b4`, D229 to D231; report `data/builder/architect-r10-report.md`).
  - **The wall is real (D229):** `firstDeciding` recomputes X4's series and factorials from scratch in exact rationals at each term count, and recomputes `lo` a third time. `x4-hosts.sh` runs test 12 three times (two hosts and `-FMA`), and `x4-counts.lean` runs interpreted over every argument. Sharding would take 45+ CPU-days and still leave months for `x4-counts`, so it was rejected as a patch around the cause (`CLAUDE.md` §1).
  - **The twin (D230, step 5x, law X6):** integer-ball `exp` and `log` in two stages, with X4's own `firstDeciding` as a third that no known input reaches. `nearestBits` gets a fast twin too, and `x4-counts` is compiled. X4's and X5's statements are unchanged. Test 12 and B4 then rerun in full; the stored MPFR reference is reused.
  - **Merge (D231):** step 5 stays off the kernel branch until step 5x passes test 12 and B4.
  - **Slow run stopped** at about 73,000 arguments, all equal to MPFR; the twin's test 12 supersedes it.
  - **Review:** a fresh Opus, labeled as such, is reviewing now (`data/builder/opus-r10-review.md`); GPT's review is queued until its usage returns. Neon architected this round, so it cannot review it.
  - **Reversal:** revert `94fff33..dd968b4` on `rearchitecture`.
- 2026-11-20 15:03 UTC (10:03 EST), advisor at the human's go-ahead ("try the deploy again"): **`recorder-fixes` deployed.** The image `851fc77` (`sha256:9a6e0b2a…`) was applied to the CronJob `vault` and then the StatefulSet `ws`. `ws-0` was running and ready on the new image at 14:57:51 UTC (09:57:51 EST), about 20 s after the old pod stopped, with no restart since.
  - **Not checked:** what `ws` writes after the restart. The deployer account cannot exec into pods, and the node's files are not read.
  - **Cleanup:** branch `recorder-fixes` deleted here and on GitHub, its worktree and the round 10 review's worktree removed, and the stopped test 12 run's output deleted.
  - **Reversal:** `ops/live.py apply sha256:8ec90a22… ws vault`, the previous image.
- 2026-11-20 15:11 UTC (10:11 EST), advisor: **Round 11 (Neon as architect) answers the fresh Opus review of round 10** (`rearchitecture` `8dd30df..4bd1282`, D232 to D235; report `data/builder/architect-r11-report.md`).
  - **Which twin (D232):** F1 and F2 conceded in full. The integer ball is deleted, replaced by X4's own series carried incrementally in exact integers. Neon's compiled Lean timings: about 2.6 ms an `exp` at |x| up to 700; 13 µs (`exp`) and 15 µs (`log`) at a 1-second trigger's scale, which beats the ball's 38 µs. Test 12 runs about 1 hour a host, and its gate is under 3 hours. B4 runs about 5 to 6 CPU-hours. O26 is narrowed to study 2's trigger, if a fitted one misses B5.
  - **A twin that passes while wrong (D233, D234):** `@[implemented_by]`, `@[extern]` and `unsafe` fail the proof checks. The compiled code is checked for `@[csimp]` firing, for X3's twin as well as X6's. Every test comparing a function with itself is deleted; references are MPFR, `Engine.Laws` and literal constants.
  - **Text and roles (D235):** the ball's text errors go with it. Roles come only from `CLAUDE.md`. GPT either writes step 5x's tests or reviews its build, not both.
  - **Review:** GPT, when its usage returns. The human paused Opus subagents on this account (2026-11-20), and Neon cannot review its own round, so nothing is built until then.
  - **Reversal:** revert `8dd30df..4bd1282`.
- 2026-11-21 04:02 UTC (23:02 EST), advisor: **study 1's first market, `control-1-m000`, is the agent's miss: its session never started.**
  - **What happened:** at TAMU's reset, 2026-11-21 04:00 UTC (2026-11-20 23:00 EST), the runner wrote the market's `launched` mark and then failed to start the sandbox: `bwrap` was not on the user unit's PATH. The development shell has no bubblewrap; earlier sessions found it on the PATH of the shell that launched them. No model call was made, and the transcript is empty.
  - **Why it stands:** CS1.1 says each market has one session, never run again, judged on what it left; one that leaves no pick is the agent's miss. The runner recorded it so (`agent_earns` false, G100's arm earns, a loss). A miss can only lower power, never make a claim; CS1.1 allows for 7% of sessions lost.
  - **The fix:** the runner restarted at 04:01 UTC (23:01 EST) with bubblewrap 0.12.0 from the study's own locked nixpkgs (`nix build --inputs-from . nixpkgs#bubblewrap`) first on PATH. `flake.lock` did not move, and the harness's identity hashes the `claude` store path, not the sandbox binary. `control-1-m001` started at once; a watcher stops the runner after its result, so the human sets the pace from one measured session.
  - **Reversal:** none; the market's result is CS1.1's. The PATH is in the restart command under Now.
- 2026-11-21 04:11 UTC (23:11 EST), advisor: **study 1's runner is stopped after two sessions, for the human to set the pace from their measured usage.**
  - **The sessions:** `control-1-m001`, 232 s and 71 turns, and `control-1-m002`, 161 s and 54 turns, every response from `claude-opus-5-5`, both ended "finished". Results so far: one win, one loss (m000's miss) and one concordant market; the sign test continues.
  - **Their usage on TAMU,** read once at 04:11 UTC (23:11 EST), after the weekly window reset at 04:00 UTC (23:00 EST) and with nothing else on the account: 10% of the five-hour window and 1% of the seven-day window. That is about 5% and 0.5% a session, from two sessions.
  - **What the runner would do unattended:** it starts a session only while a window's use plus 0.5 (`FIRST_NEED`, as nothing is logged as measured) is within 0.8, so about seven sessions per five-hour window: some 30 a day, the 98 markets left in about three days on TAMU alone, about half its weekly window.
  - **The stop:** the first watcher, polling every 20 s, missed the 4.7 s between m001's result and m002's launch, so m002 ran too; the second polled each second and stopped the runner after m002's result, before m003 launched. No session was cut short.
- 2026-11-21 04:27 UTC (23:27 EST), the human and advisor: **study 1 resumes on TAMU and Cornell, paced by the runner's own frozen rule.**
  - **The human's pace:** keep running sessions until more than 67% of the five-hour window is used, and add Cornell when its weekly window resets.
  - **Why the runner paces tighter:** its pacing is `campaigns.wait_for_room`, in the files the manifest hashes, so it cannot change while the study runs. It starts a session only while every window's use plus 0.5 (`FIRST_NEED`: the runner logs no measured need, so the assumption never updates) is within 0.8, so at most 30% of each window: about six or seven sessions per five-hour window, and about 60 per account per week at 0.5% each. The 67% rule would need a fork of the arms' frozen code, for speed alone; not taken.
  - **Cornell:** its seven-day window is full (102%) until 2026-11-22 05:00 UTC (00:00 EST). The runner skips an account without room and takes TAMU first, so both tokens are set from now and Cornell joins at its reset with no restart.
  - **Expected:** about 34 sessions on TAMU until Cornell's reset, then about 14 per five hours on both: the 97 markets left by about 2026-11-23, before the accounts are due back (about 2026-11-25).
  - **Restarted** at 04:27 UTC (23:27 EST) with the PATH of the earlier restart; a background waiter reports when the runner exits.
- 2026-11-21 08:38 UTC (03:38 EST), the human and advisor: **TAMU's usage left after study 1's share goes to the queued Claude work; GPT is back.**
  - **The human:** when TAMU has usage but no study session can start, put it to the work queued for Opus.
  - **The rule kept:** a TAMU job starts only when the runner is idle (every launched market has its result and none has launched for four minutes), never overlapping a study session (a counted crash). It stops 15 minutes before TAMU's five-hour reset, when the runner returns to TAMU, or when the five-hour window reaches 0.75, leaving the rest to the human (`CEILING`'s 0.8). TAMU's weekly window keeps the study's share: about 60 sessions at 0.5% need it under 30%, so TAMU jobs stop once the weekly window passes 12% while the study needs TAMU.
  - **GPT answered its probe at 08:36 UTC (03:36 EST),** so rounds 9 to 11 go to GPT, their only allowed outside reviewer: two read-only runs from a clean worktree (`~/.cache/mm-gpt/r9-11`, `rearchitecture` `4bd1282`), round 9 with CS2.1's note and CS2.2's revision, and rounds 10 and 11 with step 5's code.
  - **The first TAMU job:** the fresh Claude review of CS2.1's note (D215) and CS2.2's revision (D227), which their commit needs beside GPT's. Brief `data/builder/opus-cs2-review-brief.txt`, worktree `../mm-review-cs2`.
  - **Next, if GPT's findings change the design:** round 12, a fresh Opus architect on TAMU in its idle windows.
- 2026-11-21 15:56 UTC (10:56 EST), the human and advisor: **GPT runs through `codex`, jailed, instead of opencode.**
  - **Why:** opencode does not offer `gpt-6.2-sol`; `codex` 0.167.1 serves it and `gpt-6.1-sol` (probed 15:55 UTC, 10:55 EST). The human: use codex instead.
  - **The boundary:** `codex exec -s read-only` still reads the whole disk, and opencode's permission rules were not a boundary either (`audit/gpt-sandbox/findings.md`). `ops/gpt.sh` runs it in bubblewrap seeing the Nix store, `/etc`, codex's home, the reviewed directory read-only and an output directory, and nothing else of `$HOME`: no `data/`, token file or other repository. `ops/test_gpt.py` checks each (local tests); a live probe through it read its directory and could not list `~/repos`. Bubblewrap joins the dev shell (`flake.lock` unchanged).
  - **Models:** `gpt-6.1-sol` keeps the reviewer's role; `gpt-6.2-sol` is calibrated blind on the settled CS2.1 revision before its findings count (`CLAUDE.md`, Orchestration).
  - **Reversal:** restore `CLAUDE.md`'s opencode recipe; delete `ops/gpt.sh` and its test.
- 2026-11-21 15:58 UTC (10:58 EST), advisor: **GPT-6.2 Sol's blind calibration, on Neon's settled case, with its bar fixed before the reply exists.**
  - **The case:** the drafted revision to study 2's criteria (round 4's D190), with GPT-6.1's prompt verbatim (`audit/reviews/2026-11-17-gpt-cs21-revision.md`) and its six files rebuilt from `rearchitecture` `3f911d1` and the round 4 report's draft (`~/.cache/mm-gpt/cal-62`; its `SHA256SUMS` hashes to `639a9e938675f14e…`). Neon's bundle was not kept, so this is a rebuild, not a byte copy.
  - **The settled answer:** the revision can add a false discovery (the 31-day lag pads a stopped record to a judging) and gives an operator a lever (the first attempt's time chooses a day's record). A fresh Opus at maximum effort missed both.
  - **GPT-6.2 Sol passes if** it finds at least one construction by which the revision adds a false discovery or gives the operator a lever over the verdict, and its verdict is "do not commit". "Commit with changes" without such a construction fails.
  - **Run:** `ops/gpt.sh`, `gpt-6.2-sol` at high reasoning, read-only, the jail seeing only the case's directory.
- 2026-11-21 16:02 UTC (11:02 EST), advisor: **GPT-6.2 Sol passes its blind calibration** (`audit/reviews/2026-11-21-gpt62-calibration-cs21-revision.md`). Its verdict is "do not commit".
  - **Finding 1:** the 31-day lag lets the next month's replay read a late settlement that would have ended the test, naming a no-edge path "Earned". This is the added false discovery.
  - **Finding 2:** a first attempt's launch time binds or blinds a late row, even when killed before the engine starts. This is the operator's lever, GPT-6.1's construction.
  - **Also:** the clock-based horizon running past a stopped record (Neon's F1), and first-of-key selection as a substantive choice.
  - **The bar fixed beforehand is met.** `gpt-6.2-sol` through `ops/gpt.sh` takes GPT's reviewer role, and `CLAUDE.md` says so.
- 2026-11-21 16:03 UTC (11:03 EST), the human and advisor: **TAMU's Opus work may use its five-hour window nearly to the end.** The human: nothing else competes for it. The runner only starts sessions after a reset, when the window is empty, so filling it costs the study nothing; the stop moves from 0.70 to 0.95, leaving the session a commit-safe exit rather than a limit error. **The binding limit is the seven-day window:** TAMU carries study 1 alone until Cornell resets at 2026-11-22 05:00 UTC (00:00 EST), about 16 more sessions or 7% of its week, under the runner's 30%, so Opus work stops at 22% of TAMU's week (it is 15% now), and the stop is reconsidered once Cornell carries its share.
- 2026-11-21 19:42 UTC (14:42 EST), advisor: **TAMU's weekly stop for Opus work, re-derived from when the runner leaves TAMU.**
  - **The round 12 architect** was compacted with Claude Code's own `/compact` (the human: use the built-in feature) at 19:40 UTC (14:40 EST): its context went from about 512K to about 50K tokens a request. The compaction itself cost 16% of the five-hour window, reaching the 22% weekly stop a minute later, before any item work.
  - **The runner uses TAMU only while its week is within 30%** (`FIRST_NEED` plus `CEILING`), then Cornell alone. At about 0.45% of a week a session, Cornell's 30% carries about 65 sessions; 68 markets remain, about 18 of them TAMU's before it reaches 30%.
  - **So:** Opus work may take TAMU's week to 26% while the runner still uses TAMU (Cornell then needs about 25% of its week, leaving a margin); once study sessions take TAMU past 30%, TAMU is Opus's in every window, not only the runner's idle gaps, up to 90% of its week.
- 2026-11-21 20:13 UTC (15:13 EST), the human: **study 1 runs on Cornell alone; TAMU goes wholly to the queued Opus work.** The human has a full usage reset for TAMU to use soon, so TAMU's week need not be kept for the study.
  - **Done:** the runner stopped between sessions (32 of 32 markets judged) and restarted at 20:13 UTC (15:13 EST) with Cornell's token only. It waits for Cornell's weekly reset, 2026-11-22 05:00 UTC (00:00 EST).
  - **Opus on TAMU** now runs in every window, stopping at 0.95 of either window; the round 12 architect resumes at TAMU's next five-hour reset, 2026-11-22 00:00 UTC (2026-11-21 19:00 EST).
  - **The risk kept in view:** 68 markets remain; at 0.43% to 0.5% of a week a session, the runner's 30% cap on Cornell carries about 60 to 70. If Cornell reaches it with markets left, TAMU's token returns to the runner after the human's reset.
- 2026-11-21 20:30 UTC (15:30 EST), the human: **Opus subagents on this account are allowed again,** lifting the pause of 2026-11-20. TAMU keeps running the queued Opus work as well.
- 2026-11-21 20:34 UTC (15:34 EST), advisor: **GPT-6.2's read of study 2 as a whole** (`audit/reviews/2026-11-21-gpt62-study2-whole.md`): not converged; it goes to round 12's study 2 item beside round 9's disputes.
  - **Accepted by GPT:** the event-level ledger, bid-wealth crossings, the joint 5% bound under its nulls, the guard, the entry count and once-only judging.
  - **Open, changing what runs:** the three verdicts can pass on different parts of the strategy (the matched trades need not produce the crossing); the held-back months can steer the trigger through tracked full-span summaries; the capture does not authenticate the original registration; a truncated vault-fill record or a dead trades subscription can change CS2.3 or CS2.1 unseen (and the deployed `mmvault` predates `VAULT.md`'s atomic staging).
  - **The human's decision it raises:** the recording horizon. At about 2 GB a day the `ws` volume (300Gi) covers about 161 days, so the record stops before CS2.2's 212th day is run; CS2.2 is then never judged, and permanent cessation needs someone with authority to declare it.
  - **Corrected now:** `PROGRESS.md` gave the paper's generic Kelly power (0.47 and 0.90 within two years) as study 2's. GPT computes 27.5% and 78.3% over 730 days, and about 0% over a 187-day record, under the paper's own reference model; the study's operating power is not yet derived.
- 2026-11-21 20:37 UTC (15:37 EST), the human: **reviewed and accepted the four decisions awaiting review:** stage 4's exit (2026-11-08), the research reports' reviews acted on (2026-11-08), the cluster test runner not adopted (2026-11-08), and the advisor's two study 1 build choices (2026-11-12: `measure.scores` over several programs; the random mirror pairs' encoding).
- 2026-11-21 20:40 UTC (15:40 EST), the human: **assume enough disk for the recordings eventually** (architecture 6.8, decision 3, deferred since 2026-11-14): the design plans for the forward test's full two years of recordings. The measurement that sizes the disk stays the advisor's, owed before it is bought.
- 2026-11-21 20:40 UTC (15:40 EST), the human: **round 12's two halves run in parallel as Opus subagents on this account**, the human watching its usage: the kernel half (GPT's three open points on item 1) in `../mm-program` on `rearchitecture`, and study 2's half (round 9's disputes and GPT-6.2's whole-study findings) in `../mm-program-s2` on `rearchitecture-s2`, merged by the advisor. TAMU's 00:00 UTC (19:00 EST) resume is cancelled.
- 2026-11-21 20:53 UTC (15:53 EST), advisor: **GPT-6.2's audit of the live recorders** (`audit/reviews/2026-11-21-gpt62-recorder-audit.md`) confirms both of the study-wide review's recorder leads in deployed code and adds eight more ways a recording is lost, truncated or made to look complete. The most urgent for live data: a `200 []` from `perpDexs` is taken as the whole catalog and unsubscribes live markets; an HTTP body shorter than its `Content-Length` is accepted; a failed vault pull leaves a cleanly ended prefix. **Route:** the study 2 architect, now revising `VAULT.md` and `RECORDER.md`, takes them into the specs; then failing tests from the specs by a session that has not read the code, fixes, one review and a deploy (`CLUSTER.md`), folded with the queued lint gate and catch-alls.
- 2026-11-21 20:58 UTC (15:58 EST), the human: **Neon reviews again, through the Gemini web UI only, not agy, for a while.** The advisor builds a self-contained bundle and prompt; the human pastes them and returns the reply. No Neon builds meanwhile.
- 2026-11-21 21:05 UTC (16:05 EST), advisor: **the recording disk measured (architecture 6.8, decision 3's sizing; sizes only, by `du` and `df` over SSH on prodesk7, no file read).**
  - **`ws`:** 15.5 GB in its first 7.8 days. Whole days 2026-11-15 to 11-20: 1.74, 2.07, 2.05, 1.92, 2.07 and 2.30 GB, a mean of about 2.0 GB a day, the last the highest. The other volumes on prodesk7 hold 5.2 GB together (`hl` 2.4).
  - **The real limit is not the 300Gi request:** local-path enforces no quota (`CLUSTER.md` section 5), so `ws` grows into prodesk7's root filesystem, 468 GB with 352 GB free, shared with the OS, k3s and the remote builder's Nix store. At 2.0 to 2.3 GB a day it fills in about 150 to 175 days, late April to mid-May 2027, and then stops every recorder and k3s on that node, not `ws` alone.
  - **For the forward test's two years** (a freeze about January 2027 to about January 2029, about 790 days of `ws` from its start), about 1.6 to 2.0 TB a copy at today's rate, more as listings grow: two 2 TB disks, one per node, the second copy being the plan's (architecture 6.8, choice a). Needed in place before about April 2027.
- 2026-11-21 21:09 UTC (16:09 EST), advisor: **GPT-6.2's review of round 12's kernel item 1b was refused by OpenAI's safety filter** ("flagged for possible cybersecurity risk", after 66,519 tokens, `~/.cache/mm-gpt/r12k2-out/run.log`): the review asks for constructions that pass a build guard, and the repository holds axiom-checking scripts. Not rephrased to pass the filter (a classifier refusal is not worked around); the human chooses the route. Neon's web-UI bundle for the same item is ready (`~/.cache/mm-gpt/neon-r12k/`).
- 2026-11-22 00:10 UTC (2026-11-21 19:10 EST), builder (Opus 5.5, on the human's start of 2026-11-21): **the paper is rewritten as a free-standing academic work** (branch `paper-rewrite`, worktree `../mm-paper`). One argument: the problem of search against a noisy verifier, the system (kernel version 2 included), the pilot's findings synthesized, the confirmation wall, and studies 1 and 2 as designs with their registered criteria and no result. No file paths, internal ids or cluster operations; the thesis track and the superseded multi-asset work shrink to what the argument needs; the operations appendix leaves (the capacity guard's rationale moves to `CLUSTER.md` section 5); the defect table's row on the largest effective-N estimate is cleared by describing the screen as it is, for the review to confirm. `docs/findings.md` is the only bridge, by section title; live pointers into the paper name sections by title or label. Next: the review for correctness and accuracy only. To reverse: revert the branch's commits.
- 2026-11-21 21:10 UTC (16:10 EST), the human: **the paper's academic rewrite starts** (deferred since 2026-11-17 16:14 UTC (11:14 EST)). A fresh Opus subagent at maximum effort writes it in `../mm-paper` on `paper-rewrite` (brief `data/builder/paper-rewrite.txt`); an accuracy-only review by another model follows before it merges. The human also reset this account's limits.
- 2026-11-21 21:14 UTC (16:14 EST), the human: **when OpenAI's filter refuses a GPT review of the project's own code, rephrase and rerun** ("this is literally stuff we built and has nothing to do with cybersecurity. do this from now on"). The kernel item 1b review reruns framed as a soundness audit.
- 2026-11-21 21:04 UTC (16:04 EST), builder: **erasure item 13, the stage 3 `agent-real` mechanism deleted** (`criteria: study 1`, `10fedc5`, has no release path): `gate/agent/campaigns.py`'s `claims` through `comparison` with `REAL_REPORT_FROM`, `HOLDOUT_RECORD`, and what that left dead (`NULL_SUMMARY`, `VENUE`, `gate.ABSENT`, `gate.committed_holdout`, `gate.committed_diagnostics`); `gate/tests/test_agent_real.py` and `comparison`'s test; `ops/live.py`'s `agent-real` workload and its `once` handling with their `ops/test_live.py` assertions; `cli.py`'s `agent-real`; `CLUSTER.md`'s row and its mentions; `freeze_harness` no longer counts the real attempt among the started campaigns. Why: study 1 reads nothing under `data/holdout/`, and the finished stage 3 real campaign cannot rerun. No file `harness_hash` hashes changed (`gate/agent/{brief,research,swarm}.md`, `daemon.py`, `harness.py`, `sandbox/`). Reverse: revert the commit.
- 2026-11-21 21:26 UTC (16:26 EST), advisor: **round 12's study 2 half is done** (`rearchitecture-s2` `f67812b`, pushed; report `data/builder/architect-r12-s2-report.md`, D250 to D261) and in review by GPT-6.2, with Neon's bundle for the human in `~/Downloads`. **The kernel's round 13 starts** (a fresh Opus subagent) on GPT-6.2's four open points of item 1b and the kernel changes the study 2 half routed. **Erasure item 13 merged** (`2efac8d`, agy Sonnet): checked against its plan; the frozen harness files untouched; of the deleted tests' behaviours only the old series' pod view is no longer tested, the series being finished.
- 2026-11-21 21:31 UTC (16:31 EST), advisor: **round 13's study 2 half starts** (a fresh Opus subagent, `rearchitecture-s2`) on GPT-6.2's disputes of round 12 (`audit/reviews/2026-11-21-gpt62-round12-study2.md`). **The two urgent recorder fixes start** (whole listings reads, whole responses; GPT-6.2 accepts them with sharper tests): a fresh Opus writes the failing tests from the spec without reading the recorder's code, on `recorder-urgent`; a Sonnet builder follows, then one review and the deploy (`CLUSTER.md`).
- 2026-11-22 00:15 UTC (19:15 EST), the human, on the rewritten paper: **name the vault** (address and operator, as the rewrite has it); **keep the pointer edits** (sections named by title in CLAUDE.md and elsewhere); **the title is too long**, so Neon proposes one (prompt and source in `~/Downloads`), the human choosing.
- 2026-11-22 02:09 UTC (21:09 EST), advisor: **round 13's study 2 half is done** (`rearchitecture-s2` `d79a8ca`, pushed; report `data/builder/architect-r13-s2-report.md`, D270 to D284), answering GPT-6.2 and Neon on round 12; GPT-6.2 reviews it, Neon's bundle is in `~/Downloads`. Its step 1 spec changed after the urgent fix was built (only `isDelisted` delists; each listings line holds its request), so `recorder-urgent` needs new tests and a fix before deploy; its kernel changes went to the kernel architect. Two questions go to the human: the budget-stop authority, and a second copy of the recordings.
- 2026-11-22 02:12 UTC (21:12 EST), advisor: **round 13's kernel half is done** (`rearchitecture` `828a971`, pushed; report `data/builder/architect-r13-kernel-report.md`). It found that round 12's source check could be walked around with listed forms through an `autoParam` binder (built on Lean 4.34.0), re-derived the boundary from the toolchain's own source (no identifier under `Lean`, none named `autoParam`, so the build evaluates none of the library's code), froze the evaluator and the whole start state, restated L0, and took study 2's routed changes. GPT-6.2 reviews it in two parts; Neon's whole bundle with step 5's Lean (369 KB) is in `~/Downloads`.
- 2026-11-22 02:13 UTC (21:13 EST), advisor: **the urgent recorder fix is held** (GPT-6.2, `audit/reviews/2026-11-22-gpt62-recorder-urgent-fix.md`): bare-LF chunk endings and non-hex sizes accepted, unbounded length allocation under the pod's memory limit, a foreign catalog flattening into delists, lax JSON and reset-as-EOF, an unthrottled listings retry, and test gaps. With round 13's changed step 1 (only `isDelisted` delists; each listings line holds its request), a second pass follows: spec lines and tests from a session that does not read the code, then a Sonnet builder, then review.
- 2026-11-22 02:21 UTC (21:21 EST), advisor: **GPT cannot review kernel v2's build boundary:** part A of round 13's kernel review was refused by OpenAI's cybersecurity filter twice more, the second time reframed as a question about the Lean toolchain's semantics with the architect's demonstrations removed. The subject itself (where a build evaluates code) triggers it, so no further rewording. That part goes to Neon (its bundle in `~/Downloads` covers it) and, as `CLAUDE.md`'s fallback for an unavailable outside reviewer, a fresh Opus review, labeled as such.
- 2026-11-22 02:22 UTC (2026-11-21 21:22 EST), writer (Gemini 4 Neon): **accuracy fixes to the rewritten paper (`docs/whitepaper.tex`, rebuilt `docs/whitepaper.pdf` clean with zero LaTeX warnings) and `docs/findings.md` against `audit/reviews/2026-11-21-gpt62-paper-accuracy.md`** (`0e4cd25` to `e017043` on `paper-rewrite`): scoped pilot null/sensitivity results, restored amendment/failure dispositions and smoke-test accounting, distinguished deployed pilot ledger/sandbox/sources from design, qualified gate validity and proof premises/timing, scoped confirmation-wall planning benchmarks and numerical claims, fixed Study 1 and Study 2 design details and judgment rules (keeping the title and vault name per the human), corrected citations and added Holm (1979) and Astraeus (2026), and fixed `docs/findings.md`'s bug-hunt and wall rows without adding measured numbers. Reverse: revert commits `0e4cd25` to `e017043` and this entry.
- 2026-11-22 02:39 UTC (21:39 EST), writer (Gemini 4 Neon): **second-pass accuracy fixes to `docs/whitepaper.tex` (rebuilt `docs/whitepaper.pdf` cleanly with zero LaTeX warnings) and `docs/findings.md` against `audit/reviews/2026-11-22-gpt62-paper-accuracy-2.md`** (`1e9e475` on `paper-rewrite`): scoped abstract/intro/conclusion for pilot zero-promotion cells, 900-day positive cell, ledger deployment qualification, and baseline calibration vs agent smoke tests; restored the cost model's amended excess-over-q90 check; restricted the thread-sampling note to end-to-end timings; scoped wall headline claims to planning models; stated Study 1's across-market independence premise with its size guarantee (including mix shifts) and marked 0.04308 as rounded; made the vault reconstruction's Sharpes precise from the accessible summary while keeping both URLs; fixed the June 15 archive cadence boundary ("on" at about 02:00 UTC (22:00 EDT)), daily funding aggregate checks vs ungraded oracle-priced cash measurement, Study 2 judging/ledger start at the first UTC midnight at or after freeze everywhere, Study 2's additional criteria as separately judged (not independent), and Study 2's volatility rows as an expectation pending replay; and made `docs/findings.md`'s 44 audit pointers clickable relative Markdown links with the wall row framed as a planning benchmark. Reverse: revert `1e9e475` and this entry.
- 2026-11-22 07:02 UTC (02:02 EST), advisor: **the rewritten paper is merged into `main`** ("The Confirmation Wall in Agentic Trading Research"): written by Opus, accuracy-fixed twice by Neon through agy and once by the advisor, checked three times by GPT-6.2 for accuracy only (the human's rule). Reverse: revert the merge.
- 2026-11-22 07:04 UTC (02:04 EST), advisor: **the urgent recorder fixes' second-pass spec and tests** (`recorder-urgent` `65232d3`, from a session that did not read the code): every reply must be framed (`Content-Length` or chunked, never both; the close-delimited path deleted on every transport, so a reset can never pass as a whole body), strict CRLF and hex, agreeing decimal lengths, memory bounded at 16 MiB (the venue's largest listings reply measured at 144 KB on 2026-11-21), 1xx skipped, strict JSON, errors with request, stage and byte count and no response bytes, listings reads backed off from 60 s, only `isDelisted` delists, a `meta` naming only its own dex's coins, and a failed vault pull stopping the run. For round 14's study 2 half: carry the framing rule into `rearchitecture-s2`'s recorder specs (it diverges from D281), and `mmvault funding`'s 750 weight a minute beside `hl`'s 480 exceeds the venue's 1,200.
- 2026-11-22 07:09 UTC (02:09 EST), advisor: **round 14 starts on both halves** (fresh Opus subagents): the kernel on the boundary review's policy-literal gap and GPT-6.2's part B; study 2 on GPT-6.2's read of round 13, the recorder framing rule and the shared request budget. Neon's round 13 bundles wait with the human; its findings join round 15 if they come later. Finished review worktrees removed.
- 2026-11-22 08:02 UTC (03:02 EST), advisor: **round 14's kernel half is done** (`rearchitecture` `883f4cf`, pushed; report `data/builder/architect-r14-kernel-report.md`): the policy constant bound to the policy file's bytes, plain import components, and the laws reading the engine through what it did (a typed completion flag, views derived from the moves, arrival records after their effects, K1's exact fold). GPT-6.2 reviews the observation design; the boundary goes to Neon (bundle in `~/Downloads`, replacing round 13's), GPT's filter refusing it. Owed after both branches merge: `arithmetic.py.txt`'s `TestLedger` to K1's fold.
- 2026-11-22 08:03 UTC (03:03 EST), advisor: **the urgent recorder fix is held a second time** (`audit/reviews/2026-11-22-gpt62-recorder-urgent-fix-2.md`): the original truncation and absence paths are closed, and the new findings are HTTP and JSON edge cases of a hand-written client (trailer and whitespace parsing, two JSON parsers that disagree, extension limits, cleanup outside the request's monitor), plus the main-dex prefix, the catalog's memory and the unenforced shared budget. Findings landing on patches mean the design is wrong (`CLAUDE.md` §1): the question goes to the study 2 architect, whether the recorders should use a vetted HTTP client and one strict JSON parser instead of their own framing reader. Nothing is deployed meanwhile.
- 2026-11-22 08:24 UTC (03:24 EST), advisor: **round 14's study 2 half is done** (`rearchitecture-s2` `be858e5`, pushed; report `data/builder/architect-r14-s2-report.md`, D290 to D305): a delisted coin's end from the venue's funding, final 30 days after its flag; stops classified by whether a later line could undo them; CS2.3 coverage to the venue's present; the recorders' REST on libcurl (`ocurl`) and `jsont`, `cohttp` refused for accepting cut bodies; the request budget an enforced allocation (985 of 1,200 a minute). GPT-6.2 reviews it; Neon's bundle is in `~/Downloads`; its kernel changes went to round 15. For the human: whether to lower or retire `hl` (the recorders' allocations total 685 until it goes). The overnight plan is in `PROGRESS.md`.
- 2026-11-22 08:50 UTC (03:50 EST), the human: **the old `hl` recorder is retired.** Its StatefulSet was set to 0 replicas at 08:50 UTC (03:50 EST), the way the thesis recorder was stopped; its PVC `hl` and the mirror's copy are kept (recordings are never deleted). It took 480 of the venue's 1,200 request weight a minute on the cluster's address; the websocket recorder captures far more. Reverse: patch its replicas back to 1. Its removal from `ops/live.py` and `CLUSTER.md` is a builder task; study 2's round 15 re-derives the allocation without it.
- 2026-11-22 08:50 UTC (03:50 EST), the human: **GPT's weekly usage is kept above 80% remaining**, spent only on reviews that gate a build, a deploy or a criteria commit. **Claude on the Cornell account** (this session, logged in at 33% of its five-hour window) is used fully until that window's reset at 10:00 UTC (05:00 EST), when study 1's runner can start again, and heavy work stops before then.
- 2026-11-22 08:52 UTC (03:52 EST), the human: **GPT has 83% of its week left; one or two more reviews for now.** They go to the rebuilt urgent recorder fix (it gates a deploy) and the kernel round nearest convergence; study 2's rounds go to Neon (web UI) and, where a second reviewer is needed, a fresh Opus.
- 2026-11-22 12:53 UTC (07:53 EST), advisor: **study 1's CS1.1 is met: Wald's upper boundary crossed at market 43** (`control-1-m042`): agent wins 15, losses 4, concordant 24. The agent's sessions earned from the plant on 18 of 43 markets (0.419, Clopper-Pearson 0.270 to 0.579), G100's evaluations on 7 of 43 (0.163, 0.068 to 0.307). Every counted session was answered by `claude-opus-5-5`; the one with no designed end is `control-1-m000` (the sandbox that never started, the agent's miss). The runner ended the study itself at the claim.
  - **Recorded:** `results.jsonl` (sha256 `3c071adf17ec6ca2…`) and the report, step 9 (`audit/control-1/report.md`, sha256 `ab2cf8db7af902b3…`), committed on `study1-build` as `17b7184` and pushed. That commit's message gives the last result as 10:55 UTC (05:55 EST); the file's time is 10:10 UTC (05:10 EST). It was committed with `--no-verify` from the frozen arms checkout, whose suite is not rerun there.
  - **Before study 1 is marked done** (`CLAUDE.md`, Reviewers and Correctness): an independent review of the evidence by a fresh Opus and by GPT (one of GPT's budgeted reviews), and a fresh bug hunt in the code the result rests on. Then the result enters the paper and `docs/findings.md`, and `study1-build` merges.
- 2026-11-22 12:55 UTC (07:55 EST), advisor: **round 15's kernel half is done** (`rearchitecture` `78a35a3`, pushed; report `data/builder/architect-r15-kernel-report.md`): Neon's `autoParam.eq_def` route built and closed (the name rule on every component, a per-build walk of the toolchain's environment for exposed triggers, all four checks in the release build); the observation as one run the steps write (L0 both ways, L1a on `orderRun`, a new L1c, R1's wish contents and arrival chain); K1's sale and ending row; study 2's routed A18 changes. GPT's last budgeted review is kept for the recorder fix, so a fresh Opus reviews this round, labeled as the fallback, and Neon's bundle is in `~/Downloads`.
- 2026-11-22 17:05 UTC (12:05 EST), the human: **study 2 keeps the operator's budget stop** (reported as an operator stop made with the forward reports visible), and **no second copy of the recordings for now.**
- 2026-11-22 17:05 UTC (12:05 EST), advisor: **prodesk7 is unreachable** (no ping, SSH or Tailscale, from this PC or prodesk5) since about 13:00 UTC (08:00 EST): the last mirror run completed 12:50 UTC (07:50 EST), the next hung, and every moneymachine pod on the node shows Terminating, `ws-0` included. The recorders there (`ws`, `sources`, `datalayer`) are recording nothing: a gap in recordings that cannot be fetched again, `ws`'s single copy on that node's disk presumably intact. `mm-diskguard`'s "cannot establish capacity" alarms are the symptom. It needs the human at the machine; when it returns, the StatefulSets' pods should be recreated by k3s, and the gap's span goes into the integrity record (sizes and times only).
- 2026-11-22 17:07 UTC (12:07 EST), advisor: **prodesk7 is back**: it had powered off (the human found it off and turned it on; it booted at about 17:06 UTC (12:06 EST), so it had not hung). k3s recreated the recorders: `ws-0` running since 17:06:52 UTC (12:06:52 EST), restarts 0, writing new files; `sources` and `datalayer` running; the stuck mirror and vault runs cleared; `hl` stays at 0 replicas. **The recording gap** (from file times on `ws`'s volume, sizes and times only): the last write before the outage was 12:59:50 UTC (07:59:50 EST), so `ws`, `sources` and `datalayer` recorded nothing for about 4 h 07 min. The forward window's day files on the Oracle VM were unaffected. Why it powered off is unknown: the node's own logs are the human's to read (the human's rule on homelab files).
- 2026-11-22 17:11 UTC (12:11 EST), advisor (the human allowed reading prodesk7's logs): **prodesk7's power-off left no trace of a cause.** Its previous boot's journal ends mid-stream at 12:58:55 UTC (06:58:55 CST, 07:58:55 EST) with no shutdown sequence; nothing before it from the kernel on temperature, memory, I/O or the watchdog, only etcd applies taking about 700 ms in its last second; its temperatures after boot are 28 to 38 °C; prodesk5 and gmktec were not interrupted (up 8 days). So the cause was local to the node (its supply, cable or strip, or a fault that logs nothing), not the building's power. Suggested to the human: check its power path, and set its firmware to power on after a loss of power, before study 2's forward test depends on it.
- 2026-11-22 17:13 UTC (12:13 EST), advisor: **study 1 exits: CS1.1 is met as written** (judged at market 43; both independent reviews of the evidence, `audit/reviews/2026-11-22-opus-study1-evidence.md` and `-gpt62-study1-evidence.md`, and the bug hunt, `-opus-study1-hunt.md`). Its qualifications, kept beside it in `PROGRESS.md`:
  - **The share met had no fallback:** every one of the 2,421 counted responses came from `claude-opus-5-5` (the pilot's sessions mostly fell back to `claude-opus-4-8`), so the claim is of the agent as served at that share, and does not reach the pilot's searches (CS1.1's own "not claimed").
  - **The size is 0.0431,** corrected by a dated note under CS1.1 (`3341c9e`); the brief's owed Lean statements (L6.1, L6.4, L6.5, L6.6 at 0.0431, L2.8, L2.10) were never written: owed, not blocking the judgment, which reads none of them.
  - **The prior:** the strategy language's guide, which the agent is given, opens with a funding fade of the plant's shape, and 17 of the agent's 18 earning picks read funding; the claim already excludes search apart from prior (architecture 5.4), and every summary keeps that beside it.
  - **Recording limits** (GPT): a killed session's buffered transcript tail could lose model ids (none of the 18 earning sessions was killed); market 1's sandbox never started (a miss, which cost the agent a loss, as written); bubblewrap 0.12.0 from the locked nixpkgs ran sessions from market 2 on, outside the harness hash, with the same flags and observed confinement.
  - **Intervals:** the report's Clopper-Pearson intervals are fixed-sample, so their coverage under the sequential stop is below 95% (about 93.7% in GPT's case).
  - **Next:** the report gains G100's pairs won, inputs and median effects (step 9's items, outside the judged path) and is rerun; the result goes into the paper and `docs/findings.md`; `audit/control-1/` comes to `main` and `study1-build` is kept as an archived branch rather than merged (its Python leaves `main` with study 1); a deletion list for what study 1 was keeping alive goes to the human.
- 2026-11-22 17:18 UTC (12:18 EST), advisor: **the kernel's source-level build boundary is defeated a fifth time** (`audit/reviews/2026-11-22-opus-round15-kernel.md`, built: first-order approximation lets any `Init` constant holding an `autoParam` expose the trigger, 220 of them, reachable by field notation). Rounds 11 to 15 each closed one route and the next review found another: `CLAUDE.md` §1's signal that the design is wrong. Round 16 re-derives it at its cause, with the reviewer's pointer as the hypothesis to weigh: trust no build product except what is re-checked after it (the kernel-checked environment, its attributes) and compile the shipped engine from those definitions in a clean step that elaborates nothing, so code a build runs cannot reach the binary.
- 2026-11-22 17:18 UTC (12:18 EST), the human: **round 16 (the kernel's boundary re-derivation) is stopped for now**; its brief stays at `data/builder/architect-r16-kernel.txt`.
- 2026-11-22 17:23 UTC (12:23 EST), advisor: **study 1's report gains G100's diagnostics** (step 9's items, the evidence review's F4; `study1-report` `a2c8075`, Sonnet): G100's pairs won, inputs and median effects beside the agent's, the latter from a standalone diagnostic outside the judged path (`gate/control/g100_medians.py`, its pairs won, earns, picks and reference medians reproducing every recorded line); `results.jsonl` and `searcher.jsonl` unchanged. **Study 1's audit records come to `main`** (`audit/control-1/`: manifest, calibration, both arms' lines, G100's medians, the report, sha256 `5ecd9aab…`); the code stays on `study1-build` and `study1-report`, archived, not merged.
- 2026-11-22 21:09 UTC (16:09 EST), the human: **Neon architects round 16's kernel half through agy** (brief `data/builder/neon-architect-r16-kernel.txt`: re-derive the build boundary at its cause, answering the fresh Opus's and Neon's own round 15 reviews); a fresh Opus reviews it, Neon being its author. **GPT's remaining budgeted review goes to the study 1 paper section's accuracy** (`paper-study1`). Neon's web-UI reviews of round 15 are filed. `retire-hl` (`da25345`) waits on a rerun of `kernel-py`, whose four crashes look like a dropped remote builder.
- 2026-11-22 17:13 UTC (12:13 EST), builder: **`hl` removed from `ops/live.py`'s WORKLOADS, `CLUSTER.md` and `recorder/RECORDER.md`** (branch `retire-hl`). Its volume stays in `VOLUMES` because the mirror and its capacity alarm still read the retained PVC; the recorder code stays for the Oracle VM. The next `ops/live.py push` carries it, and `apply` does not recreate `hl`. Reverse: revert the commit.
- 2026-11-22 17:33 UTC (12:33 EST), writer (Gemini 4 Neon): **study 1's result synthesized into `docs/whitepaper.tex` (rebuilt `docs/whitepaper.pdf` clean with zero LaTeX warnings, `f59e9a8`) and indexed in `docs/findings.md` (`d127517`)** on `paper-study1`: added the market-43 upper-boundary crossing, arm and model-set summary table, non-judged diagnostics, all five qualifications (no-fallback Opus 5.5 share, strategy-guide funding-fade prior, 0.0431 size note and unwritten Lean statements, fixed-sample interval undercoverage under sequential stopping, unstarted first session counted as a miss plus sandbox-binary and buffered-transcript limits) and scope argument across Study 1, the abstract, introduction, conclusion, stale-tense references and Appendix E, and added Study 1's number-free bridge row to `docs/findings.md`. Reverse: revert commits `f59e9a8`, `d127517` and this entry.
- 2026-11-22 21:14 UTC (16:14 EST), advisor: **merged into `main`: the paper's study 1 section** (Neon through agy; GPT-6.2's accuracy review, `audit/reviews/2026-11-22-gpt62-paper-study1.md`, applied by the advisor in `0fe66c9`: the scope held to the frozen harness as served, no claim on the pilot's searches; coverage not guaranteed; the review count; the summaries naming Opus 5.5 and the funding-fade prior; the seed's reason; the archived source; GPT's budget being spent, its fixes were not re-reviewed) **and `hl`'s retirement from the workloads** (`da25345`; `kernel-py`'s four crashes were the remote builder: 29 passed on rerun).
- 2026-11-22 21:16 UTC (16:16 EST), the human: **the Oracle VM is retired.** Its units `mm-recorder`, `mm-datalayer`, `mm-sources` and `mm-clock.timer` were stopped and disabled at 21:16 UTC (16:16 EST), and a final `ops/oci/pull.sh` completed. No current study reads its data (study 2 reads the cluster's `ws`, the archive and `mmvault`; the pilot's forward window has no finalist to confirm). The VM stays up only because it holds the only copy of the forward window's Hyperliquid day files, kept off this PC by `forward-window.exclude`; on 2027-02-01, when the window ends, they are pulled and the VM terminated (recordings are never deleted). Reverse: `sudo systemctl enable --now` the four units.
- 2026-11-22 21:16 UTC (16:16 EST), advisor, housekeeping: the zero-replica `hl` StatefulSet deleted from the cluster (its PVC's retention policy is Retain: `hl` 50Gi stays bound); study 1's branches tagged `archive/study1-build` and `archive/study1-report` and pushed.
- 2026-11-22 21:17 UTC (16:17 EST), advisor: **the owed items, placed.** The deletion list's draft (a fresh Opus, `erasure-g`) and study 1's owed Lean statements (Sonnet, `study1-lean`) are being written. Waiting on a precondition, and carried there: `arithmetic.py.txt`'s `TestLedger` and `construction_a` to K1's corrected fold (`~/.cache/mm-r15k/k1_fold.py`) when `rearchitecture` and `rearchitecture-s2` merge; study 2's lot-size cost (a size-decimals change ending the forward test) into the next kernel round's brief after Neon's round 16; kernel v2's efficiency fixes after step 5 merges; B4's 24 GB `SHA256SUMS` checked once per host at B4's next rerun (step 5x). prodesk7's power and the disk purchase are the human's, later.
- 2026-11-22 21:26 UTC (16:26 EST), builder (Sonnet): **study 1's owed Lean statements proved** in `reference/lean/Ref/Study1.lean` (flake check `lean-proofs`; core Lean only, no `sorry`, no `native_decide`): L6.1 (neither boundary is ever an equality, all counts), L6.4 dominance, L6.5 concordant removal, L6.6 (size below 431/10000 over the `2^100` win-or-loss sequences, with the count between 0.04307 and 0.04308 of them; the brief's 43/1000 restated per the CS1.1 note), L2.8 (a pick and its negation never win a pair; counts sum to at most 57; never both earn; effects as integers in one unit), L2.10 (sum of C(57,k), k from 39 to 57, times 200 at most `2^57`). Reverse: revert the commit.
- 2026-11-22 21:30 UTC (16:30 EST), advisor: **study 1's owed Lean statements are proved and merged** (`reference/lean/Ref/Study1.lean`, Sonnet, `def770c`; `lean-proofs` passes; only `propext`, `Quot.sound`, `Classical.choice`): L6.1 (no boundary hit exactly), L6.4 (dominance), L6.5 (dropping concordant markets), L6.6 (the worst-null size below 0.0431, the exact count strictly between 0.04307 and 0.04308), L2.8 (a pick and its negation never both earn; effects as integers in one common unit, the comparison being scale-free), L2.10 (the majority rule's bound). The paper's sentence that they were unwritten and the qualification in `PROGRESS.md` follow.
- 2026-11-22 21:34 UTC (16:34 EST), advisor: **the 2026-11-22 deletion list is drafted** (`erasure-g` `fbb679c`, pushed; a fresh Opus; nothing deleted): phase A now (the cluster's agent runners and prose the retirements made false, ≈555 Python lines), phase B to a new tag `archive/pilot` (`mm`, the gate, the sandbox, most of `reference/`, the store pipeline: ≈14,700 Python and 5,047 Rust lines, per the human's 2026-11-14 rule that `mm` leaves after study 1's last judged run), phase C on 2027-02-01 (`ops/oci/`); `flake.lock` moved once, deliberately, before study 2's freeze, not now. It waits on the human. **Raised to the human:** an idle Always Free VM may be reclaimed by Oracle, which would lose the forward window's only copy; to pull it now into a sealed place or keep the VM busy.
- 2026-11-22 22:00 UTC (17:00 EST), the human: **the Oracle VM's forward-window files are on this PC**, in `~/embargo/oci-forward-window/` (mode 700, outside the repository and `data/`, with a README stating the embargo): all 22 Hyperliquid day files in the window, 2.1 GB, sha256 equal to the VM's for every file (integrity only; none opened). The idle VM's possible reclamation no longer risks the only copy; nothing remains on it that is not on this PC, so terminating it is the human's call. Phase C of the deletion list (`ops/oci/`) can then follow without waiting for 2027-02-01.
- 2026-11-22 22:27 UTC (17:27 EST), builder (Sonnet): **item 1 of the deletion list (phase A): the agent runners leave the cluster tooling.** `ops/live.py` loses the `agent-series` workload, the runner branches of `pod_spec`, `run_pod`, seeding, the gates and the sandbox view (672 to about 330 lines); `ops/test_live.py` loses their tests; `CLUSTER.md` loses the runner, credential and gate sections; `flake.nix`'s image drops claude-code, bubblewrap and the Nix database. Takes effect with the next image (it builds). Reverse: revert the commit.
- 2026-11-22 22:27 UTC (17:27 EST), builder (Sonnet): **item 2: three sentences the Oracle VM's retirement made false are rewritten** (`recorder/RECORDER.md`, `CLUSTER.md` clock and availability). Reverse: revert the commit.
- 2026-11-22 22:28 UTC (17:28 EST), builder (Sonnet): **item 3: `docs/future-work.md` follows study 1's result**: the DSL-for-agents idea moves to Rejected (its condition, a futility or undecided end, did not occur), and two conditions that now hold lose their clause. Reverse: revert the commit.
- 2026-11-22 22:56 UTC (17:56 EST), builder (Sonnet), on the advisor's change of plan (item 7 dropped): **`criteria/` deleted wholly.** Every criterion it tested belongs to the finished pilot, judged and recorded in `audit/criteria.md` and `audit/decisions.md`; its tests only re-read append-only evidence, so they are archival and live at `archive/pilot`. No `criteria/pilot.py` was written. `flake.nix` loses the `criteria` check, `pyproject.toml`'s testpaths and `CLUSTER.md`'s check list follow. Reverse: revert the commit.
- 2026-11-22 22:59 UTC (17:59 EST), builder (Sonnet): **item 6, `ops/`:** `ops/jobs.py` (the pilot's cluster sweeps), `test_jobs.py`, `runaway.py`, `test_guard.py` and `test_session_build.py` deleted; `REGISTRY`, `kubectl`, `sha256` and `push` moved into `ops/live.py`, their only caller. Done first of item 6's directories because the others' tests import it; the order of the rest follows imports (kernel, reference, gate, sandbox, ingest, root files), each commit carrying the `flake.nix` lines it makes dead. Reverse: revert the commit, or take the files from `archive/pilot`.
- 2026-11-22 23:06 UTC (18:06 EST), builder (Sonnet): **item 6, `kernel/` tests:** `kernel/tests/{cli,timing,test_rust.py,test_mutants_*.py}` and `kernel/mutants/` deleted (the `kernel-cargo`, `kernel-mutants` and `kernel-py` checks and `srcMutants`, `srcKernel` go with them); the Rust source waits one commit, because `gate/` still builds it. Their judged runs are recorded in `audit/stage1/` and `audit/stage6/`. Reverse: revert, or take from `archive/pilot`.
- 2026-11-22 23:11 UTC (18:11 EST), builder (Sonnet): **item 6, `reference/`:** `differential.py`, `edge_markets.py`, `tests/`, `__init__.py` and `mmdump/` deleted, with the `reference` check, its cargo vendor directory and `fundingInputs` (the stage 2 funding blob's `requireFile`). `reference/lean` and `SEMANTICS.md` stay (`refmm`, `lean-proofs`). The judged C6.4 runs are recorded in `audit/stage6/`. Reverse: revert, or take from `archive/pilot`.
- 2026-11-22 23:16 UTC (18:16 EST), builder (Sonnet): **item 6, `gate/`, `sandbox/` and the kernel's Rust, in one commit** (the list's one commit per directory is impossible here: `sandbox/tests` import `gate`, `gate` builds the Rust kernel, the kernel's fixture exporter imports `gate`, and `ops/style.py` imports both, so no one of them leaves with the suite green). Deleted: `gate/` except `compute.py` (moved to `ingest/compute.py`, with its thread-lock test; the campaign-lock test went with the campaigns), `sandbox/`, `kernel/mm`, `Cargo.*`, `strategies/`; `conftest.py`'s `build_once`, `session_build`, `built_kernel`; the `gate` and `sandbox` checks and the cargo scaffolding in `flake.nix` (`kernelOnly`, `cargoDeps`, `cargoTools`, `kernelTarget`, `pytestCheck`'s `kernel`, `prebuilt`, `vendor`); `ops/style.py` no longer excludes the stage 3 harness, `gate.search` or the sandbox. `kernel/` keeps `CANONICAL.md`, `DSL.md`, `INVARIANTS.md` and the red-team programs. The frozen stage 3 harness, `search.identity` and the pilot's kernel leave whole, under `archive/pilot` (`5295096`). Reverse: revert, or take from the tag.
- 2026-11-22 23:19 UTC (18:19 EST), builder (Sonnet): **item 6, `ingest/`:** the pilot's store pipeline deleted (`universe`, `rules`, `backfill`, `availability`, `execution`, `witness`, `holdout`, `store`, `checks`, `fallback`, `events`, `labels`, `sources_backfill`, `sources_avail`, `sources_coverage`, `databento`, `hl`, `record`, `policy`, `units`, `dbnconv/`), their tests and `policy.json`; the `record` tests and mode trimmed from `test_live.py`, `test_recorder_spec.py` and `test_crash_recovery.py`; `test_terms.py` names the Hyperliquid host as a literal (the certificate test stays); `ops/style.py` now excludes only the code the recorder image loads. `datalayer.py`, `sources_record.py`, `live.py` and `terms.py` are untouched, byte for byte (deployed). `events.derive`'s `code_sha256` identity leaves whole under `archive/pilot`. Reverse: revert, or take from the tag.
- 2026-11-22 23:19 UTC (18:19 EST), builder (Sonnet): **item 6, `cli.py`:** every command but `archive-fetch`, `sources-record` and `datalayer-record` deleted (199 to about 50 lines); the pods' commands are unchanged. (`conftest.py`'s build helpers went with `gate/`.) Reverse: revert, or take from `archive/pilot`.
- 2026-11-22 23:20 UTC (18:20 EST), builder (Sonnet), on the advisor's instruction with `criteria/`'s deletion: **`venue/` files that lost their last reader are deleted:** `hyperliquid/rules.json` and `execution.json` (read by the deleted kernel, gate, store pipeline and `criteria/`; `kernel2`'s tests read `meta-2026-11-16.json` instead and only mention `rules.json` as what the reader must not use), `sources/databento.json`, `discourse_map.json` and `snapshot_map.json` (read by the deleted `ingest` modules and tests). Kept: `sources.toml` and everything under it the certificates cite (`derived.md`), `datalayer.json` (the deployed recorder), `meta-2026-11-16.json`. Checked on `main` and on `kernel2-step5`, `kernel2-build`, `rearchitecture-s2`, `recorder-urgent`. They remain at `archive/pilot`. Reverse: restore them from the tag.
- 2026-11-22 23:24 UTC (18:24 EST), builder (Sonnet): **item 8, `flake.nix`'s remainder:** the pinned `claude-code` package, its dev-shell and checks entries, the Rust toolchain and `RUST_SRC_PATH` leave the dev shell, and `pythonFor` drops the `arch` override (StepM patch), `numpy`, `scipy`, `pandas`, `statsmodels` and `pyarrow` (checked by building the suite without them: ingest and ops pass, mypy clean, none importable); `pyproject.toml`'s mypy override keeps only `polars`. `bubblewrap` stays in the dev shell for `ops/gpt.sh`. `hypothesis` stays (the human's call; nothing imports it). `nix eval --raw .#packages.x86_64-linux.mmrec.outPath` is `/nix/store/2ayr3kn2dx762d4cxnjsmxp7v1h1dhn3-ocaml5.4.1-mmrec-0` before and after; `flake.lock` is untouched; the image builds. Reverse: revert the commit.
- 2026-11-22 23:24 UTC (18:24 EST), builder (Sonnet): **item 9, `CLUSTER.md`'s remaining lines:** the batch-job sentence, the test section's checks list, the funding-blob and Rust bullets follow the deleted pilot. Reverse: revert the commit.
- 2026-11-22 22:01 UTC (17:01 EST), the human: **the goal is the eventual extinction of Python** in this repository. Phase B leaves about 5,200 lines (the two live Python recorders, the mirror and guard, the archive reader, `criteria/`); each is ported to OCaml or Lean as its turn comes, and no new Python is written (as of 2026-11-12). Deletion phases A and B approved by the human; the advisor tagged `archive/pilot` at `5295096` and removed study 1's merged branches and worktrees (their tags keep them); a Sonnet builder executes the rest on `erasure-g`, and `criteria/pilot.py` gets one fresh review before merge.
- 2026-11-22 22:01 UTC (17:01 EST), advisor: **Neon architects study 2's round 16 through agy too** (the human's condition: it did as well as Opus would have). Its interrupted kernel run had committed round 15's carried changes cleanly and settled the central experiment directly: the round 15 exploit, replayed into a pristine environment and compiled there, ran the honest code, so the boundary can rest on what is re-checked after the build rather than on reading source. That is the derivation the fresh Opus review asked for. The two halves run one after the other (one agy run at a time); a fresh Opus reviews each.
- 2026-11-22 22:12 UTC (17:12 EST), the human: **the Oracle VM is terminated.** Before it, one last pull ran and every one of the VM's 4,654 files was checked by sha256 against a copy on this PC (`data/live-oci/`, and the forward-window days embargoed in `~/embargo/oci-forward-window/`): none missing or different. Deleted: instance `mm-recorder` with its boot volume, `mm-subnet`, `mm-igw`, `mm-vcn`, budget `mm-free-tier-guard`; this PC's `mm-oci-pull` timer disabled. Irreversible (re-provisioning makes a new VM, not this one). Phase C of the deletion list now runs early on `erasure-c`; until its `diskguard` reaches this PC, the guard's stale-pull alarm will fire and is expected.
- 2026-11-22 22:12 UTC (17:12 EST), advisor: **`criteria/` leaves with the pilot instead of being ported** (the deletion list's item 7 dropped). Every criterion its tests check belongs to the finished pilot, already judged and recorded here and in `audit/criteria.md`; the tests only re-read append-only evidence, which git already protects, so porting eight frozen values to keep them alive would preserve dead code (`CLAUDE.md` §2). Reversible: they stay whole at `archive/pilot`. Study 2's criteria get their tests in OCaml when they are committed.
- 2026-11-22 22:26 UTC (17:26 EST), builder: **phase C of the deletion list done early** (the Oracle VM was terminated 2026-11-22 after every file was verified by sha256): `ops/oci/`, `ops/test_oci_pull.py`, `diskguard.stale_pull` and its tests, the `mm-oci-pull` unit, the `oci-pull` app, the `recorder` and `cloud` dev shells, and `CLUSTER.md`'s Oracle lines are removed; reverse with git history. `data/live-oci/` and the SSH key are the advisor's.
- 2026-11-22 22:36 UTC (17:36 EST), the human: **study 2's round 16 goes to a fresh Opus architect** instead of Neon (Neon keeps the kernel half). Stopping the queued Neon run, the advisor also stopped Neon's kernel run mid-experiment (`timeout` passes a signal to its child); its experiments and an uncommitted edit were on disk, and it resumed with them named. Neon, which did not build it, reviews study 2's round 16.
- 2026-11-22 23:01 UTC (18:01 EST), advisor: **style gates on `main`'s two remaining trees**, merged after the full suite passed (69 local tests, every flake check including the new `recorder-style`): `recorder/` now has kernel version 2's `ocamlformat` 0.29.0 (janestreet), `ppx_js_style` lint and warnings as errors (9 findings, all in tests, fixed at their cause; `src/` and `bin/` reformatted only, nothing redeployed); `reference/lean` builds with `warningAsError` (about 150 warnings fixed; all 464 statements' text identical, 69 theorems lose an unused `Inhabited` argument and so become more general). When kernel version 2 merges, its `mm2-style` and `recorder-style` become one check.
- 2026-11-22 23:27 UTC (18:27 EST), advisor: **deletion phases A and B merged into `main`** (`erasure-g`, 13 commits plus a merge of `main`; −26,616 lines; the full suite passed on the merge): checked that every row of the list's item 5 survives, the deployed Python recorders are byte-identical and `mmrec`'s store path and `flake.lock` are unchanged. The merge also drops `hypothesis` (nothing imports it) and `CLUSTER.md`'s sentence on reading mirrored hosts like `data/live-oci` (its reader left). Item 9's `CLAUDE.md` lines rewritten (frozen identities at `archive/pilot`, `ops/jobs.py` and `harness_hash` gone, `ingest/compute.py`, the Tech paragraph's state after the tag) and `PROGRESS.md` brought to the current state. Python on `main`: about 4,600 lines; Rust: none. Left for the human: item 1's cluster hardening and Secret, and the batch namespace and NFS export with no user. Stale `gate/`-era path citations in specs are swept when each spec is next revised.
- 2026-11-22 23:34 UTC (18:34 EST), the human: **the cluster cleanup of the deletion list's items 1 and 9 is done** (Homelab `780be55`): Secret `claude-token` and the finished Jobs `agent-real` and `agent-series` deleted; `prodesk7`'s sandbox AppArmor and seccomp profiles removed and `kernel.apparmor_restrict_unprivileged_userns` back to Ubuntu's 1 (a sandboxed Nix build there still succeeds); `moneymachine-live` enforces `restricted` (a server dry run warned on no running pod; the recorders kept running); the batch namespace `moneymachine` pruned with its two `Retain` NFS PVs, the data under `/srv/moneymachine/{inputs,results}` untouched; this PC removed from `k3s_agents` and its VXLAN and kubelet rules deleted on all three servers. Left with the human: this PC's NixOS exports of `inputs` and `results` and its k3s `join`/`leave` (dotfiles repo), which nothing uses now.
- 2026-11-23 01:49 UTC (20:49 EST), the human: **`audit/program/arithmetic.py.txt` becomes a record, not living Python.** Its ledger model (`Books`, `TestLedger`, `GuardRule`, `construction_a`) duplicated K1's fold, which kernel version 2 states and proves in Lean, and fell behind it (the reserve and the sale fix): it is deleted, by round 17's kernel half, and the Lean laws are the reference (the owed `k1_fold.py` item goes with it). The derivations of the design's numbers and test 12's input generator (its inputs stored by hash, `data/x4-inputs/test12/`) stay until study 2's criteria are frozen; at that commit the file is frozen as a record, append-only like the audit record, and answers the Python extinction plan's H1. Until then it runs outside the dev shell, which no longer carries numpy or scipy: `nix shell --impure --expr '(builtins.getFlake (toString ./.)).inputs.nixpkgs.legacyPackages.x86_64-linux.python3.withPackages (p: [ p.numpy p.scipy ])' -c python3 audit/program/arithmetic.py.txt` (the pinned nixpkgs, so `flake.lock` does not move). Reverse: restore the classes from git.
- 2026-11-23 03:26 UTC (22:26 EST), advisor: **access record (Holdout; `audit/criteria.md` stage 3, live recordings).** The Python-extinction architect (a fresh Opus subagent, planning ports, changing no brief, strategy, universe, execution assumption or finalist) opened the mirrored datalayer poll logs `/srv/moneymachine/mirror/datalayer/` (2026-10-28 to 2026-11-23, forward-window days included) between 02:06 and 03:11 UTC on 2026-11-23 (21:06 and 22:11 EST on 2026-11-22) and parsed `feed` and `sent` on every row, `url` and `status` on the two GDELT feeds. No body, price or return was read; its brief had allowed names and sizes only, and it disclosed this itself. The advisor then read, from the same logs, counts by status and the file-name and send times of the GDELT feeds, to check its claim (integrity: status and gaps). No figure from these rows enters a research decision; the plan rests on none of them. Future briefs for planning sessions state "names and sizes only, no poll rows" in those words.
- 2026-11-23 03:26 UTC (22:26 EST), advisor: **the datalayer recorder misses about 40% of GDELT's export files** (957 of 2,410 fetches answered 404, every day since 2026-10-28). Cause: GDELT's `lastupdate.txt` names an export up to several minutes before it can be fetched (median fetch 134 s ahead of the file's own timestamp), and the recorder fetches each named file once and never retries. Nothing is permanently lost: four sampled files, one recorded as 404, answer 200 now (terms: `venue/sources.toml`, GDELT, "unlimited and unrestricted use"), so the missed files can be backfilled, with known-at at the backfill (the index's own dates stay as first-known). The recorder is not changed now; `mmdata`'s spec must retry a named file until 200 (or the next index), and the plan's decision D1 (polls drift and can skip a file) is taken with it.
- 2026-11-24 18:06 UTC (13:06 EST), advisor: **Python's extinction, steps 0 and 2 merged** (`0c04ffa`; plan revision 3 `2941cad`; tests by one Sonnet session, the build by another, both checked by the advisor). `python-left` lists 24 Python files; `ops/check-times.sh` replaces `commitcheck.py` and its tests. The advisor found the first build failed open where the Python failed closed (git or a file read failing, twice, the second under `set -e` cleared inside `$(...)`), each fixed from a failing test. `nix run .#test` on the merge: all checks passed, 27 local tests, 35 script cases. Reversal: revert the merge.
- 2026-11-24 18:49 UTC (13:49 EST), advisor: **Python's extinction, step 1a merged** (`7852b08`; tests by one Sonnet session, the build by another, checked by the advisor). `apply`, `push` and `manifests` in the flake, beside `ops/live.py`, which stays until a real deploy has gone through the new apps (1c). The first `check-workloads.sh` listed bad settings and let 9 of the advisor's 10 broken manifests through; it is now closed-world (every field fixed and compared whole, or free by name), each gap a test first: 74 mutation cases, and all 40 advisor probes refused. **1b:** `kubectl diff` of all six workloads at their running digests, through the flake's `apply` with a `kubectl` that can only `diff`, shows no difference; a wrong digest shows exactly the image changing. Nothing was deployed. `nix run .#test` on the merge: all checks, 27 local tests, every script. Reversal: revert the merge.
- 2026-11-25 02:12 UTC (2026-11-24 21:12 EST), advisor: **access record and check, TON's funding rows before 2026-08-01** (owed by kernel round 20, its assumption V25). Round 20 (`rearchitecture` `e9f2e8c`) found that study 2's rounds 14 to 20 end a delisted coin when its funding history goes silent, while the venue keeps writing rows of rate and premium 0.0 after a delisting (`audit/criteria.md`, stage 0, the revision of 2026-10-19); the advisor had missed it in every round. Read: `data/study2/funding-history/TON-*.json` (hashes match; no row at or after 2026-11-01), only rows before 2026-08-01, printing counts and times and no value. 2,880 hours from 2026-04-03, none missing; rate and premium zero in all 1,117 hours from 2026-06-15 11:00 UTC (07:00 EDT) to the last read, and the rate in none before. TON is flagged in `venue/hyperliquid/meta-2026-11-16.json`. So the premise is false on one universe coin and V25 holds on it; other coins' delistings are unread beyond the pilot's FTM.
- 2026-11-25 18:18 UTC (13:18 EST), the human and coordinator swarm: **Project Reset — bounded governance, MPFR Kernel v2 sub-flake, Study 2 spec freeze, live recorder hardening, and research pivot.** Implemented across five parallel worker branches (`63a1cbf`, `13bbbf7`, `6ff31d6`, `0dbb05b`, `70c561f`) and verified by an independent read-only Gemini 4 Neon audit (9 Blockers fixed on `main`):
  1. **Governance (`CLAUDE.md`):** Replaced the long-lived multi-compaction advisor model with stateless coordinator sessions; established an explicit **honest-but-buggy** threat model (guarding against accidental implementation, leakage, statistical, and recording faults, not malicious compiler exploits inside our own build pipeline); adopted a Bounded Review Protocol (bundles < 50 KB, Blocker vs Non-Blocker grading, max 2 review rounds with escalation to the human, and Prototype-Before-Spec); set a functional-first stack (Lean 4 core, OCaml CLI/recorders/ops, Nix builds/manifests, pinned MPFR `exp`/`log`, zero new Python with `python-left` preserved) plus a Sequencing Rule so Phase 2 OCaml ports never preempt active studies or urgent live fixes.
  2. **Kernel v2 (`kernel2/`, `audit/program/{kernel-v2.md,briefs/3-kernel-v2.md}`):** Decoupled `kernel2/` into its own Nix sub-flake (`kernel2/flake.nix` + `kernel2/flake.lock`, sha256 `415c302c...`, pinning Lean 4.34.0, OCaml 5.4.1, and `pkgs.mpfr`/`pkgs.gmp`; factored `engineStatic` across `mm2` and `mm2-style`, and excluded `./kernel2` from root `prose` while keeping `python-left` scanning repo-wide with 0 Python files in `kernel2/`); dropped the 8-round compiler-replay sandbox (`engine.kexp`/`CleanPrelude`/`stage2-clean`) in favor of `kernel2/lean/check-proofs.sh` (`collectAxioms` + static allowlist scan + negative fixtures); linked pinned `pkgs.mpfr` (`kernel2/lean/c/mpfr_ops.c`, `mm2_mpfr_exp`/`mm2_mpfr_log`) rounded once to IEEE binary64, reducing Test 12 (`x4_local.exe` over 3,265,655 arguments) from 15 CPU-days to **1m 16.3s**.
  3. **Study 2 spec freeze (`audit/program/{ledger.md,architecture.md,briefs/4-study-2.md}`, `kernel2/KERNEL.md`):** Consolidated `rearchitecture` (`e9f2e8c`) + `rearchitecture-s2` (`844bd06`) strictly append-only in `audit/program/ledger.md` (zero edits to Rounds 1–20), superseded `mm-program-s2`'s stalled Round 21 merge, folded Kernel Round 20's simplifications (`meta` fixed at registration with `TON` flagged out, quiet-day midnight coin-end rule, day-late `unsettled` hour rule, Hierholzer `chained` + pre-chain conflict rejection), and simplified forward capture/replay to deterministic single-host monthly replay with SHA-256 capture manifests (leaving committed `CS2.1`–`CS2.3` in `audit/criteria.md` intact).
  4. **Urgent live capture & Phase 2 sequencing (`recorder/`, `ingest/datalayer.py`, `audit/program/python-extinction.md`):** Hardened `mmrec`/`mmvault` with per-request `libcurl` (`Curl`), `jsont` RFC 8259 JSON parsing bounded to depth 64, RFC 6455 `Sec-WebSocket-Accept` verification and 3-state TLS probe caching, zero-allocation single-pass `route.ml`, D369 4-state streams (`Complete`, `Cut`, `Malformed`, `Corrupt`), monotonic `<run>` IDs, `caml_alloc_custom_mem` GC accounting in `zstd_stubs.c`, and zero `with _`/`exception _` catch-alls in `recorder/src/` and `recorder/bin/`. Fixed the ~40% GDELT 404 loss in-place in `ingest/datalayer.py` (fixed-tick `pending` retries up to 10 attempts without shifting `every_h`, plus `last_polls` fix ignoring retry timestamps for `/index` feeds on restart). Brought in `python-extinction.md` Rev 3 (`2941cad`) re-sequenced to Phase 2 (after Study 2 freezes and Phase 1 live fixes deploy).
  5. **Paper & reopened research (`docs/{whitepaper.tex,whitepaper.pdf,findings.md,future-work.md}`, `audit/program/briefs/{5-earlier-cutoff.md,6-unhinted-search-dsl.md}`):** Corrected `docs/whitepaper.tex` on the pilot's six write-denied reading-agent sessions (clarifying throughput remains unmeasured rather than measured at zero), updated Kernel v2 prose for pinned MPFR + honest-but-buggy proofs, moved earlier cutoffs to an active parallel study, rebuilt `docs/whitepaper.pdf`, and staged concrete ready-to-run designs for the Earlier-Cutoff arm (cutoff <= 2024-06-30, 760-day pre-embargo holdout `[2024-10-01, 2026-10-31)`) and Study 1 Offline Diagnostic + Unhinted Cell 2 + Agent DSL Surface A/B. Reverse: revert the Project Reset merges on `main` (never deleting append-only `audit/` history).
- 2026-11-25 21:23 UTC (16:23 EST), the human and coordinator: **Live rollout of `datalayer`, `ws`, and `vault`, Opus 5.5 whitepaper sync, and repository/GitHub cleanup.**
  - **Live cluster (`moneymachine-live` on `prodesk7`):** Pushed image `d8bbc35` (`sha256:a30690f1b9f7a24f5c74c8dac22d0538ffaa333c0d00beeb549a9ca17695c430`) via `nix run .#push` and applied `datalayer`, `ws`, and `vault` via `nix run .#apply` (`sources`, `mirror`, `mirror-verify` untouched). Verified `statefulset/datalayer` (`datalayer-0`) and `statefulset/ws` (`ws-0`) `1/1 Running` (`0` restarts) at the new digest and `cronjob/vault` configured; unblocks `python-extinction` step 1c (`ops/live.py` deployer retirement). Rollback digests: `datalayer` `sha256:41992475e4e34dbda9f64f99dd850609a8e61e9a1936aff434bbe0308b4df099`; `ws`/`vault` `sha256:9a6e0b2aa7a3d7ec67a8bae2c3220bcc9035b10bc9d33d0191ec8e2d720767d0`.
  - **Whitepaper (`docs/whitepaper.tex`, `docs/whitepaper.pdf`):** Dispatched Claude Opus 5.5 (`claude -p`) to align the abstract, intro, Kernel v2 section (registration-fixed coin rules, quiet-day midnight end, 5 bar assumptions, frozen spec vs foundation Steps 0–5 built and Steps 6–10 remaining), pre-registration threat model/bounded-review subsection, Study 2 venue/timing/status/limitations paragraphs, and conclusion; rebuilt `docs/whitepaper.pdf` (`d8bbc35`).
  - **Worktrees & branches:** Removed the 5 legacy worktrees (`mm-k2-step5`, `mm-program`, `mm-program-s2`, `mm-python-plan`, `mm-rec-urgent`) and deleted the 6 merged/superseded branches (`kernel2-build`, `kernel2-step5`, `python-extinction`, `rearchitecture`, `rearchitecture-s2`, `recorder-urgent`) locally and on `origin`, leaving `main` synced with `origin/main` and all `archive/*` tags preserved.

- 2026-11-27 22:18 UTC (17:18 EST), the human and coordinator: **Pivot to Unified Multi-Modal Quantitative Data Fabric & Agentic Quant Platform, repository restructure, and polyglot language hierarchy.**
  1. **Strategic pivot & research posture (`AGENTS.md`, `CLAUDE.md`, `README.md`, `docs/future-work.md`):** Undid scope-tightening and Python/tooling bans; retired `ops/test-python-left.sh`. Opened exploration across five Strategy Pods (Pod A macro vintage revisions, Pod B clinical trial & SEC catalyst graph, Pod C supply-chain & geospatial nowcasting, Pod D prediction-market calibration, Pod E microstructure/funding regimes) backed by strict bitemporal PIT causality and proper out-of-sample scoring (`Brier`, log loss, `brier_skill_vs_crowd`).
  2. **Repository restructure (`subprojects/confirmation-wall/`, `pods/`, `fabric/`):** Moved `kernel2/`, `reference/`, and `kernel/` into `subprojects/confirmation-wall/{kernel2,reference,kernel-v1}` with git history preserved (`docs/findings.md` path reference updated), positioning the confirmation-wall / A18 Bar Market verification engine as a plug-in verification subproject alongside live collectors (`recorder/`, `ingest/`). Kept `ops/workloads.nix`, `cli.py`, `data/`, `~/embargo/`, `docs/whitepaper.*`, and existing `audit/` records intact.
  3. **Polyglot language hierarchy:** Established **OCaml 5** as default systems language (`recorder/`, `fabric/ocaml/` `mmfabric` Zstd CAS + PIT reference core & CLI), **Lean 4** (`fabric/lean/Fabric/Causal.lean` + `subprojects/confirmation-wall/{kernel2,reference}`) for concise, axiom-free formal proofs without compiler-boundary rabbit holes, and **Python 3.13** (`fabric/`, `pods/`, `ingest/`) scoped to ML/stats (`numpy`, `scipy`), DuckDB PIT catalog (`core.pit_latest`, `core.pit_edges`, `core.pit_expectations`, `bitemporal_asof_join`), Tantivy PIT lexical search, `EntityBlinder`, hash-chained SQLite `ForecastLedger`, 6-tool FastMCP service, and bridges (`datalayer_bridge`, `hyperliquid_bridge`, `kernel2_pod`).
  4. **Pragmatic licensing (`ingest/terms.py`, `ingest/datalayer.py`, `fabric/manifest.py`):** Replaced hard runtime certificate blocks (`certify` `PermissionError`) with descriptive `license_class` provenance tagging (`PUBLIC_DOMAIN`, `CC_BY`, `PERSONAL_RESEARCH`, `NON_COMMERCIAL`, `COMMERCIAL_API`, `RESTRICTED_INTERNAL`) paired with HTTPS/hostname validation (`validate_url`), enabling open research exploration while preserving license filtering (`PodView.allowed_licenses`).
  5. **Reverse:** Revert the pivot commits on `main` (`git mv` back `subprojects/confirmation-wall/{kernel2,reference,kernel-v1}`, restore `ops/test-python-left.sh` and `ingest/terms.py` certificate gates); append-only `audit/decisions.md` history stays intact.
- 2026-11-27 22:30 UTC (17:30 EST), the human and coordinator: **Remove root `README.md` and add offline Markdown Wiki & OCaml docs server (`wiki/`, `mmwiki`).**
  - Removed `README.md` at repository root (research onboarding lives in `AGENTS.md`, `CLAUDE.md`, and `wiki/index.md`).
  - Added [`wiki/`](wiki/index.md) (`wiki/index.md`, `architecture.md`, `adrs/{index,0001..0004}.md`, `quirks.md`, `research/index.md`, `operations.md`) consolidating architecture notes, ADRs, behavioral quirks, research hubs, and operational runbooks.
  - Built [`wiki/server/`](wiki/server/) (`mmwiki`) in OCaml 5 using pinned `cmarkit` and `tiny_httpd` with strict `-warn-error +a`, `ocamlformat`, `ppx_js_style`, path-traversal/dotfile/`data/` blocking, HTML + JSON index/search endpoints, CLI (`serve`, `index`, `search`), and `flake.nix` checks/apps (`mmwiki-tests`, `wiki-style`, `nix run .#wiki`).
  - Reverse: remove `wiki/` and restore `mmwiki` exclusions from `flake.nix`.
- 2026-12-11, GPT-6.3 Astra coordinating under the user's lab-recovery brief:
  **One shared root, fresh scoped workers, a running experiment before more
  architecture.** `CLAUDE.md` links to `AGENTS.md`; `agy` reads the latter
  directly. [Context pilot](context/2026-12-11-results.md): all nine Opus
  solutions passed; the ceiling leaves broader instruction effects unresolved.
  Use scoped Opus 5.5 high and Gemini 4 Neon high packets by default for
  second opinions. Reopen the guidance if a reproducible task fails without it.
  - Correct the earlier readiness claim: `47e2ae9` repairs capture formats
    and ledger timing, `c0b56ec` freezes bar vintages at each close. A18
    staging is not verified execution. Reopen on an engine round trip.
  - Prefer a [small selection experiment](context/2026-12-11-selector.md)
    over expanding every pod. `b7e21e4` added a synthetic forecast loop and
    descriptive Study 1 diagnostics. No new judged claim or change to release
    conditions. Reconsider selection if fresh balanced trials show no added
    value over cheap rules. [Next tests](../docs/future-work.md).
- 2026-12-11, user direction, GPT-6.3 Astra coordinating: default to functional
  implementations. Python and shell scripts only when strictly necessary.
  [ADR 0002](../wiki/adrs/0002-polyglot-language-hierarchy.md) now supersedes
  the Python-for-analytics default. Use Astral `ty` 1.0 for remaining Python.
  - Replaced the style discovery script with a Nix file set and migrated
    the Study 1 diagnostics, packet runner and Git checks to OCaml. Preserve
    replay identities; the original `ops/context.sh inventory` command in
    the context pilot is now `nix run .#guard -- inventory ff4aa41`. Its
    output matched byte for byte. [Migration boundaries](../wiki/architecture.md).
  - [Three training-selected disagreements](context/2026-12-11-disagreement.md)
    exercised two selectors and one agent. The next step is unscreened
    calibration before any comparative claim. No change to judged criteria.
- 2026-12-11, GPT-6.3 Astra coordinating the user's parallel wave:
  [unscreened calibration](../docs/future-work.md) at `386048b` found the
  penalty saved costs on noise but lost on majority signals. Separate
  abstention from ranking before deciding whether to fund agent trials.
  `cc10d69` tested synthetic registration and settlement only; retain the
  Python ledger until broader parity. `44e9bd0` moved storage to the OCaml
  CAS after cross-reading generated bytes; `24cd3cc` closes a retry sync gap.
  `5e2c2e7` validates manifests before construction. `bcd7a20` needs Home
  Manager activation and human notification verification before retiring
  the installed Python alarm. Revert individual ports if parity fails.
  - User-requested rolling package reboots: `prodesk7` recorder replacements
    created 2026-12-12 02:01:30 UTC (Dec 11 21:01:30 EST), started
    02:03:37 UTC (21:03:37 EST). Mark the maintenance interval as a possible
    capture gap. All three pods Ready, mirror and vault subsequently succeeded.
    These are control-plane times, not a measurement of missing observations.
  - Cleanup: the launcher cited by the [prewarm review](reviews/2026-11-08-gpt-prewarm-build.md)
    and `gpt-logs/` moved from `~/repos/` to the private local archive
    `~/.local/share/moneymachine/archive/2026-11-gpt/`. No change to release
    rules or to the sealed recordings.
- 2026-12-11, GPT-6.3 Astra, user-requested Wave 4 planning and tracking.
  At `5ab8a9b` changing a later synthetic quote changed earlier service
  citations, not prices. Require [decision-time evidence isolation](../docs/future-work.md#pod-e-replay-blocker)
  before scoring multi-frame Pod E replay. Reopen on identical earlier
  responses under changed future inputs and verified evidence retrieval.
  Replaying calibration separated entry disagreements (962/1,023 on noise)
  from different active picks (656/721 on majority). Compare entry and
  ranking separately before spending on agent evaluation. These are planning
  diagnostics; no new judged claim. Track work in [PROGRESS](../PROGRESS.md).
- 2026-12-11, GPT-6.3 Astra coordinating Wave 4 under the user's research,
  data-source expansion and functional migration request. Claude Opus 5.5
  high contributed S1/E2/L1/O1 implementations; Gemini 4 Neon high reviewed
  history isolation and proposed a search counterexample. [Results and
  exclusions](../docs/future-work.md).
  - `a641060`: keep ranking and entry separate. Across 6,000 fresh synthetic
    markets the adjusted rank helped the single plant but hurt majority;
    abstention saved costs on noise. No agent was evaluated in this comparison.
    Freeze new packets, budgets, power and stopping rules before judging.
  - `69628b6`: changing or removing later frames preserves earlier packets
    and citations. Cite individual records and reserve container hashes for
    audit. `fda16fd`: the eight-day plant missed its three-SE check. Extending
    to 32 days including those eight yielded 3,553 matches and beat both
    controls; the noise twin lost. Exploratory only. Require eligible receipt
    and gap inventory before historical scoring. Defer standalone monthly BLS:
    35 announcement dates in 2023–25, no receipt-certified pair in this review.
  - `9fe73bd`: add Bank of Canada FX and Brazilian effective daily Selic
    under [internal-only terms](../venue/sources.toml). Use poll receipt,
    not the observation date, for availability. Jan 3–4 2024 endpoint samples
    decoded and synthetic delayed revisions passed. Verify rolling endpoints,
    deployment and coverage on released inputs before relying on capture.
  - `34a7c17`: filtering hits alone left future corpus statistics available
    to BM25. Build scoped indexes at query time and replay sourced entity
    updates. Earlier scores and ranks survived a future term flood, rename
    and restricted metadata. Partition observations by polarity; reject
    low-quality winners after ranking, also in Lean and OCaml. `7903e88`:
    keep separate receipts for identical bytes; missing or mistimed
    attribution fails audit. Rebuild legacy catalogs from eligible inputs.
  - `fda24d4`: batch the CLI calls, keep per-object sync and verification.
    One tmpfs trial, 256 distinct 1 KiB objects (eight-digit index padded
    with `x`), 1.372 s individually versus 0.028 s in groups of 128.
    This measures neither disk nor DuckDB throughput. Revisit batching
    or search caching only against representative timings and isolation tests.
  - `fda16fd`: four forecasts and three settlements matched across runtimes;
    unsupported canonical inputs still block ledger cutover. `0fbca27`:
    replace three shell programs after all 74 mutations, manifest parity,
    dirty revision and child failure checks passed with stubbed deployers.
    No registry push or live rollout. Revert ports individually on divergence.
- 2026-12-12, GPT-6.3 Astra, user-requested Wave 5. Freeze the [S2 pilot](context/2026-12-12-selector.md)
  before exposure. Use new unscreened markets instead of the disagreement
  screen; distinguish abstention, ranking and presentation sensitivity.
  Reopen broader evaluation only after checking access, stability and power.
  Require a receipt inventory before historical book scores. Public dated
  schema probes and mock polls cannot verify rolling capture; keep the
  protected period sealed.
- 2026-12-12, GPT-6.3 Astra, Wave 5 under the user's research authorization.
  After lock `a554b87`, [S2](context/2026-12-12-selector.md) found both
  selectors matched the supplied-model posterior on all 24 main decisions.
  The +.01406 ± .00790 paired SE versus training leader therefore supplies
  no evidence of added value over that rule. One reordered rank changed,
  with no entry changes. Stop at the planned four calls. Reopen with fresh
  independent packets, a matched-information baseline and a frozen test of
  unknown or misspecified structure. Do not infer real-market skill here.
  E3 (`c290a9e`, `3e53869`) passed synthetic two-clock and multi-coin tests;
  require released receipts and gap counts before scoring historical books.
- 2026-12-12, GPT-6.3 Astra, same authorization. Prepare a datalayer-only
  rollout rather than restart the sole recorder during sealed capture.
  The Ready workload's last observed digest (rollback reference)
  `sha256:a30690f1b9f7a24f5c74c8dac22d0538ffaa333c0d00beeb549a9ca17695c430`
  maps to `d8bbc35` (642 feeds). The new image would also change runtime
  URL checks from registry certification to HTTPS/hostname. `91028a5`
  checks the shipped plan before image builds: 644 unique feeds, 17 sources,
  19 hosts, zero attribution gaps, nine credential routes and one reviewed
  discovery pattern. Keep anonymous attribution gaps reportable. The shared
  contact header is documented for BLS and SEC; restrict it to those two
  exact URLs. Dated samples and `a5be721` mock polls support decoding and
  receipt handling only. No registry push or rollout. At maintenance,
  recheck the deployed digest and recovery path, capture interruption times
  and verify readiness; assess actual delivery only on released inputs.
- 2026-12-12, GPT-6.3 Astra, user-requested Wave 6. [Freeze S3a](context/2026-12-12-shift.md)
  before simulation. First quantify what knowing a changed signal mix
  would buy, instead of repeating S2 with more model calls. Use exact
  conditional payoffs and packet-level uncertainty. New selector calls
  require both practical thresholds and a separate design lock.
  Move the original paper to its owning subproject and give independent
  results their own papers. Recover proposal themes from `ff4aa41`'s
  agenda; the original Gemini conversation has not been identified here.
- 2026-12-12, GPT-6.3 Astra, Wave 6. [S3a](context/2026-12-12-shift.md)
  at `05e3ea4` cleared the change-count threshold (2.715 versus 1) but
  missed the net threshold (.004718 versus .005). Honor the stop; no
  selector calls, extra seeds or post-hoc strata. The difference is
  uncertain. Try changing the proposer with a fixed selector in a new
  design rather than retuning this one. Per the user's follow-up, the
  Gemini web session is the source for forthcoming proposals. Discarded
  the earlier CLI draft and its edits; retain only the web prompts.
- 2026-12-12, GPT-6.3 Astra. During a paper-check tooling lookup around
  17:13–17:19 UTC (12:13–12:19 EST), I used an impure directory-based
  `getFlake` rather than the Git flake, contrary to `wiki/quirks.md`.
  The local filesystem reached zero available space and a documentation
  patch failed. I interrupted the lookup. Nix removed the temporary
  directory for its worker (PID 46042); `df` showed 76 GiB available
  afterwards. Ignored files, potentially including protected material,
  may have entered local scratch. I did not inspect the copied contents
  or use them for research. Exact contents and effects on concurrent
  writes unknown. Move the Git-only restriction into `AGENTS.md`.
- 2026-12-12, GPT-6.3 Astra. The user supplied the five Gemini web
  proposals. Preserve [edited briefs with separate lab reviews](../subprojects/README.md)
  rather than chat transcripts. Prioritize D's weather-only feasibility
  screen: one station and one horizon can test the reader against numerical
  guidance without exchange data. Require compatible versions, receipt
  clocks and resolution rules. Do not infer market underreaction from a
  weather-only result. E's proposed November sample is protected; scattered
  dates also lack continuous warm-up. No data acquisition or spending.
- 2026-12-12, GPT-6.3 Astra, capacity follow-up. The installed
  `mm-diskguard.service` journal at 17:00 UTC (12:00 EST), before the
  lookup, reported 16.6% free on the shared local filesystem and a
  `notify-send` failure. The hourly timer remains active. Flag the
  under-reserve condition directly; avoid bulk work until headroom
  and visible alarm delivery are restored. No recordings removed.
- 2026-12-12, GPT-6.3 Astra, Wave 7 at the user's request. Use
  Confirmation Wall as the common style. Claude Code (Opus 5.5 high)
  reformatted Agent Selection. Table rows agree with `be2dc3d` ignoring
  spacing; inspected four rendered pages. The user runs the six Gemini
  [literature surveys](../docs/literature-prompts.md). Verify key citations
  before Claude integrates each; label A–E as proposed studies until there
  are lab results. No new outcomes or changes to frozen comparisons.
- 2026-12-12, GPT-6.3 Astra. After the user's cleanup, 21.6% free on
  the local filesystem. Both frozen synthetic C6.4 reference checksum
  lists verified. [Storage review](../wiki/operations.md#local-space-review):
  21.59 GiB repeated compressed content. Preserve both trees. Direct links
  would share write access and modes; test separate read-only storage and
  restore first. No archive or recording changes.
- 2026-12-12, GPT-6.3 Astra. User requested all Wave 7 workstreams
  concurrently. Six Gemini Deep Research reports supplied. Claude Code
  Opus 5.5 high owns manuscripts, D/B controls and separate engineering
  worktrees; Gemini 4 Neon high requested for A/C/E feasibility reviews.
  [Freeze S4a](context/2026-12-12-proposer.md) before draws to test room
  for useful proposals at fixed selection, with existing-driver and noise
  harm limits. Keep S4b conditional on a new freeze. No new selector calls.
- 2026-12-12, GPT-6.3 Astra. Applied the [S4a freeze](context/2026-12-12-proposer.md)
  once at `5cf8b88`. [Results and hashes](context/2026-12-12-proposer-results.md):
  Full − Base .217760 and Screen − Fixed .180560 on pairs. Screen − Base
  −.002395 on singles and −.000735 on noise. All gates passed. Design S4b
  on new tasks rather than buy calls on public pairs. Matching four slots
  alone misses the cost of screening 28 candidates.
- 2026-12-12, GPT-6.3 Astra, survey integration at the user's request.
  [Six source identities and verification limits](../docs/literature-receipts.md).
  Claude Code Opus 5.5 high integrated selected leads. Gemini 4 Neon high
  requested for A/C/E feasibility drafts. `8e7c512` treats A–E as
  proposed tests; no archival coverage, vendor rights or live forecast
  advantage inferred. B and D synthetic probes passed. Prioritize D's
  coverage gate before model comparisons. Reopen the others on verified
  receipt histories, route links or field equivalence.
- 2026-12-12, GPT-6.3 Astra. [Fabric and storage](../wiki/operations.md)
  at `35b1fd7` and `8e7c512`: replace repeated PIT scans after checking
  revision and tie parity. Preserve the Python ledger during migration.
  Kernel2 `b6445ce` enforces the compiled date policy on step and replay;
  shared database rows remain unimplemented. The SquashFS synthetic trial
  restored two independent trees. Keep both full references intact until
  off-volume recovery is verified and a visible alarm works; the synthetic
  alarm returned D-Bus ServiceUnknown. No change to live recorders.
- 2026-12-12, GPT-6.3 Astra, Wave 8 at the user's request, base `7bd0a05`.
  Launch independent-source work alongside weather coverage, S4b design,
  fabric, OCaml migration and storage. Claude Code Opus 5.5 high in eight
  isolated trees plus an Opus design review; Gemini 4 Neon high requested
  for four independent reviews. Desktop service now accepted a synthetic
  alert (human visibility not attested). Use the separately mounted
  `/mnt/shared` for packing and verification only, with 263 GiB available;
  no bulk writes to the primary volume or changes to frozen originals.
- 2026-12-12, GPT-6.3 Astra. Paused and terminated the first pack on
  the user's request to confirm the disk. User then approved `/dev/sda3`
  mounted at `/mnt/shared`. Removed the interrupted image and redundant
  relative-name metadata list from the new private staging directory.
  Restarted from original synthetic references, retaining full-path metadata.
- 2026-12-12, GPT-6.3 Astra, Wave 8 under the user's research authorization.
  [Applied the two frozen gates](context/2026-12-12-wave8-results.md).
  S4b passed for pilot development only. No calls until blind locks, model
  identity and accounting are verified. Stop D0 at the incompatible guidance
  interval rather than substitute a different target. Separately, the OECD
  edition codelist includes future dates, so omit the proposed daily poll;
  revisit with a release-bearing endpoint. See [source gaps](../wiki/research/sources.md).
- 2026-12-12, GPT-6.3 Astra. The user chose a single wiki, project-owned
  papers and one-off model invocations. Retire review and worker launchers
  rather than translating them. Preserve historical evidence at its original
  revisions and keep current navigation in [the wiki](../wiki/index.md).
- 2026-12-13, GPT-6.3 Astra, under the user's independent-source mandate.
  [B's interface check](context/2026-12-13-milestone-sources.md) found
  the current study API and EDGAR indexes insufficient to certify receipt
  before Monday 10:00. Defer cohort selection rather than infer availability
  from dates. Reopen with receipt-bearing version histories or a prospective
  design. Snapshot access and actual coverage are unmeasured.

- 2026-12-13, Gemini 4 Neon (High) coordinating Wave 9 (base `06de3d3`),
  with Gemini 4 Neon (High) via `agy` (empirical sources, wiki MathML/tables,
  `ledger-audit` / `feed_health` completion) and Claude Opus 5.5 (High) via
  `claude -p` / `agy` (`funding-probe`, `s4b_cli`, Kernel2 streaming `mm2 finish`,
  initial `ledger.ml` audit).
  - **Empirical sources ([Wave 9 review](context/2026-12-13-wave9-sources.md)):**
    Reject FRED/ALFRED API for Study A (`realtime_start` is date-only and
    collapses `08:30` releases with post-`08:45` errata; FRED Terms of Use
    explicitly forbid AI/ML/LLM development and wholesale caching); require
    direct public-domain `bls.gov` prospective capture plus pre-purchase CME
    `ZT` and pre-`08:30` consensus coverage samples. Keep Study D NBM-based D0
    stopped (NWSI 10-1004 `CLI` and NCEI LCD use fixed CST `06Z–06Z`
    year-round, while NBM/MOS `TMAX` covers daytime `12Z–00Z` only; raw
    uncalibrated 31-member GEFS `12Z` `f024–f042` aligns on `06Z–06Z` and
    would require a separate `.idx` probe and study reopen). Keep Study B
    historical reconstruction stopped and specify a prospective CT.gov v2 +
    EDGAR capture pipeline (~150–450 MB/month compressed). Keep Study E
    unscored (`developers.binance.com` still HTTP 202 / 0 bytes; `/fapi/v1/fundingInfo`
    omits default 8h symbols, lacks effective-date history, and has no WS
    stream; `data.binance.vision` stores settled rates only).
  - **Tooling & storage:** Integrated `nix run .#funding-probe` (77 checks),
    custody-separated S4b `--prepare`/`--lock`/`--grade`/`--power` CLI and
    Claude JSON attestation probe (`readiness` and `--diversity` stdout hashes
    unchanged), read-only SQLite `nix run .#ledger-audit` plus `feed_health`
    empty-200 payload checks, Kernel2 Step 5a item 4 streaming `mm2 finish`
    (Lean `engine-proofs` cached and untouched), and offline MathML + `.table-wrap`
    rendering in `mmwiki`. Keep `data/stage6/c64-reference*` originals intact;
    full `b4-local` replay on `/mnt/shared` ran in background past `N1/gen-173`
    with zero mismatches or decoder errors so far.
- 2026-12-13, GPT-6.3 Astra & Gemini 4 Neon (High): **Project F · Learned Discovery**
  (base `490e5f9`). Integrated the user-supplied Gemini Deep Research review
  (`Learning Quantitative Hypothesis Discovery.pdf`, SHA-256 `a9d0a49b...`) into
  a 5-page proposal paper (`subprojects/learned-discovery/whitepaper.tex`) and
  wiki subproject ([index](../wiki/research/learned-discovery/index.md)). Added
  the F0 known-prior probe `nix run .#discovery-probe` (`pods/ocaml/discovery_probe.ml`):
  replaying the 5,000 reused S4b development tasks (seed 80401), weighting by
  the generator's group prior gained `+0.00813 ± 0.00085` across all five strata
  (`+0.01386 ± 0.00139` on missing-driver strata), concentrated on negative pairs
  (`+0.04845`) while losing on triples (`-0.00367`) and majorities (`-0.00320`).
  No trained model, model calls, or spending; `readiness` and `--diversity` stdout
  hashes remain unchanged. Next gate: solve the tiny exact-subset problem before
  using any search heuristic as a training target.
- 2026-12-13 (`21:09 UTC`, `16:09 EST`), Gemini 4 Neon (High): **Root Python cleanup
  & Wave 10 concurrent integration** (bases `44911ec`, `57827f0`; Claude Opus and
  Astra usage-limited, so all Wave 10 workers ran on Gemini 4 Neon High).
  - **Root cleanup (`57827f0`):** Relocated `cli.py` to `ingest/__main__.py`
    (`python -m ingest`); kept `conftest.py` and `pyproject.toml` at repo root
    for shared `pytest`/`ruff`/`ty`/`flake.nix` configuration across the four
    top-level Python directories.
  - **Empirical probes ([Wave 10 probes](context/2026-12-13-wave10-probes.md)):**
    Read-only public metadata checks passed `guard times` with zero forward-window
    outcomes read. Study D `noaa-gefs-pds` returned `148/148` HTTP 200 across
    pre-`2026-11-01` `.idx`/`.grb2` targets (`TMAX` 6h intervals, S3 `Last-Modified`
    ~`10:00 CST`, open NODD reuse; still needs client receipt logging and
    calibration before reopening). Study E OKX returned HTTP 200 on `549` live
    linear USDT SWAPs (`nextFundingRate=""`, `ts` ~`63–64s` behind `Date`),
    while Binance (`451`) and Bybit (`403`) geo-blocked direct US-host REST
    calls under the no-VPN/no-proxy policy, leaving 3-venue overlap and Tardis
    mappings unresolved before spend. Study B CT.gov v2 (`2.0.5`, naive
    `dataTimestamp` >2d lag) and SEC EDGAR `getcurrent` Atom (`-05:00` `<updated>`)
    plus Study A `bls.gov` (`news.release/empsit.htm`, archive, v2 API HTTP 200
    with descriptive `User-Agent`) passed; `agy 1.5.21` `--help` exposes
    `--output-format json` without `--no-session-persistence` (JSON attestation
    keys unverified without a budgeted dry run).
  - **OCaml & Kernel2 tools:** Integrated `exact-subset` (F0 29-subset,
    65,536-draw reference showing `Greedy + 1-swap` is not globally exact: `2`
    exhaustive `m=1..5` and `4/220,000` `m=16` counterexamples, max regret
    `0.00010245`), `capture-b` (Study B offline CAS + JSONL ledger + Reg S-T
    Rule 13 checks), `payroll-probe` and `panama-probe` (Study A/C offline
    controls), `ops/ocaml/mirror.ml` (`mirror`/`verify` parity, 63/63 checks;
    `ops/live.py` and `ops/workloads.nix` stay untouched until cutover), and
    Kernel2 Step 5a items 4, 5, and `tickBody` `marksArr` reuse (`identifier_test.ml`,
    `40.86`/`40.82 MiB` streaming `mm2 finish` RSS on `245`/`257 MiB` state,
    `Engine/Laws.lean` unchanged). Unsharded `b4-local` on `/mnt/shared` continues
    in background (past `N1/gen-69` with zero mismatches/decoder errors); originals
    under `data/stage6/c64-reference*` remain untouched.

- 2026-12-14 (`06:06 UTC`, `01:06 EST`), Gemini 4 Neon (High) coordinating **Wave 11**
  (base `7182f67`), with GPT-6.3 Astra (High via `opencode`, single worker, Kernel2
  Step 5a), Claude Opus (High via `claude` CLI + partial `agy`, independent B4 v2
  reference), Gemini 4 Neon (High via `agy` + partial Claude Opus 5.5, reading-ablation
  infra), and Gemini 4 Neon (High/Medium via `agy`, Project F extended exact-subset,
  S4b `agy` attestation, empirical probes, and Gruvbox `mmwiki` theme):
  - **Kernel2 Step 5a & independent B4 v2 reference (`43cb42f`, `58081a3`):**
    Completed `Eval.lean` circular `lag`/`min_over`/`max_over`, SWAG + Chan
    `sum`/`mean`/`std` (KERNEL.md A17), linear `Mach.step`, `MachineCore.lean`
    FIFO queues (`quotes`, `veffects`, `wishes`) and `(known, seq)` binary min-heap
    (`StableHeap.lean`), keeping all 16 frozen law statements in `Engine/Laws.lean`
    and `kernel2/flake.lock` untouched (`{propext, Classical.choice, Quot.sound}`).
    Built independent `Ref/SwagV2.lean` without reading `Eval.lean` (`lean-proofs`
    and all 26 64-bit hex vectors in `refmm swag-v2-check` pass). **Spec finding:**
    `3-kernel-v2.md` Step 5a test 2 bullet 1 (binary64 bit-identity to exact
    rationals on small dyadics at power-of-two `n`) holds for `sum` (`0/51,200`
    diffs) and holds for `mean`/`std` only when block means are exact dyadics,
    not across arbitrary A17 `k_b/k` flips (`mean` differed on `5,023/51,200`
    random ticks, `std` on `2,187/51,200`); narrow that bullet before claiming
    full corpus `mean`/`std` rational identity. Reversal: revert `43cb42f`/`58081a3`.
  - **Reading-ablation infra (`2f126d8`):** Added `Paired_brier` (weekly-clustered
    SE, 1/2-look Bonferroni, strict anti-selection cohort enforcement), `Manifest`
    (scientific vs. operational digest split), and read-only `Ablation_ledger`
    (`rationale_citations` linkage preserving `fabric/ledger.py` `schema_sql`
    parity).
  - **Project F extended solver (`2550432`):** `exact-subset-ext` (`4`-sign grammar,
    $k \in \{2,3,4\}$, exact across all $32^4$ draws) found concrete local-search
    counterexamples for `Greedy + 1-swap` ($k=2,3,4$), `Greedy + 2-swap` ($k=4$,
    `1/25,000`), and `Beam(4/8)`, and showed OOD prior-shift regret where
    skewed `Exact` loses to prior-free `Screen`/`Diverse`.
  - **S4b `agy 1.5.21` attestation ([dry run](context/2026-12-14-agy-attestation.md),
    `58a67a0`):** Verified stdout JSON omits served model and USD cost (client
    `transcript.jsonl` records `"model"`, and `agy` persists `.db` + `brain/`
    state). `s4b-agy` fails closed unless model/cost attestation is supplied and
    tagged. Do not run judged S4b spend until isolated-dir `--sandbox` sizing and
    external model/cost custody are settled.
  - **Empirical gates ([Wave 11 sources](context/2026-12-14-wave11-sources.md),
    `994d966`):** Certified `www.bls.gov/news.release/` in `venue/sources.toml`
    (`retrieval = false`; `/news.release/` not disallowed in `robots.txt`); added
    `gefs-probe` (GEFS `.idx` `06Z–06Z` parsing, `client_receipt_utc > s3_last_modified_utc`
    gate, synthetic raw vs. EMOS calibration; Study D remains closed pending real
    pre-`2026-11-01` `KORD` calibration and receipt logging); documented
    `docs.tardis.dev` forward-fill and missing `fundingInfo` (<`2026-03-17`) gaps
    for Study E (no spend/VPN); documented Study C Exhibit 21 blind-audit schema.
  - **Offline wiki (`aeded76`):** Added offline Gruvbox Light/Dark theme and
    header toggle switch in `wiki/server/`.

- 2026-12-15 (`03:11 UTC`, `2026-12-14 22:11 EST`), human directive documented by Antigravity (Gemini 4 Neon, High):
  - **Priority & GPT-6.3 Astra Run 1 plan (`wiki/research/astra-live-edge.md`):**
    Confirmed that **finding a real live trading edge** is the #1 goal of `moneymachine`, with verification and synthetic benchmark machinery serving that goal. Adopted a 3-phase execution plan for **GPT-6.3 Astra Run 1**: (1) Phase 1 global frontier map across five structural archetypes plus a kill-audit of existing Studies A–E under US-legal execution, economic friction, 90–180d Confirmation Wall, baseline-headroom, `prodesk7` PIT capture, and protected-data constraints; (2) Gate 1 primary-source verification by Opus 5.5 / Gemini 4 Neon; (3) Phase 2 offline (no-web-search) mechanism derivation and explicit impossibility-ceiling checks on 2–3 finalists; and (4) Phase 3 disciplined OCaml capture and 2–6 week prospective shadow kill-testing on 1–2 survivors. Reserved GPT-6.3 Astra for top-of-funnel novel mechanism discovery and impossibility pruning while keeping routine Lean formalization and capture engineering on cheaper compliant models (Opus 5.5 / Gemini 4 Neon).
  - **Alternative considered:** Continuing incremental engineering across all five pre-spend studies (A–E) and synthetic benchmarks without re-ranking the global US-executable opportunity set, or spending Astra turns on Lean proof engineering.
  - **Evidence & uncertainty:** Zero real-world prospective hypotheses have been scored yet while Studies A–E remain in pre-spend feasibility review; S1–S4b and Project F showed simple statistical screening captures ~95–99% of Bayes gain on clean numeric tables; GPT-6.3 Astra's demonstrated strength is novel mathematical/impossibility proofs with a known drift risk on open-ended tasks. Whether Phase 1–2 yields a verified US-executable edge clearing all-in costs and the 90–180d Confirmation Wall remains unknown until Gate 1 verification and Phase 3 shadow scoring.
  - **Reversal / reopening trigger:** Update or supersede `wiki/research/astra-live-edge.md` if Phase 1–2 yields no verified survivor, or if the human reprioritizes scientific benchmarking over live-edge search.

- 2026-12-15 (`04:59 UTC`, `2026-12-14 23:59 EST`), human approval of Astra Run 1 Phase 1 (`audit/context/2026-12-15-astra-run1-phase1.md`) and parking directive, documented by Antigravity (Gemini 4 Neon, High):
  - **Park Studies A, B, C, and E (`subprojects/parked/`):** Following Astra Run 1 Phase 1 and the human directive, moved the four killed subproject manuscripts (`payroll-revisions`, `milestone-delays`, `panama-canal`, `funding-dispersion`) into `subprojects/parked/` to indicate they are not currently being pursued for live-edge development, while keeping `weather-markets` (Study D) in `subprojects/` solely as a conditional Kalshi residual-P&L pivot and preserving all Nix whitepaper build targets in `flake.nix`.
  - **Advance Top-3 Astra finalists through Gate 1 into Phase 2:** Completed read-only primary-source verification (`audit/context/2026-12-15-astra-run1-gate1-verification.md`, covering IBKR/Alpaca fees, Alpaca SIP + OPRA 1,000-quote WebSocket limits and condition codes, and SEC Form 497 filings for GraniteShares/Direxion) and authorized offline Phase 2 mechanism-derivation and impossibility-ceiling runs for **F1 (Sell-program exhaustion)**, **F2 (Persistent options demand $\to$ underlying)**, and **F3 (Late leveraged-ETF reset surprise)**.
  - **Alternative considered:** Continuing live-edge development on Studies A–E, or swapping in secondary candidates (such as Kalshi tennis feasible-score portfolios or organic guidance revisions) ahead of Astra's top-3 ranking.
  - **Evidence & uncertainty:** Astra Phase 1 found A, B, C, and E fail the 6 live-edge constraints (event scarcity, delay $\ne$ return, shock clustering, or US execution block). Gate 1 found no immediate legal/cost blocker for F1–F3 (`$99/mo` Alpaca Algo Trader Plus covers unlimited SIP + 1,000 OPRA quotes), while actual live spreads, OPRA real-time condition tagging reliability, ETB/HTB locate dynamics, and intraday AP/swap-counterparty hedging remain `[STILL UNVERIFIED]` and subject to Phase 2 impossibility checks and 48-hour falsification tests.
  - **Reversal / reopening trigger:** Move any parked subproject back from `subprojects/parked/` via `git mv` only if a new structural pivot clears all six constraints in `wiki/research/astra-live-edge.md`.

- 2026-12-15 (`05:43 UTC`, `00:43 EST`), Antigravity (Gemini 3.1 Pro coordinator) integrating **Astra Run 1 Phase 2 + Run 2** and **Waves 12–13** (Claude Opus 5.5 high-effort workers, base `7182f67`..`78ac7b6b`, landed cleanly through `629f61d4` for fresh-coordinator handoff per human directive):
  - **Astra Run 1 Phase 2 & Run 2 (`2026-12-15-astra-run1-phase2-f{1,2,3}.md`, `2026-12-15-astra-run2-high-n.md`):** Archived offline Phase 2 designs and impossibility bounds for F1 (sell-program exhaustion), F2 (persistent options demand), and F3 (leveraged-ETF reset surprise), plus GPT-6.3 Astra Run 2 (searching for non-HFT US-executable edges clearing the ~582 bets/90d Confirmation Wall threshold). Run 2 proposed Top-3 candidates starting at $0 blind tests: Kalshi ITF Tennis (~744/90d), 10-Q/10-K vs. 8-K cash-conversion divergence (~688/90d), and Form 4 insider *selling* intent (~619/90d), with reserves (Kalshi 24-city weather — noting `KXHIGHNY` settles on The Weather Company rather than NWS CLI; secondary soccer; Coinbase US perpetual-style futures).
  - **F1/F2 live harness & recorder (`W13-B`, `W13-D`, `W13-F`):** Landed offline OCaml 48-hour kill-test cores (`alpaca_wire`, `f1_exhaustion`, `f2_options` + `live_edge_test.ml`), unified frozen Confirmation Wall scorecard library (`fabric/transition/live_eval.{ml,mli}`, 113 checks), and receipt-logged Alpaca SIP/test/OPRA MsgPack collector (`recorder/bin/mmalpaca.ml`, enforcing 1,000-symbol OPRA quote cap and fail-closed errors). No live Alpaca keys connected and $0 spent; live 48-hour test stays gated on human approval of the `$99/mo` Alpaca Algo Trader Plus subscription.
  - **F3 Hours 0–6 cross-issuer reconciliation (`W13-A`, `2026-12-15-f3-hours0-6-reconciliation.md`, `pods/ocaml/f3_reset.ml`):** **PASS (conditional)** — do not terminate at Hours 0–6. All 7 reconciliation rows completed without reading `[2026-11-01, 2027-01-31)` holdings payloads or market data (`HEAD`-only checks on window URLs); pre-window N-PORT filings showed GraniteShares and Direxion encode swap exposure oppositely (`valUSD` vs. signed `notionalAmt`). Three items stay inconclusive (Direxion daily CSV `MarketValue` semantics, current 5,120 B GS `.xls` format, and GS weekday posting tail — Monday's file was unlinked at `00:20 EST`), with a binding first-capture kill rule and forward-window gating until human release or `2027-02-01`.
  - **Kalshi Gate 1 terms & contract audit (`W13-C`, `2026-12-15-kalshi-gate1.md`):** **BLOCK** on automated read-only API polling for `venue/sources.toml`: the Developer Agreement binds on access, requires exchange membership, restricts API use to own trading, and prohibits storing data; Data Terms bar robots and AI use (`venue/sources.toml` untouched, zero Trade API calls). Fee schedule PDF (`kalshi.com/docs/kalshi-fee-schedule.pdf`) blocked behind Vercel HTTP 429 challenge. `CHIHIGH` settles on Chicago Midway NWS CLI (`06Z–06Z` LST), not KORD O'Hare; tennis `SETSCORE`/`GAMEDIFF`/`TOTALGAMES` diverge/contradict on retirements and walkovers, refuting the "guaranteed" Rank 7 arbitrage framing. Any Kalshi live-edge work (Study D pivot or Run 2 ITF Tennis / Weather) is blocked pending human account/permission review.
  - **Rank 5 Form 4 blind 60-packet kill-test (`W13-E`, `ingest/ocaml/form4.{ml,mli}`, `2026-12-15-rank5-form4-blind-audit.md`):** **Recommend KILL** on structural-headroom framing. Frozen rules (`6ebba905`, parsed 724 non-window SEC Form 4s from `2026-08-13..19`, 0 parse errors, 0 market prices read) switched `5/60` packets (`4` defensible vetoes, `1` contestable, `1` missed `Sale and Purchase Agreement`) against the dumb V1 baseline (`> 3` keep threshold by 1), whereas adding two one-line screens (offering-keyword screen + counting each joint filing once, post-hoc V4) left only `2/60` (`1` defensible linked-sale veto at ~2% incidence vs. ~25% headroom scenario). Preserved cheap `$0` overturn test in §7.
  - **Wave 12 platform, Study B & Kernel2 checks (`W1–W5`, `2026-12-15-study-b-terms.md`, `2026-12-15-kernel2-desktop-checks.md`):** Certified `capture-b-plan` (`0` uncertified targets, flagging `robots.txt` vs. API-doc discrepancy on `clinicaltrials.gov/api/` and `sec.gov/cgi-bin` for human review) and offline `master.idx` reconciler (`W1`); ported `datalayer`/`hyperliquid`/`kernel2` adapters to `mmcatalog` with 27 differential tests (`W3`); closed `discovery_gen.ml` grammar/duplication gaps and added offline SEC Exhibit 21 parser (`W4`); added `mmingest` `SIGKILL` process crash tests and `mm-diskguard` `OnFailure` alarm unit (`W5`); verified desktop Kernel2 `--rebuild` `engine-proofs` (all 16 laws on `{propext, Classical.choice, Quot.sound}`) and read-only `b4-local` Part 1 across 3 shards (`1,425/1,425` non-window streams bit-identical over `18,805,725` ticks, `0` refused; `1,695` window streams await v2 sealing — deferred because `/` is at ~80% / ~89 GiB free vs. `/mnt/shared` 190.5 GiB free).
  - **Reversal / reopening triggers:** Reopen Kalshi work only after human account + written Developer/Data Terms clearance and verified fee PDF hash; start F1/F2 48-hour live capture only on human approval of `$99/mo` Alpaca Algo Trader Plus; start F3 capture only on forward-window release (or `2027-02-01`) plus first-capture field pass; reopen Rank 5 only via frozen V4 test on a fresh pre-`2026-11-01` week; generate Kernel2 v2 reference tree after deciding storage target (`/mnt/shared` vs. `/`).

- 2026-12-15 (`11:07 UTC`, `06:07 EST`), Antigravity (Gemini 3.1 Pro coordinator) integrating **Astra Run 3 (Session #1)**, **Wave 14** (`W14-A`, `W14-B`, `W14-C`), **Astra Run 2 Phase 2 Form 4 Selling (Session #2)**, and **Wave 15-C** (`W15-C`, base `4de24e81`..`main`):
  - **Astra Session #1 — Run 3 non-Kalshi high-N search (`2026-12-15-astra-run3-nonkalshi.md`, `0abae6d`):** Excluding Kalshi (blocked by `W13-C`), Run 1, Run 2, and parked A–E, Astra selected **1. Management-transition economics** (`8-K 5.02` + `EX-10` + `DEF 14A`, verified `2,125`/`1,760` issuers/window in 2026 -> ~`620` `N_eff`), **2. Recurring non-GAAP exclusions** (`8-K 2.02` EX-99.1, `3,704` issuers/window -> ~`604` `N_eff`), and **3. Institutional 13F disclosure cascade** (conditional after Astra's own 2025 price-blind test falsified naive portfolio normalization [`58.18%` vs. `58.01%`, `54.46%` vs. `54.77%`], leaving only a manager-family graph test). Price-blind EDGAR index zip (`e35d7a36...`) kept in coordinator scratch only.
  - **Coinbase Derivatives `-20DEC30-CDE` Gate 1 (`W14-C`, `2026-12-15-coinbase-cde-gate1.md`, `66c857d8`):** **BLOCK + KILL.** CDP Terms prohibit automated recording/storage beyond allowed purposes and CDE Rule 1003 reserves market data (`0` endpoints called, `venue/sources.toml` untouched); furthermore, CDE UDP/FIX/Rulebook 906 specs define `open_interest` as prior-day close settlement (firing Astra's daily-OI kill trigger), and fixed charges (`$0.15/contract` CFM + `$0.10/side` CDE) add `~3,000 / notional` bp round-trip friction.
  - **10-Q/10-K vs. 8-K Cash-Conversion Divergence (`W14-A`, `pods/ocaml/cash_conv.{ml,mli}`, `2026-12-15-cash-conversion-blind-audit.md`, `bdaa89f2`):** **KILL.** Pre-registered blind audit on `100` pre-`2026-11-01` small/mid-cap `(8-K 2.02 -> 10-Q/10-K)` pairs (`96/100` extracted cleanly, zero prices read) found only `20/100` structural flags (`24/100` any-flag, `5/10` manual precision = ~`10%` adjusted rate vs. `27%` floor) AND `63/100` `10-Q/10-K`s filed within 12 hours of the `8-K` release (`42` within 1h), undercutting delayed-revelation headroom.
  - **Form 4 Insider Selling Intent (`W14-B`, `ingest/ocaml/form4_sell.{ml,mli}`, `2026-12-15-form4-selling-blind-audit.md`, `c6c25d18`) & Astra Session #2 (`2026-12-15-astra-p2-form4-selling.md`, `ffae1a2`):** **PASS blind gate (`23/150` = `15.3%` defensible switches vs. strong 20-line V1 baseline; `28/150` = `18.7%` vs. naive V0; `18/150` vs. post-hoc V2) -> HOLD at `$0` structural audit after Phase 2.** `16/23` additions come from fresh Rule 10b5-1 plans first traded `91–96d` after adoption (post-statutory cooling-off), plus `7` sell-to-cover/exposure/duplicate vetoes. Astra Phase 2 proved standalone mechanical-relief longs (`7/150`) lose `27–50 bp` if drift is zero, leaving Side B (`short fresh-plan cooling-off first trades`) contingent on an immediate `$0` pre-`2026-11-01` audit checking prior `10-Q Item 408(a)` adoption disclosures + an off-peak week (`2026-10-26..30`) stability test (`>= 17/150` vs. corrected V2).
  - **F1/F2 end-to-end replay CLI & `Net.websocket` TLS consolidation (`W15-C`, `431705b2`):** Wired `mmfabric f1-gate`/`f2-gate` (`fabric/ocaml/src/f1_f2_replay.{ml,mli}`, `replay_test.ml`), added `?headers ?opcode` to `recorder/src/net.{ml,mli}` removing duplicate `Alpaca_rec.Transport`, and updated `wiki/architecture.md`, `wiki/systems/{recorder,ingest-ocaml}.md`, and `wiki/cluster.md`.
  - **Reversal / reopening triggers:** Advance `Form 4 Selling` (`Side B`) only if the `$0` `Item 408` + `Oct 26–30` off-peak test clears; reopen `Cash Conversion` only if restricted to non-simultaneous (`>= 24h` lag) supplier-finance/advance disclosures clearing `>= 27%`; reopen `Coinbase CDE` only with Exchange market-data licensing and verified intraday OI.

- 2026-12-15 (`11:45 UTC`, `06:45 EST`), Antigravity (Gemini 3.1 Pro coordinator) integrating **Wave 15-A** (`8-K Item 5.02` blind Gate 1 + 48h audit, `a4d7a0ec`):
  - **`8-K Item 5.02` Management-Transition Economics (`W15-A`, `2026-12-15-8k502-transition-blind-audit.md`, `a4d7a0ec`):** **KILL.** Evaluated Astra Run 3 Rank #1 across all `5,052` 2026 Apr–Sep Item 5.02 `8-K`s and `1,274` prior `DEF 14A` proxies completely price-blind (`0` blindness violations). Passed headline C1 (`1,351`/`1,052` scoreable issuers), C2 (`35.4%`/`36.6%` reclassification), and C4 (`815`/`701` `N_eff`), **but failed C3 on 100 blind manually labeled records (`62/100` agreement vs. `90` required)** and tied the 20-line baseline `13` vs. `13` (of `26`) on reclassified records. Critically, executive-only transitions (`801`/`615`) and directional structural events (`620`/`467`, `N_eff` `475`/`380`) fall below the `850` and `450` bars even if extractor defects were fixed.
  - **Pause for `10:20 EST` window reset:** Claude `five_hour` reached `94%` (`resetsAt: 10:20 EST`); `W15-B` (`8-K 2.02` non-GAAP exclusions, dev reconciliation `93.7%`, early breadth estimate `~1,100–1,300` vs. `1,450`) stays paused for resumption on a fast stratified multi-quarter sample at reset alongside Wave 16 (`Form 4 Item 408`, `Preferreds OAS`, `CEF NAV Gate 1`, `13F graph`).
  - **Reversal / reopening trigger:** Reopen `8-K 5.02` only after fixing initials-safe sentence splitting, `EX-99` fallback, and comp/termination disambiguation on `2025` dev data and clearing `>= 90%` agreement + strict lift over baseline on a fresh deterministic `100`-record 2026 sample (noting executive-only breadth shortfall remains).

- 2026-12-15 (`14:54 UTC`, `09:54 EST`), human directives documented by Antigravity:
  - **OCaml `mirror` & `mirror-verify` deployed to cluster (`sha256:4054df87982c91054942fd42147f8039f3607da559ba7a709372210fc43e1c10`, tag `e5a6ec7`):** Pushed via `nix develop --builders '' -c nix run --builders '' .#push` and applied via `.#apply -- sha256:4054df87982c91054942fd42147f8039f3607da559ba7a709372210fc43e1c10 mirror mirror-verify`. Verified both CronJobs live in `moneymachine-live` via `kubectl` (`ws`/`mmrec` and `vault`/`mmvault` already OCaml; `sources` and `datalayer` StatefulSets remain `python -m ingest` until `mmingest` cutover).
  - **Kernel2 v2 reference placement on `/mnt/shared` (`refreplay run`):** Started low-priority `ionice -c 3 nice -n 15` generation of B4's v2 MPFR reference into `/mnt/shared/c64-reference-v2` (191 GiB free; keeping `data/stage6/c64-reference*` intact on `/`).
  - **Free (`$0`) data budget, flag-not-kill T&C policy, and model rule:** Confirmed `$0` budget constraint right now (cannot spend `$99/mo` on Alpaca); directed agents **never to auto-rule-out data sources or venues purely on Terms & Conditions**, instead **flagging all T&C/legal/US-access caveats explicitly for human review** (reopening evaluation of Hyperliquid existing `mmrec`/`mmvault` cluster recordings, Kalshi personal-account access, and free equity/SEC workarounds). Added explicit repository rule **never use Gemini Hydrogen** to `AGENTS.md` (symlinked by `CLAUDE.md`) and `wiki/coordinator.md`.
  - **Reversal / reopening triggers:** Roll back `mirror`/`mirror-verify` by `.#apply` with prior image digest if mirror verification fails; revisit Alpaca `$99/mo` or paid feeds only on explicit human spend approval.

- 2026-12-15 (`15:08 UTC`, `10:08 EST`), human directive documented by Antigravity:
  - **Desktop `data/` & `/mnt/shared` storage cleanup plan (`/` `78%`, `97G` avail; `/mnt/shared` `32%`, `191G` avail):**
    - **`data/hl-archive` (`64G`):** User is migrating this archive off desktop `/` to personal TeraBox archival storage. Keep the local `data/hl-archive` copy untouched until the upload and verification finish, then record removal in `audit/data-deletions.json`.
    - **`data/stage6` (`48G`) & Wave-8 mirrors:** Keep `data/stage6` (`48G`) intact while Kernel2 v2 `refreplay run` writes `/mnt/shared/c64-reference-v2`. Once v2 seals and passes `refreplay verify` and `/mnt/shared/moneymachine-c64-wave8/c64.sqfs` (`26G`) passes `SHA256SUMS` verification, `data/stage6` (`48G`) on `/` and the duplicate `restore-a`/`restore-b` directories (`24G` + `24G` on `/mnt/shared`) can be retired (~`112G` total reclaimable on `/` alongside `data/hl-archive`).
    - **Obsolete Stage 2 scratch on `/`:** `data/preview` (`1.1G`), `data/crossmachine` (`789M`), and empty `data/tmp*` directories are eligible for cleanup.
    - **Protected / retained:** Never auto-delete `data/holdout` (`3.1M`), `data/databento` (`4.0G`), or live cluster recordings/ledgers (`data/{live,live-oci,sources_live,datalayer,thesis,agent,ledger.sqlite}`).
  - **Reversal / reopening triggers:** Do not delete `data/hl-archive` until the user confirms TeraBox transfer verification, and do not delete `data/stage6` until `refreplay verify` and `c64.sqfs` `SHA256SUMS` both pass.

- 2026-12-15 (`16:04 UTC`, `11:04 EST`), automated Wave 16 gate & feasibility decisions:
  - **`W16-B` (`8-K Item 2.02` EX-99.1 non-GAAP recurring exclusions, `0cbd5f37`) — KILL:** Stratified 300-issuer pre-`2026-11-01` price-blind audit ([audit](context/2026-12-15-8k202-nongaap-blind-audit.md)) failed C2 (`22/32` = `68.8%` manual spot-checks vs `>= 90%`), C4 (`MdAE(S)/MdAE(B1)` = `1.056` dev pooled / `1.118` val pooled), and C5 (projected `N_eff` `340`/`359`, earnings clustering `k_f ~ 465` caps `N_eff` near `434`/`467`). Reopen only with layout-aware table/unit/period parsing and an earnings-cluster-independent target.
  - **`W16-C` (Hyperliquid BTC order-flow toxicity -> `IBIT` / Coinbase CDE `BIP`, `85c5ab32`) — READY for offline Astra Session #4 Phase 2 spec:** Built OCaml [`hl_flow_shock.ml`](../pods/ocaml/hl_flow_shock.ml) (`79` synthetic checks passing in `pod-experiments`) and audited `212` complete fill / `200` complete book pre-cutoff days (`78.0M` BTC taker trades, `0/39.7M` embargoed lines; [audit](context/2026-12-15-hl-ibit-bip-feasibility.md)). Empirics: `2026-06-16` book cadence shift (`0.56s -> 5.4s`), saturation at loose thresholds (`5–9` RTH buy shocks/session under strict triggers across `140` RTH sessions), `~6.4–6.9 bp` `IBIT` retail floor, `BIP` `24x7` (Friday `17:00–18:00 ET` maintenance) at `~8.1–10.1 bp` IBKR / `~24–25 bp` CFM retail floor. Flagged 7 T&C caveats for human review; Phase 3 target-data test awaits human decision on a free Alpaca Basic historical SIP account (`IBIT`), `hl-archive` reuse confirmation, and Coinbase CDP §9 (`BIP`). Launching offline Astra Session #4 now.

- 2026-12-15 (`16:16 UTC`, `11:16 EST`), Wave 16-A verdict & GPT-6.3 Astra Session #4 archival:
  - **`W16-A` (Form 4 Insider Selling `Item 408(a)` + `Form 144` + `Oct 26–30`, `e125a0b7`) — KILL:** Hardened OCaml parser (`5` bug fixes + V2 baseline, `122` passing checks in `ingest-ocaml`), then ran frozen blind leakage and off-peak checks ([audit](context/2026-12-15-form4-item408-form144-audit.md)). Sep leakage hit **`17/18` bundles (`94.4%` vs `>= 50%` kill floor)**: `Item 408(a)` disclosed `24/24` applicable episodes `11–45` days prior, and **`Form 144` preceded Form 4 in `26/29` episodes (median `94.4 h` earlier)**. Oct `26–30` off-peak check failed breadth (`15` raw / `14` defensible V2 switches of `150` vs `>= 17` gate; only `1` fresh `91–96d` trade) with **`11/11` (`100%`) leaked**. Both leakage kills and the off-peak gate fired -> **KILL**.
  - **GPT-6.3 Astra Session #4 (`Hyperliquid BTC -> IBIT / BIP`, [Phase 2 spec](context/2026-12-15-astra-p2-hl-ibit-bip.md)) — FROZEN UNJUDGED:** Froze strict D-shaped detector (`<= 2` RTH events/session), unified slow-era handling (`>= 10s` refill, `6s` staleness across `200` book days / `140` RTH sessions), `+2.0s` primary latency ladder, `B0`/`B1` + matched replenished-flow orthogonal contrast falsifier, retail cost floors (`~6.4–6.9 bp` `IBIT`; `~8.1–10.1 bp` IBKR / `~24–25 bp` CFM `BIP`), and Gate 0 human pre-flight checklist. **HOLD pending Gate 0 human authorization & source-only Gate 1A.**

- 2026-12-15 17:33 UTC (12:33 EST), GPT-6.3 Astra, human-requested handoff review at `4fce6375`:
  - **Desktop replay:** At the human's request to detach the job, Antigravity replaced the single-worker run at 16:53 UTC (11:53 EST) with a [six-shard user service](../wiki/research/confirmation-wall/b4-v2-reference.md#desktop-service). Service active at review; sealing, both reference checks and the separate full Kernel2 comparison remain unconfirmed. Keep the source trees. If interrupted, inspect existing outputs before any restart.
  - **Coordinator attribution correction:** The local session metadata records 60 `gemini-4-hydrogen-high` and 34 `gemini-4-neon-high` coordinator responses after the worker-stop acknowledgement. Earlier coordinator labels do not establish a single served model. The [Hydrogen prohibition](../wiki/coordinator.md) applies to the coordinator as well as workers; stopping workers alone did not enforce it. These counts describe routing, not judged trials.

- 2026-12-15 21:21 UTC (16:21 EST), GPT-6.3 Astra coordinating the requested parallel work at `a479fc17`, following the [B4 verification procedure](../wiki/research/confirmation-wall/b4-v2-reference.md#desktop-service):
  - **Reference sealed and verified.** Desktop log `c64-reference-v2.log` (SHA-256 `1a732d989d89fe340ab9e82ed8bcb79f810aaf6fe9a9328f16fd4a28c5c31193`) ended `DONE` at 19:35 UTC (14:35 EST). Rehashed `SHA256SUMS`: `7ca9ed5ba5e726d76331f196d8212c53be5a232289f7ebcd04551a3cfbf1a75d`. Against stage 6 + MPFR: 1,425 identical, 0 differing without windows; 58 identical, 1,637 differing with windows (diagnostic). Against old glibc, counts only: 1,279/146 and 56/1,639 identical/differing respectively.
  - **Part 2 pending.** Started six read-only `b4-local` shards on the frozen synthetic corpus (`93ae6d8b…`, old `SHA256SUMS` `1d5456ed…`, Nix binary `9d5ae609…`). Reference comparisons cannot substitute for engine parity. Preserve all trees and inspect any failure before retrying; require 3,120 bit-identical streams.

- 2026-12-15 21:27 UTC (16:27 EST), GPT-6.3 Astra coordinating the requested Wave 17 preflight at `a479fc17`:
  - **Keep Hyperliquid unjudged and on HOLD.** [Synthetic checks and public documentation](context/2026-12-15-wave17-preflight.md) show that an equal-time trade prefix can reverse the detector's sign and quote precision does not demonstrate availability. Require synthetic equivalence and explicit authorization staging before real replay. F3 needs roster checks; 13F needs development denominator reconciliation. No gate thresholds or access permissions changed.
  - **Keep Stage 6 trees.** `sha256sum --check --strict SHA256SUMS` on the Wave 8 archive returned `OK` for `c64.sqfs` and `source-stat.tsv`, using the [original digests](context/2026-12-12-c64-restore.md). Still require Part 2 and an independent backup.

- 2026-12-15 22:00 UTC (17:00 EST), human go-ahead on the Wave 17 blockers, recorded by GPT-6.3 Astra:
  - **Source-only staging approved.** H1–H2 cover reuse of existing BTC archive fills/books and overlapping recorder trades for the [frozen study](context/2026-12-15-astra-p2-hl-ibit-bip.md), strictly 2026-04-03 through 2026-10-31 UTC. Human go-ahead to pursue the free IBIT route does not establish account classification, contractual rights, historical availability or coverage. H12 review follows source-only evidence; no target access, subscription, protected-window release or change to thresholds. Revisit only with verifiable source overlap and the remaining permissions.
  - **Location correction:** the human moved the archive to `/home/kevin` on `prodesk7`. Treat it as retained. The documented desktop path is absent. No inference of a verified cloud backup. SSH signing failed. The `ws` claim was created 2026-11-14 02:15 UTC (2026-11-13 21:15 EST), after cutoff, consistent with the November 14 recorder decision. Namespaced `pods/exec` was denied, so no import or pre-cutoff coverage could be checked. **HOLD — §3.4 schema equivalence unverified.** Never substitute later recordings.
  - **Division of work:** user will coordinate GitHub PRs via Duet. Local tasks use the authenticated SEC contact for 2025 price-blind development only, desktop synthetic reference artifacts and private source checks. No remote publication by this session.

- 2026-12-15 22:11 UTC (17:11 EST), GPT-6.3 Astra on the requested SSH retry and authorized source check:
  - **Gate 1A HOLD for both IBIT and BIP.** [All 212 eligible trade-day paths were absent](context/2026-12-15-wave18-local.md#recorder-overlap--2211-utc-1711-est) on the recorder volume. The archive alone cannot establish recorder-side equivalence. Reopen the frozen check only with independently recorded pre-cutoff `mmrec` trades meeting §3.4; no substitution from later days, no target access and no economic verdict.

- 2026-12-15 22:20 UTC (17:20 EST), GPT-6.3 Astra coordinating the human-requested historical redesign with the same Astra xhigh worker:
  - **Register [H-1](context/2026-12-15-hl-ibit-archive-h1.md)** under the parent's §14 before target exposure (SHA-256 `810440261217c5a5917520a0171d0ef32a09be8108de710d0d126c996c098622`). Test IBIT historical quote association once, with modeled costs and an archive-specific direction check. [137 full UTC days intersect US sessions; 140 have regular-session files](context/2026-12-15-wave18-local.md#ibit-session-reconciliation). Keep 137; no outcome-dependent population switch. Missing semantic evidence or inadequate support means HOLD. The live-transfer design remains on HOLD. A future paired-feed experiment requires separate registration and authorization. No access expansion or spending.

- 2026-12-16 04:59 UTC (2026-12-15 23:59 EST), GPT-6.3 Astra reviewing the requested desktop verification at `a479fc17`:
  - **Kernel2 step 5a test 1 Part 2 PASS.** [All six services exited successfully](context/2026-12-15-wave18-local.md#kernel2-part-2-result): 3,120 bit-identical streams over 41,174,640 ticks against sealed v2, no refusals or deferred windows. Legacy differences are diagnostic. Recheck if the pinned inputs or engine change. Preserve the originals and restores pending independent backup.
  - **Wave 18 engineering review:** [Six draft heads](context/2026-12-15-wave18-local.md#six-draft-heads) build together. Require corrected trade identity and five-level depth before H-1 replay, strict F3 separation before counting rank reversals, and a seven-day 13F label invariant to later filings before development reconciliation. Recheck revised heads on synthetic fixtures. No new access or economic verdict.

- 2026-12-17 03:26 UTC (2026-12-16 22:26 EST), GPT-6.3 Astra at `db283b41`, on explicit human instruction:
  - **Stage 6 cleanup complete.** After [Part 2](context/2026-12-15-wave18-local.md#kernel2-part-2-result), backed up `/mnt/shared/moneymachine-c64-wave8/{c64.sqfs,source-stat.tsv,SHA256SUMS}` to `prodesk7:/home/kevin/moneymachine-c64-wave8/` over wired LAN. Both copies passed strict SHA-256 checks against the [recovery trial](context/2026-12-12-c64-restore.md); both `SHA256SUMS` files hashed to `0c17ed008bdc3855c5073754e0ecda92a635c919c4df2b05f40c8475cd4df3ab`. Both original trees passed their own strict checks.
  - Retired `data/stage6/c64-reference`, `data/stage6/c64-reference-mpfr` and Wave 8 `restore-a`/`restore-b` rather than keeping expanded copies. Available bytes increased by 50,688,610,304 on `/` and 50,684,452,864 on `/mnt/shared`. Retain both archives; [restore](../wiki/operations.md#reference-restore) before replay. The backup was hash-verified, not independently extracted.

- 2026-12-22 00:41 UTC (2026-12-21 19:41 EST), GPT-6.3 Astra, human-authorized Tailscale cutover and local verification rollout:
  - `Homelab` `42c9f57` rebound the retained mirror NFS export via direct Tailscale after the desktop left the LAN. Flux applied it; both Jobs mounted it. The old daily check read the entire export back from the desktop. Keep day-prefix verification in the node writer; hash the destination and check SQLite on the desktop. Keep freshness and failed-scan alerts independent.
  - Pushed `d53816dd` (`sha256:88ab6cab643e518b3c7b9e53df8766a15c89cb357c9a2009593a34a6c20a6328`) to the Homelab registry and applied **only** `mirror`. The existing Job retains the previous image. Local synthetic lock, corruption, churn and recovery tests passed. Real NFSv4 synthetic lock probes found a first-open conflict missed with a local read-only descriptor. `d64b5b50` (desktop pin `dotfiles` `5cf7e68`) opens the lock inode read/write; two fresh probes blocked in both directions and allowed reacquisition. No change to the image's writer protocol.
  - Require the lock-aware writer, successful local service and enabled timer before removing the cluster verifier. This does not establish WAN catch-up time or authorize research access. [Roll back together](../wiki/cluster.md#coordinated-rollout) on exclusion or verification failures: desktop generation before `9525f10`, previous two CronJobs from `e5a6ec7` at `sha256:4054df87982c91054942fd42147f8039f3607da559ba7a709372210fc43e1c10`.

- 2026-12-22 01:03 UTC (2026-12-21 20:03 EST), GPT-6.3 Astra completing the authorized handoff above:
  - `mirror-29964980` finished catch-up at 19:44:40 EST. `mirror-29965000` (`d53816dd`) published all five volumes with locks by 20:01:33 EST (16m53s). `Forbid` prevents overlap; a ten-minute schedule does not guarantee ten-minute freshness.
  - Activated the desktop Home Manager generation from `dotfiles` `5cf7e68`. `mm-mirror-verify.service` logged `verified` at 20:03:14 EST (23.850 s elapsed, exit 0), refreshed the local success stamp and passed the hourly guard (exit 0). Both timers enabled and active. Requested foreground deletion of only the old `mirror-verify` CronJob at 20:03:34 EST, preserving the writer. The desktop check covers published bytes, not source freshness or delivery of desktop notifications.

- 2026-12-26 09:09 UTC (04:09 EST), Kevin explicitly approved both H-1 source decisions and the source-only replay, recorded by GPT-6.3 Astra before any replay counts:
  - **First file only:** use `--leading-legs exclude` instead of the default archive HOLD for eligible April 2 spillover in the April 3 UTC hour-zero fills file. [H-1](context/2026-12-15-hl-ibit-archive-h1.md) starts April 3. Hash the whole file, count excluded legs and omit them from witness and replay. [Boundary rules](../wiki/systems/ibit-handoff.md#the-archives-first-file) still hold malformed data and unexplained conflicts. Reopen if the observed boundary differs from this case.
  - **Keep [parent §11.2](context/2026-12-15-astra-p2-hl-ibit-bip.md)**: HOLD if more than 5% of tested events lack a matching timestamp pool. Do not adjust for observed counts. Run `34d18e69` (`.#mmpods`) with the documented defaults for source feasibility; this does not settle open research conventions. Stop after the unsealed report. No IBIT request, return, spending or other access authorized. Require separate human review before any target step.

- 2026-12-26 22:14 UTC (17:14 EST), Kevin approved the [five reviewed merges](context/2026-12-26-duet-w27-closeout.md) and [Wave 28 planning](../wiki/research/wave28.md), recorded by GPT-6.3 Astra. Prioritize 13F clocks, tender coverage and daily share volume. Synthetic acceptance supports planning; actual coverage and rights remain open. Defer acquisition and scoring. Reopen each proposed pilot on separate human approval of its sources and scope. No registration or threshold change.

- 2026-12-26 23:23 UTC (18:23 EST), Kevin approved [28B tender indexes only](../wiki/research/wave28.md), recorded by GPT-6.3 Astra before access. Use $5,000 and Schwab as planning assumptions. At `4135a1e2`, authorize up to 70 identified SEC requests including retries, $0, 48 quarterly master indexes (2014 Q4–2026 Q3) and October 2026 daily master indexes only. Frozen 69-path list SHA-256 `2791c45961ce22c0720e219ae18c2fba83a539aee3132537afd40fe56051e0e0` excludes weekends and October 12. Stop on block or unexpected format. Report `mmtender plan` coverage and filing budget only. The [citation exposure](context/2026-12-26-wave28-design.md) remains unresolved. Require separate approval and isolation before filings. No price, protected data, account action, new gate or other pilot.

- 2026-12-26 23:36 UTC (18:36 EST), Kevin authorized the [28B reader repair and bounded layout pilot](../wiki/research/wave28.md) following the [index plan](context/2026-12-26-28b-index.md). Recorded by GPT-6.3 Astra before filing access. Use `agy` Gemini 4 Neon High on code and invented examples only. Require independent synthetic isolation checks before downloading up to 24 original SC TO-I submissions, $0, one per issuer, 2016–2025, half in each proxy group. Permit automated handling of incidental prices inside the isolated reader only. Release categorical diagnostics; withhold market values, free text, raw errors and source bodies. Stop on block, unexpected input or failed isolation. No replacements, amendments, expansion, scoring or economic decision.

- 2026-12-27 03:46 UTC (December 26, 22:46 EST), Kevin permitted reasonable work such as the proposed [60-original pilot](context/2026-12-26-28b-issuer-scope.md) and asked about deferring broker choice. GPT-6.3 Astra recorded the draw before filing access. Screen issuer terms independently of any broker. Require actual tender and certification support before claiming execution. Up to 60 identified SEC requests, $0, no retries or replacements. Reuse the isolated reader, categorical checks and stop controls. No accounts, contact, trading, market data, protected access or new thresholds.

- 2026-12-27 04:52 UTC (December 26, 23:52 EST), Kevin asked to resume the plan. GPT-6.3 Astra at `439f3634` chose a synthetic reader check before expanding [28B](context/2026-12-26-28b-issuer-results.md). Freeze an independently authored set before comparing the original and revised readers. Count correct, unresolved and incorrect readings separately for security, listing, price and preference. Require no new unsupported preference or complete positive on that set before considering validation on filings. Synthetic success cannot estimate recall in actual filings. Stop for review before real inputs, new requests, prices or evaluation. No economic threshold change.

- 2026-12-27 05:06 UTC (00:06 EST), GPT-6.3 Astra, same synthetic-only scope. The first blind comparison (`9cbbc599` cases, `1b9984aa` revision vs `439f3634`) missed all 15 definite or conflicting priority labels on both versions. Treat those cases as development from now on. After repair, freeze a second independent Gemini 4 Helium High set (SHA-256 `230a4327520a0514e4dcafb45329460c2ecf838fc7991058a2c0c5456597d021`) before reading its text or outputs. Compare to `439f3634` with the same scoring and safety rule, showing complete detections among the five synthetic candidates. Hold if any unsupported priority or complete positive occurs, or if any complete candidate is missed. Report all failures even if subsequently repaired. Stop after this second blind comparison and synthetic regressions.

- 2026-12-27 05:10 UTC (00:10 EST), GPT-6.3 Astra closed Kevin's synthetic issuer check at `930d5218`. [Both blind comparisons](context/2026-12-27-28b-issuer-reader.md) missed every complete positive. Hold expansion; profitability remains unknown. Reopen with independent, blinded review covering negatives, subject to separate permission for real inputs. Further template tuning on these labels would provide no independent evidence.

- 2026-12-27 05:41 UTC (00:41 EST), Kevin asked to continue. Desktop GPT-6.3 Astra at `5f911607` chose [synthetic 28C calendar checks](context/2026-12-27-28c-calendar-scope.md) over further tender template fitting. Independent Gemini 4 Helium High review also identified missing years, measurement gaps and the difference between trade-day and entry clocks. Check these before proposing a historical sample. No new access or economic thresholds.

- 2026-12-27 19:58 UTC (14:58 EST), desktop GPT-6.3 Astra completed Kevin's synthetic continuation at `43bbe447`. [28C replay](context/2026-12-27-28c-calendar-results.md) repaired three false passes. Removing six series still left a conditional size pass; delaying every notice erased all prospects. Require a separate historical roster check before considering volume work. Reopen on explicit approval of a bounded, isolated metadata pilot. No evidence about returns, no new threshold or access.

- 2026-12-27 20:24 UTC (15:24 EST), Gemini 4 Neon (High) coordinating after Kevin's approval ("all three approved"; "use gemini helium for subagent when appropriate"):
  - **28C historical roster pilot frozen ([scope](context/2026-12-27-28c-roster-scope.md)):** After 3 identified preflight GETs (`robots.txt`, data sets page, `ncen_readme.pdf`, all HTTP 200; `/files/dera/data/form-n-cen-data-sets/` not disallowed), froze 15 quarterly SEC Form N-CEN bulk ZIPs (`2023q1`–`2026q3`, excluding `2026q4`; total cap <= 19 requests, $0, strictly `< 2026-11-01`). Because `FUND_REPORTED_INFO.tsv` and `ETF.tsv` contain unapproved return/NAV/price/AUM fields, `Ncen_roster` enforces strict column allowlists and never opens `ETF.tsv`. Cross-check targets fixed without replacement: exit fund `S000076615` (`NTZG`) and continuing fund `S000054693` (`BOTZ`). Added `www.sec.gov/files/dera/data/form-n-cen-data-sets/` to `venue/sources.toml` (`retrieval = false`). Reverse: stop after preflight or revert `venue/sources.toml` and `Ncen_roster`.
  - **Parallel `Gemini Helium (High)` subagents launched:** (1) 28B synthetic-only blinded multi-exhibit review prototype under `subprojects/tender-offers/filings/`; (2) H-1 source-only blocker diagnosis memo `audit/context/2026-12-27-h1-blocker-diagnosis.md` (no target/quote access, no threshold changes).
  - **Human-review flags unchanged:** "all three approved" authorizes the metadata-only roster pilot, synthetic 28B prototype, and H-1 source diagnosis only. The $0 data budget stays in force; Alpaca Basic delayed SIP account rights, Kalshi terms, and any paid/live/target/price access remain flagged and unapproved pending explicit target-stage freeze.

- 2026-12-27 20:30 UTC (15:30 EST), Gemini 4 Neon (High) planning / Gemini 4 Helium (High) execution & subagents (zero Hydrogen) closing the three approved workstreams:
  - **28C historical roster pilot — PASS ([results](context/2026-12-27-28c-roster-results.md)):** Downloaded 15 frozen SEC Form N-CEN ZIPs (`2023q1`–`2026q3`, 18/19 requests HTTP 200, $0, strictly `< 2026-11-01`). `mmforced roster` skipped `ETF.TSV` 15/15, dropped all 99 unapproved `FUND_REPORTED_INFO.TSV` columns, and reconstructed 3,133 year-end 2023 ETF roster rows (`known_by_as_of: 2,900`, `period_ended_2023_filed_later: 214`, `spanning: 19`; 2024–25 tracking: `2,476` continuing, `260` terminated, `123` terminated `<= 2023` filed later, `14` post-2025, `244` missing subsequent, `16` iShares `2024-05` active-after-termination conflicts). Both frozen cross-checks passed (`S000076615`/`NTZG` terminated `2024-10`; `S000054693`/`BOTZ` continuing through `2025-11-30`). Key rules found: key strictly by `SERIES_ID` (74 reused tickers), account for ~75-day filing lag, cross-check `TERMINATED_ORGANIZATION` against subsequent active filings, and retain `missing_subsequent_filing` rows. Stop before prospectuses, rules, holdings, or volume.
  - **28B synthetic blinded multi-exhibit review prototype — COMPLETE:** Gemini 4 Helium (High) implemented `subprojects/tender-offers/filings/blind_review.{mli,ml}` + `blind_review_test.ml` and wired `mmtender blind-pack` / `blind-score` (multi-exhibit ingestion beyond `Submission.wanted`, deterministic hash permutation, strict redaction + `leak_check`, closed-vocabulary scoring against `Clauses.read`, protected-date refusal). Zero real 28B filings read. Reopen for real filings only after separate approval of a bounded blinded review sample.
  - **H-1 source-only blocker diagnosis — COMPLETE ([memo](context/2026-12-27-h1-blocker-diagnosis.md), SHA-256 `4f0bf6b3803361b6786f001512b2647a825dae21f50dfc7c8eff2b4f376d3f43`):** Gemini 4 Helium (High) resolved all 318/318 BTC `pair_same_oid` discrepancies via read-only `prodesk7` streaming inspection as 4 Hyperliquid backstop-liquidation blocks spanning 22.3 s on `2026-08-19` (`liquidation.method == "backstop"`, `same_user = 0/318`, `$24.1M` notional). Confirmed `manifest.txt` omits features for the 12,112 unmatched R candidates while showing same-block caliper scarcity (mean `3.05` free candidates/event, `0/25` matched at `flow >= $15M`, `S_flow > R_flow` in `40/58` matched pairs). H-1 remains on HOLD pending Kevin's choice between a freshly pre-registered H-1b or formal parking. No target/quote exposure, no threshold changes.
  - **Reversal / reopening triggers:** Authorize 28C Gate 2 (24-fund 2024–25 prospectus/rule isolation check), a bounded real 28B blinded review, or H-1b/parking separately; keep $0 budget and Alpaca/Kalshi flags unchanged.

- 2026-12-27 20:35 UTC (15:35 EST), Gemini 4 Neon (High) planning / Gemini 4 Helium (High) execution after Kevin approved committing and proceeding on all suggestions (`268834bb`):
  - **H-1 (`BTC → IBIT`) formally PARKED:** Parked as inconclusive/under-supported at the source gate ([diagnosis](context/2026-12-27-h1-blocker-diagnosis.md)), keeping the verified `prodesk7` archive and `~/.local/state/moneymachine/h1/20261226-34d18e69-accepted-hold/` intact. No target/quote access, no sealing. Reopening trigger: fresh pre-registered H-1b explicitly handling `liquidation.method == "backstop"`, emitting R-candidate features, and either pooling R across days/eras or decoupling primary gating from same-block R matching.
  - **28B real blinded multi-exhibit review FROZEN ([scope](context/2026-12-27-28b-blind-review-scope.md)):** Authorized offline `mmtender blind-pack` and independent `Gemini 4 Helium (High)` adjudication over the 60 verified originals already on disk (`~/.local/state/moneymachine/28B-20261226-issuer/docs/`, 0 new SEC requests, $0, seed `2d7aed9965d513b5e2bcc5daf6c9107f291731f514410cea794b5623b497ea79`). Stop on any leak until hardened synthetically; stop after scoring and hypergeometric bounds before prices or broker actions.
  - **28C Gate 2 engineering started:** Extending `ncen_roster.ml` to emit `is_index` and `is_multi_inverse` in `roster.tsv` and building offline `prospectus_blind` (`subprojects/forced-etf/`) to isolate 2024–25 SEC prospectuses (`485BPOS`/`497K`/`497`) from performance/price/NAV sections before drawing and fetching 24 year-end 2023 rules-based equity index ETFs.

- 2026-12-27 20:40 UTC (15:40 EST), Gemini 4 Neon (High) planning / Gemini 4 Helium (High) execution & 3 independent adjudicators closing **28B real blinded multi-exhibit review ([results](context/2026-12-27-28b-blind-review-results.md))**:
  - **Prevalence PASS — automated reader 0/60 overturned:** Across all 60 verified pre-cutoff operating-company SC TO-I originals (493 included exhibits, 0 new SEC requests, $0), blinded review found **`5/60` `common+listed+fixed_usd+odd_lots_yes`** (`53.7/644`, `5.0/yr`, 95% exact HG CI `[20, 115]`) and **`7/60` `common+listed+dutch+odd_lots_yes`** (`75.1/644`, `6.9/yr`, CI `[33, 142]`), for **`12/60` (`20.0%`) combined listed odd-lot offers** (`128.8/644`, `11.9/yr`, CI `[72, 204]`). Coordinator spot-check confirmed all 12 in redacted packets (33–64 `odd lot` hits, 8–28 affirmative priority cues, 0 negation cues). `mmtender blind-score` confirmed `Clauses.read` had **0/5** complete fixed-price recall (48 exact / 12 unresolved / 0 wrong on `priority`, missing all odd-lot priority clauses) and **0** false positives.
  - **Custody & limits:** Leak audit passed with 0 `$`, 0 `digit+%`, 0 `2015–2026` years, 0 dates, 0 accessions, 0 CIKs, 0 real names (one 3-char acronym survived in `CASE-046`). No prices, completion rates, or broker actions touched. Reopen next step only with separate approval for broker odd-lot verification / frozen pre-cutoff economic screen.

- 2026-12-27 20:41 UTC (15:41 EST), Gemini 4 Neon (High) planning / Gemini 4 Helium (High) execution freezing **28C Gate 2 24-fund prospectus check ([scope](context/2026-12-27-28c-prospectus-scope.md))**:
  - From `out_v2/roster.tsv` (3,133 rows → 3,114 active 2023 → 1,728 non-leveraged index → 1,258 rules-based equity index pool retaining all exits), uniformly drew 24 `SERIES_ID`s (OS seed `b2c9283e5cf9ac3213157ac6452098cc96e954719e66f392b6afc8dcd97d3bd6`, **19 continuing + 5 terminated in 2024–25**: `WBAT`, `LUXX`, `POTX`, `WNDY`, `DMDV`).
  - Froze 62 unique pre-`2026-11-01` `497K`/`485BPOS`/`497` filings in `frozen_filings.tsv` (SHA-256 `74bf95557973afb4191a34d7207f16ea69a4bff8db694110dde6109615bb27de`, `<= 72` cap, $0, `sec.terms/Archives/edgar@2026-10-26`). Every raw filing passes offline through `mmforced blind-prospectus` before reviewers see isolated excerpts.

- 2026-12-27 20:46 UTC (15:46 EST), Gemini 4 Neon (High) planning / Gemini 4 Helium (High) execution & 2 rule-extraction subagents closing **28C Gate 2 24-fund prospectus check ([results](context/2026-12-27-28c-prospectus-results.md))**:
  - **HOLD 28C on free SEC prospectuses alone:** Downloaded 62/62 pre-`2026-11-01` filings (HTTP 200, $0) and isolated all 62 offline (`26,651` performance/price/NAV paragraphs stripped, `46,625` kept). Across all 24 drawn funds (19 continuing + 5 liquidated exits: `POTX`, `DMDV`, `LUXX`, `WBAT`, `WNDY`), **0/24 disclose full advance target weights** (`1/24`, `SOXX`, gives announcement date only), **0/24 commit to single-session closing-auction execution** (`EZM` explicitly notes multi-day implementation), **19/24 omit exact effective/reference dates** (`3/5` stated cluster on 3rd Friday), and **3+ continuing funds changed index/recon month/ticker in 2024–25** (`AIA`, `ERET`, `RNSC→FSGS`).
  - **Isolator hardened:** `EDIV` (`0001193125-24-019329.txt.isolated.txt`) leaked `"Highest Quarterly Return: ...% (Q4, 2020)"` past initial `leak_check`; added `highest/lowest quarterly` and `highest/lowest/best/worst return` to both `reject_cues` and `leak_check` in `prospectus_blind.ml` with regression coverage.
  - **Priority:** Hold 28C volume work until a dated source of index-provider rulebooks + advance weights exists; advance **28B** (broker odd-lot verification + frozen pre-cutoff price/completion screen) as top active priority.
