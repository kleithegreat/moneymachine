let
  paperProjects = {
    confirmation-wall = ../subprojects/confirmation-wall;
    agent-selection = ../subprojects/agent-selection;
    weather-markets = ../subprojects/weather-markets;
    learned-discovery = ../subprojects/learned-discovery;
    payroll-revisions = ../subprojects/payroll-revisions;
    milestone-delays = ../subprojects/milestone-delays;
    panama-canal = ../subprojects/panama-canal;
    funding-dispersion = ../subprojects/funding-dispersion;
  };
  packagesFor = pkgs:
    let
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
    in
    targets // {
      whitepaper = papers.confirmation-wall; # original target, for existing callers
      whitepapers = pkgs.linkFarm "whitepapers"
        (pkgs.lib.mapAttrsToList (k: path: { name = "${k}.pdf"; inherit path; }) papers);
    };
in
{
  inherit
    paperProjects
    packagesFor
    ;
}
