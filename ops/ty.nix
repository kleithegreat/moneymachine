# The locked nixpkgs has ty 0.0.38. Pin the standalone 1.0 release without
# upgrading the recorder, Lean or OCaml closures to change the checker.
{ stdenvNoCC, fetchurl, lib }:
let
  target = with stdenvNoCC.hostPlatform;
    "${parsed.cpu.name}-${if isDarwin then "apple-darwin" else "unknown-linux-musl"}";
  hashes = {
    x86_64-unknown-linux-musl = "7a934359c6a7115f0e4ca2c3634b385ec1ef087ba6d7f07b84d2e6ab2240a884";
    aarch64-unknown-linux-musl = "ef31bd8c1835723344305e889fc05d233283a6bc379e70e406486687afe5fae2";
    x86_64-apple-darwin = "59a992476f2b784d414023d8d2f6eaf05572c8d0a1d9b79857fb606566358851";
    aarch64-apple-darwin = "128f11704f9619b6db0521f8f848e88cdb0f17ad0d55b20351a0a8bbd54fbe8d";
  };
in
stdenvNoCC.mkDerivation rec {
  pname = "ty";
  version = "1.0.0";
  src = fetchurl {
    url = "https://github.com/astral-sh/ty/releases/download/${version}/ty-${target}.tar.gz";
    sha256 = hashes.${target};
  };
  dontStrip = true;
  installPhase = "install -Dm755 ty $out/bin/ty";
  meta = {
    mainProgram = "ty";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
