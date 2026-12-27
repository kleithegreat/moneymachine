# The Study B prospective capture (wiki/research/milestone-delays/index.md) as a live workload, kept apart from
# ops/workloads.nix until it is placed. `workload` has the shape of an entry of `workloads` there, plus the claim it
# needs; `capture-b-poll` (services/storage/bin/capture_b_poll_cli.ml) runs it and writes a receipt for every request.
#
# Fail closed: `workload` throws while any target's URL lacks a source certificate in venue/sources.toml (the same
# host/prefix rule as ops/feed-plan.nix). `draft` is the same entry without the gate, for review and tests only.
{ lib }:
let
  inherit (builtins) match elemAt any filter map;

  # fromTOML does not accept TOML dates. Quote only the registry's date fields (as ops/feed-plan.nix does).
  lines = lib.splitString "\n" (builtins.readFile ../venue/sources.toml);
  quoteDate = line:
    let m = match "retrieved = ([0-9]{4}-[0-9]{2}-[0-9]{2})" line;
    in if m == null then line else ''retrieved = "${builtins.head m}"'';
  registry = builtins.fromTOML (lib.concatStringsSep "\n" (map quoteDate lines));

  # Wave 9 capture plan (audit/context/2026-12-13-wave9-sources.md §B): the CT.gov version clock and
  # LastUpdatePostDate sweeps, including the Monday 09:45 ET pre-cutoff sweep, and EDGAR getcurrent every 60 s
  # from 05:55 to 22:05 ET. `getcurrent` lists at most 100 filings, so each form type gets its own feed; the
  # poller flags a full feed with nothing in common with the previous one as a possible overflow.
  # Not here yet: the nightly EDGAR master.idx (capture_b.ml has no parser for it) and the initial full
  # CT.gov baseline, a one-off sweep to schedule by hand.
  weekdays = "mon+tue+wed+thu+fri";
  sweep = "https://clinicaltrials.gov/api/v2/studies?filter.advanced=AREA[LastUpdatePostDate]RANGE[{since},MAX]&pageSize=1000";
  getcurrent = form:
    "https://www.sec.gov/cgi-bin/browse-edgar?action=getcurrent&type=${form}&company=&dateb=&owner=include&count=100&output=atom";
  targets = [
    { name = "ctgov-version"; source = "clinicaltrials"; kind = "ctgov_version"; every = 900;
      url = "https://clinicaltrials.gov/api/v2/version"; }
    { name = "ctgov-daily"; source = "clinicaltrials"; kind = "ctgov_page"; every = 86400;
      window = "06:30-08:30"; lookback = 2; url = sweep; }
    { name = "ctgov-monday"; source = "clinicaltrials"; kind = "ctgov_page"; every = 3600;
      window = "09:45-10:00"; days = "mon"; lookback = 7; url = sweep; }
    { name = "edgar-8k"; source = "sec"; kind = "edgar_getcurrent"; every = 60;
      window = "05:55-22:05"; days = weekdays; url = getcurrent "8-K"; }
    { name = "edgar-10q"; source = "sec"; kind = "edgar_getcurrent"; every = 60;
      window = "05:55-22:05"; days = weekdays; url = getcurrent "10-Q"; }
    { name = "edgar-10k"; source = "sec"; kind = "edgar_getcurrent"; every = 60;
      window = "05:55-22:05"; days = weekdays; url = getcurrent "10-K"; }
  ];

  # The spec format capture-b-poll parses (Capture_b_poll.target_of_spec); the url goes last.
  spec = t: lib.concatStringsSep "," (
    [ "name=${t.name}" "kind=${t.kind}" "every=${toString t.every}" ]
    ++ lib.optional (t ? window) "window=${t.window}"
    ++ lib.optional (t ? days) "days=${t.days}"
    ++ lib.optional (t ? lookback) "lookback=${toString t.lookback}"
    ++ [ "url=${t.url}" ]);

  covered = t:
    let
      parts = match "https://([a-z0-9.-]+)(/[^?#[:space:]]*)([?][^#[:space:]]*)?" t.url;
      host = elemAt parts 0;
      path = elemAt parts 1;
    in
    parts != null && any (c: c.host == host || c.host == host + path
      || (lib.hasSuffix "/" c.host && lib.hasPrefix c.host (host + path)))
      (registry.${t.source}.terms or [ ]);

  uncertified = map (t: t.name) (filter (t: !covered t) targets);

  claim = { name = "capture-b"; path = "data/capture_b"; };
  draft = {
    kind = "StatefulSet";
    # The keys file supplies SEC_USER_AGENT, sent only to www.sec.gov; other hosts get a generic agent.
    command = [ "capture-b-poll" "run" "--dir" claim.path "--keys" ".keys.env" ]
      ++ lib.concatMap (t: [ "--target" (spec t) ]) targets;
    volumes = [ { name = claim.name; readOnly = false; } ];
    size = { cpu = "100m"; request = "256Mi"; limit = "1Gi"; };
    # SIGTERM lets the request in flight finish and its receipt land; a request times out after 60 s.
    grace = 120;
    keys = true;
  };
in
{
  inherit targets uncertified claim draft;
  specs = map spec targets;
  workload =
    if uncertified == [ ] then draft
    else throw "capture-b: no source certificate in venue/sources.toml for ${lib.concatStringsSep ", " uncertified}";
}
