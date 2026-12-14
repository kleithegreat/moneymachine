(* ingest/tests/test_terms.py, against the OCaml Terms. *)

open Support
module T = Ingest.Terms

let registry = in_repo "venue/sources.toml"
let lc ?path s = T.license_class ~path:(Option.value path ~default:registry) s

let () =
  let feeds = Ingest.Datalayer.feeds ~path:(in_repo "venue/sources/datalayer.json") () in
  expect "every declared feed loads cleanly" (feeds.feeds <> [])
;;

let () =
  expect "treasury" (lc "treasury" = "PUBLIC_DOMAIN");
  expect "sec" (lc "sec" = "PUBLIC_DOMAIN");
  expect "gdelt-events resolves to gdelt" (lc "gdelt-events" = "PUBLIC_DOMAIN");
  expect "bls-cpi resolves to bls" (lc "bls-cpi" = "PUBLIC_DOMAIN");
  expect "worldbank" (lc "worldbank" = "CC_BY");
  expect "wikimedia" (lc "wikimedia" = "CC_BY");
  expect "databento" (lc "databento" = "PERSONAL_RESEARCH");
  expect "an unregistered source" (lc "unregistered_new_source" = "PERSONAL_RESEARCH");
  let dir = tmp_dir () in
  let custom = Filename.concat dir "sources.toml" in
  write_file
    custom
    "[explicit_nc]\n\
     license_class = \"NON_COMMERCIAL\"\n\
     [[explicit_nc.terms]]\n\
     host = \"nc.example.org\"\n";
  expect "a declared class" (lc ~path:custom "explicit_nc" = "NON_COMMERCIAL");
  expect
    "a missing source in a custom registry"
    (lc ~path:custom "missing_source" = "PERSONAL_RESEARCH")
;;

let () =
  let all = T.allowlist ~retrieval:true ~path:registry () in
  expect "gdelt's API host is retrievable" (List.mem "api.gdeltproject.org" all);
  expect
    "hyperliquid's API host is listed"
    (List.mem "api.hyperliquid.xyz" (T.allowlist ~source:"hyperliquid" ~path:registry ()));
  let dir = tmp_dir () in
  let custom = Filename.concat dir "sources.toml" in
  write_file
    custom
    {|
[pub]
license_class = "PUBLIC_DOMAIN"
[[pub.terms]]
host = "pub.example.org"
retrieval = true

[nc]
license_class = "NON_COMMERCIAL"
[[nc.terms]]
host = "nc.example.org"
retrieval = false
|};
  expect
    "every host"
    (T.allowlist ~path:custom () = [ "nc.example.org"; "pub.example.org" ]);
  expect
    "retrieval only"
    (T.allowlist ~retrieval:true ~path:custom () = [ "pub.example.org" ]);
  expect
    "public licenses"
    (T.allowlist ~allowed_licenses:[ "PUBLIC_DOMAIN"; "CC_BY" ] ~path:custom ()
     = [ "pub.example.org" ]);
  expect
    "non-commercial"
    (T.allowlist ~allowed_licenses:[ "NON_COMMERCIAL" ] ~path:custom ()
     = [ "nc.example.org" ])
;;

let () =
  let entries = [ "api.x.org"; "www.y.gov/feeds/" ] in
  expect "a bare host admits any path" (T.admits entries "api.x.org" "/anything");
  expect "a prefix admits its prefix" (T.admits entries "www.y.gov" "/feeds/a.xml");
  expect
    "a prefix admits nothing else"
    (not (T.admits entries "www.y.gov" "/newsevents/a.htm"));
  expect "a parent domain is not admitted" (not (T.admits entries "x.org" "/"));
  expect "a subdomain is not admitted" (not (T.admits entries "evil.api.x.org" "/"));
  expect
    "a longer host is not admitted"
    (not (T.admits entries "www.y.gov.evil" "/feeds/"))
;;

(* Beyond the Python tests: the classification's text search, prefix resolution and truthiness. *)
let () =
  let dir = tmp_dir () in
  let custom = Filename.concat dir "sources.toml" in
  write_file
    custom
    {|
top = "not a table"
[open]
[[open.terms]]
host = "o.example.org"
quote = "Licensed under CC-BY 4.0"
retrieval = "yes"
[open_data]
[[open_data.terms]]
host = "od.example.org"
notes = "personal use"
retrieval = 0
[bad]
license_class = "MADE_UP"
|};
  expect "a CC-BY quote" (lc ~path:custom "open" = "CC_BY");
  expect "the longest prefix wins" (lc ~path:custom "open_data-x" = "PERSONAL_RESEARCH");
  expect "a shorter prefix" (lc ~path:custom "open-x" = "CC_BY");
  expect
    "an unknown declared class is ignored"
    (lc ~path:custom "bad" = "PERSONAL_RESEARCH");
  expect "a scalar entry is not a section" (lc ~path:custom "top" = "PERSONAL_RESEARCH");
  expect
    "retrieval is Python truthiness"
    (T.allowlist ~retrieval:true ~path:custom () = [ "o.example.org" ])
;;

let () = finish ()
