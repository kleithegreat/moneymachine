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
  inherit (pythonEnvs) pythonFor;
  inherit (ocaml)
    researchTool
    mmrecFor
    mmfabricFor
    mmcatalogFor
    mmwikiFor
    ;
  system = pkgs.stdenv.hostPlatform.system;
  research = import ./research.nix { inherit (pkgs) lib; };
  manifestJSON = builtins.mapAttrs (_: builtins.toJSON) workloads.manifests;
  validateWorkloads = import ../ops/validate-workloads.nix { inherit (pkgs) lib; };
in
papers.packagesFor pkgs
// {
  ty = pkgs.callPackage ../ops/ty.nix { };
  mmpods = researchTool pkgs "mmpods" research.mmpods {
    # zstd and lz4: the compressed archive reader and witness spill (subprojects/bitcoin-ibit/ibit_spill).
    buildInputs = (with pkgs.ocamlPackages; [ yojson digestif zarith ])
      ++ [ pkgs.zstd.dev pkgs.zstd pkgs.lz4.dev pkgs.lz4 ];
    meta.mainProgram = "selection";
  };
  mmledger = researchTool pkgs "mmledger" ../services/ledger {
    buildInputs = with pkgs.ocamlPackages; [
      ocaml_sqlite3 digestif yojson self.packages.${system}.mmfabric
    ];
    meta.mainProgram = "ledger-fixture";
  };
  # Keep the revision-dependent deployer out of guard and alarm closures.
  mmdeploy = researchTool pkgs "mmdeploy" ../ops/deploy {
    postPatch = ''
      substituteInPlace apply.ml \
        --replace-fail '@manifests@' '${self.packages.${system}.manifests}' \
        --replace-fail '@registry@' '${workloads.registry}'
      substituteInPlace push.ml \
        --replace-fail '@rev@' '${if self ? rev then builtins.substring 0 7 self.rev else ""}' \
        --replace-fail '@imageDrv@' '${builtins.unsafeDiscardOutputDependency self.packages.${system}.image.drvPath}' \
        --replace-fail '@registry@' '${workloads.registry}'
    '';
  };
  mmops = researchTool pkgs "mmops" ../ops/maintenance {
    buildInputs = with pkgs.ocamlPackages; [ yojson ocaml_sqlite3 digestif ];
    meta.mainProgram = "guard";
    postPatch = ''
      substituteInPlace diskguard.ml \
        --replace-fail '@timeout@' '${pkgs.coreutils}/bin/timeout' \
        --replace-fail '@notify@' '${pkgs.libnotify}/bin/notify-send' \
        --replace-fail '@volumes@' '${pkgs.lib.concatMapStringsSep "," (v: v.name) workloads.mirrored}'
    '';
  };
  # OCaml port of ingest/ (wiki/systems/ingest-ocaml.md); the Python stays live until image cutover.
  mmingest = researchTool pkgs "mmingest" research.mmingest {
    buildInputs = (with pkgs.ocamlPackages; [ yojson digestif camlzip curl re otoml xmlm ])
      ++ [ pkgs.lz4.dev pkgs.lz4 pkgs.curl.dev ];
    # DuckDB (archive tables) is found on PATH: in the checks here, in the app below; not in the package.
    # The image's Python and the recorder modules it runs: handoff/'s Python -> OCaml -> Python rehearsal.
    nativeCheckInputs = [ pkgs.ocamlPackages.ocamlformat pkgs.duckdb (pythonFor pkgs) ];
    INGEST_REPO = pkgs.lib.fileset.toSource {
      root = ../.;
      fileset = pkgs.lib.fileset.unions [
        ../venue/sources.toml ../venue/sources/datalayer.json
        ../ingest/__init__.py ../ingest/live.py ../ingest/datalayer.py
      ];
    };
    meta.mainProgram = "mmingest";
  };
  # The live workloads' manifests, one `<name>.json` each, at a placeholder digest (ops/workloads.nix); `apply` sets the image.
  manifests = assert validateWorkloads (builtins.mapAttrs (_: builtins.fromJSON) manifestJSON);
    pkgs.runCommand "manifests" { } ''
    mkdir $out
    ${pkgs.lib.concatStrings (pkgs.lib.mapAttrsToList
      (name: json: "cp ${pkgs.writeText "${name}.json" json} $out/${name}.json\n") manifestJSON)}
  '';
  # The cluster's one image: kept lean via `pythonFor` + `mmrec`.
  image = assert feedPlan.total > 0; let
    # Only mmops' `mirror`: the package's diskguard would pull libnotify into the image.
    mirror = pkgs.runCommand "mirror" { } "install -Dm555 ${self.packages.${system}.mmops}/bin/mirror $out/bin/mirror";
    tools = with pkgs; [ (pythonFor pkgs) coreutils util-linux sqlite self.packages.${system}.mmrec mirror cacert ];
  in pkgs.dockerTools.buildLayeredImage {
    name = "moneymachine";
    tag = self.shortRev or "dirty";
    contents = [ pkgs.dockerTools.binSh pkgs.dockerTools.usrBinEnv ] ++ tools;
    extraCommands = ''
      mkdir -p app scratch tmp etc && cp -r ${self} app/repo
      printf 'root:x:0:0::/root:/bin/sh\nlive:x:1000:100::/scratch:/bin/sh\n' > etc/passwd
      printf 'root:x:0:\nusers:x:100:\n' > etc/group
    '';
    config = {
      User = "1000:100";
      WorkingDir = "/app/repo";
      Env = [
        "HOME=/scratch"
        "PYTHONDONTWRITEBYTECODE=1"
        "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
        "PATH=${pkgs.lib.makeBinPath tools}:/bin:/usr/bin"
      ];
    };
  };
  # Pinned Lean v4.34.0 toolchain.
  lean = pkgs.stdenv.mkDerivation {
    pname = "lean";
    version = "4.34.0";
    src = pkgs.fetchurl {
      url = "https://github.com/leanprover/lean4/releases/download/v4.34.0/lean-4.34.0-linux.tar.zst";
      sha256 = "0sv4dclf287zaavp56c2a5jynfbgqqg8xlmvzk05vj4qc0sriana";
    };
    nativeBuildInputs = [ pkgs.zstd pkgs.autoPatchelfHook ];
    buildInputs = [ pkgs.stdenv.cc.cc.lib pkgs.zlib pkgs.gmp pkgs.ncurses ];
    unpackPhase = "tar --zstd -xf $src";
    installPhase = "cp -r lean-4.34.0-linux $out";
    autoPatchelfIgnoreMissingDeps = true;
  };
  # Critical Lean 4 causal & PodView proofs for the Data Fabric (`services/proofs`).
  fabric-proofs = pkgs.stdenv.mkDerivation {
    pname = "fabric-proofs";
    version = "0";
    src = ../services/proofs;
    nativeBuildInputs = [ self.packages.${pkgs.stdenv.hostPlatform.system}.lean pkgs.autoPatchelfHook pkgs.gnugrep ];
    buildInputs = [ pkgs.stdenv.cc.cc.lib pkgs.zlib pkgs.gmp ];
    dontConfigure = true;
    buildPhase = ''
      if grep -rnE '\b(sorry|admit|axiom|native_decide)\b' Fabric.lean Fabric; then
        echo "forbidden proof keyword in services/proofs" >&2
        exit 1
      fi
      export HOME=$TMPDIR
      lake build
    '';
    installPhase = "install -D .lake/build/bin/ledger-spec $out/bin/ledger-spec && touch $out/ok";
  };
  # The Lean reference kernel (Stage 6 subproject), built offline by Lake.
  refmm = pkgs.stdenv.mkDerivation {
    pname = "refmm";
    version = "0";
    src = ../subprojects/confirmation-wall/reference/lean;
    nativeBuildInputs = [ self.packages.${pkgs.stdenv.hostPlatform.system}.lean pkgs.autoPatchelfHook ];
    buildInputs = [ pkgs.stdenv.cc.cc.lib pkgs.zlib pkgs.gmp ];
    dontConfigure = true;
    buildPhase = "export HOME=$TMPDIR; lake build";
    installPhase = "install -D .lake/build/bin/refmm $out/bin/refmm";
  };
  inherit (refV2For pkgs) refmm-mpfr refreplay;
  mmrec = (mmrecFor pkgs).package;
  mmfabric = (mmfabricFor pkgs).package;
  mmcatalog = (mmcatalogFor pkgs).package;
  mmwiki = (mmwikiFor pkgs).package;
  # Static wiki published to GitHub Pages (wiki/operations.md#public-wiki-site).
  wiki-site = pkgs.runCommand "wiki-site" { nativeBuildInputs = [ (mmwikiFor pkgs).package ]; } ''
    mmwiki export --root ${self} --out $out --exclude audit \
      --repo-url https://github.com/kleithegreat/moneymachine --base-path /moneymachine/
  '';
}
