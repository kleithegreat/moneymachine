open Core

type polarity =
  | Obs
  | Fcst
  | Sched
[@@deriving sexp_of, equal, quickcheck]

type revision_state =
  | Original
  | Restated
  | Retracted
[@@deriving sexp_of, equal, quickcheck]

type obs_key =
  { entity : string
  ; source : string
  ; metric : string
  ; event_time : int
  ; polarity : polarity
  }
[@@deriving sexp_of, equal, quickcheck]

type obs =
  { key : obs_key
  ; known_at : int
  ; revision_id : int
  ; obs_id : int
  ; state : revision_state
  ; quality : int
  ; license : string
  }
[@@deriving sexp_of, equal, quickcheck]

type pod_view =
  { allowed_sources : string list option
  ; allowed_licenses : string list option
  ; min_quality : int
  ; polarity_filter : polarity option
  }
[@@deriving sexp_of, equal, quickcheck]

let in_opt_list xs_opt x =
  match xs_opt with
  | None -> true
  | Some xs -> List.mem xs x ~equal:String.equal
;;

let polarity_matches filter p =
  match filter with
  | None -> true
  | Some target -> equal_polarity p target
;;

let in_scope view o =
  in_opt_list view.allowed_sources o.key.source
  && in_opt_list view.allowed_licenses o.license
  && polarity_matches view.polarity_filter o.key.polarity
;;

let admits view o = in_scope view o && view.min_quality <= o.quality

let ranks_higher cand cur =
  if cur.known_at < cand.known_at
  then true
  else if cand.known_at < cur.known_at
  then false
  else if cur.revision_id < cand.revision_id
  then true
  else if cand.revision_id < cur.revision_id
  then false
  else cur.obs_id < cand.obs_id
;;

let pick_better cand = function
  | None -> Some cand
  | Some cur -> if ranks_higher cand cur then Some cand else Some cur
;;

let rec latest_revision rows view ~as_of key =
  match rows with
  | [] -> None
  | o :: rest ->
    let tail = latest_revision rest view ~as_of key in
    if equal_obs_key o.key key && o.known_at <= as_of && in_scope view o
    then pick_better o tail
    else tail
;;

let usable view o =
  match o.state with
  | Retracted -> false
  | Original | Restated -> admits view o
;;

let pit_latest rows view ~as_of key =
  Option.filter (latest_revision rows view ~as_of key) ~f:(usable view)
;;

let asof_match right_rows view ~as_of ~left_event_time =
  (* Resolve each key once. The original right folds prefer the last input
     on both rank ties and event-time ties; retain positions explicitly.
     Quality and retraction are checked only AFTER choosing the revision. *)
  let winners = Hashtbl.Poly.create () in
  List.iteri right_rows ~f:(fun i r ->
    if r.key.event_time <= left_event_time && r.known_at <= as_of && in_scope view r
    then
      Hashtbl.update winners r.key ~f:(function
        | Some ((prev, _) as old) when ranks_higher prev r -> old
        | _ -> r, i));
  Hashtbl.fold winners ~init:None ~f:(fun ~key:_ ~data:((r, i) as row) best ->
    if not (usable view r)
    then best
    else (
      match best with
      | Some (cur, j)
        when cur.key.event_time > r.key.event_time
             || (cur.key.event_time = r.key.event_time && j > i) -> best
      | _ -> Some row))
  |> Option.map ~f:fst
;;
