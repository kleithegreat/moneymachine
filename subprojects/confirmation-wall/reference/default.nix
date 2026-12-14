# B4's version-2 reference (stage 6 + MPFR + SWAG/Chan) and its replay harness.
# Called from the root flake; see wiki/research/confirmation-wall/b4-v2-reference.md.
{ pkgs, lean, refmm }:
let
  inherit (pkgs) lib;
  o = pkgs.ocamlPackages;
  fs = lib.fileset;

  # refmm with the C library's exp and log replaced at link time by MPFR's (c/ref_mpfr.c).
  # Nothing else differs from `refmm`: `run` is stage 6 + MPFR and `run-v2` is B4's v2 reference.
  refmm-mpfr = pkgs.stdenv.mkDerivation {
    pname = "refmm-mpfr";
    version = "0";
    src = fs.toSource {
      root = ./.;
      fileset = fs.unions [ ./lean ./c ];
    };
    nativeBuildInputs = [ lean pkgs.autoPatchelfHook ];
    buildInputs = [ pkgs.stdenv.cc.cc.lib pkgs.zlib pkgs.gmp pkgs.mpfr pkgs.mpfr.dev ];
    dontConfigure = true;
    dontStrip = true; # keep __wrap_exp/__wrap_log visible to the harness's linkage check
    buildPhase = ''
      export HOME=$TMPDIR
      # The certified inputs, before anything is built (no .lake).
      find lean c -type f \( -name '*.lean' -o -name '*.toml' -o -name '*.json' \
        -o -name lean-toolchain -o -name '*.c' \) -not -path '*/.lake/*' | LC_ALL=C sort \
        | xargs sha256sum > SOURCE_SHA256SUMS
      cc -O2 -std=c11 -Wall -Werror -c c/ref_mpfr.c -o $TMPDIR/ref_mpfr.o
      cd lean
      # Appends to the last table, [[lean_exe]] refmm.
      printf '\nmoreLinkArgs = ["%s", "-Wl,--wrap=exp", "-Wl,--wrap=log", "-lmpfr", "-lgmp"]\n' \
        "$TMPDIR/ref_mpfr.o" >> lakefile.toml
      # Lake's bundled sysroot predates the libc of nixpkgs' MPFR and GMP.
      LEAN_CC=cc lake build refmm
      cd ..
    '';
    installPhase = ''
      install -D lean/.lake/build/bin/refmm $out/bin/refmm
      install -D -m 444 SOURCE_SHA256SUMS $out/share/refmm/SOURCE_SHA256SUMS
      echo mpfr-binary64 > $out/share/refmm/numeric-policy
    '';
    doInstallCheck = true;
    installCheckPhase = ''
      nm $out/bin/refmm > $TMPDIR/symbols # (grep -q on a pipe trips pipefail)
      grep -q ' T __wrap_exp$' $TMPDIR/symbols
      grep -q ' T __wrap_log$' $TMPDIR/symbols
      grep -q ' U mpfr_exp$' $TMPDIR/symbols
      grep -q ' U mpfr_log$' $TMPDIR/symbols
      [ "$(printf '0 0\n1 4607182418800017408\n' | $out/bin/refmm exp-log | tr '\n' ' ')" = "4607182418800017408 0 " ]
      $out/bin/refmm swag-v2-check > /dev/null
    '';
  };

  src = fs.toSource {
    root = ./replay;
    fileset = ./replay;
  };
  libs = [ o.yojson o.digestif ];

  # The harness: `refreplay run` writes a reference, `refreplay verify` checks one.
  refreplay = o.buildDunePackage {
    pname = "refreplay";
    version = "0";
    inherit src;
    duneVersion = "3";
    buildInputs = libs;
    nativeBuildInputs = [ pkgs.makeWrapper ];
    doCheck = false;
    postInstall = ''
      wrapProgram $out/bin/refreplay --prefix PATH : ${lib.makeBinPath [ pkgs.zstd pkgs.coreutils ]}
    '';
    meta.mainProgram = "refreplay";
  };

  # Synthetic vectors only: the frozen corpus and its markets stay on the desktop.
  tests = pkgs.stdenv.mkDerivation {
    name = "refreplay-tests";
    inherit src;
    nativeBuildInputs = [ o.ocaml o.dune_3 o.findlib o.ocamlformat pkgs.zstd pkgs.binutils ];
    buildInputs = libs;
    REFMM_GLIBC = "${refmm}/bin/refmm";
    REFMM_MPFR = "${refmm-mpfr}";
    REF_SIM = ./lean/Ref/Sim.lean;
    REF_SIMV2 = ./lean/Ref/SimV2.lean;
    buildPhase = ''
      export HOME=$TMPDIR DUNE_CACHE=disabled
      dune build --root . --display short @fmt @runtest
    '';
    installPhase = "touch $out";
  };
in
{
  inherit refmm-mpfr refreplay tests;
}
