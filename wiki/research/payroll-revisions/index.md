# A · Payroll revisions

[Paper](../../../subprojects/payroll-revisions/whitepaper.pdf) · [LaTeX](../../../subprojects/payroll-revisions/whitepaper.tex) · [Proposal](proposal.md) ·
[Clock matrix and sample requests](feasibility.md) · [Survey record](../literature-receipts.md)

Can revision details improve a forecast of two-year Treasury futures drift
from 08:45 to 15:00 New York time after accounting for the headline surprise
and initial reaction? This is a proposed study. The earlier calendar count
does not establish quote coverage.

First verify a matched sample of actual release bytes (direct `bls.gov`
prospective capture; **reject FRED/ALFRED API** under its AI/ML/caching terms
and date-only `realtime_start` per [Wave 9 review](../../../audit/context/2026-12-13-wave9-sources.md)),
consensus snapshots and intraday quotes. Freeze the contract roll and quote
tolerances before inspection. Use only features published and received strictly
before the lock. Compare reading with a deterministic parser of the same documents.

Build from the repository root: `nix build .#whitepaper-payroll-revisions`.
