(* Deterministic synthetic workloads for the 13F scale audit (task 21E): invented CIKs, CUSIPs, issuers, accessions
   and facts. Every time lies in 2024-2025, before the protected window; nothing reads data/ or the network. Each
   generator takes a seed and a size and is a pure function of them (its own Random.State). *)

module T = Thirteenf
module P = Thirteenf_pairs
module F = Thirteenf_family
module R = Thirteenf_reconcile
module G = Thirteenf_gates

let et date h m = Result.get_ok (T.utc_of_eastern date h m 0)
let day = 86400
let date_of_utc t = String.sub (T.iso_of_utc t) 0 10
let cik n = Printf.sprintf "%010d" n
let rng seed n = Random.State.make [| 21; 0xE; seed; n |]

let shuffle seed l =
  let st = Random.State.make [| 0x5eed; seed |] in
  let a = Array.of_list l in
  for i = Array.length a - 1 downto 1 do
    let j = Random.State.int st (i + 1) in
    let x = a.(i) in
    a.(i) <- a.(j);
    a.(j) <- x
  done;
  Array.to_list a
;;

let digest_lines l = Digest.to_hex (Digest.string (String.concat "\n" l))
let json j = Yojson.Safe.to_string j

let sub ~acc ~cik:c ~period ~at ?(basis = T.Local_receipt) ?(amend = false) () =
  let lo, hi =
    match basis with
    | T.Filing_date_proxy -> at - (7 * day), at
    | T.Local_receipt | T.Edgar_acceptance -> at, at
  in
  { T.accession = Printf.sprintf "0009999999-25-%08d" acc
  ; cik = cik c
  ; submission_type = (if amend then "13F-HR/A" else "13F-HR")
  ; period
  ; filing_date = date_of_utc at
  ; report_type = T.Holdings_report
  ; amendment =
      (if amend then T.Amendment { number = Some 1; kind = T.Restatement } else T.Original)
  ; file_number = ""
  ; crd = ""
  ; availability = { T.basis; lo; hi }
  ; edgar_accepted = (if basis = T.Edgar_acceptance then Some at else None)
  ; local_received = (if basis = T.Local_receipt then Some at else None)
  ; s_flags = []
  }
;;

(* --- Thirteenf_pairs ----------------------------------------------------------------------------------- *)

let pairs_t0 = et "2025-04-01" 9 0

let pairs_config =
  { P.clock = P.Known_at
  ; threshold = 2
  ; decide_from = pairs_t0 - day
  ; decide_until = pairs_t0 + (42 * day)
  ; outcome_span = 7 * day
  }
;;

type pairs_input =
  { labels : (string * string) list (* time-free family labels, CIK -> label *)
  ; disclosures : P.disclosure list
  }

(* [managers] filers (CIKs [cik_base + m]), each one filing of [rows] rows on issuers drawn uniformly from
   [issuers], at a time uniform over 49 days from [pairs_t0] (a few land after the decision window). Mostly
   local-receipt points; some acceptance points, filing-date proxies and amendments; 2% unmapped rows. Families
   group three managers each; every 20th manager is unlabelled and every 50th has two labels. *)
let pairs_input ?(cik_base = 1_000_000) ?direction ~seed ~managers ~rows ~issuers () =
  let st = rng seed managers in
  let disclosures =
    List.concat
      (List.init managers (fun m ->
         let at = pairs_t0 + Random.State.int st (49 * day) in
         let r = Random.State.int st 100 in
         let basis =
           if r < 90
           then T.Local_receipt
           else if r < 95
           then T.Edgar_acceptance
           else T.Filing_date_proxy
         in
         let amend = Random.State.int st 100 < 3 in
         let s =
           sub ~acc:m ~cik:(cik_base + m) ~period:"2025-03-31" ~at ~basis ~amend ()
         in
         List.init rows (fun _ ->
           let i = Random.State.int st issuers in
           let issuer =
             if Random.State.int st 100 < 2
             then None
             else Some (Printf.sprintf "ISS-%07d" i)
           in
           let r = Random.State.int st 5 in
           let direction =
             match direction, r with
             | Some d, _ -> d
             | None, (0 | 1) -> P.Increase
             | None, (2 | 3) -> P.Decrease
             | None, _ -> P.Unchanged
           in
           { P.sub = s; cusip = Printf.sprintf "%08dX" i; issuer; direction })))
  in
  let groups = max 1 (managers / 3) in
  let labels =
    List.concat
      (List.init managers (fun m ->
         let c = cik (cik_base + m) in
         if m mod 20 = 7
         then []
         else if m mod 50 = 3
         then [ c, "FAM-A"; c, "FAM-B" ]
         else [ c, Printf.sprintf "FAM-%d" (m mod groups) ]))
  in
  { labels; disclosures }
