# C · Panama Canal congestion and U.S. importer return spreads

[Web proposal · provenance and shared rules](../papers.md) · Feasibility only

## Proposed experiment

Does a capacity cut at the Panama Canal predict lower **20-trading-day
returns** for East Asia–to–U.S. East Coast importers relative to comparable
West Coast importers? Delayed shipping, inventory drawdowns and freight
surcharges could matter before the next earnings call.

- **Exposure.** At Tuesday 16:30 New York time, estimate the trailing
  12-month weight share of waterborne imports loaded in East Asia and
  unloaded on the East or Gulf Coast. Link consignees to dated SEC Exhibit
  21 subsidiary rosters. Compare $> 50\%$ exposed firms with firms routing
  $> 80\%$ of East Asian volume to the West Coast. Match industry, size,
  inventory/COGS and East Asia import intensity.
- **Roster.** U.S. common stocks in consumer sectors and industrials,
  \$300M–10B capitalization, $\ge 2$ analysts, $\ge 12$ months of identifiable
  manifests and $\ge \$2\text{M}$ trailing average daily dollar volume. Exclude freight
  intermediaries and infrastructure operators. Flag confidential records
  as missing. Only preannounced buffer-period events may exclude a firm.
- **Shock.** Require a contemporaneous capacity advisory (lock, draft or
  slot cut), elevated non-booked waits, low transit counts relative to
  trailing seasonal history and non-rising East-minus-West throughput.
  Check coverage loss, demand, lake levels and West Coast disruptions.
  Forecast from the next eligible Wednesday close, using a frozen holiday
  convention. Include delisting returns.
- **Comparison.** A ridge panel using the wait anomaly times exact-name
  exposure, West Coast arrivals and industry/size controls. Add audited
  agent extraction of superseding advisories, subsidiary links and
  conflicting coverage evidence. Attribute gains by component.
- **Controls.** Europe-to-East-Coast importers on the same dates, and
  timing shifts of 13 weeks. Future-shifted data are diagnostic only.
  Score the exposed-minus-matched return per episode; secondary rank IC,
  directional Brier and paired forecast losses.

## First check and lab review

The web proposal starts with 60 importers disclosing East Asian sourcing,
their subsidiary lists and a one-month manifest sample. Within five days
and $< \$500$, count redactions, intermediary masking and agreement with
distribution-center disclosures. The proposed gate is $\ge 40\%$ clean matches
(24 of 60), before a six-week pilot estimated at \$4,000–12,000.

**A port pair is not proof of canal transit.** Goods can travel via Suez
or intermodal routes. Audit route precision independently on a blinded
subset, record unresolved tonnage and report sensitivity to its allocation.
One month tests linkage, not annual exposure stability. Check whether
West Coast firms receive diverted traffic; they may be affected too.

Define continuous shocks as episodes before looking at prices. Weekly
20-day labels overlap; 12–20 episodes is a web estimate, not an observed
sample. Report episode-level effects and leave-one-episode-out sensitivity.
Many firms do not rescue a handful of shocks. The proposed stop criteria
are one-sided $p \ge .10$ or rank $\text{IC} < .02$, a placebo absolute $t$-statistic
at least half the main one, or agent lift $< .015$ IC. Treat them as pilot
spending choices. Do not rely on large-sample panel errors for confirmation.
Use a fixed matching rule known at decision time and explicitly define
whether the primary spread is raw matched or additionally factor-adjusted.

## Source leads

[Canal advisories](https://pancanal.com/en/maritime-services/advisory-to-shipping/) ·
[waiting information](https://pancanal.com/en/maritime-services/vessel-eta-and-transit-booking/) ·
[Gatun Lake](https://pancanal.com/maritime-services/nivel-del-lago-gatun/) ·
[IMF PortWatch methodology](https://portwatch.imf.org/pages/data-and-methodology) ·
[manifest confidentiality](https://www.ecfr.gov/current/title-19/chapter-I/part-103/subpart-C/section-103.31) ·
[EDGAR](https://www.sec.gov/search-filings/edgar-application-programming-interfaces) ·
[CRSP](https://www.crsp.org/archives/).
Verify unrevised dated snapshots, acquisition rights and analyst coverage.
Today's revised traffic series cannot establish historical availability.
