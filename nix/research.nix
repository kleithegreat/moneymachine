{ lib }:
let
  fs = lib.fileset;
  common = [
    ../dune
    ../dune-project
    ../.ocamlformat
    ../services/dune
    ../subprojects/dune
    ../subprojects/tender-offers/fixtures
  ];
  studies = [
    ../services/evaluation
    ../tests
    ../subprojects/agent-selection
    ../subprojects/bitcoin-ibit
    ../subprojects/cash-conversion
    ../subprojects/funding-dispersion
    ../subprojects/learned-discovery
    ../subprojects/leveraged-etf
    ../subprojects/milestone-delays
    ../subprojects/order-book
    ../subprojects/panama-canal
    ../subprojects/payroll-revisions
    ../subprojects/preferred-stock
    ../subprojects/tender-offers/payoff
    ../subprojects/weather-markets
    ../subprojects/wiki-attention
    ../subprojects/dividend-plans/evaluation/events/24D.tsv
  ];
  readers = [
    ../services/ingestion
    ../services/filings
    ../subprojects/dividend-plans
    ../subprojects/forced-etf
    ../subprojects/insider-trading
    ../subprojects/institutional-holdings
    ../subprojects/shared-ownership
    ../subprojects/tender-offers/filings
  ];
  papers = fs.fileFilter (f: f.hasExt "pdf" || f.hasExt "tex" || f.hasExt "md") ../subprojects;
  source = paths: fs.toSource {
    root = ../.;
    fileset = fs.difference (fs.unions (common ++ paths)) papers;
  };
  # A new study must participate in a sandboxed check as well as local Dune.
  missing = fs.difference
    (fs.fileFilter (f: f.name == "dune") ../subprojects)
    (fs.unions (common ++ studies ++ readers ++ [ ../subprojects/confirmation-wall ]));
in
assert lib.assertMsg (fs.toList missing == [ ]) "Add new study directories to nix/research.nix";
{
  mmpods = source studies;
  mmingest = source readers;
}
