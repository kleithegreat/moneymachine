module S = Shared_ownership
module L = Nport_ledger
module R = Nport_refs

type refs =
  { funds : R.funds
  ; securities : R.securities
  ; shares_out : R.shares_out
  ; actions : R.actions
  ; events : R.fund_events
  }

let load_refs dir =
  let file = Filename.concat dir in
  let optional name load none =
    if Sys.file_exists (file name) then load (file name) else none
  in
  { funds = R.load_funds (file "funds.tsv")
  ; securities = R.load_securities (file "securities.tsv")
  ; shares_out = R.load_shares_out (file "shares_out.tsv")
  ; actions = optional "actions.tsv" R.load_actions R.no_actions
  ; events = optional "fund_events.tsv" R.load_fund_events R.no_fund_events
  }
;;

let count_age_limit = 400

type tally =
  { reports : int
  ; closed : int
  ; replaced : int
  ; doubtful : int
  ; incomplete : int
  ; gone : int
  ; unclear : int
  ; not_public : int
  ; unplaced : int
  }

type t =
  { at : int
  ; on : string
  ; funds : S.t
  ; lookup : string -> S.security
  ; section : S.cross_section
  ; tally : tally
  }

(* What becomes of a fund's newest report. *)
type standing =
  | Current
  | Doubtful
  | Closed
  | Replaced

let standing refs ~at ~on ~newest (s : L.snapshot) ~age_days =
  let f = s.filing in
  let later series =
    match Hashtbl.find_opt newest series with
    | Some date -> date > f.report_date
    | None -> false
  in
  let renamed = List.assoc_opt f.series (R.renames refs.events ~at) in
  let events = R.events refs.events ~at ~from:f.report_date ~until:on f.series in
  (* Closed for certain only when every version of the report says so. *)
  let final =
    f.final_filing
    && List.for_all (fun (v : L.version) -> v.v_filing.final_filing) s.alternatives
  in
  if final || List.mem R.Closure events
  then Closed
  else if Option.fold ~none:false ~some:later renamed
  then Replaced
  else (
    let absorbed =
      List.filter_map
        (function
          | R.Absorbed into -> Some into
          | R.Closure | R.Renamed _ -> None)
        events
    in
    if List.exists later absorbed
    then Replaced
    else if
      absorbed <> []
      || s.conflict
      || f.clock_conflict <> ""
      || age_days > L.stale_after_days
    then Doubtful
    else Current)
;;

(* An identifier no real security has, so that its lookup is unknown. *)
let untraceable security = "unclear:" ^ security

let carried refs ~at ~on ~from held =
  let sums = Hashtbl.create 64 in
  let gone = ref 0
  and unclear = ref 0 in
  let bump security shares =
    Hashtbl.replace
      sums
      security
      (float_of_int shares +. Option.value ~default:0. (Hashtbl.find_opt sums security))
  in
  Array.iter
    (fun (h : L.holding) ->
       match R.carry refs.actions ~at ~from ~until:on h.security h.shares with
       | Carried { security; shares; applied = _ } -> bump security shares
       | Gone -> incr gone
       | Unclear _ ->
         incr unclear;
         bump (untraceable h.security) h.shares)
    held;
  sums, !gone, !unclear
;;

(* A security's largest balance over every version that may be the right one. *)
let holdings refs ~at ~on (s : L.snapshot) =
  let read = carried refs ~at ~on ~from:s.filing.report_date in
  List.fold_left
    (fun (most, gone, unclear) (v : L.version) ->
       let sums, g, u = read v.v_holdings in
       Hashtbl.iter
         (fun security shares ->
            match Hashtbl.find_opt most security with
            | Some x when x >= shares -> ()
            | _ -> Hashtbl.replace most security shares)
         sums;
       most, max gone g, max unclear u)
    (read s.holdings)
    s.alternatives
;;

let lookup refs ~count_age ~at ~on security : S.security =
  let info = R.security refs.securities ~at security in
  { issuer = Option.map (fun (i : R.security) -> i.issuer) info
  ; sector =
      Option.bind info (fun (i : R.security) ->
        if i.sector = "?" then None else Some i.sector)
  ; outstanding =
      Option.bind (R.shares_out refs.shares_out ~at ~on security) (fun (count, as_of) ->
        if Nport_io.days_between as_of on > count_age
        then None
        else (
          match R.carry refs.actions ~at ~from:as_of ~until:on security count with
          | Carried { security = same; shares; applied = _ } when same = security ->
            Some (float_of_int shares)
          | Carried _ | Gone | Unclear _ -> None))
  }
;;

let build ?(count_age = count_age_limit) ledger refs ~at =
  let on = Nport_io.eastern_date at in
  let newest = Hashtbl.create 1024 in
  ignore
    (L.iter_latest ledger ~at (fun s ~age_days:_ ->
       Hashtbl.replace newest s.filing.series s.filing.report_date)
     : L.coverage);
  let t = S.create () in
  let tally =
    ref
      { reports = 0
      ; closed = 0
      ; replaced = 0
      ; doubtful = 0
      ; incomplete = 0
      ; gone = 0
      ; unclear = 0
      ; not_public = 0
      ; unplaced = L.unplaced ledger
      }
  in
  let coverage =
    L.iter_latest ledger ~at (fun s ~age_days ->
      let n = !tally in
      let n = { n with reports = n.reports + 1 } in
      match standing refs ~at ~on ~newest s ~age_days with
      | Closed -> tally := { n with closed = n.closed + 1 }
      | Replaced -> tally := { n with replaced = n.replaced + 1 }
      | (Current | Doubtful) as standing ->
        let known = R.fund refs.funds ~at s.filing.series in
        let kind : S.kind =
          match known with
          | None -> Unclassified
          | Some { kind = Broad | Other; _ } -> Wide
          | Some { kind = Thematic | Sector; _ } ->
            if standing = Doubtful then Unclassified else Narrow
        in
        let fund : S.fund =
          { series = s.filing.series
          ; family = Option.map (fun (f : R.fund) -> f.family) known
          ; kind
          }
        in
        let sums, gone, unclear = holdings refs ~at ~on s in
        Hashtbl.iter (fun security shares -> S.add t fund ~security ~shares) sums;
        let wide = kind = Wide in
        let bump on k = if on then k + 1 else k in
        tally
        := { n with
             doubtful = bump (standing = Doubtful) n.doubtful
           ; incomplete =
               bump
                 ((not wide)
                  && (s.filing.unreadable_rows > 0
                      || List.exists
                           (fun (v : L.version) -> v.v_filing.unreadable_rows > 0)
                           s.alternatives))
                 n.incomplete
           ; gone = (n.gone + if wide then 0 else gone)
           ; unclear = (n.unclear + if wide then 0 else unclear)
           })
  in
  let lookup = lookup refs ~count_age ~at ~on in
  { at
  ; on
  ; funds = t
  ; lookup
  ; section = S.cross_section t ~lookup
  ; tally = { !tally with not_public = coverage.hidden }
  }
;;

let gate t =
  match S.gate t.section with
  | Fails when t.tally.incomplete > 0 || t.tally.unplaced > 0 -> S.Open
  | g -> g
;;
