{
  description = "Kernel version 2";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" "x86_64-darwin" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      mm2For = pkgs:
        let
          system = pkgs.stdenv.hostPlatform.system;
          lean = self.packages.${system}.lean;
          o = pkgs.ocamlPackages;
          leanSrc = pkgs.lib.fileset.toSource {
            root = ./.;
            fileset = pkgs.lib.fileset.unions [ ./lean ./protected-windows.json ];
          };
          src = pkgs.lib.fileset.toSource {
            root = ./.;
            fileset = pkgs.lib.fileset.unions [ ./lean ./ocaml ./protected-windows.json ./flake.lock ];
          };
          unpackPhase = ''
            export LEAN_NUM_THREADS=$NIX_BUILD_CORES
            mkdir -p kernel2
            cp -r "$src"/. kernel2/
            chmod -R u+w kernel2
          '';
          leanBuild = {
            version = "0";
            src = leanSrc;
            inherit unpackPhase;
            nativeBuildInputs = [ lean ];
            dontFixup = true;
            buildInputs = [
              pkgs.stdenv.cc.cc.lib
              pkgs.zlib
              pkgs.gmp.dev
              pkgs.gmp
              pkgs.mpfr.dev
              pkgs.mpfr
            ];
            dontConfigure = true;
          };
          proofCheck = pkgs.runCommandCC "proof-check" { nativeBuildInputs = [ o.ocaml ]; } ''
            cp ${./tests/proof_check.ml} proof_check.ml
            mkdir -p $out/bin
            ocamlopt -I +unix -I +str unix.cmxa str.cmxa proof_check.ml -o $out/bin/proof-check
          '';
          # Fork after runtime elaboration: neither native linking nor OCaml
          # tests wait on the proof chain. Only sandbox outputs seed Lake.
          runtime = pkgs.stdenv.mkDerivation (leanBuild // {
            pname = "engine-runtime";
            buildPhase = ''
              export HOME=$TMPDIR
              (cd kernel2/lean && lake build Engine)
            '';
            installPhase = "mv kernel2/lean/.lake/build $out";
          });
          reuseLake = artifacts: ''
            export HOME=$TMPDIR DUNE_CACHE=disabled
            mkdir -p kernel2/lean/.lake
            cp -r ${artifacts} kernel2/lean/.lake/build
            chmod -R u+w kernel2/lean/.lake
          '';
          proofs = pkgs.stdenv.mkDerivation (leanBuild // {
            pname = "engine-proofs";
            requiredSystemFeatures = [ "native-optimized-desktop" ];
            outputs = [ "out" "cache" ];
            buildPhase = reuseLake runtime + ''
              ${proofCheck}/bin/proof-check kernel2/lean > proofs.txt || {
                cat proofs.txt
                exit 1
              }
            '';
            installPhase = ''
              install -D proofs.txt $out/proofs.txt
              mv kernel2/lean/.lake/build "$cache"
            '';
          });
          fixture = name: expected: pkgs.stdenv.mkDerivation (leanBuild // {
            pname = "engine-fixture-${name}";
            buildPhase = reuseLake proofs.cache + ''
              cd kernel2/lean
              cp test-fixtures/${name}.lean Engine/Fixture.lean
              sed -i '1i import Engine.Fixture' Engine/Proofs.lean
              status=0
              ${proofCheck}/bin/proof-check . > result 2>&1 || status=$?
              if ! test "$status" ${if name == "Clean" then "-eq" else "-ne"} 0 ||
                 ! grep -F '${expected}' result; then
                tail -50 result
                exit 1
              fi
            '';
            installPhase = "touch $out";
          });
          fixtures = pkgs.lib.mapAttrsToList fixture {
            Clean = "Fixture.clean:";
            Sorry = "declaration uses";
            Axiom = "FAIL: forbidden escape hatch";
            NativeDecide = "FAIL: Fixture.viaNative rests on an axiom";
            BadImplementedBy = "FAIL: forbidden escape hatch";
          };
          engineStatic = pkgs.stdenv.mkDerivation (leanBuild // {
            pname = "mm2-engine-static";
            outputs = [ "out" "cache" ];
            buildPhase = reuseLake runtime + ''
              export LAKE_CACHE_DIR=$cache LAKE_ARTIFACT_CACHE=true LAKE_RESTORE_ARTIFACTS=true
              (cd kernel2/lean && lake build Engine:static Engine:shared)
            '';
            installPhase = ''
              mkdir -p $out/lib
              cp kernel2/lean/.lake/build/lib/libengine_Engine.{a,so} $out/lib/
            '';
          });
          buildFromStatic = ''
            export HOME=$TMPDIR DUNE_CACHE=disabled
            mkdir -p kernel2/lean/.lake/build/lib
            ln -s ${engineStatic}/lib/libengine_Engine.a kernel2/lean/.lake/build/lib/libengine_Engine.a
            export MM2_ENGINE_LIB=$PWD/kernel2/lean/.lake/build/lib/libengine_Engine.a
          '';
          common = {
            version = "0";
            inherit src unpackPhase;
            nativeBuildInputs = [ lean o.ocaml o.dune_3 o.findlib pkgs.autoPatchelfHook ];
            buildInputs = [
              pkgs.stdenv.cc.cc.lib
              pkgs.zlib
              pkgs.gmp.dev
              pkgs.gmp
              pkgs.mpfr.dev
              pkgs.mpfr
              o.yojson
              o.digestif
              pkgs.duckdb.dev
              pkgs.duckdb.lib
            ];
            dontConfigure = true;
          };
        in {
          package = pkgs.stdenv.mkDerivation (common // {
            pname = "mm2";
            dontStrip = true;
            buildPhase = buildFromStatic + "(cd kernel2/ocaml && dune build --root . bin/mm2.exe)";
            installPhase = "install -D kernel2/ocaml/_build/default/bin/mm2.exe $out/bin/mm2";
          });
          tests =
            assert pkgs.lib.assertMsg
              (builtins.hashFile "sha256" ./flake.lock == "415c302c51d5ef65241ba0c845256bceca418b90da4df45cc0d71e4eb139153b")
              "kernel2/flake.lock differs from the pinned lock";
            pkgs.stdenv.mkDerivation (common // {
              pname = "mm2-tests";
              dontFixup = true;
              buildPhase = buildFromStatic + ''
                export LEAN_PATH=${runtime}/lib/lean
                export MM2_ENGINE_SHARED=${engineStatic}/lib/libengine_Engine.so
                (cd kernel2/ocaml && dune build --root . @runtest)
              '';
              installPhase = "touch $out";
            });
          policyTests = pkgs.stdenv.mkDerivation (common // {
            pname = "mm2-policy-tests";
            dontFixup = true;
            buildPhase = buildFromStatic + ''
              export LAKE_CACHE_DIR=$TMPDIR/lake-cache LAKE_ARTIFACT_CACHE=true LAKE_RESTORE_ARTIFACTS=true
              cp -r ${engineStatic.cache} "$LAKE_CACHE_DIR"
              chmod -R u+w "$LAKE_CACHE_DIR"
              (cd kernel2/ocaml && dune build --root . @policy)
            '';
            installPhase = "touch $out";
          });
          localTools = pkgs.stdenv.mkDerivation (common // {
            pname = "mm2-local-tools";
            meta.mainProgram = "b4-local";
            nativeBuildInputs = common.nativeBuildInputs ++ [ pkgs.pkg-config pkgs.zstd ];
            buildPhase = buildFromStatic + ''
              dune build --root kernel2/ocaml bin/mm2.exe test/{local_gate,local_tools_test,x4_reference_local,x4_local,lean_fixture,b4_local,archive_local,scale_local,scale_test,strings_scale_test,step5a_bench}.exe
              kernel2/ocaml/_build/default/test/x4_local.exe --check-linkage
              kernel2/ocaml/_build/default/test/local_tools_test.exe
            '';
            installPhase = ''
              install -D kernel2/ocaml/_build/default/test/b4_local.exe $out/bin/b4-local
              install -D kernel2/ocaml/_build/default/test/step5a_bench.exe $out/bin/step5a-bench
            '';
          });
          style = pkgs.stdenv.mkDerivation (common // {
            pname = "mm2-style";
            dontFixup = true;
            nativeBuildInputs = common.nativeBuildInputs ++ [ o.ocamlformat o.ppx_js_style ];
            buildInputs = common.buildInputs ++ [ o.ppx_js_style ];
            buildPhase = buildFromStatic + ''
              (cd kernel2/ocaml && dune build --root . @fmt @check @lint)
            '';
            installPhase = "touch $out";
          });
          inherit proofs proofCheck;
          proofsFixtures = pkgs.runCommand "engine-proofs-fixtures" {
            inherit fixtures;
          } ''
            for law in X2 C1 C2 X3_readBits X3_onGrid L2_checker L2_units L3_rewrite L5_binding N1_renaming L1a X1 R1 S1 X4 X5; do
              grep -F "Engine.Laws.$law:" ${proofs}/proofs.txt
            done
            touch $out
          '';
        };
    in
    {
      devShells = forAll (pkgs:
        let
          tools = self.packages.${pkgs.stdenv.hostPlatform.system};
        in
        {
          default = pkgs.mkShell {
            packages = with pkgs; [
              tools.lean
              tools.proof-check
              ocamlPackages.ocaml
              ocamlPackages.dune_3
              ocamlPackages.findlib
              ocamlPackages.yojson
              ocamlPackages.digestif
              ocamlPackages.ocamlformat
              ocamlPackages.ppx_js_style
              ocamlPackages.ocaml-lsp
              duckdb.dev
              duckdb.lib
              mpfr.dev
              mpfr
              gmp.dev
              gmp
              zlib
              zstd
              pkg-config
              git
            ];
            shellHook = ''
              k2_dir=$(pwd)
              if [ -d "$k2_dir/subprojects/confirmation-wall/kernel2/lean" ]; then
                k2_dir="$k2_dir/subprojects/confirmation-wall/kernel2"
              elif [ ! -d "$k2_dir/lean" ] && [ -d "$k2_dir/kernel2/lean" ]; then
                k2_dir="$k2_dir/kernel2"
              fi
              export MM2_ENGINE_LIB="$k2_dir/lean/.lake/build/lib/libengine_Engine.a"
            '';
          };
        });

      packages = forAll (pkgs: {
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
        mm2 = (mm2For pkgs).package;
        b4-local = (mm2For pkgs).localTools;
        proof-check = (mm2For pkgs).proofCheck;
      });

      checks.x86_64-linux =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
          mm2 = mm2For pkgs;
        in
        {
          engine-proofs = mm2.proofs;
          engine-proofs-fixtures = mm2.proofsFixtures;
          mm2-tests = mm2.tests;
          mm2-policy-tests = mm2.policyTests;
          mm2-local-tools = self.packages.x86_64-linux.b4-local;
          mm2-style = mm2.style;
        };

      formatter = forAll (pkgs: pkgs.nixfmt-rfc-style);
    };
}
