{ lib }:
let
  plan = feeds: import ./feed-plan.nix { inherit lib feeds; };
  refused = feeds: !(builtins.tryEval (plan feeds).total).success;
  base = {
    name = "test";
    source = "bls";
    url = "https://api.bls.gov/publicAPI/v2/example";
    auth = { env = "BLS_API_KEY"; param = "registrationkey"; };
    every_h = 1;
  };
  anonymous = {
    name = "new";
    source = "unknown";
    url = "https://example.org/test";
    every_h = 2;
  };
  report = plan [ base anonymous ];
  contact = base // {
    url = "https://www.bls.gov/schedule/news_release/bls.ics";
    auth = { env = "SEC_USER_AGENT"; header = "User-Agent"; };
  };
  edgar = contact // {
    source = "sec";
    url = "https://www.sec.gov/Archives/edgar/xbrlrss.all.xml";
  };
  gdelt = lib.findFirst (f: f ? discover) null
    (builtins.fromJSON (builtins.readFile ../venue/sources/datalayer.json)).feeds;
  changeDiscovery = attrs: gdelt // { discover = gdelt.discover // attrs; };
in
assert report.total == 2 && report.keyed == 1 && report.unregistered == [ "new" ];
assert (plan [ contact ]).keyed == 1 && (plan [ edgar ]).keyed == 1;
assert refused [ (contact // { url = "https://www.bls.gov/schedule/other"; }) ];
assert refused [ (edgar // { url = "https://www.sec.gov/Archives/edgar/other"; }) ];
assert refused [ (contact // { inherit (base) auth; }) ];
assert (plan [ gdelt ]).unregistered == [];
assert refused [ (changeDiscovery { template = "https://example.org{}"; }) ];
assert refused [ (changeDiscovery { pattern = "(.*)"; }) ];
assert refused [ (gdelt // { inherit (base) auth; }) ];
assert refused [ (base // {
  source = "bea";
  auth = { env = "BEA_API_KEY"; param = "UserID"; };
  url = "https://apps.bea.gov/api/database";
}) ];
assert refused [ base (base // { name = "alias"; }) ];
assert refused [ base (anonymous // { name = "test"; }) ];
assert refused [ (anonymous // { every_h = 0; }) ];
assert refused [ (base // { auth = { env = "EIA_API_KEY"; param = "registrationkey"; }; }) ];
assert refused [ (base // { auth = { env = "BLS_API_KEY"; header = "registrationkey"; }; }) ];
assert refused [ ((removeAttrs base [ "url" ]) // { discover.url = base.url; }) ];
assert builtins.all (url: refused [ (base // { inherit url; }) ]) [
  "http://api.bls.gov/publicAPI/v2/example"
  "https://api.bls.gov.example.org/publicAPI/v2/example"
  "https://api.bls.gov/outside"
  "https://api.bls.gov/publicAPI/v2/../other"
  "https://api.bls.gov/publicAPI/v2/%2e%2e/other"
];
true
