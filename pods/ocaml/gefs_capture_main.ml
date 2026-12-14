(* gefs-capture: GEFS TMAX capture with client receipt logging.
   Offline only: [simulate] drives the synthetic S3 server; there is no live
   transport until Study D is reopened. *)

open Gefs_capture

let usage =
  {|gefs-capture: GEFS TMAX byte-range capture with client receipt-time logging

  gefs-capture plan --date YYYYMMDD [--cycle 12] [--members all|N|gec00,gep01] [--fhours 24,30,36,42]
      Print the .idx and GRIB2 URLs a capture would poll. No network.
  gefs-capture simulate --out DIR [--date 20261015] [--members ...] [--fhours ...]
                        [--server-skew-ms N] [--deadline-utc HH:MM]
      Capture from the synthetic S3 server into DIR (CAS + receipts.jsonl).
  gefs-capture verify --root DIR
      Re-check the ledger's hash chain, CAS blobs, slices and receipt claims.
  gefs-capture manifest --root DIR --date YYYYMMDD --member gec00 [--cycle 12] [--lock-utc EPOCH_S]
      Build the 06Z-06Z TMAX window manifest from captured receipts.

Live capture is not implemented: it needs Study D reopened and a recording
host approved. Cycles touching [2026-11-01, 2027-01-31) are refused.
|}
;;

let die fmt =
  Printf.ksprintf
    (fun s ->
       prerr_endline ("gefs-capture: " ^ s);
       exit 2)
    fmt
;;

let ok_or_die = function
  | Ok v -> v
  | Error e -> die "%s" e
;;

let rec flags acc = function
  | [] -> List.rev acc
  | k :: v :: rest when String.length k > 2 && String.sub k 0 2 = "--" ->
    flags ((k, v) :: acc) rest
  | k :: _ -> die "unexpected argument %S\n%s" k usage
;;

let flag fl k = List.assoc_opt k fl
let flag_or fl k d = Option.value (flag fl k) ~default:d

let int_flag fl k d =
  match flag fl k with
  | None -> d
  | Some v ->
    (match int_of_string_opt v with
     | Some n -> n
     | None -> die "%s expects an integer, got %S" k v)
;;

let members_of = function
  | "all" -> all_members
  | s ->
    (match int_of_string_opt s with
     | Some n when n >= 1 && n <= 31 -> List.filteri (fun i _ -> i < n) all_members
     | Some _ -> die "--members N must be 1..31"
     | None ->
       let ms = String.split_on_char ',' s in
       List.iter
         (fun m -> if not (List.mem m all_members) then die "unknown member %S" m)
         ms;
       ms)
;;

let fhours_of s =
  let hs =
    List.map
      (fun h ->
         match int_of_string_opt h with
         | Some n when List.mem n Gefs_idx.required_fhours -> n
         | _ -> die "--fhours: %S is not one of 24,30,36,42" h)
      (String.split_on_char ',' s)
  in
  if hs = [] then die "--fhours is empty" else hs
;;

let cycle_of fl ~default_date =
  let date = flag_or fl "--date" default_date in
  let cycle = ok_or_die (parse_cycle ~date ~hour:(int_flag fl "--cycle" 12)) in
  cycle
;;

let print_summary (s : verify_summary) =
  Printf.printf
    "ledger OK: %d records (%d captured, %d failed, %d clock-flagged)\n"
    s.records
    s.captured
    s.failed
    s.clock_flagged
;;

