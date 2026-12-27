let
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
  # Shared OCaml Dune test and style check derivations.
  duneChecks = pkgs:
    { src
    , testsName
    , styleName
    , nativeBuildInputs ? [ ]
    , testNativeBuildInputs ? [ ]
    , buildInputs
    , styleBuildInputs ? buildInputs ++ [ pkgs.ocamlPackages.ppx_js_style ]
    }:
    let
      o = pkgs.ocamlPackages;
      baseNative = [ o.ocaml o.dune_3 o.findlib ];
      mk = name: native: inputs: args:
        pkgs.stdenv.mkDerivation {
          inherit name src;
          nativeBuildInputs = native;
          buildInputs = inputs;
          buildPhase = ''
            export HOME=$TMPDIR DUNE_CACHE=disabled
            dune build --root . ${args}
          '';
          installPhase = "touch $out";
        };
    in {
      tests = mk testsName (baseNative ++ nativeBuildInputs ++ testNativeBuildInputs) buildInputs "--display short @runtest";
      style = mk styleName (baseNative ++ [ o.ocamlformat o.ppx_js_style ] ++ nativeBuildInputs) styleBuildInputs "@fmt @check @lint";
    };
  # Websocket recorder: wiki/systems/recorder.md.
  mmrecFor = pkgs:
    let
      o = pkgs.ocamlPackages;
      libs = [ o.core o.core_unix o.async o.async_ssl o.async_websocket o.ppx_jane o.yojson o.curl o.jsont ];
      testLibs = libs ++ [ o.ppx_expect o.base_quickcheck ];
      src = pkgs.lib.fileset.toSource {
        root = ../services/capture;
        fileset = ../services/capture;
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
    } // duneChecks pkgs {
      inherit src;
      testsName = "mmrec-tests";
      styleName = "recorder-style";
      nativeBuildInputs = [ pkgs.zstd ];
      testNativeBuildInputs = [ pkgs.libfaketime ];
      buildInputs = testLibs ++ [ pkgs.zstd.dev pkgs.curl.dev pkgs.curl ];
      styleBuildInputs = testLibs ++ [ o.ppx_js_style pkgs.zstd.dev pkgs.curl.dev pkgs.curl ];
    };
  # Default OCaml systems implementation of the Data Fabric CAS, PIT core, and CLI.
  mmfabricFor = pkgs:
    let
      o = pkgs.ocamlPackages;
      libs = [ o.core o.core_unix o.digestif o.yojson o.yaml o.ppx_jane o.curl ];
      testLibs = libs ++ [ o.ppx_expect o.base_quickcheck ];
      src = pkgs.lib.fileset.toSource {
        root = ../services/storage;
        fileset = ../services/storage;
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
    } // duneChecks pkgs {
      inherit src;
      testsName = "mmfabric-tests";
      styleName = "fabric-ocaml-style";
      nativeBuildInputs = [ pkgs.zstd ];
      buildInputs = testLibs ++ [ pkgs.zstd.dev pkgs.zstd pkgs.curl.dev pkgs.curl ];
      styleBuildInputs = testLibs ++ [ o.ppx_js_style pkgs.zstd.dev pkgs.zstd pkgs.curl.dev pkgs.curl ];
    };
  # OCaml port of the DuckDB catalog, pod views and point-in-time search (`services/catalog/`).
  mmcatalogFor = pkgs:
    let
      o = pkgs.ocamlPackages;
      libs = [ o.core o.core_unix o.digestif o.yojson o.ppx_jane ];
      testLibs = libs ++ [ o.ppx_expect ];
      native = [ pkgs.duckdb.dev pkgs.duckdb.lib ];
      src = pkgs.lib.fileset.toSource {
        root = ../services/catalog;
        fileset = ../services/catalog;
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
    } // duneChecks pkgs {
      inherit src;
      testsName = "mmcatalog-tests";
      styleName = "catalog-ocaml-style";
      buildInputs = testLibs ++ native;
    };
  # OCaml markdown wiki and repository docs server (`tools/wiki/`).
  mmwikiFor = pkgs:
    let
      o = pkgs.ocamlPackages;
      libs = [ o.core o.core_unix o.cmarkit o.tiny_httpd o.yojson o.ppx_jane ];
      testLibs = libs ++ [ o.ppx_expect ];
      src = pkgs.lib.fileset.toSource {
        root = ../tools/wiki;
        fileset = ../tools/wiki;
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
    } // duneChecks pkgs {
      inherit src;
      testsName = "mmwiki-tests";
      styleName = "wiki-style";
      buildInputs = testLibs;
    };
in
{
  inherit
    researchTool
    duneChecks
    mmrecFor
    mmfabricFor
    mmcatalogFor
    mmwikiFor
    ;
}
