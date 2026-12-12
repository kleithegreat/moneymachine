# The live workloads' boundaries (CLUSTER.md), closed-world, in pure Nix: a port of ops/check-workloads.sh. Takes an attrset of
# parsed manifests keyed by workload name (one per `<name>.json`) and returns true only if exactly the six workloads are present
# and each equals its allowed form; otherwise throws, one line per violation, each prefixed with the offending workload's name.
# A field is fixed (the manifest, less its free fields, equals the form below) or free (type checked: image digest, command,
# resources, workingDir, schedule, successfulJobsHistoryLimit, the grace period, volumes and mounts), and a mount is judged by the
# claim its volume resolves to, never by a name. The form and the claims table are the plan's, not read from ops/workloads.nix.
{ lib }:
manifests:
let
  inherit (builtins) isAttrs isList isString isInt isFloat isBool toJSON attrNames length elemAt head filter concatMap match elem;

  names = [ "sources" "datalayer" "ws" "vault" "mirror" "mirror-verify" ];

  recording = { hl = false; sources = false; datalayer = false; thesis = false; agent = false; };
  # claims each workload may mount; true where it may mount the claim writable
  table = {
    sources = { sources = true; };
    datalayer = { datalayer = true; };
    ws = { ws = true; };
    vault = { ws = true; };
    mirror = recording // { thesis = true; agent = true; mirror = true; };
    "mirror-verify" = recording // { mirror = false; };
  };

  emptyDir = n: { name = n; emptyDir = { sizeLimit = "2Gi"; }; };
  keysVolume = { name = "keys"; secret = { secretName = "datalayer-keys"; }; };
  keysMount = { name = "keys"; mountPath = "/app/repo/.keys.env"; subPath = ".keys.env"; readOnly = true; };
  imageRe = "git\\.home\\.lab/admin/moneymachine@sha256:[0-9a-f]+";

  # JSON helpers with jq's semantics where the original relies on them
  isNumber = v: isInt v || isFloat v;
  truthy = v: v != null && v != false;
  str = v: if isString v then v else toJSON v; # jq string interpolation / tostring
  typeOf = v:
    if v == null then "null"
    else if isBool v then "boolean"
    else if isNumber v then "number"
    else if isString v then "string"
    else if isList v then "array"
    else if isAttrs v then "object"
    else "other";
  isType = v: t: what: if typeOf v == t then [ ] else [ "${what} must be a ${t}" ];

  # getpath that yields null for a missing key, an index out of range or a step through the wrong type
  get = v: k:
    if isAttrs v && isString k then v.${k} or null
    else if isList v && isInt k && k >= 0 && k < length v then elemAt v k
    else null;
  getPath = v: path: builtins.foldl' get v path;

  # delpaths of one path; a path that does not resolve leaves the value as it is (the form comparison then catches it)
  delPath = v: path:
    let k = head path; rest = builtins.tail path; in
    if rest == [ ] then
      (if isAttrs v && isString k then removeAttrs v [ k ] else v)
    else if isAttrs v && isString k && v ? ${k} then v // { ${k} = delPath v.${k} rest; }
    else if isList v && isInt k && k >= 0 && k < length v then lib.imap0 (i: x: if i == k then delPath x rest else x) v
    else v;

  # paths to scalar leaves, excluding the root (as jq's `paths`)
  leaves = v:
    if isAttrs v then concatMap (k: map (p: [ k ] ++ p) (leaves v.${k})) (attrNames v)
    else if isList v then builtins.concatLists (lib.imap0 (i: x: map (p: [ i ] ++ p) (leaves x)) v)
    else [ [ ] ];
  leavesTop = v: if isAttrs v || isList v then leaves v else [ ];
  pathStr = lib.concatMapStringsSep "." (s: if isInt s then toString s else s);

  same = got: want: what:
    if got == want then [ ] else
    let
      ps = lib.unique (leavesTop got ++ leavesTop want);
      d = concatMap
        (p:
          let g = getPath got p; w = getPath want p; in
          if g == w then [ ] else [ "${what} ${pathStr p} is ${toJSON g}, want ${toJSON w}" ])
        ps;
    in
    if d == [ ] then [ "${what} is not its allowed form" ] else d;

  check = name: m:
    if !isAttrs m then [ "manifest is not a JSON object" ] else
    let
      kind = m.kind or null;
      pp =
        if kind == "StatefulSet" then [ "spec" "template" "spec" ]
        else if kind == "CronJob" then [ "spec" "jobTemplate" "spec" "template" "spec" ]
        else null;
    in
    if kind != (if elem name [ "mirror" "mirror-verify" "vault" ] then "CronJob" else "StatefulSet")
    then [ "unexpected controller kind ${toJSON kind}" ] else
    let
      p = getPath m pp;
      cron = length pp > 3;
      mv = name == "mirror-verify";
      labels = { app = name; };
      csRaw = get p "containers";
      volsRaw = get p "volumes";
      cs = if isList csRaw then csRaw else [ ];
      vols = if isList volsRaw then volsRaw else [ ];

      pod = {
        serviceAccountName = "live";
        automountServiceAccountToken = false;
        enableServiceLinks = false;
        priorityClassName = "moneymachine-live";
        nodeSelector = { "kubernetes.io/hostname" = "prodesk7"; };
        securityContext = {
          runAsUser = 1000;
          runAsGroup = 100;
          fsGroup = 100;
          runAsNonRoot = true;
          seccompProfile = { type = "RuntimeDefault"; };
          appArmorProfile = { type = "RuntimeDefault"; };
        };
        containers = [{
          inherit name;
          securityContext = {
            allowPrivilegeEscalation = false;
            readOnlyRootFilesystem = true;
            capabilities = { drop = [ "ALL" ]; };
          };
        }];
      } // lib.optionalAttrs cron { restartPolicy = "Never"; };
      template = { metadata = { inherit labels; }; spec = pod; };
      form =
        if cron then {
          apiVersion = "batch/v1";
          kind = "CronJob";
          metadata = { inherit name labels; };
          spec = { concurrencyPolicy = "Forbid"; jobTemplate = { spec = { backoffLimit = 0; inherit template; }; }; };
        } else {
          apiVersion = "apps/v1";
          kind = "StatefulSet";
          metadata = { inherit name labels; };
          spec = { replicas = 1; serviceName = name; selector = { matchLabels = labels; }; inherit template; };
        };

      free =
        [ (pp ++ [ "volumes" ]) (pp ++ [ "terminationGracePeriodSeconds" ]) ]
        ++ map (k: pp ++ [ "containers" 0 k ]) [ "image" "command" "resources" "workingDir" "volumeMounts" ]
        ++ lib.optionals cron [ [ "spec" "schedule" ] [ "spec" "successfulJobsHistoryLimit" ] ]
        ++ lib.optionals mv [ (pp ++ [ "activeDeadlineSeconds" ]) [ "spec" "jobTemplate" "spec" "activeDeadlineSeconds" ] ];

      formViolations = same (builtins.foldl' delPath m free) form "manifest";

      containerViolations = concatMap
        (c:
          isType (get c "workingDir") "string" "workingDir"
          ++ isType (get c "command") "array" "command"
          ++ isType (get c "resources") "object" "resources"
          ++ (let img = get c "image"; in
            if isString img && match imageRe img != null then [ ]
            else [ "image ${toJSON img} is not the registry's by digest" ])
          ++ isType (get c "volumeMounts") "array" "volumeMounts")
        cs;

      cronViolations = lib.optionals cron (
        isType (getPath m [ "spec" "schedule" ]) "string" "schedule"
        ++ isType (getPath m [ "spec" "successfulJobsHistoryLimit" ]) "number" "successfulJobsHistoryLimit"
      );

      grace = get p "terminationGracePeriodSeconds";
      graceViolations = isType grace "number" "terminationGracePeriodSeconds";

      volumesShape = isType volsRaw "array" "volumes";

      volNames = map (v: get v "name") vols;
      dupViolations = map (n: "volume ${str n} is defined twice")
        (lib.unique (filter (n: lib.count (x: x == n) volNames > 1) volNames));

      volViolations = concatMap
        (v:
          if !isAttrs v then [ "volume entry ${toJSON v} is not an object" ] else
          let vn = v.name or null; pvc = v.persistentVolumeClaim or null; in
          if !isString vn || vn == "" then [ "volume needs a name" ]
          else if truthy pvc then
            same v { name = vn; persistentVolumeClaim = { claimName = get pvc "claimName"; }; } "claim volume ${str vn}"
            ++ (let claim = str (get pvc "claimName"); in
              if builtins.hasAttr claim table.${name} then [ ] else [ "claim ${claim} is not one ${name} may mount" ])
          else if name == "datalayer" && vn == "keys" then same v keysVolume "volume keys"
          else if vn == "tmp" || vn == "scratch" then same v (emptyDir vn) "volume ${vn}"
          else [ "volume ${str vn} is not a claim, an emptyDir or the datalayer's keys" ])
        vols;

      mounts = concatMap (c: let vm = get c "volumeMounts"; in if isList vm then vm else [ ]) cs;
      findVol = n: let hits = filter (v: get v "name" == n) vols; in if hits == [ ] then null else head hits;
      mountViolations = concatMap
        (mt:
          if !isAttrs mt then [ "mount entry ${toJSON mt} is not an object" ] else
          let
            mn = mt.name or null;
            what = "mount ${str mn}";
            ro = mt.readOnly or null;
            v = findVol mn;
            pvc = get v "persistentVolumeClaim";
          in
          if v == null then [ "${what} names no volume" ]
          else if mt ? readOnly && !isBool ro then [ "${what} readOnly must be boolean" ]
          else if truthy pvc then
            same mt ({ name = mn; mountPath = mt.mountPath or null; } // lib.optionalAttrs (ro != null) { readOnly = ro; }) what
            ++ isType (mt.mountPath or null) "string" "${what} mountPath"
            ++ (let claim = str (get pvc "claimName"); in
              if ro == true || (table.${name}.${claim} or null) == true then [ ]
              else [ "claim ${claim} is mounted writable (as ${str mn})" ])
          else if truthy (get v "secret") then same mt keysMount what
          else same mt { name = mn; mountPath = "/${str mn}"; } what)
        mounts;

      invalidDeadline = d: d != null && (!isInt d || d < 1200);
      mvViolations = lib.optionals mv (
        lib.optional (isNumber grace && grace < 600) "grace period under 600 s"
        ++ map (d: "activeDeadlineSeconds ${str d} must be an integer >= 1200")
          (filter invalidDeadline [ (get p "activeDeadlineSeconds") (getPath m [ "spec" "jobTemplate" "spec" "activeDeadlineSeconds" ]) ])
      );
    in
    formViolations ++ containerViolations ++ cronViolations ++ graceViolations ++ volumesShape
    ++ dupViolations ++ volViolations ++ mountViolations ++ mvViolations;

  unexpected = map (n: "${n}: not a workload (expected exactly ${lib.concatStringsSep ", " names})")
    (filter (n: !(elem n names)) (attrNames manifests));
  found = concatMap
    (n:
      if manifests ? ${n} then map (v: "${n}: ${v}") (check n manifests.${n})
      else [ "${n}: no manifest" ])
    names;
  violations = unexpected ++ found;
in
if !isAttrs manifests then throw "validate-workloads: expected an attrset of parsed manifests keyed by workload name"
else if violations == [ ] then true
else throw ("validate-workloads: workload boundaries violated:\n" + lib.concatStringsSep "\n" violations)