let () =
  match Array.to_list Sys.argv with
  | _ :: ("-h" | "--help" | "help") :: _ | [ _ ] -> print_string usage
  | _ :: "plan" :: rest ->
    let fl = flags [] rest in
    if flag fl "--date" = None then die "plan needs --date";
    let cycle = cycle_of fl ~default_date:"" in
    let fhours = fhours_of (flag_or fl "--fhours" "24,30,36,42") in
    ok_or_die (check_unprotected ~cycle ~max_fhour:(List.fold_left max 0 fhours));
    List.iter
      (fun t ->
         Printf.printf "%s%s\n%s%s\n" bucket_url (idx_key t) bucket_url (grib_key t))
      (plan ~cycle ~members:(members_of (flag_or fl "--members" "all")) ~fhours)
  | _ :: "simulate" :: rest ->
    let fl = flags [] rest in
    let root =
      match flag fl "--out" with
      | Some r -> r
      | None -> die "simulate needs --out"
    in
    let cycle = cycle_of fl ~default_date:"20261015" in
    let members = members_of (flag_or fl "--members" "all") in
    let fhours = fhours_of (flag_or fl "--fhours" "24,30,36,42") in
    ok_or_die (check_unprotected ~cycle ~max_fhour:(List.fold_left max 0 fhours));
    let day0 = cycle_start_ms { cycle with hour = 0 } in
    let start_ms = cycle_start_ms cycle + (((3 * 3600) + (50 * 60)) * 1000) in
    let deadline_ms =
      match flag fl "--deadline-utc" with
      | None -> day0 + (22 * 3_600_000)
      | Some hm ->
        (match String.split_on_char ':' hm with
         | [ h; m ] ->
           (match digits ~width:2 h, digits ~width:2 m with
            | Some h, Some m when h < 24 && m < 60 -> day0 + (((h * 60) + m) * 60_000)
            | _ -> die "--deadline-utc expects HH:MM")
         | _ -> die "--deadline-utc expects HH:MM")
    in
    let server =
      Synthetic.make
        ~server_skew_ms:(int_flag fl "--server-skew-ms" 0)
        ~start_ms
        (synthetic_objects ~cycle ~members ~fhours)
        []
    in
    let receipts =
      ok_or_die
        (capture
           ~root
           ~transport:(Synthetic.transport server)
           ~run_id:(synthetic_run_id ~cycle ~members ~fhours ~start_ms)
           ~config:(default_config ~deadline_ms)
           (plan ~cycle ~members ~fhours))
    in
    let captured =
      List.filter
        (fun r ->
           match r.outcome with
           | Captured _ -> true
           | Failed _ -> false)
        receipts
    in
    Printf.printf
      "captured %d/%d targets into %s\n"
      (List.length captured)
      (List.length receipts)
      (ledger_path ~root);
    List.iter
      (fun r ->
         match r.outcome with
         | Captured c ->
           Printf.printf
             "  %s f%03d receipt=%s last_modified=%s lag=%dms polls=%d\n"
             r.target.member
             r.target.fhour
             (iso_of_ms c.client_receipt_ms)
             (iso_of_ms c.s3_last_modified_ms)
             (c.client_receipt_ms - c.s3_last_modified_ms)
             r.poll_attempts
         | Failed f ->
           Printf.printf "  %s f%03d FAILED: %s\n" r.target.member r.target.fhour f.reason)
      receipts
  | _ :: "verify" :: rest ->
    let fl = flags [] rest in
    let root =
      match flag fl "--root" with
      | Some r -> r
      | None -> die "verify needs --root"
    in
    print_summary
      (ok_or_die
         (verify ~root ~skew_tolerance_ms:(int_flag fl "--skew-tolerance-ms" 2_000)))
  | _ :: "manifest" :: rest ->
    let fl = flags [] rest in
    let root =
      match flag fl "--root" with
      | Some r -> r
      | None -> die "manifest needs --root"
    in
    if flag fl "--date" = None then die "manifest needs --date";
    let cycle = cycle_of fl ~default_date:"" in
    let member = flag_or fl "--member" "gec00" in
    let decision_lock_utc = int_flag fl "--lock-utc" (default_lock_utc cycle) in
    let m =
      ok_or_die
        (window_manifest
           ~root
           ~skew_tolerance_ms:(int_flag fl "--skew-tolerance-ms" 2_000)
           ~cycle
           ~member
           ~decision_lock_utc)
    in
    Printf.printf
      "%s %s lock=%s max_last_modified=%s max_receipt=%s margin=%ds\n"
      m.member_id
      (cycle_tag cycle)
      (iso_of_ms (m.decision_lock_utc * 1000))
      (iso_of_ms (m.max_s3_last_modified_utc * 1000))
      (iso_of_ms (m.max_client_receipt_utc * 1000))
      (m.decision_lock_utc - m.max_client_receipt_utc);
    List.iter
      (fun (sl : Gefs_idx.tmax_slice) ->
         Printf.printf
           "  f%03d %-20s Range: %s\n"
           sl.slice_fhour
           sl.slice_fcst_range
           sl.slice_http_range)
      m.slices
  | _ :: cmd :: _ -> die "unknown command %S\n%s" cmd usage
  | [] -> print_string usage
;;
