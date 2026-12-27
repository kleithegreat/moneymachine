{
  description = "Auditable agentic quant research and multi-modal data fabric";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" "x86_64-darwin" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      pythonEnvs = import ./nix/python.nix;
      ocaml = import ./nix/ocaml.nix;
      papers = import ./nix/papers.nix;
      workloads = import ./ops/workloads.nix { lib = nixpkgs.lib; };
      feedPlan = import ./ops/feed-plan.nix { lib = nixpkgs.lib; };
      # B4's version-2 reference with MPFR, and its replay harness.
      refV2For = pkgs: import ./subprojects/confirmation-wall/reference {
        inherit pkgs;
        inherit (self.packages.${pkgs.stdenv.hostPlatform.system}) lean refmm;
      };
    in
    {
      devShells = forAll (pkgs:
        import ./nix/devshells.nix {
          inherit pkgs self pythonEnvs ocaml;
        });

      packages = forAll (pkgs:
        import ./nix/packages.nix {
          inherit pkgs self pythonEnvs ocaml papers workloads feedPlan refV2For;
        });

      checks.x86_64-linux = import ./nix/checks.nix {
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
        inherit self pythonEnvs ocaml papers workloads feedPlan refV2For;
      };

      apps.x86_64-linux = import ./nix/apps.nix {
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
        tools = self.packages.x86_64-linux;
      };

      homeManagerModules.default = import ./ops/units.nix { inherit (self.packages.x86_64-linux) mmops; };

      formatter = forAll (pkgs: pkgs.nixfmt-rfc-style);
    };
}
