module I = Ibit_infer
module D = Ibit_design
module Q_ = Ibit_quotes
module Qf = Ibit_quote_file
module Mf = Ibit_manifest
module A = Ibit_admit
module M = Ibit_match
module S = H1_sens
module J = Yojson.Safe.Util

type side =
  [ `Earlier
  | `Later
  ]

type leg =
  { s : float
  ; c : float
  ; side : side
  ; clear_ms : int
  }

type study =
  { net_s : S.study
  ; s_b0 : S.study
  ; s_b1 : S.study
  ; s_r : S.study
  ; r_pairs : I.pair list
  ; legs_b0 : leg list
  ; legs_b1 : leg list
  ; legs_r : leg list
  }

let blinded m ~judge =
  let get k = J.member k judge in
  let need ok why = if ok then [] else [ why ] in
  match judge with
  | `Assoc _ ->
    need (get "schema" = `String "mm-ibit-judge/1") "not a report of ibit_judge"
    @ need (get "manifest" = `String (Mf.digest m)) "the report judges another manifest"
    @ need (get "targets_requested" = `Bool true) "the judge requested no target"
    @ need
        (get "clock" = `String (Q_.clock_name Q_.Receipt_causal))
        "the judge did not use receipt-causal marks"
    @ need
        (match get "endpoints" with
         | `Assoc _ -> true
         | _ -> false)
        "the judge did not reach the economics, so outcomes stay unread"
  | _ -> [ "not a report of ibit_judge" ]
;;

let lat = Q_.primary_latency_ms

(* Net returns at the primary setting by decision time; [None] without a complete round
   trip. *)
let nets (f : D.frozen) ~additions ~quotes =
  let out = Hashtbl.create 2048
  and errors = ref [] in
  List.iter
    (fun day ->
       let times =
         List.concat_map
           (fun (e : D.s_event) ->
              if e.session <> day
              then []
              else
                e.decision_ms
                :: List.filter_map
                     (Option.map (fun (c : D.control) -> c.time))
                     [ e.b0; e.b1; e.r ])
           f.s
         |> List.sort_uniq compare
       in
       if times <> []
       then (
         let refuse e = errors := (Qf.file_name day ^ ": " ^ e) :: !errors in
         match quotes day with
         | Error e -> refuse e
         | Ok (d : Qf.day) ->
           (match Q_.feed d.events with
            | Error _ -> refuse "feed errors"
            | Ok feed ->
              List.iter
                (fun t ->
                   let label =
                     Q_.label
                       Q_.Receipt_causal
                       feed
                       ~additions
                       { Q_.decision_ms = t
                       ; latency_ms = lat
                       ; horizon_ms = Q_.primary_horizon_ms
                       }
                   in
                   match Result.map (Q_.exact_age ~time_ns:(Qf.time_ns d)) label with
                   | Ok (Q_.Complete { primary; _ }) ->
                     Hashtbl.replace out t (Q.to_float primary.net)
                   | Ok _ -> ()
                   | Error e -> refuse (Q_.label_error_name e))
                times)))
    f.sessions;
  match !errors with
  | [] -> Ok (Hashtbl.find_opt out)
  | l -> Error (List.rev l)
;;

let era_of day =
  match A.era_of_date day with
  | Some A.Fast -> I.Fast
  | _ -> I.Slow
;;

let obs day z = { I.z; day; week = I.week_of_day day; era = era_of day }

(* Eligible events, each with its outcome or a gap. *)
let study outcome eligible =
  let l = List.map (fun (e : D.s_event) -> e.session, outcome e) eligible in
  { S.obs = List.filter_map (fun (d, z) -> Option.map (obs d) z) l
  ; missing = List.filter_map (fun (d, z) -> if z = None then Some d else None) l
  }
;;

let rebuild (f : D.frozen) net =
  let at (c : D.control option) = Option.bind c (fun c -> net c.time) in
  let s (e : D.s_event) = net e.decision_ms in
  let common =
    List.filter (fun (e : D.s_event) -> Option.is_some e.b0 && Option.is_some e.b1) f.s
  in
  (* As the judge: a baseline difference needs all three legs. *)
  let minus pick (e : D.s_event) =
    match s e, at e.b0, at e.b1 with
    | Some y, Some x0, Some x1 -> Some (y -. pick x0 x1)
    | _ -> None
  in
  let with_r = List.filter (fun (e : D.s_event) -> Option.is_some e.r) f.s in
  let minus_r (e : D.s_event) =
    match s e, at e.r with
    | Some a, Some b -> Some (a -. b)
    | _ -> None
  in
  let legs events control complete =
    List.filter_map
      (fun (e : D.s_event) ->
         match control e, complete e with
         | Some (c : D.control), Some _ ->
           Option.bind (s e) (fun s ->
             Option.map
               (fun c_net ->
                  { s
                  ; c = c_net
                  ; side = (if c.time < e.decision_ms then `Earlier else `Later)
                  ; clear_ms = abs (c.time - e.decision_ms) - M.holding_ms
                  })
               (net c.time))
         | _ -> None)
      events
  in
  { net_s = study s f.s
  ; s_b0 = study (minus (fun x _ -> x)) common
  ; s_b1 = study (minus (fun _ x -> x)) common
  ; s_r = study minus_r with_r
  ; r_pairs =
      List.filter_map
        (fun (e : D.s_event) ->
           match minus_r e, e.dx with
           | Some d, Some dx ->
             Some
               { I.d
               ; dx
               ; pday = e.session
               ; pweek = I.week_of_day e.session
               ; pera = era_of e.session
               }
           | _ -> None)
        with_r
  ; legs_b0 = legs common (fun (e : D.s_event) -> e.b0) (minus (fun x _ -> x))
  ; legs_b1 = legs common (fun (e : D.s_event) -> e.b1) (minus (fun x _ -> x))
  ; legs_r = legs with_r (fun (e : D.s_event) -> e.r) minus_r
  }
;;

(* What was rebuilt must be what was judged, to the last digit JSON keeps. *)
let differences judge t =
  let endpoints = J.member "endpoints" judge in
  let near a = function
    | `Float b -> Float.abs (a -. b) <= 1e-9 *. Float.max 1. (Float.abs b)
    | `Int b -> a = float b
    | _ -> false
  in
  List.concat_map
    (fun (name, (s : S.study)) ->
       let e = J.member name endpoints in
       match e, S.registered s.obs with
       | `Assoc _, Ok r ->
         if
           J.member "n" e = `Int r.n
           && near r.mean (J.member "mean_bps" e)
           && near r.lcb (J.member "lcb95_bps" e)
         then []
         else [ name ^ ": the outcomes read here are not the ones judged" ]
       | _ -> [ name ^ ": not measured by the judge" ])
    [ "net_s", t.net_s; "delta_b0", t.s_b0; "delta_b1", t.s_b1; "delta_refilled", t.s_r ]
;;

let read m ~judge ~additions ~quotes =
  match blinded m ~judge with
  | _ :: _ as l -> Error l
  | [] ->
    (match D.of_manifest m with
     | Error l -> Error l
     | Ok f ->
       (match nets f ~additions ~quotes with
        | Error l -> Error l
        | Ok net ->
          let t = rebuild f net in
          (match differences judge t with
           | [] -> Ok t
           | l -> Error l)))
;;
