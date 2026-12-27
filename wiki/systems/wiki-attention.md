# Wikimedia attention density falsifier (reserve 22E)

`wiki_attention` answers one question for the Wikimedia retail-attention reserve: does a replay of hourly pageview files produce enough independent, tradable episodes to pass Astra Run 3's density kill? It reads no Wikimedia data and no market data. **No verdict it prints on synthetic fixtures is evidence about Wikimedia or any market.** The code is in [`subprojects/wiki-attention/`](../../subprojects/wiki-attention/wiki_attention.mli). The governing text is [Run 3](../../audit/context/2026-12-15-astra-run3-nonkalshi.md), rank 6: freeze ownership mappings at June 2025, replay July–September hourly files, and kill below 2,100 independent episodes. The common protocol there also asks for a planning N_eff of at least 450 after measured clustering.

## Why this reserve, and why only density

The overnight directive asks which feasibility decision each Wave 22 reserve could change. Most audited kills on the [agenda](../research/agenda.md) failed on density after clustering or on information that was already public. For this reserve, the density gate is mechanical, uses free CC0 dumps and needs no account. That makes it the cheapest reserve whose kill gate a tool can settle. The second gate, a 10% relative improvement in predicting parent-page anomalies, needs real data and is not measured here. So the best outcome is `DENSITY PASS`, and that is never a pass of the candidate.

## What counts as an episode

A product-page hour counts as an episode only when every condition below holds, using what was knowable at its decision:

1. **Spike:** at least `min_views`, and at least `ratio_num / ratio_den` times the mean of the same hour in the previous `baseline_weeks` weeks. The caller supplies every value, because this module selects no threshold.
2. **Decision time:** the decision is the hour file's receipt time, so publication delay is explicit. It must fall inside a session's entry window (Run 3's is 10:00–15:45 ET). With `defer`, a late file moves to the next entry open instead. Run 3 does not say which rule to use, so the caller chooses and reports it.
3. **Mapping:** the page is resolved through redirects frozen at the mapping cut. It maps through exactly one dated product-to-parent link that is valid at the decision. A link learned after the freeze is unused. A link whose end was known by the freeze stops at that end. Two parents make the hour ambiguous.
4. **Parent not already visible:** no parent-page spike from `h − lookback + 1` up to the decision whose file had arrived by then. With deferral, overnight parent spikes count.
5. **Independence:** one episode per parent per session, keeping the first decision. Cross-language pages and sibling products of one parent therefore collapse.

Planning N_eff uses Run 3's formula and its quoted [UNVERIFIED] weights, with each `k` measured on the episodes. The keys are issuer, session day, sector-day, Monday-start week and source file.

## Gaps are never filled

A page missing from a received file had zero views, which is how the dumps omit zero rows. A missing file is different. If it makes an evaluation undecidable, that evaluation is counted as unevaluable and adds at most one episode to an explicit upper bound. A missing spike-hour file counts once for each frozen product page. A baseline or parent-check gap with a known parent and session counts only if that session has no certain episode.

| Result | When |
| --- | --- |
| HOLD (machinery) | Malformed or conflicting inputs, a redirect cycle, a protected instant, or a mapping freeze after the window start |
| KILL (density) | The upper bound is below the episode floor, or, with no gaps, planning N_eff is below its floor |
| INCONCLUSIVE HOLD | Missing files could change the decision |
| DENSITY PASS | Certain episodes and N_eff clear both floors with no gaps; feasibility only |

`stale_in_hindsight` counts certain episodes whose link, by versions learned after the freeze, had already ended at the decision. It is a diagnostic for Run 3's ownership-precision concern and never changes the verdict.

## What the tests show

The tests use synthetic fixtures only. A full-scale case at Run 3's floors shows how much the issuer weight costs:

- **220 parents, 10 episodes each:** 2,200 episodes, `DENSITY PASS`.
- **40 parents, 60 episodes each:** 2,400 episodes, planning N_eff 183, `KILL`.

With the issuer weight at 0.18, the 450 floor allows each parent only about a dozen episodes in the window. On real data, the count of distinct parents with frozen mappings may matter more than the count of spikes.

## Commands

```bash
nix build --no-link .#checks.x86_64-linux.pod-experiments   # includes wiki_attention_test
```

The module is a library with no command-line driver yet. Running it on real dumps needs a streaming reader for the hourly files and a frozen mapping extract, and both are follow-up work.

## Open questions for review

- Deferral policy: Run 3 says "exit same session" but not whether a late file defers to the next open.
- Run 3 gives the density floor per window. The common protocol asks for both windows separately, so run the module once for each.
- The protected window is checked at UTC midnight boundaries. Any input instant inside it refuses the run.
