(* See the interface. Times are UTC seconds since 1970; Eastern conversion is Thirteenf's. *)

module T = Thirteenf

let digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s
let two s i = int_of_string (String.sub s i 2)

(* "YYYY-MM-DD?HH:MM:SS" with [sep] at the '?', as (date, h, m, s). *)
let split_stamp sep s =
  if
    String.length s = 19
    && s.[10] = sep
    && s.[13] = ':'
    && s.[16] = ':'
    && digits (String.sub s 11 2 ^ String.sub s 14 2 ^ String.sub s 17 2)
  then (
    match T.parse_date (String.sub s 0 10) with
    | Some d when d = String.sub s 0 10 -> Some (d, two s 11, two s 14, two s 17)
    | _ -> None)
  else None
;;

let epoch_day d =
  (* Eastern midnight is 04:00 or 05:00 UTC on the same date *)
  match T.utc_of_eastern d 0 0 0 with
  | Ok t -> Ok (t / 86400)
  | Error e -> Error e
;;

let utc_stamp s =
  let n = String.length s in
  if n < 20 || s.[n - 1] <> 'Z'
  then Error "not a UTC time ending in Z"
  else (
    let body = String.sub s 0 (n - 1) in
    let whole, fraction = String.sub body 0 19, String.sub body 19 (n - 20) in
    if
      fraction <> ""
      && not
           (fraction.[0] = '.'
            && digits (String.sub fraction 1 (String.length fraction - 1)))
    then Error "malformed fraction of a second"
    else (
      match split_stamp 'T' whole with
      | Some (d, h, m, s) when h < 24 && m < 60 && s < 60 ->
        Result.map (fun day -> (day * 86400) + (h * 3600) + (m * 60) + s) (epoch_day d)
      | _ -> Error "malformed UTC time"))
;;

module Acceptance = struct
  type t = int

  let of_eastern s =
    let parts =
      if String.length s = 14 && digits s
      then (
        match
          T.parse_date
            (Printf.sprintf
               "%s-%s-%s"
               (String.sub s 0 4)
               (String.sub s 4 2)
               (String.sub s 6 2))
        with
        | Some d -> Some (d, two s 8, two s 10, two s 12)
        | None -> None)
      else split_stamp ' ' s
    in
    match parts with
    | None -> Error "malformed Eastern time"
    | Some (d, h, m, s) -> T.utc_of_eastern d h m s
  ;;

  let of_utc = utc_stamp
  let utc t = t

  let eastern t =
    let local h = T.iso_of_utc (t - (h * 3600)) in
    let parts h =
      let s = local h in
      String.sub s 0 10, (two s 11 * 3600) + (two s 14 * 60) + two s 17
    in
    let agrees h =
      let d, s = parts h in
      T.utc_of_eastern d (s / 3600) (s / 60 mod 60) (s mod 60) = Ok t
    in
    (* In the repeated autumn hour neither reading converts back; the offset then comes from the hour before. *)
    if agrees 4
    then parts 4
    else if agrees 5
    then parts 5
    else (
      let d, s = parts 4 in
      if s < 7200 then d, s else parts 5)
  ;;

  let to_eastern t =
    let d, s = eastern t in
    Printf.sprintf "%s %02d:%02d:%02d" d (s / 3600) (s / 60 mod 60) (s mod 60)
  ;;

  let equal = Int.equal
end

module Receipt = struct
  type kind =
    | Live
    | Backfill

  type t =
    { kind : kind
    ; at : int
    }

  let of_utc kind s =
    if String.length s <> 20
    then Error "not YYYY-MM-DDTHH:MM:SSZ"
    else Result.map (fun at -> { kind; at }) (utc_stamp s)
  ;;

  let kind r = r.kind
  let utc r = r.at
end

module Dissemination = struct
  type basis =
    | Seen_in_listing
    | Not_before_acceptance
    | Not_after_receipt
    | Assumed of string

  type t =
    { lo : (int * basis) option
    ; hi : (int * basis) option
    }

  let unknown = { lo = None; hi = None }

  let listed ~absent ~present =
    match absent with
    | Some a when a >= present -> Error "listed as absent at or after it was present"
    | _ ->
      Ok
        { lo = Option.map (fun a -> a, Seen_in_listing) absent
        ; hi = Some (present, Seen_in_listing)
        }
  ;;

  let not_before t = t.lo
  let not_after t = t.hi

  let tighter better a b =
    match a, b with
    | None, x | x, None -> x
    | Some (i, _), Some (j, _) -> if better j i then b else a
  ;;

  let narrow a b =
    let lo = tighter ( > ) a.lo b.lo
    and hi = tighter ( < ) a.hi b.hi in
    match lo, hi with
    | Some (l, _), Some (h, _) when l > h -> Error "bounds cross"
    | _ -> Ok { lo; hi }
  ;;

  let observed_only t =
    let plain = function
      | Some (_, Assumed _) -> false
      | _ -> true
    in
    plain t.lo && plain t.hi
  ;;
end

module Convert = struct
  module D = Dissemination

  let acceptance_bounds_dissemination_below a =
    { D.unknown with lo = Some (a, D.Not_before_acceptance) }
  ;;

  let receipt_bounds_dissemination_above (r : Receipt.t) =
    { D.unknown with hi = Some (r.at, D.Not_after_receipt) }
  ;;

  type policy =
    { name : string
    ; cutoff : int
    ; release : int
    ; delay : int
    }

  let check_policy p =
    let day s = s >= 0 && s < 86400 in
    if p.name = "" || String.exists (fun c -> c < ' ' || c > '~') p.name
    then Error "a policy needs a printable name"
    else if not (day p.cutoff && day p.release)
    then Error "policy times must fall within one day"
    else if p.delay < 0
    then Error "policy delay is negative"
    else Ok p
  ;;

  let assume_dissemination p ~filing_date a =
    match check_policy p with
    | Error e -> Error e
    | Ok p ->
      let day, second = Acceptance.eastern a in
      let from =
        if filing_date > day
        then
          Result.map
            (Int.max a)
            (T.utc_of_eastern
               filing_date
               (p.release / 3600)
               (p.release / 60 mod 60)
               (p.release mod 60))
        else if second <= p.cutoff
        then Ok a
        else Error "accepted after the cutoff and not dated later"
      in
      Result.map
        (fun lo ->
           { D.lo = Some (lo, D.Assumed p.name)
           ; hi = Some (lo + p.delay, D.Assumed p.name)
           })
        from
  ;;
end

type source =
  | Sgml_header
  | Submissions_api
  | Form_index
  | Listing_poll
  | Own_receipt

let source_name = function
  | Sgml_header -> "sgml_header"
  | Submissions_api -> "submissions_api"
  | Form_index -> "form_index"
  | Listing_poll -> "listing_poll"
  | Own_receipt -> "own_receipt"
;;

type claim =
  | Accepted of Acceptance.t
  | Accepted_undecided of
      { as_utc : Acceptance.t option
      ; as_eastern : Acceptance.t option
      }
  | Listed_absent of int
  | Listed_present of int
  | Received of Receipt.t * string

type evidence =
  { accession : string
  ; source : source
  ; origin : string
  ; ciks : string list
  ; form : string option
  ; period : string option
  ; filing_date : string option
  ; claim : claim option
  }

type filing =
  { f_accession : string
  ; f_cik : string
  ; f_form : string
  ; f_period : string
  ; f_filing_date : string
  ; f_amendment_no : string
  ; f_amendment_type : string
  }

let normal_accession s =
  let dashed = String.length s = 20 && s.[10] = '-' && s.[13] = '-' in
  let d =
    if dashed
    then String.concat "" [ String.sub s 0 10; String.sub s 11 2; String.sub s 14 6 ]
    else s
  in
  if String.length d = 18 && digits d
  then
    Some (String.concat "-" [ String.sub d 0 10; String.sub d 10 2; String.sub d 12 6 ])
  else None
;;

type acceptance =
  | Known of Acceptance.t * source list
  | Conflicting of (Acceptance.t * source list) list
  | Missing

type problem =
  | Acceptance_conflict
  | Acceptance_missing
  | Acceptance_zone_undecided
  | Acceptance_after_filing_date
  | Acceptance_long_before_filing_date
  | Dated_later
  | Cik_mismatch
  | Form_mismatch
  | Period_mismatch
  | Filing_date_mismatch
  | Api_time_disagrees
  | Received_before_acceptance
  | Received_before_filing_window
  | Listed_before_acceptance
  | Listed_before_filing_window
  | Listing_behind_receipt
  | Bytes_differ
  | Assumption_contradicted

let problem_code = function
  | Acceptance_conflict -> "acceptance_conflict"
  | Acceptance_missing -> "acceptance_missing"
  | Acceptance_zone_undecided -> "acceptance_zone_undecided"
  | Acceptance_after_filing_date -> "acceptance_after_filing_date"
  | Acceptance_long_before_filing_date -> "acceptance_long_before_filing_date"
  | Dated_later -> "dated_later"
  | Cik_mismatch -> "cik_mismatch"
  | Form_mismatch -> "form_mismatch"
  | Period_mismatch -> "period_mismatch"
  | Filing_date_mismatch -> "filing_date_mismatch"
  | Api_time_disagrees -> "api_time_disagrees"
  | Received_before_acceptance -> "received_before_acceptance"
  | Received_before_filing_window -> "received_before_filing_window"
  | Listed_before_acceptance -> "listed_before_acceptance"
  | Listed_before_filing_window -> "listed_before_filing_window"
  | Listing_behind_receipt -> "listing_behind_receipt"
  | Bytes_differ -> "bytes_differ"
  | Assumption_contradicted -> "assumption_contradicted"
;;

let disqualifies = function
  | Dated_later
  | Listing_behind_receipt
  | Acceptance_missing
  | Acceptance_zone_undecided
  | Assumption_contradicted -> false
  | Acceptance_conflict
  | Acceptance_after_filing_date
  | Acceptance_long_before_filing_date
  | Cik_mismatch
  | Form_mismatch
  | Period_mismatch
  | Filing_date_mismatch
  | Api_time_disagrees
  | Received_before_acceptance
  | Received_before_filing_window
  | Listed_before_acceptance
  | Listed_before_filing_window
  | Bytes_differ -> true
;;

type clocks =
  { filing : filing
  ; acceptance : acceptance
  ; dissemination : Dissemination.t
  ; assumed : Dissemination.t option
  ; live_receipt : Receipt.t option
  ; backfill : Receipt.t option
  ; problems : problem list
  }

type joined =
  { clocks : clocks list
  ; orphans : int
  ; zone : zone_audit
  }

and zone_audit =
  { compared : int
  ; utc_matches : int
  ; eastern_matches : int
  ; neither : int
  }

let settle_acceptance evidence =
  let stated =
    List.filter_map
      (fun e ->
         match e.claim with
         | Some (Accepted a) -> Some (a, e.source)
         | _ -> None)
      evidence
  in
  let times = List.sort_uniq compare (List.map fst stated) in
  let by t =
    List.sort_uniq
      compare
      (List.filter_map
         (fun (a, s) -> if Acceptance.equal a t then Some s else None)
         stated)
  in
  match times with
  | [] -> Missing
  | [ t ] -> Known (t, by t)
  | ts -> Conflicting (List.map (fun t -> t, by t) ts)
;;

(* A field agrees when no evidence states another value. *)
let disagrees value field evidence =
  List.exists
    (fun e ->
       match field e with
       | Some v -> v <> value
       | None -> false)
    evidence
;;

(* Eastern midnight seven dates before the filing date, where Thirteenf's window opens. Counted in
   dates: across a clock change, seven times 86,400 seconds is an hour off. *)
let window_opens filing_date =
  match T.utc_of_eastern filing_date 12 0 0 with
  | Error _ -> None
  | Ok noon ->
    let day = String.sub (T.iso_of_utc (noon - (7 * 86400))) 0 10 in
    Result.to_option (T.utc_of_eastern day 0 0 0)
;;

let settle ?policy filing evidence =
  let problems = ref [] in
  let add b p = if b then problems := p :: !problems in
  let acceptance = settle_acceptance evidence in
  let receipts =
    List.filter_map
      (fun e ->
         match e.claim with
         | Some (Received (r, sha)) -> Some (r, sha)
         | _ -> None)
      evidence
  in
  let first kind =
    List.fold_left
      (fun best (r, _) ->
         if Receipt.kind r <> kind
         then best
         else (
           match best with
           | Some b when Receipt.utc b <= Receipt.utc r -> best
           | _ -> Some r))
      None
      receipts
  in
  let live_receipt = first Receipt.Live
  and backfill = first Receipt.Backfill in
  let times f = List.filter_map f evidence in
  let present =
    times (fun e ->
      match e.claim with
      | Some (Listed_present t) -> Some t
      | _ -> None)
  in
  let absent =
    times (fun e ->
      match e.claim with
      | Some (Listed_absent t) -> Some t
      | _ -> None)
  in
  let earliest_receipt =
    List.fold_left
      (fun m r -> Option.fold ~none:m ~some:(fun r -> Int.min m (Receipt.utc r)) r)
      max_int
      [ live_receipt; backfill ]
  in
  (* A listing drops old filings, so only an absence before the first presence bounds anything. *)
  let first_present = List.fold_left Int.min max_int present in
  let absent = List.filter (fun t -> t < first_present) absent in
  let bounding, behind = List.partition (fun t -> t <= earliest_receipt) absent in
  add (behind <> [] && present <> []) Listing_behind_receipt;
  let listing =
    if present = []
    then Dissemination.unknown
    else (
      let absent =
        match bounding with
        | [] -> None
        | l -> Some (List.fold_left Int.max min_int l)
      in
      Result.value
        (Dissemination.listed ~absent ~present:first_present)
        ~default:Dissemination.unknown)
  in
  (* Listing and receipt bounds cannot cross: an absence after the receipt was set aside above. *)
  let observed =
    List.fold_left
      (fun d r ->
         match r with
         | None -> d
         | Some r ->
           Result.value
             (Dissemination.narrow d (Convert.receipt_bounds_dissemination_above r))
             ~default:d)
      listing
      [ live_receipt; backfill ]
  in
  (* What each statement about acceptance allows: the settled time, or both readings of an unsettled one. A
     contradiction is one that no reading escapes. *)
  let unsettled =
    List.filter_map
      (fun e ->
         match e.claim with
         | Some (Accepted_undecided { as_utc; as_eastern }) ->
           Some (List.filter_map Fun.id [ as_utc; as_eastern ])
         | _ -> None)
      evidence
  in
  let whatever_the_zone f readings = readings <> [] && List.for_all f readings in
  let statements =
    match acceptance with
    | Known (a, _) ->
      add
        (List.exists (whatever_the_zone (fun r -> not (Acceptance.equal r a))) unsettled)
        Api_time_disagrees;
      [ [ a ] ]
    | Missing -> unsettled
    | Conflicting _ -> []
  in
  let contradicts f = List.exists (whatever_the_zone f) statements in
  add
    (contradicts (fun a -> earliest_receipt < Acceptance.utc a))
    Received_before_acceptance;
  add (contradicts (fun a -> first_present < Acceptance.utc a)) Listed_before_acceptance;
  add
    (contradicts (fun a -> fst (Acceptance.eastern a) > filing.f_filing_date))
    Acceptance_after_filing_date;
  let before_window t =
    match window_opens filing.f_filing_date with
    | Some opens -> t < opens
    | None -> true
  in
  add
    (contradicts (fun a -> before_window (Acceptance.utc a)))
    Acceptance_long_before_filing_date;
  add
    (earliest_receipt < max_int && before_window earliest_receipt)
    Received_before_filing_window;
  add (first_present < max_int && before_window first_present) Listed_before_filing_window;
  let dissemination =
    match acceptance with
    | Known (a, _) ->
      Result.value
        (Dissemination.narrow observed (Convert.acceptance_bounds_dissemination_below a))
        ~default:observed
    | Conflicting _ | Missing -> observed
  in
  let assumed =
    match policy, acceptance with
    | Some p, Known (a, _) ->
      (match
         Result.bind
           (Convert.assume_dissemination p ~filing_date:filing.f_filing_date a)
           (Dissemination.narrow dissemination)
       with
       | Ok d -> Some d
       | Error _ ->
         add true Assumption_contradicted;
         None)
    | _ -> None
  in
  (match acceptance with
   | Conflicting _ -> add true Acceptance_conflict
   | Missing ->
     let undecided =
       List.exists
         (fun e ->
            match e.claim with
            | Some (Accepted_undecided _) -> true
            | _ -> false)
         evidence
     in
     add true (if undecided then Acceptance_zone_undecided else Acceptance_missing)
   | Known (a, _) ->
     let day, _ = Acceptance.eastern a in
     add (day < filing.f_filing_date) Dated_later);
  add
    (List.exists (fun e -> e.ciks <> [] && not (List.mem filing.f_cik e.ciks)) evidence)
    Cik_mismatch;
  add (disagrees filing.f_form (fun e -> e.form) evidence) Form_mismatch;
  add (disagrees filing.f_period (fun e -> e.period) evidence) Period_mismatch;
  add
    (disagrees filing.f_filing_date (fun e -> e.filing_date) evidence)
    Filing_date_mismatch;
  add
    (List.length
       (List.sort_uniq compare (List.filter (( <> ) "") (List.map snd receipts)))
     > 1)
    Bytes_differ;
  { filing
  ; acceptance
  ; dissemination
  ; assumed
  ; live_receipt
  ; backfill
  ; problems = List.sort compare !problems
  }
;;

let audit_zone groups =
  let z = ref { compared = 0; utc_matches = 0; eastern_matches = 0; neither = 0 } in
  Hashtbl.iter
    (fun _ evidence ->
       let header =
         settle_acceptance (List.filter (fun e -> e.source = Sgml_header) evidence)
       in
       List.iter
         (fun e ->
            match header, e.claim with
            | Known (h, _), Some (Accepted_undecided { as_utc; as_eastern }) ->
              let is = Option.fold ~none:false ~some:(Acceptance.equal h) in
              let u = is as_utc
              and l = is as_eastern in
              let one b = Bool.to_int b in
              z
              := { compared = !z.compared + 1
                 ; utc_matches = !z.utc_matches + one u
                 ; eastern_matches = !z.eastern_matches + one l
                 ; neither = (!z.neither + if u || l then 0 else 1)
                 }
            | _ -> ())
         evidence)
    groups;
  !z
;;

let join ?policy filings evidence =
  let known = Hashtbl.create 4096 in
  List.iter
    (fun f ->
       if Hashtbl.mem known f.f_accession
       then invalid_arg "Thirteenf_clock.join: repeated accession";
       Hashtbl.add known f.f_accession ())
    filings;
  let groups = Hashtbl.create 4096
  and strangers = Hashtbl.create 64 in
  List.iter
    (fun e ->
       if Hashtbl.mem known e.accession
       then
         Hashtbl.replace
           groups
           e.accession
           (e :: Option.value (Hashtbl.find_opt groups e.accession) ~default:[])
       else Hashtbl.replace strangers e.accession ())
    evidence;
  let clocks =
    List.map
      (fun f ->
         settle
           ?policy
           f
           (Option.value (Hashtbl.find_opt groups f.f_accession) ~default:[]))
      (List.sort (fun a b -> compare a.f_accession b.f_accession) filings)
  in
  { clocks; orphans = Hashtbl.length strangers; zone = audit_zone groups }
;;

type basis =
  | On_live_receipt
  | On_observed_dissemination
  | On_assumed_dissemination
  | On_acceptance_as_if_public

let basis_name = function
  | On_live_receipt -> "live_receipt"
  | On_observed_dissemination -> "observed_dissemination"
  | On_assumed_dissemination -> "assumed_dissemination"
  | On_acceptance_as_if_public -> "acceptance_as_if_public"
;;

type verdict =
  | Known_by
  | Maybe_by
  | Not_by
  | No_evidence

(* The clock's bounds on one filing, both ends inclusive; [None] with no evidence at all. *)
let bounds basis c =
  if List.exists disqualifies c.problems
  then None
  else (
    let of_dissemination d =
      match Dissemination.(not_before d, not_after d) with
      | None, None -> None
      | lo, hi -> Some (Option.map fst lo, Option.map fst hi)
    in
    let point t = Some (Some t, Some t) in
    match basis with
    | On_live_receipt -> Option.bind c.live_receipt (fun r -> point (Receipt.utc r))
    | On_observed_dissemination -> of_dissemination c.dissemination
    | On_assumed_dissemination -> Option.bind c.assumed of_dissemination
    | On_acceptance_as_if_public ->
      (match c.acceptance with
       | Known (a, _) -> point (Acceptance.utc a)
       | Conflicting _ | Missing -> None))
;;

let known_at basis t c =
  match bounds basis c with
  | None -> No_evidence
  | Some (_, Some hi) when hi <= t -> Known_by
  | Some (Some lo, _) when lo > t -> Not_by
  | Some _ -> Maybe_by
;;

type original =
  | No_original
  | Original of string
  | Unordered_originals of string list

type history =
  { h_cik : string
  ; h_period : string
  ; h_filings : clocks list
  }

let histories j =
  let t = Hashtbl.create 1024 in
  List.iter
    (fun c ->
       let k = c.filing.f_cik, c.filing.f_period in
       Hashtbl.replace t k (c :: Option.value (Hashtbl.find_opt t k) ~default:[]))
    j.clocks;
  Hashtbl.fold (fun k l a -> (k, List.rev l) :: a) t []
  |> List.sort (fun (a, _) (b, _) -> compare a b)
  |> List.map (fun ((h_cik, h_period), h_filings) -> { h_cik; h_period; h_filings })
;;

let accession c = c.filing.f_accession
let is_original c = c.filing.f_form = "13F-HR"
let is_amendment c = c.filing.f_form = "13F-HR/A"

let certainly_before basis a b =
  match bounds basis a, bounds basis b with
  | Some (_, Some hi), Some (Some lo, _) -> hi < lo
  | _ -> false
;;

let first_among basis = function
  | [] -> No_original
  | [ c ] -> Original (accession c)
  | l ->
    (match
       List.find_opt
         (fun a -> List.for_all (fun b -> a == b || certainly_before basis a b) l)
         l
     with
     | Some a -> Original (accession a)
     | None -> Unordered_originals (List.map accession l))
;;

let first_original basis h = first_among basis (List.filter is_original h.h_filings)

type as_of =
  { original : original
  ; amendments : string list
  ; maybe : string list
  ; order_uncertain : bool
  }

let as_of basis t h =
  let verdict = known_at basis t in
  let known = List.filter (fun c -> verdict c = Known_by) h.h_filings in
  let maybe =
    List.filter
      (fun c ->
         match verdict c with
         | Maybe_by | No_evidence -> true
         | Known_by | Not_by -> false)
      h.h_filings
  in
  let originals = List.filter is_original known in
  let original =
    if originals = []
    then No_original
    else
      (* One that may have come earlier, or has no evidence, competes with those certainly known. *)
      first_among basis (originals @ List.filter is_original maybe)
  in
  let amendments =
    (* By lower bound: neighbours that are certainly ordered then order the whole list. *)
    List.sort
      (fun a b -> compare (bounds basis a, accession a) (bounds basis b, accession b))
      (List.filter is_amendment known)
  in
  let rec unordered = function
    | a :: (b :: _ as rest) -> (not (certainly_before basis a b)) || unordered rest
    | _ -> false
  in
  let number c =
    match int_of_string_opt c.filing.f_amendment_no with
    | Some n when digits c.filing.f_amendment_no -> n
    | _ -> 0
  in
  let rec backwards = function
    | a :: (b :: _ as rest) -> number b <= number a || backwards rest
    | _ -> false
  in
  let before_original =
    match original with
    | Original o ->
      let first = List.find (fun c -> accession c = o) h.h_filings in
      List.exists (fun a -> not (certainly_before basis first a)) amendments
    | No_original | Unordered_originals _ -> amendments <> []
  in
  { original
  ; amendments = List.map accession amendments
  ; maybe = List.map accession maybe
  ; order_uncertain = unordered amendments || backwards amendments || before_original
  }
;;
