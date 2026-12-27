{
  pkgs,
  self,
  pythonEnvs,
  ocaml,
}:
let
  inherit (pythonEnvs) fabricPythonFor;
  inherit (ocaml)
    mmrecFor
    mmfabricFor
    mmcatalogFor
    mmwikiFor
    ;
  tools = self.packages.${pkgs.stdenv.hostPlatform.system};
  editor = pkgs.mkShell {
    inputsFrom = [
      (mmrecFor pkgs).style
      (mmfabricFor pkgs).style
      (mmcatalogFor pkgs).style
      (mmwikiFor pkgs).style
      tools.mmpods
    ];
    # mmingest's native inputs include Python and the DuckDB CLI for integration tests.
    buildInputs = tools.mmingest.buildInputs ++ tools.mmledger.buildInputs;
    packages = [ pkgs.ocamlPackages.ocaml-lsp ];
  };
  default = pkgs.mkShell {
    inputsFrom = [ editor ];
    packages = with pkgs; [
      sqlite
      (fabricPythonFor pkgs)
      duckdb
      zstd
      uv
      jq
      git
      openssh
      rsync
      tools.ty
      tools.mmledger
      tools.mmcatalog
    ];
    shellHook = "git rev-parse --is-inside-work-tree >/dev/null 2>&1 && git config core.hooksPath .githooks";
  };
in
{
  inherit editor default;
  full = pkgs.mkShell {
    inputsFrom = [ default ];
    packages = with pkgs; [
      tools.lean
      libnotify
      kubectl
      skopeo
    ];
  };
}