;;

(* [family_changes] as for [Thirteenf_pairs.build]. The default snapshot never changes,
   so it gets [[]] (the fast path) unless [~slow:true] asks for the per-instant path, kept
   to compare digests and times. *)
let pairs_build ?(slow = false) ?families ?family_changes (i : pairs_input) =
  let families, family_changes =
    match families with
    | Some f -> f, family_changes
    | None ->
      ( P.families_known_since ~known_at:min_int i.labels
      , if slow then None else Some (Option.value family_changes ~default:[]) )
  in
  let family_changes = if slow then None else family_changes in
  P.build ?family_changes pairs_config ~families i.disclosures
;;

let built_lines (b : P.built) =
  List.map (fun e -> json (P.event_to_json e)) b.events
  @ ("--" :: List.map (fun x -> json (P.exclusion_to_json x)) b.exclusions)
  @ ("--" :: b.before_window)
  @ ("--" :: b.no_crossing)
;;

let exclusion_lines (b : P.built) =
  List.map (fun x -> json (P.exclusion_to_json x)) b.exclusions
;;

(* --- Thirteenf_family ---------------------------------------------------------------------------------- *)

let fam_t0 = 1735689600 (* 2025-01-01T00:00:00Z *)
let fam_query = fam_t0 + (270 * day)
let fam_cik_base = 2_000_000

let fact_known st =
  let k = fam_t0 + Random.State.int st (300 * day) in
  if Random.State.int st 10 = 0
  then { T.basis = T.Filing_date_proxy; lo = k - (5 * day); hi = k }
  else { T.basis = T.Local_receipt; lo = k; hi = k }
;;

(* [n] CIKs ([fam_cik_base + i]), each with a name and a file number; every fifth holds a CRD shared with the
   next fifth CIK; three of four link to one of their three predecessors (shared discretion, other manager by CIK
   or by file number, or a merger into the later CIK), so components stay small. About 4% of links are later
   ended and 2% retracted; one CIK in fifty states a separation from a far CIK. Known times spread over 300 days,
   a tenth proxy-dated, so a query at [fam_query] sees applied, possibly known and unknown facts. *)
let family_facts ~seed ~ciks:n =
  let st = rng seed n in
  let facts = ref [] in
  let id = ref 0 in
  let add ?(from = fam_t0 - (365 * day)) ?until relation =
    incr id;
    let f =
      { F.id = Printf.sprintf "f%08d" !id
      ; relation
      ; valid_from = from
      ; valid_until = until
      ; known = fact_known st
      ; source = "synthetic"
      }
    in
    facts := f :: !facts;
    f.id
  in
  let c i = cik (fam_cik_base + i) in
  for i = 0 to n - 1 do
    ignore (add (F.Name { cik = c i; name = Printf.sprintf "MANAGER %d" i }));
    ignore
      (add
         (F.Identifier
            { cik = c i; scheme = F.File_number; value = Printf.sprintf "028-%07d" i }));
    if i mod 5 = 0
    then
      ignore
        (add
           (F.Identifier
              { cik = c i; scheme = F.Crd; value = Printf.sprintf "%d" (i / 10) }));
    if i mod 4 <> 0
    then (
      let j = i - 1 - Random.State.int st (min i 3) in
      let link =
        match Random.State.int st 4 with
        | 0 -> F.Shared_discretion { a = c i; b = c j }
        | 1 -> F.Other_manager { filer = c i; other = F.Ref_cik (c j) }
        | 2 ->
          F.Other_manager
            { filer = c i; other = F.Ref_id (F.File_number, Printf.sprintf "028-%07d" j) }
        | _ -> F.Merger { absorbed = c j; successor = c i }
      in
      let l = add link in
      match Random.State.int st 50 with
      | 0 | 1 ->
        ignore (add (F.End { target = l; at = fam_t0 + Random.State.int st (200 * day) }))
      | 2 -> ignore (add (F.Retract { target = l }))
      | _ -> ());
    if i mod 50 = 25 && n > 2
    then (
      let j = (i + (n / 2)) mod n in
      if j <> i then ignore (add (F.Separate { a = c i; b = c j })))
  done;
  List.rev !facts
