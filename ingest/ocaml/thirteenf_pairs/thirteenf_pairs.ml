(* Paired-denominator diagnostics: thirteenf_pairs.mli. Votes are per family and issuer; nothing reads a price. *)

module T = Thirteenf

type direction =
  | Increase
  | Decrease
  | Unchanged

type disclosure =
  { sub : T.submission
  ; cusip : string
  ; issuer : string option
  ; direction : direction
  }

type clock =
  | Known_at
  | Filing_day

type config =
  { clock : clock
  ; threshold : int
  ; decide_from : int
  ; decide_until : int
  ; outcome_span : int
  }

type side =
  | Up
  | Down

type timing =
  | Received_known_at
  | Acceptance_time
  | Interval_unresolved
  | Filing_day_only

type outcome =
  | Positive
  | Negative
  | Zero
  | Uncertain

type event_flag =
  | Same_instant_group
  | Family_split
  | Possibly_disclosed_at_decision
  | Outcome_boundary_uncertain
  | Amendment_before_decision
  | Late_amendment
  | Amendment_in_outcome
  | Later_crossing_suppressed

let all_event_flags =
  [ Same_instant_group
  ; Family_split
  ; Possibly_disclosed_at_decision
  ; Outcome_boundary_uncertain
  ; Amendment_before_decision
  ; Late_amendment
  ; Amendment_in_outcome
  ; Later_crossing_suppressed
  ]
;;

let event_flag_code = function
  | Same_instant_group -> "same_instant_group"
  | Family_split -> "family_split"
  | Possibly_disclosed_at_decision -> "possibly_disclosed_at_decision"
  | Outcome_boundary_uncertain -> "outcome_boundary_uncertain"
  | Amendment_before_decision -> "amendment_before_decision"
  | Late_amendment -> "late_amendment"
  | Amendment_in_outcome -> "amendment_in_outcome"
  | Later_crossing_suppressed -> "later_crossing_suppressed"
;;

type votes =
  { up : int
  ; down : int
  ; zero : int
  ; split : int
  }

type family_label =
  | Family of string
  | Unlabeled
  | Conflicting

type families = known_at:int -> string -> family_label

type vote_kind =
  | Vote_up
  | Vote_down
  | Vote_zero
  | Vote_split

type family_vote =
  { f_label : string
  ; f_ciks : string list
  ; f_rows : int
  ; f_vote : vote_kind
  }

type event =
  { issuer : string
  ; decided_at : int
  ; side : side
  ; timing : timing
  ; breadth : votes
  ; rows : int
  ; cusips : int
  ; managers : int
  ; outcome : outcome
  ; outcome_votes : votes
  ; e_flags : event_flag list
  ; families : family_vote list
  ; filing_day : string
  }

type reason =
  | Unlabeled_manager
  | Conflicting_family_label
  | Unmapped_cusip
  | Filing_day_unconvertible

let reason_code = function
  | Unlabeled_manager -> "unlabeled_manager"
  | Conflicting_family_label -> "conflicting_family_label"
  | Unmapped_cusip -> "unmapped_cusip"
  | Filing_day_unconvertible -> "filing_day_unconvertible"
;;

type exclusion =
  { x_accession : string
  ; x_cik : string
  ; x_cusip : string
  ; reason : reason
  ; x_at : int option
  }

type built =
  { events : event list
  ; before_window : string list
  ; no_crossing : string list
  ; exclusions : exclusion list
  }

module SM = Map.Make (String)
module SS = Set.Make (String)

(* --- Protected window ---------------------------------------------------------------------------------- *)

