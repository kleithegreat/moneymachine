(* Synthetic 13F worlds for the Wave 23 red team, all with no information to find: see
   wiki/systems/red-team-w23.md. Every CIK, CUSIP, issuer and accession is invented. *)

module T = Thirteenf
module P = Thirteenf_pairs
module R = Thirteenf_reconcile

let et date h m s = Result.get_ok (T.utc_of_eastern date h m s)
let pe = "2025-03-31"
let prior_pe = "2024-12-31"

(* Accessions are derived, so one seed gives one world. *)
let sub ~cik ~period ~fd ~k at =
  { T.accession = Printf.sprintf "%010d-25-%06d" cik k
  ; cik = Printf.sprintf "%010d" cik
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

(* One filer: prior known in February, current on April [day] at [secs] after 09:00 ET.
   [ps]: (cusip, prior shares, current shares). *)
let mgr ~cik ~day ?(secs = 3600) ps =
  let date = Printf.sprintf "2025-04-%02d" day in
  let p = sub ~cik ~period:prior_pe ~fd:"2025-02-10" ~k:1 (et "2025-02-10" 10 0 0) in
  let c = sub ~cik ~period:pe ~fd:date ~k:2 (et date 9 0 0 + secs) in
  let rows s pick = List.map (fun x -> row s (pick x)) ps in
  { R.cik = Printf.sprintf "%010d" cik
  ; prior = [ p, rows p (fun (c, a, _) -> c, string_of_int a) ]
  ; current = [ c, rows c (fun (c, _, b) -> c, string_of_int b) ]
  }
;;

let filler ?(k = 20) ?(cur = 1000) cik =
  List.init k (fun i -> Printf.sprintf "F%04d%03d" cik i, 1000, cur)
;;

(* The screen as the registration describes it, wherever it speaks. *)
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

let input ?family_at ?family_changes ~issuers managers =
  { R.period_end = pe; managers; issuers; family_at; family_changes }
;;

(* ---- Null worlds ---- *)

type world =
  { filers : int
  ; universe : int (** issuers *)
  ; held : int (** positions per filer *)
  ; group : int
    (** filers per affiliate group, all holding the same issuers; 1 means independent *)
  ; copy : float (** chance a member's trade copies its group's *)
  ; flow : float
    (** half-width of the filer-wide share change (subscriptions and redemptions), as a
      fraction; it moves every position together *)
  ; seed : int
  }

let cusip j = Printf.sprintf "U%07d" j

(* Every filer (or group) trades each issuer up 25%, down 25% or not at all with equal
   chances, independently of every other group, so nothing disclosed predicts anything
   still undisclosed by an independent filer. *)
let world w =
  let st = Random.State.make [| w.seed; 23_013 |] in
  let dirs () = Array.init w.universe (fun _ -> Random.State.int st 3 - 1) in
  let group = ref (dirs ()) in
  let draw () =
    let perm = Array.init w.universe Fun.id in
    for k = 0 to w.held - 1 do
      let j = k + Random.State.int st (w.universe - k) in
      let t = perm.(k) in
      perm.(k) <- perm.(j);
      perm.(j) <- t
    done;
    perm
  in
  let perm = ref [||] in
  let managers =
    List.init w.filers (fun i ->
      if i mod w.group = 0
      then (
        group := dirs ();
        perm := draw ());
      let own = dirs () in
      let perm = !perm in
      let drift = 1. +. (w.flow *. (Random.State.float st 2. -. 1.)) in
      let ps =
        List.init w.held (fun k ->
          let j = perm.(k) in
          let d =
            if w.group > 1 && Random.State.float st 1. < w.copy
            then !group.(j)
            else own.(j)
          in
          cusip j, 100_000, int_of_float (100_000. *. (drift +. (0.25 *. float_of_int d))))
      in
      let day = 2 + Random.State.int st 28 in
      mgr ~cik:(i + 1) ~day ~secs:(Random.State.int st 25_000) ps)
  in
  let issuers = List.init w.universe (fun j -> cusip j, Printf.sprintf "ISS%05d" j) in
  managers, issuers
;;

type links =
  | At_start (** every affiliate link known before the first filing *)
  | At_own_filing
  (** a filer's link is disclosed in its own current filing, so an affiliate that has not
      filed yet still looks like a separate family, as {!Thirteenf_family} would answer *)

(* The group label of each filer once its link is known, its own CIK before. *)
let lookup w links managers =
  let tbl = Hashtbl.create w.filers in
  List.iteri
    (fun i (m : R.manager) ->
       let at =
         match m.current with
         | (s, _) :: _ -> s.T.availability.hi
         | [] -> assert false
       in
       Hashtbl.replace tbl m.cik (Printf.sprintf "G%05d" (i / w.group), at))
    managers;
  fun ~known_at cik ->
    let g, at = Hashtbl.find tbl cik in
    P.Family (if links = At_start || at <= known_at then g else cik)
;;

type score =
  { events : int
  ; decided : int
  ; a : P.tally
  ; b : P.tally
  }

let score (s : R.step) =
  List.fold_left
    (fun acc (x : P.stratum) ->
       let add (p : P.tally) (q : P.tally) =
         { P.correct = p.correct + q.correct
         ; wrong = p.wrong + q.wrong
         ; abstain = p.abstain + q.abstain
         }
       in
       { events = acc.events + x.events
       ; decided = acc.decided + x.positive + x.negative
       ; a = add acc.a x.a
       ; b = add acc.b x.b
       })
    { events = 0
    ; decided = 0
    ; a = { P.correct = 0; wrong = 0; abstain = 0 }
    ; b = { P.correct = 0; wrong = 0; abstain = 0 }
    }
    s.report.strata
;;

let sum l =
  List.fold_left
    (fun a s ->
       let add (p : P.tally) (q : P.tally) =
         { P.correct = p.correct + q.correct
         ; wrong = p.wrong + q.wrong
         ; abstain = p.abstain + q.abstain
         }
       in
       { events = a.events + s.events
       ; decided = a.decided + s.decided
       ; a = add a.a s.a
       ; b = add a.b s.b
       })
    (List.hd l)
    (List.tl l)
;;

(* Accuracy in percent, an abstention earning [credit]. *)
let acc ~credit s (t : P.tally) =
  100.
  *. (float_of_int t.correct +. (credit *. float_of_int t.abstain))
  /. float_of_int s.decided
;;

(* About the size of one registered window: 1,500 issuers, 1,240 decided decisions. *)
let standard =
  { filers = 900; universe = 1500; held = 60; group = 1; copy = 0.; flow = 0.; seed = 0 }
;;

(* The screen on one world. Without [links] every CIK is its own family. *)
let run ?links w =
  let managers, issuers = world w in
  match links with
  | None -> score (R.run (input ~issuers managers) base)
  | Some l ->
    score
      (R.run
         (input ~family_at:(lookup w l managers) ~issuers managers)
         { base with families = R.Supplied_families })
;;