;;

let family_ciks n = List.init n (fun i -> cik (fam_cik_base + i))
let families_lines l = List.map (fun (c, f) -> c ^ "\t" ^ json (F.family_to_json f)) l

(* A chain of [n] shared-discretion links over [n + 1] CIKs and [n] separations from the chain's first CIK to each
   later one: every separation is contradicted, so each asks for a shortest path. *)
let separate_chain n =
  let k = fam_t0 + day in
  let known = { T.basis = T.Local_receipt; lo = k; hi = k } in
  let fact id relation =
    { F.id
    ; relation
    ; valid_from = fam_t0 - day
    ; valid_until = None
    ; known
    ; source = "synthetic"
    }
  in
  let c i = cik (fam_cik_base + i) in
  List.init n (fun i ->
    fact (Printf.sprintf "l%08d" i) (F.Shared_discretion { a = c i; b = c (i + 1) }))
  @ List.init n (fun i ->
    fact (Printf.sprintf "s%08d" i) (F.Separate { a = c 0; b = c (i + 1) }))
;;

(* [n] CIKs holding one CRD. *)
let shared_crd n =
  let k = fam_t0 + day in
  let known = { T.basis = T.Local_receipt; lo = k; hi = k } in
  List.init n (fun i ->
    { F.id = Printf.sprintf "c%08d" i
    ; relation =
        F.Identifier { cik = cik (fam_cik_base + i); scheme = F.Crd; value = "777" }
    ; valid_from = fam_t0 - day
    ; valid_until = None
    ; known
    ; source = "synthetic"
    })
;;

(* [n] portfolios of ten positions from 5,000 CUSIPs; one in ten copies the previous portfolio exactly and one in
   twenty copies its CUSIPs with other shares. Families (synthetic, assigned) group three CIKs. *)
let portfolios ~seed n =
  let st = rng seed n in
  let fresh () =
    List.init 10 (fun _ ->
      ( Printf.sprintf "%08dP" (Random.State.int st 5000)
      , string_of_int (1 + Random.State.int st 100000) ))
  in
  let prev = ref (fresh ()) in
  List.init n (fun i ->
    let p =
      match Random.State.int st 20 with
      | 0 | 1 -> !prev
      | 2 ->
        List.map (fun (c, _) -> c, string_of_int (1 + Random.State.int st 100000)) !prev
      | _ -> fresh ()
    in
    prev := p;
    cik (fam_cik_base + i), p)
;;

let synthetic_family c =
  let i = int_of_string c - fam_cik_base in
  let label = cik (fam_cik_base + (i / 3 * 3)) in
  F.Assigned { cik = c; label; members = [ c ]; evidence = []; possibly_known = [] }
;;

(* --- Thirteenf_reconcile ------------------------------------------------------------------------------- *)

let holding s (cusip, shares, disc) =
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
  ; discretion = disc
  ; other_managers_raw = ""
  ; other_managers = Some []
  ; flags = []
  }
;;

(* [managers] filers, each with [positions] distinct CUSIPs from a pool of [issuers]: a prior original early in
   February 2025 and a current original over 45 days from April 1 (a few after the decision window). One position
   in ten is new and one in ten closed; the rest move by -50% to +50%. One row in ten has shared discretion. 2% of
   the pool is unmapped. *)
