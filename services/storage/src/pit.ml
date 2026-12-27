open Core

type polarity =
  | Obs
  | Fcst
  | Sched
[@@deriving sexp_of, equal, compare, quickcheck]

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
[@@deriving sexp_of, equal, compare, quickcheck]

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

module Key = struct
  module T = struct
    type t = obs_key [@@deriving compare, sexp_of]
  end

  include T
  include Comparator.Make (T)
end

module Index = struct
  type t =
    { view : pod_view
    ; as_of : int
    ; winners : obs Map.M(Key).t
    ; (* Usable winners in ascending (event_time, input position) order. *)
      usable_by_time : obs array
    }

  let build rows view ~as_of =
    (* Same per-key winner as the scans: a later row replaces the current
       winner unless the current one ranks strictly higher. *)
    let winners =
      List.foldi
        rows
        ~init:(Map.empty (module Key))
        ~f:(fun i acc r ->
          if r.known_at <= as_of && in_scope view r
          then
            Map.update acc r.key ~f:(function
              | Some ((prev, _) as old) when ranks_higher prev r -> old
              | _ -> r, i)
          else acc)
    in
    let usable_by_time =
      Map.data winners
      |> List.filter ~f:(fun (r, _) -> usable view r)
      |> List.sort ~compare:(fun (a, i) (b, j) ->
        [%compare: int * int] (a.key.event_time, i) (b.key.event_time, j))
      |> List.map ~f:fst
      |> Array.of_list
    in
    { view; as_of; winners = Map.map winners ~f:fst; usable_by_time }
  ;;

  let view t = t.view
  let as_of t = t.as_of
  let latest_revision t key = Map.find t.winners key
  let pit_latest t key = Option.filter (latest_revision t key) ~f:(usable t.view)

  let asof_match t ~left_event_time =
    Array.binary_search
      t.usable_by_time
      ~compare:(fun r left -> Int.compare r.key.event_time left)
      `Last_less_than_or_equal_to
      left_event_time
    |> Option.map ~f:(Array.get t.usable_by_time)
  ;;
end
