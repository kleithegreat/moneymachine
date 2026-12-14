# C · Route-Link Validation Audit Plan (Importer Design)

## Scope, Findings, and Uncertainty

Proposed check only: 60 importers disclosing East Asian sourcing, one month of waterborne import manifests, and dated corporate subsidiary rosters (`SEC Form 10-K Exhibit 21`). The five-day, under-`$500` estimate and `$4,000–12,000` pilot budget are provisional. Manifest confidentiality (`19 CFR 103.31`), intermediary masking, alternative routes, unstable annual exposure, and West Coast diversion could all defeat identification. Redaction rates, linkage lags, archive access, and acquisition rights remain unverified.

## Four-Mechanism Audit Protocol

1. **Missing denominator:** Check U.S. Customs manifest confidentiality (`19 CFR 103.31`) applicability and record known gaps against sourcing and distribution-center disclosures. Allocate known unresolved weight to both extremes; if even total weight is unknown, require an independent upper bound or mark exposure unidentified.
2. **Ambiguous intermediaries:** Tag consignees as direct importer, dated subsidiary, or freight intermediary. Exclude intermediary-masked tonnage from confirmed exposure unless corroborated by unrevised disclosures; place ambiguous weight in unresolved tonnage and audit exact-name matching against agent extraction on a blinded slice.
3. **Alternative routes:** Never treat an East Asia to East/Gulf port pair as proof of Panama Canal transit. On a blinded manifest subset, verify actual routing (Panama, Suez, or West Coast intermodal) via independent transit records and measure whether $> 80\%$ West Coast controls absorb diverted cargo.
4. **Changing ownership:** Match consignees to `SEC Exhibit 21` subsidiary lists published and received before Tuesday `16:30` New York time, checking interim filings for M&A or divestitures and applying only preannounced exclusions. Schedule a 12-month stability check before pilot scoring.

## Synthetic Worked Counterexample

Consider *Synthetic Importer X* (`nix run .#panama-probe`, fully synthetic, no market data). Naive trailing-12-month port-pair matching with a static Exhibit 21 roster observes `1,000` tons: `600` East Asia to East/Gulf and `400` to West Coast, giving **60.0%** exposure (**$> 50\%$ Exposed**). Auditing uncovers four errors:
- **Changing ownership:** `100` East/Gulf tons belong to a subsidiary divested four months earlier (dropped from numerator and denominator).
- **Alternative routes:** `150` East/Gulf tons transited via Suez (non-Panama denominator only).
- **Ambiguous intermediaries:** `150` East/Gulf tons list an unverified intermediary (moved to unresolved).
- **Missing denominator:** `400` additional tons are confidentially redacted (moved to unresolved).

Confirmed tonnage is `750` (`200` Panama, `150` Suez, `400` West Coast) plus `550` unresolved (`1,300` total). Panama share among resolved shipments is **26.7%** (`200/750`); worst-case bounds span **15.4%** (`200/1,300`) to **57.7%** (`750/1,300`). The East/Gulf proxy includes Suez too (`350/1,300` to `900/1,300`), so neither classification is robust at `50%`.

## Concrete Go / Defer Rules

Evaluate all gates before inspecting equity returns:
- **Go to six-week pilot** only if:
  1. **Packet linkage gate:** $\ge 40\%$ ($\ge 24/60$) firms cleanly match dated Exhibit 21 entities and corroborate distribution-center disclosures, populating both $> 50\%$ exposed and $> 80\%$ West Coast cohorts.
  2. **Bounded classification:** For $\ge 24$ matched firms, unresolved-tonnage bounds (redacted plus intermediary) stay strictly inside one side of the $50\%$ or $80\%$ cutoffs.
  3. **Blinded route precision:** Pre-frozen threshold of $\ge 80\%$ Panama transit precision on East/Gulf port pairs, with bounded West Coast diversion.
  4. **Provenance verified:** Unrevised dated snapshots, acquisition rights, interim ownership checks, and a 12-month stability plan are confirmed.
- **Defer** if any gate fails—including $< 24/60$ clean matches, $> 20\%$ non-Panama route contamination, threshold-crossing exposure bounds, or unverified historical archives.
