# Runnable experiments

From the repository root, no keys or recordings required:

```sh
nix run .#fabric-smoke
nix run .#selection
nix run .#probe -- packet 1
nix run .#probe -- grade B A B
nix run .#calibrate
nix run .#factorial
nix run .#pilot -- packet main
nix run .#pilot -- grade AADAcAaCcBBBDACADCCDDACB CDBAADBABDBACCCdDbBdBABB
nix run .#shift
nix run .#proposer
nix run .#readiness
nix run .#discovery-probe
nix run .#exact-subset
nix run .#weather
nix run .#milestones
nix run .#payroll-probe
nix run .#panama-probe
nix run .#funding-probe
nix run .#fabric-bench
nix run .#book-probe
nix run .#book-probe -- --control noise
nix run .#book-probe -- --lag-ms 6000
nix run .#registration
nix develop -c python -m pods.selector_trial --calibrate
nix develop -c pytest -n 2 -q fabric/tests pods
```

**[S4a](../../audit/context/2026-12-12-proposer.md)** replays 6,000 synthetic
markets with fixed selection. `proposer --test` runs hand controls only.
**[S4b](agent-selection/index.md)** runs a public 5,000-packet calibration;
`readiness --test` checks dummy-key packets, reply handling and the
[proposal lock](agent-selection/index.md#offline-proposal-lock) offline.
**[F0 discovery probe](learned-discovery/index.md)** replays those 5,000
development tasks comparing score screening, driver-support filtering, and
known-prior weighting (`discovery-probe --test` verifies the majority identity).
**[F0 exact-subset solver](learned-discovery/index.md)** enumerates all `65,536`
selection draws across 29 subsets on a 3-sign grammar and compares Greedy,
Greedy+1-swap, Posterior Top-2, and Screen Top-2 (`exact-subset --test`).
**[A payroll probe](payroll-revisions/index.md)** and **[C panama probe](panama-canal/index.md)**
exercise synthetic PIT lookahead negative controls and the *Synthetic Importer X*
four-mechanism audit + 60-importer Go/Defer gates offline (`--test`).
**[E funding probe](funding-dispersion/index.md)** exercises 23 gate checks
and synthetic §3 counterexamples, decoupled delays, and zero-lookahead causal outages.
The [weather](weather-markets/index.md) and
[milestone](milestone-delays/index.md) programs exercise
invented clocks and outcomes. The [fabric benchmark](../operations.md#synthetic-retrieval)
measures checked operations on temporary objects.

**[Milestone label clock](../../pods/ocaml/milestones.ml).** A record is visible on day k
when both posting and receipt precede 10:00; withdrawals use the same rule.
The origin o is the first Monday in [0, 364] whose latest live timetable has
deadline d with 30 ≤ d − o ≤ 45 (inclusive), with no live change, delivery,
exit or earlier deadline; it is then locked. Grace ends at d + 45 and the
endpoint is o + 90, so grace ≤ endpoint (asserted). The earliest event visible
in (o, grace] decides: change (a Change record, a later deadline or withdrawal
of the origin timetable) > exit > delivery on same-day ties. Same-deadline
restatements are ignored. Records withdrawn by the endpoint are void; later
withdrawals are ignored; records in (grace, endpoint] cannot alter the label.
A silent miss needs no event and coverage of every day in [o, grace];
otherwise, or if an event follows a gap, or a withdrawal predates its posting,
the label is unknown. Out of scope: entity linking and filters, DST,
interval-censored times, measured coverage, text extraction, forecasting and
timely achievement.

**[Weather lock](../../pods/ocaml/weather.ml)** assumptions, unverified against real
feeds: revisions are ordered by issuer sequence within station and target
(real archives may need issue time and correction tags); retracting a
correction re-exposes the highest live earlier version; a late superseded
revision is logged as stale and never locks. Bins, the 1e-3 floor and the 0.3
mechanical shift are fixed. No market quote is scored.

**[Pod D registration](../../fabric/transition/registration.ml)** submits a
baseline and a deterministic document rule to a disposable OCaml ledger.
A late-only packet must abstain. The constructed outcome tests settlement
and evidence retrieval, not reading skill.

**[Pod E smoke](../../fabric/transition/smoke.ml)** writes four synthetic recorder frames in a temporary
directory. An as-of view supplies bid/ask sizes for a probability of a higher
mid in one minute. Only after submission does the settlement frame arrive.
Late and out-of-view frames test the cutoff. The run checks raw bytes,
revisions and the simulation ledger. A [differential test](../../fabric/tests/test_smoke.py)
checks the same report through the Python catalog and service. The outcome
is constructed; the scores test plumbing.

**[Book probe](../../pods/ocaml/imbalance.ml)** compares 60-second imbalance, constant
and lagged-direction forecasts on simulated days. The noise twin changes
only the size tilt. A six-second delay exceeds the five-second freshness
limit, so the run should produce no scores.

**[Study 1 selection](../../pods/ocaml/selection.ml)** pairs the committed, stopped results
with the same manifest prefix of G100's recorded changes of leader. It
reports final picks, hindsight diagnostics and agent input groups. It does
not regenerate or rejudge the strategies. See the [Confirmation Wall paper](../../subprojects/confirmation-wall/whitepaper.pdf).

**[Disagreement probe](../../pods/ocaml/probe.ml)** compares two policies on three
synthetic markets selected only on training results. It uses an unfitted
majority vote. The grading command replays [locked choices](../../audit/context/2026-12-11-disagreement.md).

**[Unscreened calibration](../../pods/ocaml/calibration.ml)** keeps 6,000 markets,
allows both policies to abstain and reports paired differences by family.
The [factorial](../../pods/ocaml/factorial.ml) separates the entry and ranking decisions
on 6,000 additional markets with the original generator.
[Results and interpretation](agenda.md).

**[S2 pilot](../../audit/context/2026-12-12-selector.md)** replays locked
agent ranks and abstentions on 24 fresh markets against three baselines.
The example grades the Opus main packet and measures control stability;
the audit includes the Neon pair and both output hashes.

**[S3a mixture shifts](../../audit/context/2026-12-12-shift.md)** compares
fixed, fitted and known mixture weights over 3,000 independent synthetic
packets, without model calls. See the [Agent Selection paper](../../subprojects/agent-selection/whitepaper.pdf).

**[Selector v1 replay](../../pods/selector_trial.py)** retains the Python RNG and exact
packet formatting required by the published hashes. It generates synthetic training
packets. `--calibrate` measures disagreement between two cheap policies without
model calls. [Locked picks and replay commands](../../audit/context/2026-12-11-selector.md)
show where both agents and both policies agreed.

For a new experiment, scope reads with [`PodView`](../../fabric/views.py) and
pin the [service](../../fabric/mcp_server.py) to the decision time. This limits
reads; it cannot backdate a live forecast. Injected clocks require a separate
simulation database. A digest identifies evidence; a resolver still has to
verify the observation against the registered target. [Research plan](agenda.md).
