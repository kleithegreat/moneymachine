# Tests as checks: `nix run .#test` builds them, then runs what stays on this PC (`-m local`).
{
  pkgs,
  self,
  pythonEnvs,
  ocaml,
  papers,
  workloads,
  feedPlan,
  refV2For,
}:
let
  inherit (pythonEnvs) pythonFor fabricPythonFor;
  inherit (ocaml)
    mmrecFor
    mmfabricFor
    mmcatalogFor
    mmwikiFor
    ;
  inherit (papers) paperProjects;
  system = pkgs.stdenv.hostPlatform.system;
  inherit (pkgs) lib;
  fs = lib.fileset;
  python = pythonFor pkgs;
  fabricPython = fabricPythonFor pkgs;
  toolsFor = py: [ py pkgs.git pkgs.sqlite pkgs.jq pkgs.openssh pkgs.rsync pkgs.procps pkgs.util-linux ];
  # Archived reviews contain old scripts outside the supported Python packages.
  modules = fs.difference (fs.fileFilter (file: file.hasExt "py") ../.)
    (fs.unions [ ../audit ../wiki/research/library ]);
  srcAll = fs.toSource {
    root = ../.;
    fileset = fs.unions [ modules ../pyproject.toml ../fabric/manifests ../venue ];
  };
  # These modules ship together on the recorder; update at image cutover.
  frozen = map (p: ../. + "/${p}") (builtins.fromTOML (builtins.readFile ../pyproject.toml)).tool.ty.src.exclude;
  pythonFiles = fs.toList (fs.difference modules (fs.unions frozen));
  styleFiles = lib.escapeShellArgs (map (lib.path.removePrefix ../.) pythonFiles);
  pytestCheck =
    { name, paths, src ? srcAll, select ? "not local", env ? { }, py ? python }:
    pkgs.stdenv.mkDerivation ({
      inherit name src env;
      nativeBuildInputs = toolsFor py ++ lib.optionals (name == "fabric")
        (with self.packages.${system}; [ mmfabric mmledger mmcatalog ]);
      dontConfigure = true;
      buildPhase = ''
        export HOME=$TMPDIR SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
        mkdir -p data
        pytest -m ${lib.escapeShellArg select} -n $NIX_BUILD_CORES -p no:cacheprovider ${paths}
      '';
      installPhase = "touch $out";
    });