let days_from_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let mp = (m + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

(* The earliest instant of the embargo date in any zone: its UTC midnight less 14 hours (UTC+14). *)
let embargo_utc =
  Scanf.sscanf T.embargo_start "%4d-%2d-%2d" (fun y m d ->
    (days_from_civil y m d * 86400) - (14 * 3600))
;;

(* The [Filing_day] clock's time for a [YYYY-MM-DD] date: its day number times 86,400, a date label rather than
   an instant, so that [n * 86400] is exactly [n] calendar days whatever the daylight-saving changes between.
   Only a real calendar date written exactly as [YYYY-MM-DD] is read: "2025-09-31" is [None], never 2025-10-01. *)
let filing_day_label s =
  match T.parse_date s with
  | Some iso when iso = s ->
    Scanf.sscanf iso "%4d-%2d-%2d" (fun y m d -> Some (days_from_civil y m d * 86400))
  | _ -> None
;;

(* The Eastern calendar date (as a day number) of an instant: the date whose midnights enclose it. Eastern time is
   four or five hours behind UTC, so it is the UTC date of [t - 5 h] or the next one. *)
let eastern_midnight dn =
  let z = dn + 719468 in
  let era = (if z >= 0 then z else z - 146096) / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let d = doy - (((153 * mp) + 2) / 5) + 1 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  let y = yoe + (era * 400) + if m <= 2 then 1 else 0 in
  match T.utc_of_eastern (Printf.sprintf "%04d-%02d-%02d" y m d) 0 0 0 with
  | Ok t -> t
  | Error e -> invalid_arg ("Thirteenf_pairs: " ^ e)
;;

let eastern_day t =
  let dn = (t - (5 * 3600)) / 86400 in
  if t >= eastern_midnight (dn + 1) then dn + 1 else dn
;;

let eastern_days_after n t =
  if n < 0 then invalid_arg "Thirteenf_pairs.eastern_days_after";
  eastern_midnight (eastern_day t + n + 1) - 1
;;

let embargo_label = Option.get (filing_day_label T.embargo_start)

(* The filing date is compared as a parsed day, in any spelling {!T.parse_date} reads, never as a string ("30-SEP-2025"
   sorts after "2026-11-01"). A date no spelling reads is excluded by [build] and never read. *)
let refuse_protected (d : disclosure) =
  let date_protected =
    match T.parse_date d.sub.filing_date with
    | Some iso -> Option.get (filing_day_label iso) >= embargo_label
    | None -> false
  in
  if date_protected || d.sub.availability.hi >= embargo_utc
  then
    raise
      (T.Fatal
         (Printf.sprintf "accession %s reaches the protected window" d.sub.accession))
;;

(* --- Votes --------------------------------------------------------------------------------------------- *)

type vote =
  | V_up
  | V_down
  | V_zero
  | V_split

(* One vote from several: unanimous or split. [None] for no input. *)
let combine = function
  | [] -> None
  | v :: rest -> Some (if List.for_all (( = ) v) rest then v else V_split)
;;

let vote_of_direction = function
  | Increase -> V_up
  | Decrease -> V_down
  | Unchanged -> V_zero
;;

let no_votes = { up = 0; down = 0; zero = 0; split = 0 }

let add_vote t = function
  | V_up -> { t with up = t.up + 1 }
  | V_down -> { t with down = t.down + 1 }
  | V_zero -> { t with zero = t.zero + 1 }
  | V_split -> { t with split = t.split + 1 }
;;

(* --- Families as known at each instant ----------------------------------------------------------------- *)

let families_known_since ~known_at labels =
  let m =
    List.fold_left
      (fun m (cik, fam) ->
         SM.update cik (fun l -> Some (SS.add fam (Option.value l ~default:SS.empty))) m)
      SM.empty
      labels
  in
  fun ~known_at:t cik ->
    if t < known_at
    then
      invalid_arg
        (Printf.sprintf
           "Thirteenf_pairs: a family snapshot from %d was asked about %d, before it"
           known_at
           t);
    match SM.find_opt cik m with
    | None -> Unlabeled
    | Some s when SS.cardinal s > 1 -> Conflicting
    | Some s -> Family (SS.choose s)
;;

(* A disclosure placed on the configured clock. Its family is asked of the lookup at each instant it is used. *)
type placed =
  { d : disclosure
  ; lo : int
  ; hi : int
  }

let is_original p = p.d.sub.amendment = T.Original
let point p = p.lo = p.hi

(* Family votes of [(family, p)] pairs (originals, labelled at one instant): rows -> manager vote -> family
   vote, with each family's managers and row count. *)
let family_votes_detail lps =
  let by_family =
    List.fold_left
      (fun m (fam, p) ->
         let mgrs = Option.value (SM.find_opt fam m) ~default:SM.empty in
         let rows = Option.value (SM.find_opt p.d.sub.cik mgrs) ~default:[] in
         SM.add fam (SM.add p.d.sub.cik (vote_of_direction p.d.direction :: rows) mgrs) m)
      SM.empty
      lps
  in
  SM.map
    (fun mgrs ->
       let mv = SM.fold (fun _ rows acc -> Option.get (combine rows) :: acc) mgrs [] in
       ( Option.get (combine mv)
       , List.map fst (SM.bindings mgrs)
       , SM.fold (fun _ rows n -> n + List.length rows) mgrs 0 ))
    by_family
;;

let family_votes lps = SM.map (fun (v, _, _) -> v) (family_votes_detail lps)
let tally_votes fv = SM.fold (fun _ v t -> add_vote t v) fv no_votes
let net t = t.up - t.down
let sort_uniq_ints l = List.sort_uniq compare l

let vote_kind = function
  | V_up -> Vote_up
  | V_down -> Vote_down
  | V_zero -> Vote_zero
  | V_split -> Vote_split
;;

(* --- One issuer ---------------------------------------------------------------------------------------- *)

type issuer_result =
  | Decision of event
  | Before_window
  | No_crossing

(* Running family breadth over originals added one at a time: rows -> manager vote -> family vote, as
   [family_votes] computes it from scratch. Vote kinds index 0 up, 1 down, 2 zero, 3 split. *)
type sweep =
  { fams : (string, (string, int array) Hashtbl.t * int array * int ref) Hashtbl.t
    (* family -> (manager -> row counts by kind, manager votes by kind, family vote or -1) *)
  ; tally : int array
  }

let kind_of_vote = function
  | V_up -> 0
  | V_down -> 1
  | V_zero -> 2
  | V_split -> 3
;;

(* Unanimous kind, or split (3) when more than one kind is present. *)
let unanimous counts =
  let present = ref [] in
  Array.iteri (fun k c -> if c > 0 then present := k :: !present) counts;
  match !present with
  | [ k ] -> k
  | _ -> 3
;;

let sweep_reset sw =
  Hashtbl.reset sw.fams;
  Array.fill sw.tally 0 4 0
;;

let sweep_add sw fam p =
  let mgrs, mvk, fv =
    match Hashtbl.find_opt sw.fams fam with
    | Some x -> x
    | None ->
      let x = Hashtbl.create 4, Array.make 4 0, ref (-1) in
      Hashtbl.add sw.fams fam x;
      x
  in
  if !fv >= 0 then sw.tally.(!fv) <- sw.tally.(!fv) - 1;
  let rows =
    match Hashtbl.find_opt mgrs p.d.sub.cik with
    | Some r -> r
    | None ->
      let r = Array.make 4 0 in
      Hashtbl.add mgrs p.d.sub.cik r;
      r
  in
  if Array.exists (fun c -> c > 0) rows
  then (
    let old = unanimous rows in
    mvk.(old) <- mvk.(old) - 1);
  let k = kind_of_vote (vote_of_direction p.d.direction) in
  rows.(k) <- rows.(k) + 1;
  let mv = unanimous rows in
  mvk.(mv) <- mvk.(mv) + 1;
  fv := unanimous mvk;
  sw.tally.(!fv) <- sw.tally.(!fv) + 1
;;

(* [label_at t p] is [p]'s family as known at [t], or [None] when the lookup gave none (recorded by the caller).
   Every family used for a decision at [t] is asked at [t]; labels are compared only within one instant. *)
let decide config ~outcome_end ~label_at ~segment issuer (ps : placed list) =
  let originals = List.filter is_original ps in
  let amendments = List.filter (fun p -> not (is_original p)) ps in
  let labelled t l =
    List.filter_map (fun p -> Option.map (fun f -> f, p) (label_at t p)) l
  in
  let known_by t = labelled t (List.filter (fun p -> p.hi <= t) originals) in
  (* Net breadth at ascending instants, in one sweep: originals sorted by [hi] are added as they become known,
     labelled at that instant. The sweep starts again, relabelling every known original, whenever [segment]
     changes, so the result equals labelling every known original afresh at each instant whenever answers are
     constant within a segment (see [build]'s [family_changes]; without it every instant is its own segment). *)
  let by_hi = Array.of_list (List.stable_sort (fun a b -> compare a.hi b.hi) originals) in
  let sw = { fams = Hashtbl.create 16; tally = Array.make 4 0 } in
  let next = ref 0 in
  let seg = ref None in
  let net_at t =
    let s = segment t in
    if !seg <> Some s
    then (
      sweep_reset sw;
      next := 0;
      seg := Some s);
    while !next < Array.length by_hi && by_hi.(!next).hi <= t do
      let p = by_hi.(!next) in
      (match label_at t p with
       | Some f -> sweep_add sw f p
       | None -> ());
      incr next
    done;
    sw.tally.(0) - sw.tally.(1)
  in
  (* Breadth is evaluated when a filing becomes certainly known, so the candidate instants are the [hi]s; a
     family change between them takes effect at the next one. *)
  let times = sort_uniq_ints (List.map (fun p -> p.hi) originals) in
  let rec first_crossing = function
    | [] -> None
    | t :: rest ->
      if abs (net_at t) >= config.threshold then Some (t, rest) else first_crossing rest
  in
  match first_crossing times with
  | None -> No_crossing
  | Some (t, _) when t < config.decide_from -> Before_window
  | Some (t, _) when t > config.decide_until -> No_crossing
  | Some (t, after_t) ->
    let known = known_by t in
    let detail = family_votes_detail known in
    let fv = SM.map (fun (v, _, _) -> v) detail in
    let breadth = tally_votes fv in
    let side = if net breadth > 0 then Up else Down in
    let voters = List.fold_left (fun s (_, p) -> SS.add p.d.sub.cik s) SS.empty known in
    let possibly_known_at t =
      labelled t (List.filter (fun p -> p.lo <= t && p.hi > t) originals)
    in
    let may_be_known = List.map snd (labelled t (List.filter (fun p -> p.lo <= t) ps)) in
    let timing =
      match config.clock with
      | Filing_day -> Filing_day_only
      | Known_at ->
        if not (List.for_all point may_be_known)
        then Interval_unresolved
        else if
          List.for_all
            (fun p -> p.d.sub.availability.basis = T.Local_receipt)
            may_be_known
        then Received_known_at
        else Acceptance_time
    in
    (* Outcome: families (as known at [t]) with nothing of this issuer, original or amendment, possibly known at
       [t]. *)
    let touched_by_t =
      List.fold_left
        (fun s (f, _) -> SS.add f s)
        SS.empty
        (labelled t (List.filter (fun p -> p.lo <= t) ps))
    in
    let w_end = outcome_end t in
    let later =
      List.filter
        (fun (f, _) -> not (SS.mem f touched_by_t))
        (labelled t (List.filter (fun p -> p.lo > t && p.lo <= w_end) originals))
    in
    let families_of l = List.fold_left (fun s (f, _) -> SS.add f s) SS.empty l in
    let straddle = List.filter (fun (_, p) -> p.lo <= w_end && p.hi > w_end) later in
    let in_window = List.filter (fun (_, p) -> p.hi <= w_end) later in
    (* A family votes from its in-window disclosures; one certainly after the window ([lo > w_end]) is never
       read, so a later filing cannot erase an eligible vote. A straddle makes the outcome Uncertain. *)
    let uncertain_families = families_of straddle in
    let outcome_votes =
      tally_votes
        (family_votes
           (List.filter (fun (f, _) -> not (SS.mem f uncertain_families)) in_window))
    in
    let possibly = possibly_known_at t <> [] in
    let outcome =
      if possibly || straddle <> []
      then Uncertain
      else (
        let n = net outcome_votes in
        if n > 0 then Positive else if n < 0 then Negative else Zero)
    in
    (* Re-crossing: breadth reaches the threshold again after leaving it, or flips side at one instant. *)
    let later_crossing =
      let state u =
        let n = net_at u in
        if abs n >= config.threshold then compare n 0 else 0
      in
      let rec go prev = function
        | [] -> false
        | u :: _ when u > config.decide_until -> false
        | u :: rest ->
          let s = state u in
          if s <> 0 && s <> prev then true else go s rest
      in
      go (if side = Up then 1 else -1) after_t
    in
    let at_instant = List.filter (fun (_, p) -> p.hi = t) known in
    let instant_accessions =
      List.sort_uniq compare (List.map (fun (_, p) -> p.d.sub.accession) at_instant)
    in
    let filing_day =
      List.fold_left (fun m (_, p) -> max m p.d.sub.filing_date) "" at_instant
    in
    let flags =
      [ List.length instant_accessions > 1, Same_instant_group
      ; breadth.split > 0, Family_split
      ; possibly, Possibly_disclosed_at_decision
      ; straddle <> [], Outcome_boundary_uncertain
      ; List.exists (fun p -> p.lo <= t) amendments, Amendment_before_decision
      ; ( List.exists (fun p -> p.hi > t && SS.mem p.d.sub.cik voters) amendments
        , Late_amendment )
      ; ( List.exists
            (fun p -> p.lo > t && p.hi <= w_end && not (SS.mem p.d.sub.cik voters))
            amendments
        , Amendment_in_outcome )
      ; later_crossing, Later_crossing_suppressed
      ]
    in
    Decision
      { issuer
      ; decided_at = t
      ; side
      ; timing
      ; breadth
      ; rows = List.length known
      ; cusips =
          List.length (List.sort_uniq compare (List.map (fun (_, p) -> p.d.cusip) known))
      ; managers = SS.cardinal voters
      ; outcome
      ; outcome_votes
      ; e_flags =
          List.filter
            (fun f -> List.exists (fun (b, g) -> b && g = f) flags)
            all_event_flags
      ; families =
          List.map
            (fun (f_label, (v, f_ciks, f_rows)) ->
               { f_label; f_ciks; f_rows; f_vote = vote_kind v })
            (SM.bindings detail)
      ; filing_day
      }
;;

let build ?family_changes ?outcome_end config ~(families : families) disclosures =
  if config.threshold < 1 then invalid_arg "Thirteenf_pairs.build: threshold below one";
  if config.decide_until < config.decide_from
  then invalid_arg "Thirteenf_pairs.build: inverted window";
  if config.outcome_span < 0
  then invalid_arg "Thirteenf_pairs.build: negative outcome span";
  if
    config.decide_until >= embargo_utc
    || config.outcome_span >= embargo_utc - config.decide_until
  then raise (T.Fatal "decision or outcome window reaches the protected window");
  let outcome_end =
    match outcome_end with
    | None -> fun t -> t + config.outcome_span
    | Some _ when config.clock = Filing_day ->
      invalid_arg "Thirteenf_pairs.build: outcome_end on the filing-day clock"
    | Some f ->
      fun t ->
        let e = f t in
        if e < t
        then invalid_arg "Thirteenf_pairs.build: outcome window ends before it starts";
        if e >= embargo_utc
        then raise (T.Fatal "decision or outcome window reaches the protected window");
        e
  in
  List.iter refuse_protected disclosures;
  (match List.sort_uniq compare (List.map (fun d -> d.sub.period) disclosures) with
   | [] | [ _ ] -> ()
   | _ -> invalid_arg "Thirteenf_pairs.build: more than one report period");
  (* Static exclusions, and label exclusions keyed by disclosure with the first instant the lookup gave none. *)
  let exclusions = ref [] in
  let exclude (d : disclosure) reason =
    exclusions
    := { x_accession = d.sub.accession
       ; x_cik = d.sub.cik
       ; x_cusip = d.cusip
       ; reason
       ; x_at = None
       }
       :: !exclusions;
    None
  in
  (* An instant's segment: itself without [family_changes]; with them, the number of change instants at or
     before it, so answers are reused between changes. *)
  let segment =
    match family_changes with
    | None -> fun t -> t
    | Some cs ->
      let cs = Array.of_list (List.sort_uniq compare cs) in
      fun t ->
        (* count of cs.(i) <= t *)
        let lo = ref 0
        and hi = ref (Array.length cs) in
        while !lo < !hi do
          let mid = (!lo + !hi) / 2 in
          if cs.(mid) <= t then lo := mid + 1 else hi := mid
        done;
        !lo
  in
  (* Answers are cached by segment and reused only at an instant no earlier than the one they were asked at, so
     a cached answer never carries later knowledge to an earlier instant. *)
  let cache = Hashtbl.create 64 in
  let unlabelled = Hashtbl.create 16 in
  let label_at t p =
    let cik = p.d.sub.cik in
    let key = segment t, cik in
    let l =
      match Hashtbl.find_opt cache key with
      | Some (asked, l) when asked <= t -> l
      | _ ->
        let l = families ~known_at:t cik in
        (match Hashtbl.find_opt cache key with
         | Some (asked, _) when asked <= t -> ()
         | _ -> Hashtbl.replace cache key (t, l));
        l
    in
    let record reason =
      let key = p.d.sub.accession, cik, p.d.cusip, reason in
      match Hashtbl.find_opt unlabelled key with
      | Some u when u <= t -> ()
      | _ -> Hashtbl.replace unlabelled key t
    in
    match l with
    | Family f -> Some f
    | Unlabeled ->
      record Unlabeled_manager;
      None
    | Conflicting ->
      record Conflicting_family_label;
      None
  in
  let placed =
    List.filter_map
      (fun (d : disclosure) ->
         match d.issuer, filing_day_label d.sub.filing_date with
         | None, _ -> exclude d Unmapped_cusip
         | Some _, None -> exclude d Filing_day_unconvertible
         | Some issuer, Some label ->
           (match config.clock with
            | Known_at ->
              Some (issuer, { d; lo = d.sub.availability.lo; hi = d.sub.availability.hi })
            | Filing_day -> Some (issuer, { d; lo = label; hi = label })))
      disclosures
  in
  let by_issuer =
    List.fold_left
      (fun m (i, p) -> SM.update i (fun l -> Some (p :: Option.value l ~default:[])) m)
      SM.empty
      placed
  in
  let events, before, none =
    SM.fold
      (fun issuer ps (ev, bw, nc) ->
         match decide config ~outcome_end ~label_at ~segment issuer (List.rev ps) with
         | Decision e -> e :: ev, bw, nc
         | Before_window -> ev, issuer :: bw, nc
         | No_crossing -> ev, bw, issuer :: nc)
      by_issuer
      ([], [], [])
  in
  { events =
      List.sort
        (fun a b -> compare (a.decided_at, a.issuer) (b.decided_at, b.issuer))
        events
  ; before_window = List.rev before
  ; no_crossing = List.rev none
  ; exclusions =
      List.sort
        compare
        (Hashtbl.fold
           (fun (x_accession, x_cik, x_cusip, reason) t acc ->
              { x_accession; x_cik; x_cusip; reason; x_at = Some t } :: acc)
           unlabelled
           !exclusions)
  }
;;

(* --- JSON ---------------------------------------------------------------------------------------------- *)

let timing_code = function
  | Received_known_at -> "received_known_at"
  | Acceptance_time -> "acceptance_time"
  | Interval_unresolved -> "interval_unresolved"
  | Filing_day_only -> "filing_day_only"
;;

let outcome_code = function
  | Positive -> "positive"
  | Negative -> "negative"
  | Zero -> "zero"
  | Uncertain -> "uncertain"
;;

let votes_json v =
  `Assoc
    [ "up", `Int v.up; "down", `Int v.down; "zero", `Int v.zero; "split", `Int v.split ]
;;

let vote_kind_code = function
  | Vote_up -> "up"
  | Vote_down -> "down"
  | Vote_zero -> "zero"
  | Vote_split -> "split"
;;

let family_vote_json f =
  `Assoc
    [ "label", `String f.f_label
    ; "ciks", `List (List.map (fun c -> `String c) f.f_ciks)
    ; "rows", `Int f.f_rows
    ; "vote", `String (vote_kind_code f.f_vote)
    ]
;;

let event_to_json e =
  `Assoc
    [ "issuer", `String e.issuer
    ; "decided_at", `String (T.iso_of_utc e.decided_at)
    ; ( "side"
      , `String
          (match e.side with
           | Up -> "up"
           | Down -> "down") )
    ; "timing", `String (timing_code e.timing)
    ; "breadth", votes_json e.breadth
    ; "rows", `Int e.rows
    ; "cusips", `Int e.cusips
    ; "managers", `Int e.managers
    ; "outcome", `String (outcome_code e.outcome)
    ; "outcome_votes", votes_json e.outcome_votes
    ; "flags", `List (List.map (fun f -> `String (event_flag_code f)) e.e_flags)
    ; "families", `List (List.map family_vote_json e.families)
    ; "filing_day", `String e.filing_day
    ]
;;

let exclusion_to_json x =
  `Assoc
    [ "accession", `String x.x_accession
    ; "cik", `String x.x_cik
    ; "cusip", `String x.x_cusip
    ; "reason", `String (reason_code x.reason)
    ; ( "at"
      , match x.x_at with
        | None -> `Null
        | Some t -> `String (T.iso_of_utc t) )
    ]
;;

(* --- Pairing ------------------------------------------------------------------------------------------- *)

type prediction =
  | Predict_up
  | Predict_down
  | Abstain

type problem =
  | Missing of
      { arm : string
      ; issuer : string
      }
  | Unknown_event of
      { arm : string
      ; issuer : string
      }
  | Duplicate of
      { arm : string
      ; issuer : string
      }

let problem_to_string = function
  | Missing { arm; issuer } -> Printf.sprintf "%s: no prediction for %s" arm issuer
  | Unknown_event { arm; issuer } ->
    Printf.sprintf "%s: prediction for %s, which is not a decision" arm issuer
  | Duplicate { arm; issuer } ->
    Printf.sprintf "%s: more than one prediction for %s" arm issuer
;;

type tally =
  { correct : int
  ; wrong : int
  ; abstain : int
  }

type on_zero =
  { z_up : int
  ; z_down : int
  ; z_abstain : int
  }

type stratum =
  { s_timing : timing
  ; events : int
  ; positive : int
  ; negative : int
  ; zero : int
  ; uncertain : int
  ; a : tally
  ; b : tally
  ; a_zero : on_zero
  ; b_zero : on_zero
  ; both_correct : int
  ; a_only : int
  ; b_only : int
  ; neither : int
  }

type report =
  { arm_a : string
  ; arm_b : string
  ; strata : stratum list
  }

let index_predictions decisions (arm, preds) =
  let problems = ref [] in
  let m =
    List.fold_left
      (fun m (issuer, p) ->
         if not (SS.mem issuer decisions)
         then (
           problems := Unknown_event { arm; issuer } :: !problems;
           m)
         else if SM.mem issuer m
         then (
           problems := Duplicate { arm; issuer } :: !problems;
           m)
         else SM.add issuer p m)
      SM.empty
      preds
  in
  SS.iter
    (fun issuer ->
       if not (SM.mem issuer m) then problems := Missing { arm; issuer } :: !problems)
    decisions;
  m, List.rev !problems
;;

let empty_tally = { correct = 0; wrong = 0; abstain = 0 }
let empty_zero = { z_up = 0; z_down = 0; z_abstain = 0 }

let empty_stratum s_timing =
  { s_timing
  ; events = 0
  ; positive = 0
  ; negative = 0
  ; zero = 0
  ; uncertain = 0
  ; a = empty_tally
  ; b = empty_tally
  ; a_zero = empty_zero
  ; b_zero = empty_zero
  ; both_correct = 0
  ; a_only = 0
  ; b_only = 0
  ; neither = 0
  }
;;

(* [Some true] right, [Some false] wrong, [None] abstained; only on a decided outcome. *)
let score outcome p =
  match outcome, p with
  | _, Abstain -> None
  | Positive, Predict_up | Negative, Predict_down -> Some true
  | _ -> Some false
;;

let add_tally t = function
  | None -> { t with abstain = t.abstain + 1 }
  | Some true -> { t with correct = t.correct + 1 }
  | Some false -> { t with wrong = t.wrong + 1 }
;;

let add_zero z = function
  | Predict_up -> { z with z_up = z.z_up + 1 }
  | Predict_down -> { z with z_down = z.z_down + 1 }
  | Abstain -> { z with z_abstain = z.z_abstain + 1 }
;;

let add_event s e pa pb =
  let s = { s with events = s.events + 1 } in
  match e.outcome with
  | Uncertain -> { s with uncertain = s.uncertain + 1 }
  | Zero ->
    { s with
      zero = s.zero + 1
    ; a_zero = add_zero s.a_zero pa
    ; b_zero = add_zero s.b_zero pb
    }
  | Positive | Negative ->
    let s =
      if e.outcome = Positive
      then { s with positive = s.positive + 1 }
      else { s with negative = s.negative + 1 }
    in
    let ra = score e.outcome pa
    and rb = score e.outcome pb in
    let s = { s with a = add_tally s.a ra; b = add_tally s.b rb } in
    (match ra = Some true, rb = Some true with
     | true, true -> { s with both_correct = s.both_correct + 1 }
     | true, false -> { s with a_only = s.a_only + 1 }
     | false, true -> { s with b_only = s.b_only + 1 }
     | false, false -> { s with neither = s.neither + 1 })
;;

let timings = [ Received_known_at; Acceptance_time; Interval_unresolved; Filing_day_only ]

let pair events ~a ~b =
  if fst a = fst b then invalid_arg "Thirteenf_pairs.pair: arms share a name";
  let decisions =
    List.fold_left
      (fun s e ->
         if SS.mem e.issuer s then invalid_arg "Thirteenf_pairs.pair: repeated issuer";
         SS.add e.issuer s)
      SS.empty
      events
  in
  let ma, pa = index_predictions decisions a in
  let mb, pb = index_predictions decisions b in
  match pa @ pb with
  | _ :: _ as problems -> Error problems
  | [] ->
    let strata =
      List.filter_map
        (fun t ->
           let s =
             List.fold_left
               (fun s e ->
                  if e.timing = t
                  then add_event s e (SM.find e.issuer ma) (SM.find e.issuer mb)
                  else s)
               (empty_stratum t)
               events
           in
           if s.events = 0 then None else Some s)
        timings
    in
    Ok { arm_a = fst a; arm_b = fst b; strata }
;;

(* --- Percentages --------------------------------------------------------------------------------------- *)

let percent num den =
  if den <= 0 || num < 0 || num > den then invalid_arg "Thirteenf_pairs.percent";
  (* hundredths of a percent, half up: floor((20000 num + den) / (2 den)) *)
  let h = ((20000 * num) + den) / (2 * den) in
  Printf.sprintf "%d.%02d" (h / 100) (h mod 100)
;;

let parse_percent s =
  let bad () = invalid_arg ("Thirteenf_pairs.consistent_numerators: " ^ s) in
  let digits x = x <> "" && String.for_all (fun c -> c >= '0' && c <= '9') x in
  match String.split_on_char '.' s with
  | [ w ] when digits w && String.length w <= 6 -> int_of_string w, 0
  | [ w; f ] when digits w && digits f && String.length w <= 6 && String.length f <= 9 ->
    ( (int_of_string w * int_of_float (10. ** float_of_int (String.length f)))
      + int_of_string f
    , String.length f )
  | _ -> bad ()
;;

let max_denominator = 10_000_000

let consistent_numerators ~percent ~denominator =
  if denominator <= 0 || denominator > max_denominator
  then invalid_arg "Thirteenf_pairs.consistent_numerators: denominator";
  let p, d = parse_percent percent in
  let scale = int_of_float (10. ** float_of_int d) in
  (* No count out of [n] is more than 100%, and rounding within half a unit cannot carry a percentage above 100 at
     the string's own precision (m = n gives [n (2p - 200 scale)], even and so > n once p > 100 scale). Checking
     this first keeps [p <= 100 scale <= 10^11], so both products below stay under 2 * 10^18. *)
  if p > 100 * scale
  then []
  else
    (* |100 m / n - p / scale| <= 1 / (2 scale)  <=>  |200 scale m - 2 p n| <= n *)
    List.filter
      (fun m -> abs ((200 * scale * m) - (2 * p * denominator)) <= denominator)
      (List.init (denominator + 1) Fun.id)
;;

(* --- Report JSON --------------------------------------------------------------------------------------- *)

let tally_json t =
  `Assoc [ "correct", `Int t.correct; "wrong", `Int t.wrong; "abstain", `Int t.abstain ]
;;

let zero_json z =
  `Assoc [ "up", `Int z.z_up; "down", `Int z.z_down; "abstain", `Int z.z_abstain ]
;;

let accuracy t decided =
  if decided = 0
  then `Null
  else
    `Assoc
      [ "numerator", `Int t.correct
      ; "denominator", `Int decided
      ; "percent", `String (percent t.correct decided)
      ]
;;

let stratum_json s =
  let decided = s.positive + s.negative in
  `Assoc
    [ "timing", `String (timing_code s.s_timing)
    ; "events", `Int s.events
    ; "positive", `Int s.positive
    ; "negative", `Int s.negative
    ; "zero", `Int s.zero
    ; "uncertain", `Int s.uncertain
    ; "decided", `Int decided
    ; "a", tally_json s.a
    ; "b", tally_json s.b
    ; "a_accuracy", accuracy s.a decided
    ; "b_accuracy", accuracy s.b decided
    ; "a_on_zero", zero_json s.a_zero
    ; "b_on_zero", zero_json s.b_zero
    ; "both_correct", `Int s.both_correct
    ; "a_only", `Int s.a_only
    ; "b_only", `Int s.b_only
    ; "neither", `Int s.neither
    ]
;;

let report_to_json r =
  `Assoc
    [ "format", `String "thirteenf_pairs/1"
    ; "arm_a", `String r.arm_a
    ; "arm_b", `String r.arm_b
    ; "strata", `List (List.map stratum_json r.strata)
    ]
;;
