(* Thirteenf_reconcile (PR32) under generated synthetic holdings: invented CIKs, CUSIPs and share counts, filed in
   early 2025. The screen reads each manager's share ratios, so the order of managers, rows and issuer mappings
   and a common rescaling of one manager's shares must leave every count unchanged; waterfall steps must equal
   separate runs; edge share counts inside Thirteenf's grammar must not crash it. *)

open Adv13f
module T = Thirteenf
module P = Thirteenf_pairs
module R = Thirteenf_reconcile

let et date h = Result.get_ok (T.utc_of_eastern date h 0 0)
let acc_n = ref 0

let sub ~cik ~period ~fd at =
  incr acc_n;
  { T.accession = Printf.sprintf "0009999999-25-%06d" !acc_n
  ; cik
  ; submission_type = "13F-HR"
  ; period
  ; filing_date = fd
  ; report_type = T.Holdings_report
  ; amendment = T.Original
  ; file_number = ""
  ; crd = ""
  ; availability = { T.basis = T.Local_receipt; lo = at; hi = at }
  ; edgar_accepted = None
  ; local_received = Some at
  ; s_flags = []
  }
;;

let row s (cusip, shares) =
  { T.sub = s
  ; line = 0
  ; row_sk = ""
  ; issuer = "SYNTHETIC"
  ; class_title = "COM"
  ; cusip
  ; figi = ""
  ; shares
  ; principal = false
  ; put_call = T.No_option
  ; discretion = T.Sole
  ; other_managers_raw = ""
  ; other_managers = Some []
  ; flags = []
  }
;;

let mapped = [ "XXXXXXXX1"; "YYYYYYYY2"; "ZZZZZZZZ3"; "WWWWWWWW4" ]
let issuers = List.mapi (fun i c -> c, Printf.sprintf "ISS-%d" i) mapped

(* A position held in both quarters: CUSIP, prior shares, current shares. *)
type pos = string * string * string

let manager ~cik ~day (ps : pos list) =
  let c = Printf.sprintf "%010d" cik in
  let prior = sub ~cik:c ~period:"2024-12-31" ~fd:"2025-02-10" (et "2025-02-10" 10) in
  let date = Printf.sprintf "2025-04-%02d" day in
  let cur = sub ~cik:c ~period:"2025-03-31" ~fd:date (et date 10) in
  { R.cik = c
  ; prior = [ prior, List.map (fun (u, p, _) -> row prior (u, p)) ps ]
  ; current = [ cur, List.map (fun (u, _, n) -> row cur (u, n)) ps ]
  }
;;

type spec =
  { cik : int
  ; day : int
  ; ps : pos list
  }

let gen st =
  let n = 6 + Random.State.int st 25 in
  List.init n (fun i ->
    let cik = i + 1 in
    let filler = 20 + Random.State.int st 10 in
    let base = 100 + Random.State.int st 100_000 in
    let move () =
      (* Most fillers sit near the manager's median ratio; mapped positions move more widely. *)
      string_of_int (base * (90 + Random.State.int st 21) / 100)
    in
    let fill =
      List.init filler (fun k ->
        Printf.sprintf "F%04d%03dQ" cik k, string_of_int base, move ())
    in
    let own =
      List.filter_map
        (fun u ->
           if Random.State.int st 4 = 0
           then None
           else (
             let p = 100 + Random.State.int st 100_000 in
             Some
               ( u
               , string_of_int p
               , string_of_int (p * (50 + Random.State.int st 101) / 100) )))
        mapped
    in
    { cik; day = 1 + Random.State.int st 28; ps = fill @ own })
;;

let to_input specs =
  { R.period_end = "2025-03-31"
  ; managers = List.map (fun s -> manager ~cik:s.cik ~day:s.day s.ps) specs
  ; issuers
  ; family_at = None
  ; family_changes = None
  }
;;

let base =
  { R.share_class = R.Sh_no_option
  ; row_filter = R.Sole_blank_other
  ; row_count_basis = R.Qualifying_cusips
  ; duplicate_rows = R.Sum_as_filed
  ; original_choice = R.Certain_order
  ; prior_baseline = R.Prior_original
  ; prior_rows = R.Any_prior_rows
  ; entries_exits = R.Continuing_only
  ; even_median = R.Mean_of_middle
  ; change_rule = R.Excess_over_median
  ; boundary = R.Strict
  ; below_threshold = R.Omitted
  ; clock = P.Known_at
  ; outcome_window = R.Elapsed_seconds
  ; families = R.Cik_is_family
  ; tie_credit = R.Tie_wrong
  }
;;

(* What a run computed, without the convention bookkeeping that differs between run and waterfall. *)
let result (s : R.step) =
  ( s.screen
  , s.pairs_exclusions
  , s.before_window
  , s.no_crossing
  , s.report
  , s.events
  , s.scores )
;;

(* Decision fields only: events also name accessions, which are drawn fresh for each input built. *)
let erase (s : R.step) =
  ( s.screen
  , s.report
  , List.map
      (fun (ev : P.event) -> ev.issuer, ev.decided_at, ev.side, ev.breadth, ev.outcome)
      s.events
  , s.scores )
;;

let invariance () =
  let st = rng "invariance" in
  let events = ref 0
  and eligible = ref 0 in
  for w = 1 to 120 do
    let specs = gen st in
    let r = erase (R.run (to_input specs) base) in
    let s = R.run (to_input specs) base in
    events := !events + List.length s.events;
    eligible := !eligible + s.screen.eligible;
    let name x = Printf.sprintf "world %d: %s" w x in
    check
      (name "manager order changes nothing")
      (erase (R.run (to_input (shuffle st specs)) base) = r);
    check
      (name "row order changes nothing")
      (erase
         (R.run
            (to_input (List.map (fun s -> { s with ps = shuffle st s.ps }) specs))
            base)
       = r);
    check
      (name "issuer mapping order changes nothing")
      (erase (R.run { (to_input specs) with issuers = shuffle st issuers } base) = r);
    let k = Random.State.int st (List.length specs) in
    let scaled f =
      List.mapi (fun i s -> if i = k then { s with ps = List.map f s.ps } else s) specs
    in
    check
      (name "ten times one manager's shares changes nothing")
      (erase (R.run (to_input (scaled (fun (u, p, n) -> u, p ^ "0", n ^ "0"))) base) = r);
    check
      (name "trailing decimal zeros and leading zeros change nothing")
      (erase (R.run (to_input (scaled (fun (u, p, n) -> u, "000" ^ p, n ^ ".000"))) base)
       = r);
    let raw = { base with change_rule = R.Ratio_to_median; boundary = R.Inclusive } in
    check
      (name "rescaling holds under another change rule")
      (erase (R.run (to_input (scaled (fun (u, p, n) -> u, p ^ "00", n ^ "00"))) raw)
       = erase (R.run (to_input specs) raw))
  done;
  info "120 worlds: %d eligible managers, %d decisions" !eligible !events
;;

(* Each waterfall step is the run of its own convention. *)
let waterfall () =
  let st = rng "waterfall" in
  let targets =
    [ { base with entries_exits = R.Entries_exits; even_median = R.Lower_middle }
    ; { base with
        row_filter = R.Any_discretion
      ; below_threshold = R.Zero_vote
      ; tie_credit = R.Tie_half
      }
    ; { base with
        clock = P.Filing_day
      ; change_rule = R.Ratio_to_median
      ; boundary = R.Inclusive
      }
    ; { base with row_count_basis = R.All_filed_rows; prior_baseline = R.Prior_as_known }
    ]
  in
  let bad = ref 0
  and steps = ref 0 in
  for _ = 1 to 25 do
    let i = to_input (gen st) in
    List.iter
      (fun target ->
         let path = R.path base target in
         let ws = R.waterfall i path in
         List.iter
           (fun (s : R.step) ->
              incr steps;
              if result s <> result (R.run i s.convention) then incr bad)
           ws;
         if List.length ws <> List.length path then incr bad)
      targets
  done;
  check
    (Printf.sprintf "waterfall steps equal separate runs (%d of %d differ)" !bad !steps)
    (!bad = 0)
;;

(* Share counts Thirteenf accepts as decimals but a ratio screen may stumble on. *)
let edges () =
  let st = rng "edges" in
  let ok_exn = function
    | Invalid_argument _ | T.Fatal _ -> true
    | _ -> false
  in
  let values =
    [ "0"
    ; "0.0"
    ; "000"
    ; "0.000000001"
    ; String.make 60 '9'
    ; "1" ^ String.make 40 '0' ^ ".5"
    ; "1"
    ]
  in
  let crashed = ref [] in
  List.iter
    (fun (which, v) ->
       let specs = gen st in
       let specs =
         List.map
           (fun s ->
              { s with
                ps =
                  List.map
                    (fun (u, p, n) ->
                       if List.mem u mapped
                       then
                         if which = `Prior
                         then u, v, n
                         else if which = `Current
                         then u, p, v
                         else u, v, v
                       else u, p, n)
                    s.ps
              })
           specs
       in
       List.iter
         (fun c ->
            if not (raises_only ok_exn (fun () -> R.run (to_input specs) c))
            then
              crashed
              := Printf.sprintf
                   "%s=%S"
                   (match which with
                    | `Prior -> "prior"
                    | `Current -> "current"
                    | `Both -> "both")
                   v
                 :: !crashed)
         [ base
         ; { base with change_rule = R.Ratio_to_median }
         ; { base with entries_exits = R.Entries_exits }
         ])
    (List.concat_map (fun v -> [ `Prior, v; `Current, v; `Both, v ]) values);
  check
    (Printf.sprintf
       "edge share counts raise only Invalid_argument or Fatal (crashed: %s)"
       (String.concat ", " (List.sort_uniq compare !crashed)))
    (!crashed = [])
;;

let () =
  invariance ();
  waterfall ();
  edges ();
  finish "adv_13f_reconcile"
;;