in
{
  editor-shell =
    let
      settings = builtins.fromJSON (builtins.readFile ../.vscode/settings.json);
    in
    assert lib.hasInfix "#editor " settings."ocaml.sandbox".template;
    self.devShells.${system}.editor.overrideAttrs {
      name = "editor-shell";
      buildPhase = ''
        ocamllsp --version
        dune --version
        ocamlformat --version
        ocamlfind query mmfabric sqlite3 xmlm async cmarkit
        for tool in lean python3 kubectl skopeo; do
          if command -v "$tool"; then
            echo "unexpected $tool in the editor shell" >&2
            exit 1
          fi
        done
        touch "$out"
      '';
    };
  progress-cap = pkgs.runCommand "progress-cap" { } ''
    test "$(stat -c %s ${../wiki/progress.md})" -le 12288 || { echo "wiki/progress.md is over 12 KiB"; exit 1; }
    touch $out
  '';
  # The mirror copies mirror.ml's `volumes`, and the workloads' table (and so diskguard) must say the same.
  volume-table = pkgs.runCommand "volume-table" { } ''
    sed -n '/^let volumes =$/,/^;;$/p' ${../ops/maintenance/mirror.ml} | sed -n 's/^  [[;] "\([a-z]*\)", "\([^"]*\)"$/\1 \2/p' | LC_ALL=C sort > guard
    printf '%s\n' ${lib.escapeShellArgs (map (v: "${v.name} ${v.path}") workloads.mirrored)} | LC_ALL=C sort > table
    test -s guard
    diff table guard
    touch $out
  '';
  workload-boundaries = self.packages.${system}.manifests;
  archive-fixture = pkgs.runCommand "archive-fixture" {
    nativeBuildInputs = [ pkgs.ocamlPackages.ocaml pkgs.squashfsTools ];
  } ''
    ocaml -I +unix unix.cma ${../ops/archive_fixture.ml} > "$out"
  '';
  inherit (self.packages.${system}) whitepapers;
  whitepaper-copies = pkgs.runCommand "whitepaper-copies" { } (
    lib.concatStrings (lib.mapAttrsToList (project: dir: ''
      cmp ${self.packages.${system}.whitepapers}/${project}.pdf ${dir}/whitepaper.pdf
    '') paperProjects) + "touch $out"
  );
  feed-plan = assert import ../ops/feed-plan-test.nix { inherit lib; };
    pkgs.writeText "feed-plan.json" (builtins.toJSON feedPlan);
  # ops/capture-b.nix: its specs parse in capture-b-poll unchanged, and its workload is gated on source certificates.
  capture-b-plan = let cb = import ../ops/capture-b.nix { inherit lib; }; in
    assert (builtins.tryEval cb.workload).success == (cb.uncertified == [ ]);
    pkgs.runCommand "capture-b-plan" { nativeBuildInputs = [ self.packages.${system}.mmfabric ]; } ''
      capture-b-poll plan ${lib.concatMapStringsSep " " (s: "--target " + lib.escapeShellArg s) cb.specs} > got
      printf '%s\n' ${lib.escapeShellArgs cb.specs} > want
      diff want got
      printf '%s\n' ${lib.escapeShellArgs cb.uncertified} > $out
    '';
  deployer = self.packages.${system}.mmdeploy;
  operations = self.packages.${system}.mmops;
  style = pkgs.stdenv.mkDerivation {
    name = "style";
    src = srcAll;
    nativeBuildInputs = (toolsFor fabricPython) ++ [ self.packages.${system}.ty ];
    dontConfigure = true;
    buildPhase = ''
      export HOME=$TMPDIR
      ruff format --check ${styleFiles}
      ruff check --no-cache ${styleFiles}
      ty check --python ${fabricPython} ${styleFiles}
    '';
    installPhase = "touch $out";
  };
  fabric = pytestCheck { name = "fabric"; paths = "fabric/tests"; py = fabricPython; };
  pod-experiments = self.packages.${system}.mmpods;
  ledger-transitions = self.packages.${system}.mmledger;
  fabric-proofs = self.packages.${system}.fabric-proofs;
  # OCaml ledger traces replayed through the Lean model (wiki/systems/ledger.md).
  ledger-model-replay = pkgs.runCommand "ledger-model-replay" { } ''
    ${self.packages.${system}.mmledger}/bin/ledger-trace --seed 1 --scripts 400 > trace.tsv
    ${self.packages.${system}.fabric-proofs}/bin/ledger-spec trace.tsv > $out
    cat $out
  '';
  mmfabric-tests = (mmfabricFor pkgs).tests;
  fabric-ocaml-style = (mmfabricFor pkgs).style;
  mmcatalog-tests = (mmcatalogFor pkgs).tests;
  catalog-ocaml-style = (mmcatalogFor pkgs).style;
  mmwiki-tests = (mmwikiFor pkgs).tests;
  wiki-style = (mmwikiFor pkgs).style;
  wiki-site = self.packages.${system}.wiki-site;
  # Check the wiki and both root entry points against the tracked tree.
  wiki-links = pkgs.runCommand "wiki-links" { nativeBuildInputs = [ self.packages.${system}.mmwiki ]; } ''
    mmwiki links --root ${self} wiki AGENTS.md README.md
    touch $out
  '';
  ingest = pytestCheck { name = "ingest"; paths = "ingest/tests"; };
  ingest-ocaml = self.packages.${system}.mmingest;
  lean-proofs = self.packages.${system}.refmm;
  refreplay-tests = (refV2For pkgs).tests;
  mmrec-tests = (mmrecFor pkgs).tests;
  recorder-style = (mmrecFor pkgs).style;
}
