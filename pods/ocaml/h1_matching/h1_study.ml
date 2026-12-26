module I = Ibit_infer
module H = Hl_flow_shock
open H1_worlds

type paired = session -> float list

type estimator =
  | Paired of paired
  | Pooled of (session -> side)

let diff l = l.s -. l.c

type bound =
  { n : int
  ; mean : float
  ; lcb : float
  ; se : float
  }

let t975 =
  let table = Array.init 101 (fun df -> if df = 0 then nan else I.t_quantile ~df 0.975) in
  fun df -> if df < Array.length table then table.(df) else I.t_quantile ~df 0.975
;;

(* [parts] holds each session's summed influence on the estimate (its deviations over n). *)
let clustered ~n ~mean parts =
  let level key =
    let t = Hashtbl.create 64 in
    List.iter
      (fun (day, u) ->
         let k = key day in
         Hashtbl.replace t k (u +. Option.value ~default:0. (Hashtbl.find_opt t k)))
      parts;
    let g = Hashtbl.length t in
    if g < 2
    then None
    else (
      let ss = Hashtbl.fold (fun _ u a -> a +. (u *. u)) t 0. in
      let se = sqrt (ss *. float g /. float (g - 1)) in
      Some (se, mean -. (t975 (g - 1) *. se)))
  in
  match level Fun.id, level I.week_of_day with
  | Some (sd, ld), Some (sw, lw) ->
    Some { n; mean; lcb = Float.min ld lw; se = Float.max sd sw }
  | _ -> None
;;

(* Paired differences reach the bound only through each session's count and sum. *)
let of_sums ~edge l =
  let n = List.fold_left (fun a (_, (n, _)) -> a + n) 0 l in
  if n < 2
  then None
  else (
    let fn = float n in
    let mean = List.fold_left (fun a (_, (_, z)) -> a +. z) 0. l /. fn in
    List.filter_map
      (fun (d, (k, z)) ->
         if k = 0 then None else Some (d, (z -. (float k *. mean)) /. fn))
      l
    |> clustered ~n ~mean:(mean +. edge))
;;

let sums f s =
  let z = f s in
  List.length z, List.fold_left ( +. ) 0. z
;;

let bound ?(edge = 0.) e l =
  match e with
  | Paired f -> of_sums ~edge (List.map (fun (d, s) -> d, sums f s) l)
  | Pooled side ->
    let strata = Hashtbl.create 16 in
    List.iter
      (fun (_, s) ->
         List.iter
           (fun (k, y, n) ->
              let a, b = Option.value ~default:(0., 0) (Hashtbl.find_opt strata k) in
              Hashtbl.replace strata k (a +. y, b + n))
           (side s).strata)
      l;
    let events s = List.filter (fun p -> Hashtbl.mem strata (stratum p)) s.events in
    let used = Hashtbl.create 16 in
    let n =
      List.fold_left
        (fun a (_, s) ->
           List.fold_left
             (fun a p ->
                let k = stratum p in
                Hashtbl.replace
                  used
                  k
                  (1 + Option.value ~default:0 (Hashtbl.find_opt used k));
                a + 1)
             a
             (events s))
        0
        l
    in
    if n < 2
    then None
    else (
      let fn = float n in
      let rate k =
        let y, m = Hashtbl.find strata k in
        y /. float m, float m
      in
      let z p = p.pay +. edge -. fst (rate (stratum p)) in
      let mean =
        List.fold_left
          (fun a (_, s) -> List.fold_left (fun a p -> a +. z p) a (events s))
          0.
          l
        /. fn
      in
      (* Linearized: S's deviations, less the error of each stratum's candidate mean. *)
      clustered
        ~n
        ~mean
        (List.map
           (fun (d, s) ->
              let own = List.fold_left (fun a p -> a +. z p -. mean) 0. (events s) in
              let theirs =
                List.fold_left
                  (fun a (k, y, m) ->
                     match Hashtbl.find_opt used k with
                     | None -> a
                     | Some u ->
                       let r, total = rate k in
                       a +. (float u /. total *. (y -. (r *. float m))))
                  0.
                  (side s).strata
              in
              d, (own -. theirs) /. fn)
           l))
;;

let monday = H.days_of_civil 2026 4 6
let weekday i = monday + (i / 5 * 7) + (i mod 5)
let overall e a = bound e (List.mapi (fun i s -> weekday i, s) (Array.to_list a))

type rate =
  { positive : float
  ; events : float
  }

let rate ?edge ~reps e pool =
  let days = List.init 75 (fun i -> weekday (2 * i)) in
  let n = Array.length pool in
  let study st of_index = List.map (fun d -> d, of_index (Random.State.int st n)) days in
  let one =
    match e with
    | Paired f ->
      let z = Array.map (sums f) pool in
      fun st -> of_sums ~edge:(Option.value ~default:0. edge) (study st (Array.get z))
    | Pooled _ -> fun st -> bound ?edge e (study st (Array.get pool))
  in
  let domains = min 4 (Domain.recommended_domain_count ()) in
  let work k =
    let hits = ref 0
    and events = ref 0 in
    let i = ref k in
    while !i < reps do
      (match one (Random.State.make [| 7; !i; 2627 |]) with
       | None -> ()
       | Some b ->
         events := !events + b.n;
         if b.lcb > 0. then incr hits);
      i := !i + domains
    done;
    !hits, !events
  in
  let others = List.init (domains - 1) (fun k -> Domain.spawn (fun () -> work (k + 1))) in
  let first = work 0 in
  let hits, events =
    List.fold_left
      (fun (a, b) d ->
         let x, y = Domain.join d in
         a + x, b + y)
      first
      others
  in
  let r = float reps in
  { positive = 100. *. float hits /. r; events = float events /. r }
;;
