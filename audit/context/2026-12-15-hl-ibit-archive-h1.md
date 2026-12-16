# H-1 · Does depleted BTC depth predict subsequent IBIT quotes?

**Registered 2026-12-15 22:19 UTC (17:19 EST) · unjudged · source checks pending.**
The human requested a historical redesign. GPT-6.3 Astra coordinated and
checked the `openai/gpt-6.3-astra#xhigh` worker's proposal at `a479fc17`.
No target quotes, returns or protected observations were used to set these rules.

This is the sole replacement under [Phase 2 §14](2026-12-15-astra-p2-hl-ibit-bip.md)
for this historical IBIT sample. Parent SHA-256:
`333fc1955df6b664f60d8c91d00c6e48af7da76551654a45f6a46bbb0e179eb0`.
Inherit the parent exactly except for the changes and tie rules below.
The original live-transfer study remains **HOLD**: the [two sources do
not overlap](2026-12-15-wave18-local.md#historical-archive-versus-live-recorder).
This registration is not permission to open targets.

## Claim and limits

After an aggressive BTC buy burst, does **sampled** opposing depth below
80% of its earlier level predict higher subsequent IBIT quote returns
after modeled costs than (B0) BTC momentum, (B1) aggressive flow alone
and (R) similar bursts with replenished depth? S is the depleted arm.
Retain all comparisons, including cash and the adjusted S−R intercept.

The claim is a predictive association on archival clocks. Two snapshots
cannot establish continuous failure to refill. Neither a retrospective
match nor full regression rank implies causation. Historical quote marks
do not establish client receipt, fillability or trading profits. Exclude
BIP entirely: contract hours, funding and data rights need separate
verification. It cannot rescue a negative IBIT result.

## Population and clocks · replaces §§3.1, 4.1 counts

- Apply §0.2 to every input and derived observation: `[2026-04-03,
  2026-11-01)` UTC. Check paths before opening, validate whole lines
  before selection, round sub-ms times upward and recheck boundaries.
  Never complete a position across the cutoff. Preserve hashes, vintage,
  license tags, revisions, retractions, receipt delays and rejection counts.
- Use only UTC days with **all 24** BTC book and fill hours. Continue
  across the whole source day; reset at UTC midnight. Require 212 full
  fill days, 200 full book days, 74 fast and 126 slow. No partial-day rescue.
- Freeze the intersection with full US sessions, America/New_York,
  excluding shortened days. The [NYSE calendar](https://www.nyse.com/trade/hours-calendars)
  retrieved 2026-12-15 22:18 UTC (17:18 EST), SHA-256
  `ef96db5e183821fd6072b02e215b63727c43daffb0601d0b106a108984e007a1`,
  agrees with §4.1's five closures and no in-window scheduled early closes.
  Reconcile instrument-specific exceptions before targets.
- Coordinator OCaml calendar check in `nix develop .#mmpods` and the
  independent worker calculation: 151 weekdays minus five closures, then
  remove July 8, 13–17, August 24, September 4 and 17 for missing book
  hours per [W16-C §2](2026-12-15-hl-ibit-bip-feasibility.md). Expected
  **137 sessions (50 fast, 87 slow), 29 Monday-start weeks, 274 cells**.
  The earlier 140 counts six wholly missing weekdays but includes three
  partial weekdays arithmetically. This does not verify the earlier
  driver's choices. Reconstruct and hash the hour/date intersection;
  unexplained discrepancies mean HOLD. Do not equate 137 eligible dates
  with W16-C's 137 dates having a buy under a different selection rule.
- Keep `[09:35,12:40)` and `[12:40,15:45)` ET. First eligible buy
  confirmation per block, no replacement or rollover. For common primary
  support require `decision + 5 s + 12 min < close`. Entry and exit at
  decision plus latency, then plus horizon. Primary **2 s / 12 min**;
  retain 0.5 s, 5 s, 5/30 min, extra source lag and fast-only diagnostics
  with original masks. No choice among variants.

## Archive integrity · replaces §3.4 for H-1 only

1. Pin historically applicable documentation for block and local times,
   book sides, `crossed`, `side`, `dir` and `tid`. Before filtering to takers,
   audit every eligible BTC match at native precision. Require one crossed
   and one resting leg with opposite sides, equal price, size, event time
   and `(coin,time,tid)`; verify block identity and both order IDs. Check
   repeated order pairs across blocks. Report repeats before suppression,
   including within a line. A second leg is not a duplicate. A repeated
   bare `tid` at another time is not enough to collapse two trades.
   Count a documented retransmission once at earliest known time;
   unexplained repeats, missing legs or conflicting identities mean HOLD.
   See [D119–121 and O19](../program/ledger.md#L1485).
2. Check the crossed leg's sign against a separately decoded economic
   direction, without reading `side`: `Open Long`/`Close Short` imply buy,
   `Open Short`/`Close Long` sell. Use only documented ordinary perpetual
   actions for this witness; report all other actions separately. No
   `startPosition` chain assumption. Across **all** checkable identities,
   require ≥10,000 unique matches, ≥3 UTC dates, ≥1,000 of each sign,
   both eras, zero unexplained disagreements. Missing semantic evidence
   means HOLD. A synthetic inversion of both legs' sides must fail even
   though the legs still oppose. This checks field interpretation within
   one archive; it cannot detect every upstream error or certify `mmrec`.
3. Keep `K=max(event,recorded receipt)+lag`, primary lag zero, no imputed
   receipts. Order by K, event time, then source (fills before books),
   UTC date, numeric hour, line and original within-line sequence. Use
   whole known-ms batches including the final batch. Never sort by `tid`
   as a proxy for venue order. Evaluate flow once per batch containing
   trades. Require chunking and future-mutation invariance.
4. Keep §§2.2–2.5, including $3M, ratio 16, all-sign 15-minute cooldown,
   five strictly ordered positive levels per side and alignment ≥0.20.
   One pending trigger; resolve its check or expiry before testing a
   new trigger at that millisecond. The first structurally valid book
   in `[u+10 s,u+16 s]` is definitive; stale (>6 s), refilled or
   misaligned cannot be retried. Expire after the inclusive deadline or
   at reset. Count every accepted slow-era trigger including expiries:
   ≥50% must get timely fresh checks independent of the answer, ≥25%
   of admitted slow events must satisfy §3.3's stricter J. A check at
   +10 s aged 6 s is fresh but fails J. Empty denominators mean HOLD.
   Require the [equal-time cancellation, reversal and positive control](2026-12-15-wave17-preflight.md)
   to pass before real replay.

## Identification before targets · §§6–7

Run each causal policy independently. Keep one-second B0/B1 grids,
all §6.2 trailing inputs and all §7.3 calipers. Run the shadow detector
before admission caps, taking the first valid aligned check regardless
of label, then 60 s cooldown. Ratio exactly 0.80 belongs to R.
Match on decision-time volatility bin; normalize trigger quantities
by `max(v(u),1 bp)`. Sum squares of raw log-flow and log-ratio
differences, differences of normalized signed trigger momentum and
trigger-to-check return, and clock distance divided by block length.
Use §6.6 nearest-time matching for baselines. Process S chronologically,
earlier control wins ties. No reuse within a comparator; forbid overlap
with S holdings or that comparator's previously matched intervals.

Use the common S/B0/B1 intersection for both baseline differences;
use distinct S/R support for the pair mean and §7.4 regression. Report
earlier/later controls separately as diagnostics: later matching can
select on an intervening return. Scale regression columns without
moving the zero-difference intercept. Report rank, leverage, extrapolation
weights and condition number. No dropping controls or unfavorable pairs.

Require ≥100 S on ≥70 dates, ≥70% with both baselines, ≥50% with R,
≥75 S/R pairs on ≥50 dates including ≥25 slow dates. Check ≥50 dates
and ≥20 weeks **per primary endpoint**, including the common baseline
intersection, both before the join and after coverage exclusions.
The [76/108 on 38 dates counterexample](2026-12-15-wave17-preflight.md)
must stop before acquisition. Require identified full rank and freeze
all source-only pools, match lists and design matrices.

## Target labels and cost test · replaces §§5.1–5.2 for H-1 only

Use one authorized, unadjusted historical SIP IBIT quote tape. Pin its
vendor, feed, query, corrections policy and retrieval vintage before
acquisition. End inclusive requests strictly before the cutoff. Retain
original sequences and cancellations. Never represent event time as
client receipt. Quote events are **labels only**; they cannot affect
the BTC policies, match choices or clocks. Use the last quote state at
or before each fixed mark in documented event/sequence order. Apply
corrections as of their documented effective availability, never backdate
later updates. Ambiguous sequencing, timestamps, condition codes or
revisions that prevent point-in-time reconstruction mean HOLD.

Require age ≤2 s, zero settlement grace, valid uncrossed two-sided
NBBO, no halt, sufficient displayed shares for 100 on the relevant
side. No fallback past a withdrawal or invalidation, future quote,
bar or fill. Long/flat only. In bp, with entry midpoint `M`:

`Y = 10000 × (exit bid − entry ask) / M − 4.00 − 0.24 − applicable additions`.

Keep the parent retail model and report actual spread separately.
Synthetic entry 99.99/100.01 and exit 100.11/100.13 must give 10 bp
touch and 5.76 bp net with no additions. The [existing ask denominator](../../pods/ocaml/hl_flow_shock.ml#L1219)
does not implement this endpoint. No double-counting spread.

## Freeze sequence and verdict

1. **H-0 / H-1A:** Existing authorization covers pre-cutoff BTC source
   checks only. Require the preceding checks and all applicable §12.2
   gates. Preserve §14 artifacts, substituting archive reconciliation
   for item 4. Freeze code, deterministic randomization, calendar, costs,
   event and match hashes, source report and exclusions before targets.
   H1 and H3–H5 documentation, classification, agreement, rights,
   retention and H12 human review required before any target request.
   Verify H5 coverage empirically only in the approved blind audit.
   $0; no BIP or new recorder access.
2. **H-1B:** Blind schema and coverage checks only. Require ≥95%
   coverage separately per required arm, comparison, latency and era,
   supported fees, no unresolved exits and surviving support/rank.
   Missing entry earns zero for opportunity returns; use complete pairs
   for inference. Report all abstentions, misses and exclusions. No
   quote-dependent resampling. Sign gate record before unblinding.
3. **One historical test:** §§9–12.7 remain binding. Use day/week
   clustered lower bounds, the less favorable of the two, and measured
   effective N ≥50 for each primary mean. At assumed 40 bp SD, `112/√N`
   gives a best-case single-endpoint MDE of 6.77 bp at 274 independent
   events, 9.57 at 137 and 12.93 at 75. These are planning numbers, not
   observed effects or joint power.
4. Keep the §11 seed and 9,999 replications. Freeze exact hash encoding,
   pools and draws before targets. Require clock p ≤0.025 and **both**
   structural p-values ≤0.025 (week sign flips and restricted-null
   wild bootstrap). Require wrong-sign ordering and bound, slow-era,
   latency and best-week removal checks. All primary tests must pass;
   no favorable endpoint selection. Holm for promoted secondaries.
5. **Precedence:** invalid machinery, rights, coverage or inadequate
   support → **HOLD** before economic judgment. Adequately measured
   nonpositive required economics or failed directional, latency, era,
   concentration or structural falsifiers → **ARCHIVE KILL** per
   §§12.4–12.7. Positive points with insufficient inference →
   **INCONCLUSIVE HOLD**. Only every required pass → **ARCHIVE PASS,
   independent review only**. Publish the complete §14 table. No second
   confirmatory attempt on these outcomes; later changes are exploratory.

## Live transfer is a separate experiment

Before collecting or comparing any newly eligible paired period, obtain
separate authorization and register its dates, coverage, receipt-delay,
detector-event and admission agreement tests. Retain the original §3.4
identity, sign and conflict minima using **both** feeds. Require genuine
contemporaneous target receipt and execution evidence for a trading claim.
Neither experiment can lift the original HOLD retroactively.
