{ pkgs, tools }:
let
  commands = package: names: pkgs.lib.genAttrs names (name: {
    type = "app";
    program = pkgs.lib.getExe' package name;
  });
  script = attrs: {
    type = "app";
    program = pkgs.lib.getExe (pkgs.writeShellApplication attrs);
  };
in
commands tools.mmdeploy [ "apply" "push" ]
// commands tools.mmops [ "workload-tests" "diskguard" "guard" "guard-tests" ]
// commands tools.mmfabric [ "mmfabric" "feed-health" "capture-b" "capture-b-poll" "fabric-bench" ]
// commands tools.mmcatalog [ "mmcatalog" ]
// commands tools.mmwiki [ "mmwiki" ]
// commands tools.mmledger [ "registration" "fabric-smoke" "ledger-audit" ]
// commands tools.mmpods [
  "selection" "calibrate" "factorial" "pilot" "shift" "proposer" "readiness" "s4b-agy"
  "selector-trial" "probe" "discovery-probe" "exact-subset" "exact-subset-ext"
  "exact-subset-gen" "discovery-gen" "weather" "milestones" "funding-probe"
  "payroll-probe" "panama-probe" "gefs-probe" "gefs-capture" "book-probe"
]
// {
  heavy = script {
    name = "heavy";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      memory=$1; shift
      exec systemd-run --user --scope -p MemoryMax="$memory" -p MemorySwapMax=1G choom -n 1000 -- nix develop -c "$@"
    '';
  };
  mmingest = script {
    name = "mmingest";
    runtimeInputs = [ tools.mmingest pkgs.duckdb ];
    text = ''exec mmingest "$@"'';
  };
  wiki = script {
    name = "wiki";
    runtimeInputs = [ tools.mmwiki ];
    text = ''exec mmwiki serve "$@"'';
  };
  test = script {
    name = "test";
    runtimeInputs = [ pkgs.nix pkgs.git pkgs.jq pkgs.coreutils pkgs.findutils pkgs.gnugrep ];
    text = ''
      nix flake check -L "$@"
      nix develop -c pytest -m local
      ${tools.mmops}/bin/guard pre-commit
      ${tools.mmops}/bin/guard-tests
      ${tools.mmops}/bin/workload-tests
    '';
  };
}
