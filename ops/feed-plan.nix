# Static inventory of the shipped recorder configuration. Never read keys.
{ lib
, feeds ? (builtins.fromJSON (builtins.readFile ../venue/sources/datalayer.json)).feeds
}:
let
  inherit (builtins) map length filter match elemAt;
  # fromTOML does not accept TOML dates. Quote only the registry's date fields.
  lines = lib.splitString "\n" (builtins.readFile ../venue/sources.toml);
  quoteDate = line:
    let m = match "retrieved = ([0-9]{4}-[0-9]{2}-[0-9]{2})" line;
    in if m == null then line else ''retrieved = "${builtins.head m}"'';
  registry = builtins.fromTOML (lib.concatStringsSep "\n" (map quoteDate lines));

  # Tie each credential to the source, host and exact transport used by the
  # recorder. An unauthenticated feed must never inherit another feed's key.
  credentials = {
    "apps.bea.gov" = { source = "bea"; auth = { env = "BEA_API_KEY"; param = "UserID"; }; };
    "api.bls.gov" = { source = "bls"; auth = { env = "BLS_API_KEY"; param = "registrationkey"; }; };
    "api.eia.gov" = { source = "eia"; auth = { env = "EIA_API_KEY"; param = "api_key"; }; };
  };
  # Both registry entries document the same contact identity. Limit it to
  # these two requests, not every resource covered by their directory terms.
  contacts = {
    "https://www.bls.gov/schedule/news_release/bls.ics" = "bls";
    "https://www.sec.gov/Archives/edgar/xbrlrss.all.xml" = "sec";
  };
  # The recorder formats a remote capture into the URL. Checking the index
  # alone would miss a change of destination. Review new patterns explicitly.
  gdelt = {
    url = "https://data.gdeltproject.org/gdeltv2/lastupdate.txt";
    pattern = ''data\.gdeltproject\.org(/gdeltv2/\d{14}\.export\.CSV\.zip)'';
    template = "https://data.gdeltproject.org{}";
  };
  check = f:
    let
      url = f.url or f.discover.url;
      parts = match "https://([a-z0-9.-]+)(/[^?#[:space:]]*)([?][^#[:space:]]*)?" url;
      host = elemAt parts 0;
      path = elemAt parts 1;
      covered = builtins.any (t: t.host == host || t.host == host + path
        || (lib.hasSuffix "/" t.host && lib.hasPrefix t.host (host + path)))
        (registry.${f.source}.terms or []);
      expected = if builtins.hasAttr url contacts then {
        source = contacts.${url};
        auth = { env = "SEC_USER_AGENT"; header = "User-Agent"; };
      } else credentials.${host} or null;
      authOK = !(f ? auth) || (covered && !(f ? discover)
        && expected == { inherit (f) source auth; });
    in
    if match "[A-Za-z0-9_.-]+" f.name == null || match "[A-Za-z0-9_.-]+" f.source == null
      || !(f.every_h > 0)
      || (f ? url) == (f ? discover) || parts == null || lib.hasInfix "%" path
      || builtins.any (s: s == "." || s == ".." || lib.hasInfix "\\" s) (lib.splitString "/" path)
    then throw "Invalid feed schedule or URL: ${f.name}"
    else if f ? discover && (f.source != "gdelt" || f.discover != gdelt)
    then throw "Unreviewed discovery rule: ${f.name}"
    else if !authOK then throw "Unexpected credential destination: ${f.name}"
    else {
      inherit (f) name source;
      inherit url host covered;
      keyed = f ? auth;
      discovery = f ? discover;
    };
  rows = map check feeds;
  counts = f: builtins.mapAttrs (_: length) (builtins.groupBy f rows);
  duplicates = f: lib.any (n: n > 1) (builtins.attrValues (counts f));
in
if feeds == [] || duplicates (r: r.name) || duplicates (r: r.url)
then throw "Empty feed plan or duplicate feed name/endpoint"
else {
  total = length rows;
  bySource = counts (r: r.source);
  byHost = counts (r: r.host);
  keyed = length (filter (r: r.keyed) rows);
  discovery = map (r: r.name) (filter (r: r.discovery) rows);
  unregistered = map (r: r.name) (filter (r: !r.covered) rows);
}
