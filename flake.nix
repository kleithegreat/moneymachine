{
  description = "Auditable agentic quant research and multi-modal data fabric";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" "x86_64-darwin" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      # The live cluster image Python environment (kept lean for deployment).
      pythonFor = pkgs: pkgs.python313.withPackages (ps: with ps; [
        polars
        httpx
        certifi
        pytest
        ruff
        pytest-xdist
        pytest-timeout
        lz4
        boto3
      ]);
      # Python environment scoped to ML/stats, fabric analytics, and MCP tooling.
      fabricPythonFor = pkgs: pkgs.python313.withPackages (ps: with ps; [
        polars
        httpx
        certifi
        pytest
        ruff
        pytest-xdist
        pytest-timeout
        lz4
        boto3
        numpy
        scipy
        duckdb
        pyarrow
        pydantic
        pyyaml
        types-pyyaml
        zstandard
        tantivy
        mcp
        xarray
      ]);
      linux = nixpkgs.legacyPackages.x86_64-linux;
      researchTool = pkgs: pname: src: extra:
        pkgs.ocamlPackages.buildDunePackage ({
          inherit pname src;
          version = "0";
          duneVersion = "3";
          buildInputs = [ pkgs.ocamlPackages.yojson ];
          nativeCheckInputs = [ pkgs.ocamlPackages.ocamlformat ];
          DUNE_CACHE = "disabled";
          doCheck = true;
          checkPhase = "dune build @fmt @runtest";
        } // extra);
      paperProjects = {
        confirmation-wall = ./subprojects/confirmation-wall;
        agent-selection = ./subprojects/agent-selection;
        weather-markets = ./subprojects/weather-markets;
        learned-discovery = ./subprojects/learned-discovery;
        payroll-revisions = ./subprojects/parked/payroll-revisions;
        milestone-delays = ./subprojects/parked/milestone-delays;
        panama-canal = ./subprojects/parked/panama-canal;
        funding-dispersion = ./subprojects/parked/funding-dispersion;
      };
      workloads = import ./ops/workloads.nix { lib = nixpkgs.lib; };
      feedPlan = import ./ops/feed-plan.nix { lib = nixpkgs.lib; };
      manifestJSON = builtins.mapAttrs (_: builtins.toJSON) workloads.manifests;
      validateWorkloads = import ./ops/validate-workloads.nix { lib = nixpkgs.lib; };
      apps64 = {
        # Deployment: wiki/cluster.md.
        apply = self.packages.x86_64-linux.mmdeploy // { meta.mainProgram = "apply"; };
        push = self.packages.x86_64-linux.mmdeploy // { meta.mainProgram = "push"; };
        workload-tests = self.packages.x86_64-linux.mmops // { meta.mainProgram = "workload-tests"; };
        # Memory-bounded heavy work on this PC: `nix run .#heavy -- 8G pytest ...`.
        heavy = linux.writeShellApplication {
          name = "heavy";
          runtimeInputs = [ linux.coreutils ];
          text = ''
            memory=$1; shift
            exec systemd-run --user --scope -p MemoryMax="$memory" -p MemorySwapMax=1G choom -n 1000 -- nix develop -c "$@"
          '';
        };
        diskguard = self.packages.x86_64-linux.mmops // {
          meta.mainProgram = "diskguard";
        };
      };
      # Websocket recorder: wiki/systems/recorder.md.
      mmrecFor = pkgs:
        let
          o = pkgs.ocamlPackages;
          libs = [ o.core o.core_unix o.async o.async_ssl o.async_websocket o.ppx_jane o.yojson o.curl o.jsont ];
          testLibs = libs ++ [ o.ppx_expect o.base_quickcheck ];
          src = pkgs.lib.fileset.toSource {
            root = ./recorder;
            fileset = ./recorder;
          };
        in {
          package = o.buildDunePackage {
            pname = "mmrec";
            version = "0";
            inherit src;
            duneVersion = "3";
            buildInputs = libs ++ [ pkgs.zstd.dev pkgs.zstd pkgs.curl.dev pkgs.curl ];
            doCheck = false;
          };
          tests = pkgs.stdenv.mkDerivation {
            name = "mmrec-tests";
            inherit src;
            nativeBuildInputs = [ o.ocaml o.dune_3 o.findlib pkgs.zstd pkgs.libfaketime ];
            buildInputs = testLibs ++ [ pkgs.zstd.dev pkgs.curl.dev pkgs.curl ];
            buildPhase = ''
              export HOME=$TMPDIR DUNE_CACHE=disabled
              dune build --root . --display short @runtest
            '';
            installPhase = "touch $out";
          };
          style = pkgs.stdenv.mkDerivation {
            name = "recorder-style";
            inherit src;
            nativeBuildInputs = [ o.ocaml o.dune_3 o.findlib o.ocamlformat o.ppx_js_style pkgs.zstd ];
            buildInputs = testLibs ++ [ o.ppx_js_style pkgs.zstd.dev pkgs.curl.dev pkgs.curl ];
            buildPhase = ''
              export HOME=$TMPDIR DUNE_CACHE=disabled
              dune build --root . @fmt @check @lint
            '';
            installPhase = "touch $out";
          };
        };
      # Default OCaml systems implementation of the Data Fabric CAS, PIT core, and CLI.
      mmfabricFor = pkgs:
        let
          o = pkgs.ocamlPackages;
          libs = [ o.core o.core_unix o.digestif o.yojson o.yaml o.ppx_jane o.curl ];
          testLibs = libs ++ [ o.ppx_expect o.base_quickcheck ];
          src = pkgs.lib.fileset.toSource {
            root = ./fabric/ocaml;
            fileset = ./fabric/ocaml;
          };
        in {
          package = o.buildDunePackage {
            pname = "mmfabric";
            version = "0";
            inherit src;
            duneVersion = "3";
            propagatedBuildInputs = libs ++ [ pkgs.zstd.dev pkgs.zstd ];
            doCheck = false;
            meta.mainProgram = "mmfabric";
          };
          tests = pkgs.stdenv.mkDerivation {
            name = "mmfabric-tests";
            inherit src;
            nativeBuildInputs = [ o.ocaml o.dune_3 o.findlib pkgs.zstd ];
            buildInputs = testLibs ++ [ pkgs.zstd.dev pkgs.zstd pkgs.curl.dev pkgs.curl ];
            buildPhase = ''
              export HOME=$TMPDIR DUNE_CACHE=disabled
              dune build --root . --display short @runtest
            '';
            installPhase = "touch $out";
          };
          style = pkgs.stdenv.mkDerivation {
            name = "fabric-ocaml-style";
            inherit src;
            nativeBuildInputs = [ o.ocaml o.dune_3 o.findlib o.ocamlformat o.ppx_js_style pkgs.zstd ];
            buildInputs = testLibs ++ [ o.ppx_js_style pkgs.zstd.dev pkgs.zstd pkgs.curl.dev pkgs.curl ];
            buildPhase = ''
              export HOME=$TMPDIR DUNE_CACHE=disabled
              dune build --root . @fmt @check @lint
            '';
            installPhase = "touch $out";
          };
        };
      # OCaml port of the DuckDB catalog, pod views and point-in-time search (`fabric/catalog/`).
      mmcatalogFor = pkgs:
        let
          o = pkgs.ocamlPackages;
          libs = [ o.core o.core_unix o.digestif o.yojson o.ppx_jane ];
          testLibs = libs ++ [ o.ppx_expect ];
          native = [ pkgs.duckdb.dev pkgs.duckdb.lib ];
          src = pkgs.lib.fileset.toSource {
            root = ./fabric/catalog;
            fileset = ./fabric/catalog;
          };
        in {
          package = o.buildDunePackage {
            pname = "mmcatalog";
            version = "0";
            inherit src;
            duneVersion = "3";
            buildInputs = libs ++ native;
            doCheck = false;
            meta.mainProgram = "mmcatalog";
          };
          tests = pkgs.stdenv.mkDerivation {
            name = "mmcatalog-tests";
            inherit src;
            nativeBuildInputs = [ o.ocaml o.dune_3 o.findlib ];
            buildInputs = testLibs ++ native;
            buildPhase = ''
              export HOME=$TMPDIR DUNE_CACHE=disabled
              dune build --root . --display short @runtest
            '';
            installPhase = "touch $out";
          };
          style = pkgs.stdenv.mkDerivation {
            name = "catalog-ocaml-style";
            inherit src;
            nativeBuildInputs = [ o.ocaml o.dune_3 o.findlib o.ocamlformat o.ppx_js_style ];
            buildInputs = testLibs ++ native ++ [ o.ppx_js_style ];
            buildPhase = ''
              export HOME=$TMPDIR DUNE_CACHE=disabled
              dune build --root . @fmt @check @lint
            '';
            installPhase = "touch $out";
          };
        };
      # B4's version-2 reference with MPFR, and its replay harness.
      refV2For = pkgs: import ./subprojects/confirmation-wall/reference {
        inherit pkgs;
        inherit (self.packages.${pkgs.stdenv.hostPlatform.system}) lean refmm;
      };
      # OCaml markdown wiki and repository docs server (`wiki/server/`).
      mmwikiFor = pkgs:
        let
          o = pkgs.ocamlPackages;
          libs = [ o.core o.core_unix o.cmarkit o.tiny_httpd o.yojson o.ppx_jane ];
          testLibs = libs ++ [ o.ppx_expect ];
          src = pkgs.lib.fileset.toSource {
            root = ./wiki/server;
            fileset = ./wiki/server;
          };
        in {
          package = o.buildDunePackage {
            pname = "mmwiki";
            version = "0";
            inherit src;
            duneVersion = "3";
            buildInputs = libs;
            doCheck = false;
            meta.mainProgram = "mmwiki";
          };
          tests = pkgs.stdenv.mkDerivation {
            name = "mmwiki-tests";
            inherit src;
            nativeBuildInputs = [ o.ocaml o.dune_3 o.findlib ];
            buildInputs = testLibs;
            buildPhase = ''
              export HOME=$TMPDIR DUNE_CACHE=disabled
              dune build --root . --display short @runtest
            '';
            installPhase = "touch $out";
          };
          style = pkgs.stdenv.mkDerivation {
            name = "wiki-style";
            inherit src;
            nativeBuildInputs = [ o.ocaml o.dune_3 o.findlib o.ocamlformat o.ppx_js_style ];
            buildInputs = testLibs ++ [ o.ppx_js_style ];
            buildPhase = ''
              export HOME=$TMPDIR DUNE_CACHE=disabled
              dune build --root . @fmt @check @lint
            '';
            installPhase = "touch $out";
          };
        };
    in
    {
      devShells = forAll (pkgs:
        let
          tools = self.packages.${pkgs.stdenv.hostPlatform.system};
          python = fabricPythonFor pkgs;
        in
        {
          default = pkgs.mkShell {
            # OCaml toolchain and libraries across recorder/, fabric/ocaml/, and wiki/server/.
            inputsFrom = [ (mmrecFor pkgs).style (mmfabricFor pkgs).style (mmcatalogFor pkgs).style (mmwikiFor pkgs).style ];
            packages = with pkgs; [
              ocamlPackages.ocaml-lsp
              ocamlPackages.ocaml_sqlite3
              sqlite
              python
              duckdb
              zstd
              uv
              jq
              git
              openssh
              rsync
              libnotify
              tools.lean
              tools.ty
              tools.mmfabric
              tools.mmledger
              tools.mmcatalog
              kubectl
              skopeo
            ];
            shellHook = "git rev-parse --is-inside-work-tree >/dev/null 2>&1 && git config core.hooksPath .githooks";
          };
        });

      packages = forAll (pkgs: let
        system = pkgs.stdenv.hostPlatform.system;
        # Keep each TeX source standalone, with the original paper's typesetting.
        manuscript = project: paperProjects.${project} + "/whitepaper.tex";
        original = builtins.readFile (manuscript "confirmation-wall");
        preamble = builtins.head (pkgs.lib.splitString "\\title{" original);
        papers = pkgs.lib.mapAttrs (project: _:
          assert pkgs.lib.assertMsg
            (pkgs.lib.hasPrefix (preamble + "\\title{") (builtins.readFile (manuscript project)))
            "${project}: use Confirmation Wall's preamble through the title command";
          pkgs.runCommand "${project}.pdf" {
            nativeBuildInputs = [
              (pkgs.texliveBasic.withPackages (ps: with ps; [
                latexmk lm microtype amsmath booktabs tools enumitem listings xcolor pgf hyperref geometry
              ]))
            ];
          } ''
            cp ${manuscript project} whitepaper.tex
            latexmk -pdf -interaction=nonstopmode -halt-on-error whitepaper.tex
            cp whitepaper.pdf $out
          '') paperProjects;
        targets = pkgs.lib.mapAttrs' (k: v: pkgs.lib.nameValuePair "whitepaper-${k}" v) papers;
      in targets // {
        ty = pkgs.callPackage ./ops/ty.nix { };
        mmpods = researchTool pkgs "mmpods" ./pods/ocaml {
          # zstd and lz4: the compressed archive reader and witness spill (pods/ocaml/ibit_spill).
          buildInputs = (with pkgs.ocamlPackages; [ yojson digestif zarith ])
            ++ [ pkgs.zstd.dev pkgs.zstd pkgs.lz4.dev pkgs.lz4 ];
          meta.mainProgram = "selection";
        };
        mmledger = researchTool pkgs "mmledger" ./fabric/transition {
          buildInputs = with pkgs.ocamlPackages; [
            ocaml_sqlite3 digestif yojson self.packages.${system}.mmfabric
          ];
          meta.mainProgram = "ledger-fixture";
        };
        # Keep the revision-dependent deployer out of guard and alarm closures.
        mmdeploy = researchTool pkgs "mmdeploy" ./ops/deploy {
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
        mmops = researchTool pkgs "mmops" ./ops/ocaml {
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
        mmingest = researchTool pkgs "mmingest" ./ingest/ocaml {
          buildInputs = (with pkgs.ocamlPackages; [ yojson digestif camlzip curl re otoml xmlm ])
            ++ [ pkgs.lz4.dev pkgs.lz4 pkgs.curl.dev ];
          # DuckDB (archive tables) is found on PATH: in the checks here, in the app below; not in the package.
          # The image's Python and the recorder modules it runs: handoff/'s Python -> OCaml -> Python rehearsal.
          nativeCheckInputs = [ pkgs.ocamlPackages.ocamlformat pkgs.duckdb (pythonFor pkgs) ];
          INGEST_REPO = pkgs.lib.fileset.toSource {
            root = ./.;
            fileset = pkgs.lib.fileset.unions [
              ./venue/sources.toml ./venue/sources/datalayer.json
              ./ingest/__init__.py ./ingest/live.py ./ingest/datalayer.py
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
        # Critical Lean 4 causal & PodView proofs for the Data Fabric (`fabric/lean`).
        fabric-proofs = pkgs.stdenv.mkDerivation {
          pname = "fabric-proofs";
          version = "0";
          src = ./fabric/lean;
          nativeBuildInputs = [ self.packages.${pkgs.stdenv.hostPlatform.system}.lean pkgs.autoPatchelfHook pkgs.gnugrep ];
          buildInputs = [ pkgs.stdenv.cc.cc.lib pkgs.zlib pkgs.gmp ];
          dontConfigure = true;
          buildPhase = ''
            if grep -rnE '\b(sorry|admit|axiom|native_decide)\b' Fabric.lean Fabric; then
              echo "forbidden proof keyword in fabric/lean" >&2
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
          src = ./subprojects/confirmation-wall/reference/lean;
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
        whitepaper = papers.confirmation-wall; # original target, for existing callers
        whitepapers = pkgs.linkFarm "whitepapers"
          (pkgs.lib.mapAttrsToList (k: path: { name = "${k}.pdf"; inherit path; }) papers);
      });

      # Tests as checks: `nix run .#test` builds them, then runs what stays on this PC (`-m local`).
      checks.x86_64-linux =
        let
          system = "x86_64-linux";
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (pkgs) lib;
          fs = lib.fileset;
          python = pythonFor pkgs;
          fabricPython = fabricPythonFor pkgs;
          toolsFor = py: [ py pkgs.git pkgs.sqlite pkgs.jq pkgs.openssh pkgs.rsync pkgs.procps pkgs.util-linux ];
          prose = [
            ./audit
            ./CLAUDE.md
            ./AGENTS.md
            ./pods/ocaml
            ./ops/ocaml
            ./ops/archive_fixture.ml
            ./ops/deploy
            (fs.difference ./wiki ./wiki/cluster.md)
            ./flake.nix
            ./flake.lock
            ./.githooks
            ./.gitignore
            ./ops/units.nix
            ./ops/workloads.nix
            ./ops/check-workloads.nix
            ./ops/feed-plan.nix
            ./ops/feed-plan-test.nix
            ./ops/validate-workloads.nix
            ./subprojects/confirmation-wall
            (fs.fileFilter (file: file.hasExt "md" || file.hasExt "tex" || file.hasExt "pdf") ./subprojects)
            ./fabric/lean
            ./fabric/catalog
            ./fabric/ocaml
            ./fabric/transition
            ./ingest/ocaml
          ];
          # The tracked tree minus prose and non-Python subtrees so non-Python edits leave Python checks cached.
          srcAll = fs.toSource { root = ./.; fileset = fs.difference ./. (fs.unions prose); };
          # These modules ship together on the recorder; update at image cutover.
          frozen = map (p: ./. + "/${p}") (builtins.fromTOML (builtins.readFile ./pyproject.toml)).tool.ty.src.exclude;
          pythonFiles = fs.toList (fs.difference
            (fs.fileFilter (file: file.hasExt "py") ./.)
            (fs.unions (prose ++ frozen)));
          styleFiles = lib.escapeShellArgs (map (lib.path.removePrefix ./.) pythonFiles);
          pytestCheck =
            { name, paths, src ? srcAll, select ? "not local", env ? { }, py ? python }:
            pkgs.stdenv.mkDerivation ({
              inherit name src env;
              nativeBuildInputs = toolsFor py ++ lib.optionals (name == "fabric")
                (with self.packages.${system}; [ mmfabric mmledger mmcatalog ]);
              dontConfigure = true;
              buildPhase = ''
                export HOME=$TMPDIR SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
                patchShebangs ops
                mkdir -p data
                pytest -m ${lib.escapeShellArg select} -n $NIX_BUILD_CORES -p no:cacheprovider ${paths}
              '';
              installPhase = "touch $out";
            });
        in
        {
          progress-cap = pkgs.runCommand "progress-cap" { } ''
            test "$(stat -c %s ${./wiki/progress.md})" -le 12288 || { echo "wiki/progress.md is over 12 KiB"; exit 1; }
            touch $out
          '';
          # The mirror copies mirror.ml's `volumes`, and the workloads' table (and so diskguard) must say the same.
          volume-table = pkgs.runCommand "volume-table" { } ''
            sed -n '/^let volumes =$/,/^;;$/p' ${./ops/ocaml/mirror.ml} | sed -n 's/^  [[;] "\([a-z]*\)", "\([^"]*\)"$/\1 \2/p' | LC_ALL=C sort > guard
            printf '%s\n' ${lib.escapeShellArgs (map (v: "${v.name} ${v.path}") workloads.mirrored)} | LC_ALL=C sort > table
            test -s guard
            diff table guard
            touch $out
          '';
          workload-boundaries = self.packages.${system}.manifests;
          archive-fixture = pkgs.runCommand "archive-fixture" {
            nativeBuildInputs = [ pkgs.ocamlPackages.ocaml pkgs.squashfsTools ];
          } ''
            ocaml -I +unix unix.cma ${./ops/archive_fixture.ml} > "$out"
          '';
          inherit (self.packages.${system}) whitepapers;
          whitepaper-copies = pkgs.runCommand "whitepaper-copies" { } (
            lib.concatStrings (lib.mapAttrsToList (project: dir: ''
              cmp ${self.packages.${system}.whitepapers}/${project}.pdf ${dir}/whitepaper.pdf
            '') paperProjects) + "touch $out"
          );
          feed-plan = assert import ./ops/feed-plan-test.nix { inherit lib; };
            pkgs.writeText "feed-plan.json" (builtins.toJSON feedPlan);
          # ops/capture-b.nix: its specs parse in capture-b-poll unchanged, and its workload is gated on source certificates.
          capture-b-plan = let cb = import ./ops/capture-b.nix { inherit lib; }; in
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
          # Relative links and #anchors in the wiki and AGENTS.md resolve in the tracked tree (`mmwiki links`).
          wiki-links = pkgs.runCommand "wiki-links" { nativeBuildInputs = [ self.packages.${system}.mmwiki ]; } ''
            mmwiki links --root ${self} wiki AGENTS.md
            touch $out
          '';
          ingest = pytestCheck { name = "ingest"; paths = "ingest/tests"; };
          ingest-ocaml = self.packages.${system}.mmingest;
          lean-proofs = self.packages.${system}.refmm;
          refreplay-tests = (refV2For pkgs).tests;
          mmrec-tests = (mmrecFor pkgs).tests;
          recorder-style = (mmrecFor pkgs).style;
        };

      apps.x86_64-linux =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
          app = script: {
            type = "app";
            program = pkgs.lib.getExe script;
          };
        in
        builtins.mapAttrs (_: app) apps64
        // {
          mmfabric = app (mmfabricFor pkgs).package;
          mmcatalog = app (mmcatalogFor pkgs).package;
          feed-health = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmfabric}/bin/feed-health";
          };
          capture-b = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmfabric}/bin/capture-b";
          };
          capture-b-poll = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmfabric}/bin/capture-b-poll";
          };
          fabric-bench = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmfabric}/bin/fabric-bench";
          };
          selection = app self.packages.x86_64-linux.mmpods;
          registration = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmledger}/bin/registration";
          };
          fabric-smoke = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmledger}/bin/fabric-smoke";
          };
          ledger-audit = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmledger}/bin/ledger-audit";
          };
          calibrate = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/calibrate";
          };
          factorial = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/factorial";
          };
          pilot = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/pilot";
          };
          shift = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/shift";
          };
          weather = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/weather";
          };
          milestones = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/milestones";
          };
          funding-probe = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/funding-probe";
          };
          proposer = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/proposer";
          };
          readiness = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/readiness";
          };
          discovery-probe = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/discovery-probe";
          };
          exact-subset = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/exact-subset";
          };
          exact-subset-ext = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/exact-subset-ext";
          };
          exact-subset-gen = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/exact-subset-gen";
          };
          discovery-gen = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/discovery-gen";
          };
          s4b-agy = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/s4b-agy";
          };
          payroll-probe = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/payroll-probe";
          };
          panama-probe = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/panama-probe";
          };
          gefs-probe = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/gefs-probe";
          };
          gefs-capture = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/gefs-capture";
          };
          book-probe = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/book-probe";
          };
          selector-trial = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/selector-trial";
          };
          guard = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmops}/bin/guard";
          };
          guard-tests = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmops}/bin/guard-tests";
          };
          probe = {
            type = "app";
            program = "${self.packages.x86_64-linux.mmpods}/bin/probe";
          };
          mmingest = app (pkgs.writeShellApplication {
            name = "mmingest";
            runtimeInputs = [ self.packages.x86_64-linux.mmingest pkgs.duckdb ];
            text = ''exec mmingest "$@"'';
          });
          mmwiki = app (mmwikiFor pkgs).package;
          wiki = app (pkgs.writeShellApplication {
            name = "wiki";
            runtimeInputs = [ (mmwikiFor pkgs).package ];
            text = ''exec mmwiki serve "$@"'';
          });
          test = app (pkgs.writeShellApplication {
            name = "test";
            runtimeInputs = [ pkgs.nix pkgs.git pkgs.jq pkgs.coreutils pkgs.findutils pkgs.gnugrep ];
            text = ''
              nix flake check -L "$@"
              nix develop -c pytest -m local
              ${self.packages.x86_64-linux.mmops}/bin/guard pre-commit
              ${self.packages.x86_64-linux.mmops}/bin/guard-tests
              ${self.packages.x86_64-linux.mmops}/bin/workload-tests
            '';
          });
        };

      homeManagerModules.default = import ./ops/units.nix { inherit (self.packages.x86_64-linux) mmops; };

      formatter = forAll (pkgs: pkgs.nixfmt-rfc-style);
    };
}
