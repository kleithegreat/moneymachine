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
  python = fabricPythonFor pkgs;
in
{
  default = pkgs.mkShell {
    # OCaml toolchain and libraries across services/capture/, services/storage/, and tools/wiki/.
    inputsFrom = [ (mmrecFor pkgs).style (mmfabricFor pkgs).style (mmcatalogFor pkgs).style (mmwikiFor pkgs).style tools.mmpods tools.mmingest ];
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
}
