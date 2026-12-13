# S4b readiness · non-agent development gate

Wave 8, after [S4a](2026-12-12-proposer-results.md). Freeze before
calibration draws. Public development packets only. No judged calls.

Use eight independent fair signs and independent rows as in S4a. Grammar:
eight singles, 28 unordered pair products, 56 triple products and 56
three-sign majority votes; all positive, then all negative, indices
lexicographic within family. Base is the eight positive singles. Remaining
288 are eligible additions. Draw a driver uniformly within each stratum:
negative pairs, signed triple products, signed majorities, positive singles,
noise (no driver), in that order. Retain 1,000 packets per stratum.
OCaml 5.4.1 seeds `[|80401; stratum; packet; phase|]` zero-based,
phases 0 driver, 1 discovery, 2 selection, 3 random additions.

The return copies its driver with probability .30, otherwise a fair sign.
Generate 64 discovery and 96 independent selection rows. Compare Base,
Fixed (first four additions), Random (four distinct additions), Screen
(best four of all 288 on discovery mean), Full (all 288) and Oracle
(driver only if missing). Select on highest selection mean, base first,
then grammar order for all ties. Enter strictly above .20. Exact fresh
net is .30 times mean candidate × driver over all 256 sign states, less
.01 on entry. No driver earns only the cost loss; abstention earns zero.
Do not grade majority near misses as orthogonal.

Report entries, net, paired packet SD and SE. Use equal weights across
the first three strata for the primary contrasts. Require Screen − Fixed
≥ .05 and Oracle − Screen ≥ .03 there. Require Screen − Base ≥ −.01
on positive singles and ≥ −.005 on noise. Apply once to point estimates;
stop this design on any miss. Failure measures task suitability, not
agent ability. Oracle measures potential, not reachable gain.

Passing permits building a separate blind pilot only. Prior to any call,
commit a fresh hidden seed commitment, generator, guide, parser, budget,
power and stopping rules. Both agents and the deterministic comparison
must have identical discovery information and external evaluator access.
Count four slots including failures, all attempted evaluations and token
costs. Compare against cheap exhaustive screening as well as random and
fixed additions. Keep selection inaccessible until every proposal locks.
No calibration seed, subset or fold can be reused as a judged test.