let reconcile_input ~seed ~managers ~issuers ~positions =
  let st = rng seed managers in
  let positions = min positions issuers in
  let ms =
    List.init managers (fun m ->
      let c = 3_000_000 + m in
      let prior_at = et "2025-02-03" 9 0 + Random.State.int st (5 * day) in
      let cur_at = pairs_t0 + Random.State.int st (45 * day) in
      let ps = sub ~acc:(2 * m) ~cik:c ~period:"2024-12-31" ~at:prior_at () in
      let cs = sub ~acc:((2 * m) + 1) ~cik:c ~period:"2025-03-31" ~at:cur_at () in
      let picked = Hashtbl.create positions in
      let rec pick () =
        let i = Random.State.int st issuers in
        if Hashtbl.mem picked i
        then pick ()
        else (
          Hashtbl.replace picked i ();
          i)
      in
      let prior_rows, cur_rows =
        List.split
          (List.init positions (fun _ ->
             let cusip = Printf.sprintf "%08dR" (pick ()) in
             let disc = if Random.State.int st 10 = 0 then T.Defined else T.Sole in
             let p = 1000 + Random.State.int st 99000 in
             let q = p * (50 + Random.State.int st 101) / 100 in
             match Random.State.int st 10 with
             | 0 -> None, Some (cusip, string_of_int q, disc)
             | 1 -> Some (cusip, string_of_int p, disc), None
             | _ ->
               Some (cusip, string_of_int p, disc), Some (cusip, string_of_int q, disc)))
      in
      { R.cik = cik c
      ; prior = [ ps, List.map (holding ps) (List.filter_map Fun.id prior_rows) ]
      ; current = [ cs, List.map (holding cs) (List.filter_map Fun.id cur_rows) ]
      })
  in
  { R.period_end = "2025-03-31"
  ; managers = ms
  ; issuers =
      List.filter_map
        (fun i ->
           if i mod 50 = 49
           then None
           else Some (Printf.sprintf "%08dR" i, Printf.sprintf "ISS-%07d" i))
        (List.init issuers Fun.id)
  ; family_at = None
  ; family_changes = None
  }
;;

let reconcile_base =
  { R.share_class = R.Sh_no_option
  ; row_filter = R.Sole_blank_other
  ; row_count_basis = R.Qualifying_cusips
  ; duplicate_rows = R.Sum_as_filed
  ; original_choice = R.Certain_order
  ; prior_baseline = R.Prior_original
  ; prior_rows = R.Any_prior_rows
  ; entries_exits = R.Entries_exits
  ; even_median = R.Mean_of_middle
  ; change_rule = R.Excess_over_median
  ; boundary = R.Strict
  ; below_threshold = R.Zero_vote
  ; clock = P.Known_at
  ; outcome_window = R.Elapsed_seconds
  ; families = R.Cik_is_family
  ; tie_credit = R.Tie_wrong
  }
;;

(* Three dimensions away from [reconcile_base]: a four-step waterfall. *)
let reconcile_target =
  { reconcile_base with
    row_filter = R.Any_discretion
  ; even_median = R.Lower_middle
  ; boundary = R.Inclusive
  }
;;

let step_lines (s : R.step) = [ json (R.step_to_json s) ]

(* --- Thirteenf_gates ----------------------------------------------------------------------------------- *)

let gates_conventions =
  { G.decision_count = Some G.Count_decided
  ; tie_credit = Some G.Half_credit
  ; family_rank = Some G.By_attributed_decisions
  ; busiest_day = Some G.By_decision_count
  ; removal = Some G.Each_and_jointly
  ; survival = Some G.At_registered_margin
  }
;;

let no_votes = { P.up = 0; down = 0; zero = 0; split = 0 }

(* Two windows of [n / 2] events each: outcomes 40/40/15/5 positive/negative/zero/uncertain, one event in ten in
   the acceptance-time stratum, one to three families from a pool of [max 10 (n / 20)], filing days from 30
   labels; the structural arm is right more often than the baseline. *)
