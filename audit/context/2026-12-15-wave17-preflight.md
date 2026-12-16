# Wave 17 · preflight before access

2026-12-15 21:26 UTC (16:26 EST), base `a479fc17`. GPT-6.3 Astra coordinated;
one `openai/gpt-6.3-astra#xhigh` worker reviewed identification offline. Six
Claude Code workers requested `claude-opus-5-5` high and returned that model
in usage (Alpaca, BIP, 13F, CEF/preferred, F3, detector). The Alpaca call
also reported `claude-haiku-5-5` during web retrieval; the coordinator checked
the primary documents directly. No Gemini. Static review, synthetic inputs
and public documentation only. No new registration, permissions, observations
or economic verdicts.

## Hyperliquid → IBIT: HOLD

The [frozen spec](2026-12-15-astra-p2-hl-ibit-bip.md) is unchanged. Two
different issues precede empirical work.

1. **Signal mismatch (§2.3).** Compiled the base revision's `hl_flow_shock`
   and `f3_reset` with `nix develop .#mmpods` and `ocamlfind ocamlopt
   -package yojson -linkpkg` in scratch. The synthetic probe SHA-256 was
   `36d22878d63424187894c1f80fe528b05e91885318df733f78082558346973c6`.
   Use a book known at `u−60s` with $100k per side, one BTC fills block
   received at `u` (distinct crossed trades, event times `u−20ms`, `u−10ms`),
   then a book at `u+10s` with $100k bid and $50k ask. Each side has five
   levels of equal dollar depth. Apply §2.2 to `ingest` then `detect`.

   | Trades in receipt order within block | Frozen signed flow at u | Observed emitted flow |
   |---|---:|---:|
   | Buy $3.1M only (control) | +$3.1M | +$3.1M |
   | Buy $3.1M, sell $3.1M | $0 | +$3.1M |
   | Buy $3.1M, sell $6.5M | −$3.4M | +$3.1M |

   [`step`](../../pods/ocaml/hl_flow_shock.ml#L887) triggers after each trade.
   The first trigger stays pending as the rest arrive. The last case should
   not confirm a sell either: bid depth did not deplete. Repeating one taker
   `tid` in a line gave one parsed trade but `dup_tid=0`. Also check strict
   level ordering and positive sizes before admission. The implementation
   **does** check prior freshness at window start (`prior`, line 775);
   it is not necessary to reconstruct that test after cooldown.

2. **Identification (§§6.6, 7.5, 10.4).** A feasible count allocation is
   108 admissions on 70 dates: 38 double dates and 32 singles. Matching
   both baselines on the doubles gives 76/108 = 70.37%, yet only 38 dates
   against a required 50. The separate 75 replenishment pairs could span
   50 dates without curing this. Report dates and weeks **per endpoint**
   before joining any outcomes. A source-side count pass alone cannot
   guarantee inference. At the assumed 40 bp paired SD, even 280 independent
   events yield a single-endpoint MDE of 6.69 bp; 5 bp needs 502.

   A later control can also condition on movement during the earlier
   holding interval. For example, one +6 or −12 bp minute amid 14 flat
   minutes gives trailing RMS 1.55 or 3.10 bp: only the former matches a
   bin-zero event. The move can have zero expectation (probabilities 2/3
   and 1/3) before matching. Preserve the distinction between retrospective
   matches and independent causal policies. Full regression rank alone
   does not demonstrate a causal replenishment effect.

**Decision needed:** §12.1 requires applicable approvals before Gate 1A,
while H12 itself asks for source-only hashes and a gate report. Obtain an
explicit decision on staging and H1–H5 before accessing either source.
Reserve H12 sign-off on the resulting artifacts for human review if that
staging is approved. No inferred waiver. Apply §14 to any design change.

## Broker documentation, not entitlement

Coordinator receipts, 2026-12-15 21:22–21:23 UTC (16:22–16:23 EST).
SHA-256 over the fetched documentation bytes; current pages do not establish
historical account terms.

| Document | Finding | SHA-256 |
|---|---|---|
| [Alpaca plans](https://docs.alpaca.markets/docs/about-market-data-api) | Basic real-time equities are IEX only; general history since 2016 | `5e2d4f2da5cf442ff4230c5059186029708f84ac421b5e255d487ade33c161ef` |
| [Alpaca FAQ](https://docs.alpaca.markets/docs/market-data-faq) | Historical SIP `end` must be at least 15 minutes old without subscription | `d61807d0e57e53cd25bd05d4e5b170b4467d3aa40cd5425a038ff73667dc0bb2` |
| [Historical stock quotes](https://docs.alpaca.markets/us/reference/stockquotes-1.md) | Explicit `feed=sip`; start and end inclusive; sizes in shares since 2025-11-03. RFC-3339 nanoseconds specify precision, not availability or receipt | `f8ff2eb30d5fd97e0a07cd5a3cdcb8404c03da3b11305a16f8dd7b243f8ef5f7` |
| [IBKR Coinbase futures commissions](https://www.interactivebrokers.com/en/pricing/commissions-futures.php) | BIP listed; lowest volume tier and fixed commission $0.20/contract | `8d0aa1706e9dfc27f21ba2fc1abd75affefe6863a001d6c4ccdfbf6d4be2492e` |
| [IBKR fee recovery](https://www.interactivebrokers.com/en/accounts/fees/Coinbase.php) | BIP $0.10 exchange plus $0.01 regulatory; supports the $0.31/side planning sum | `d2fa2dc51ba3ec52ce5a22aaab2e990265201a86e00afaa3f4b82cddbd31d745` |

The obsolete Alpaca `/reference/stockquotes` returned 404; the current
schema above came from its documentation index. Never use the cutoff as an
inclusive `end`. No IBIT coverage, research/storage rights or receipt-causal
availability established (§5.2). [Coinbase's contract page](https://help.coinbase.com/derivatives/perpetual-style-futures/contract-specifications)
returned 403 to the worker. Historical maintenance, funding, actual account
charges, eligibility and permissions remain unresolved. BIP is independent
of the IBIT decision.

## F3 · missing input can reverse the ranking check

The same probe ran the existing `f3_reset` tests successfully. For the
[original fund list](2026-12-15-f3-hours0-6-reconciliation.md), take unit
ADV and AUM, β equal to leverage, zero initial return and no innovations.
Compare AAPL (AAPU +2, AAPD −1; late return 0.004) to COIN (CONL +2;
−0.0165). With both AAPL funds, the score gap 0.049 fails stress radius
0.050. Omit AAPD: 0.041 now passes 0.040. The arithmetic is correct for
the supplied lists. It cannot certify their completeness. The 15 tickers
in the reconciliation map to **seven** underlying names (its header says
six). Validate the roster, issuer, signed exposure, effective date and
receipt cutoff before scoring. No daily-file interpretation was tested.

## Reserves · planning checks only

- [13F](2026-12-15-astra-run3-nonkalshi.md): 2025 had 1,787/1,781 security
  signals, but 1,143/1,111 nonzero subsequent labels. Neither is a count
  of uniquely mapped eligible issuers. The reported summer raw 54.77%
  cannot be an integer number correct over 1,111 (608 gives 54.73%, 609
  gives 54.82%). Reconstruct paired denominators and zero-label treatment
  in development before freezing the graph. No 2026 validation was run.
- [CEF and preferred](2026-12-15-astra-run2-high-n.md): over 20 blocks,
  `N_eff = universe × 20 × fresh fraction / dependence factor`. The
  planning inputs give 491 and 465, below Run 2's 582 promotion threshold.
  Holding universe and dependence fixed, promotion requires at least
  35.57% fresh CEFs (180, 2.20) or 32.57% preferreds (210, 2.35).
  Passing the cheaper 44-per-block or 23% screens does not suffice.
  None of these fractions or dependence factors was measured here.