let gates_windows ~seed n =
  let st = rng seed n in
  let pool = max 10 (n / 20) in
  let window label k0 k =
    let rows =
      List.init k (fun j ->
        let i = k0 + j in
        let outcome =
          match Random.State.int st 20 with
          | x when x < 8 -> P.Positive
          | x when x < 16 -> P.Negative
          | x when x < 19 -> P.Zero
          | _ -> P.Uncertain
        in
        let nf = 1 + Random.State.int st 3 in
        let fams =
          List.sort_uniq
            compare
            (List.init nf (fun _ -> Printf.sprintf "FAM-%d" (Random.State.int st pool)))
        in
        let e : P.event =
          { issuer = Printf.sprintf "G-%08d" i
          ; decided_at = pairs_t0 + i
          ; side = P.Up
          ; timing =
              (if Random.State.int st 10 = 0
               then P.Acceptance_time
               else P.Received_known_at)
          ; breadth = { no_votes with up = 2 }
          ; rows = 2
          ; cusips = 1
          ; managers = 2
          ; outcome
          ; outcome_votes = no_votes
          ; e_flags = []
          ; families =
              List.map
                (fun l -> { P.f_label = l; f_ciks = []; f_rows = 1; f_vote = P.Vote_up })
                fams
          ; filing_day = Printf.sprintf "2025-04-%02d" (1 + Random.State.int st 30)
          }
        in
        let guess right =
          let r = Random.State.int st 100 in
          if r < 5
          then P.Abstain
          else (
            let correct = r < right in
            match outcome, correct with
            | P.Negative, true | (P.Positive | P.Zero | P.Uncertain), false ->
              P.Predict_down
            | _ -> P.Predict_up)
        in
        e, (e.issuer, guess 55), (e.issuer, guess 62))
    in
    { G.label
    ; timing = P.Received_known_at
    ; events = List.map (fun (e, _, _) -> e) rows
    ; baseline = "baseline", List.map (fun (_, a, _) -> a) rows
    ; structural = "structural", List.map (fun (_, _, b) -> b) rows
    ; attribution = None
    }
  in
  let h = n / 2 in
  let ws = [ window "W1" 0 h; window "W2" h (n - h) ] in
  ( ws
  , Some
      { G.formula = "synthetic"
      ; value =
          G.Per_window [ "W1", float_of_int (h / 3); "W2", float_of_int ((n - h) / 3) ]
      } )
;;

(* The same windows with every list inside each window permuted. *)
let permute_windows seed ws =
  List.map
    (fun (w : G.window) ->
       { w with
         events = shuffle seed w.events
       ; baseline = fst w.baseline, shuffle (seed + 1) (snd w.baseline)
       ; structural = fst w.structural, shuffle (seed + 2) (snd w.structural)
       })
    ws
;;

let gates_lines (r : G.report) = [ json (G.report_to_json r) ]

(* --- Minimal reproductions ----------------------------------------------------------------------------- *)

(* [n] originals of one issuer, one per manager, each manager its own family, local-receipt points 30 seconds
   apart from [pairs_t0] (all inside the decision window up to n = 120,960), every one with [direction]. *)
let hot_minimal ~direction n =
  let disclosures =
    List.init n (fun m ->
      let s =
        sub ~acc:m ~cik:(4_000_000 + m) ~period:"2025-03-31" ~at:(pairs_t0 + (30 * m)) ()
      in
      { P.sub = s; cusip = "00000001H"; issuer = Some "HOT"; direction })
  in
  { labels = List.init n (fun m -> cik (4_000_000 + m), cik (4_000_000 + m))
  ; disclosures
  }
;;

(* [n] one-position portfolios: all distinct ([distinct]) or all identical; families of one. *)
let portfolios_minimal ~distinct n =
  List.init n (fun i ->
    ( cik (fam_cik_base + i)
    , [ (if distinct then Printf.sprintf "%08dD" i else "00000000D"), "1" ] ))
;;

let singleton_family c =
  F.Assigned { cik = c; label = c; members = [ c ]; evidence = []; possibly_known = [] }
;;

(* [n] managers, current originals 30 seconds apart from [pairs_t0], each with 20 unchanged filler positions of its
   own and one shared CUSIP doubled: under [reconcile_minimal_convention] every manager makes exactly one
   disclosure, an Increase of the shared issuer. *)
let reconcile_minimal n =
  let ms =
    List.init n (fun m ->
      let c = 5_000_000 + m in
      let ps =
        sub ~acc:(2 * m) ~cik:c ~period:"2024-12-31" ~at:(et "2025-02-03" 9 0) ()
      in
      let cs =
        sub ~acc:((2 * m) + 1) ~cik:c ~period:"2025-03-31" ~at:(pairs_t0 + (30 * m)) ()
      in
      let filler = List.init 20 (fun k -> Printf.sprintf "%07d%02dF" m k, "1000") in
      let rows s hot =
        List.map
          (fun (cu, sh) -> holding s (cu, sh, T.Sole))
          (("00000001H", hot) :: filler)
      in
      { R.cik = cik c; prior = [ ps, rows ps "1000" ]; current = [ cs, rows cs "2000" ] })
  in
  { R.period_end = "2025-03-31"
  ; managers = ms
  ; issuers = [ "00000001H", "HOT" ]
  ; family_at = None
  ; family_changes = None
  }
;;

let reconcile_minimal_convention =
  { reconcile_base with entries_exits = R.Continuing_only; below_threshold = R.Omitted }
;;
