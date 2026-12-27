type cell =
  { truth : string
  ; belief : string
  ; false_positive : float
  ; power : float
  }

let gaussian state =
  let u = 1. -. Random.State.float state 1. in
  sqrt (-2. *. log u) *. cos (2. *. Float.pi *. Random.State.float state 1.)
;;

(* Standardised means under [w], drawn from one shared effect per group. *)
let means ~seed ~draws (w : Fz_depend.weights) (events : Fz_event.t list) =
  let state = Random.State.make [| seed |] in
  let n = float_of_int (List.length events) in
  let layer weight label =
    let sizes = Hashtbl.create 64 in
    List.iter
      (fun e ->
         let k = label e in
         Hashtbl.replace
           sizes
           k
           (1. +. Option.value ~default:0. (Hashtbl.find_opt sizes k)))
      events;
    let shares = Hashtbl.fold (fun _ size acc -> size :: acc) sizes [] in
    sqrt weight, Array.of_list (List.sort Float.compare shares)
  in
  let known = Option.value ~default:"?" in
  let day (e : Fz_event.t) = known (Option.map string_of_int e.event)
  and week (e : Fz_event.t) =
    known (Option.map (fun d -> string_of_int ((d + 3) / 7)) e.event)
  in
  let layers =
    [ layer w.issuer (fun (e : Fz_event.t) -> known e.issuer)
    ; layer w.batch (fun e -> known e.batch)
    ; layer w.day day
    ; layer w.sector_day (fun e -> day e ^ "\t" ^ known e.sector)
    ; layer w.week week
    ; layer w.family (fun e -> known e.family)
    ]
  in
  let own = 1. -. (w.issuer +. w.batch +. w.day +. w.sector_day +. w.week +. w.family) in
  Array.init draws (fun _ ->
    let shared =
      List.fold_left
        (fun acc (scale, sizes) ->
           if scale = 0.
           then acc
           else
             acc
             +. (scale
                 *. Array.fold_left (fun s size -> s +. (size *. gaussian state)) 0. sizes
                ))
        0.
        layers
    in
    (shared +. (sqrt (own *. n) *. gaussian state)) /. n)
;;

let sd_of w events =
  let set = Fz_depend.create w Together in
  List.iter (fun e -> Fz_depend.add set e ~s:1.) events;
  Fz_depend.sd_mean set
;;

let variance_ratio ~seed ~draws w events =
  let m = means ~seed ~draws w events in
  let v = Array.fold_left (fun acc x -> acc +. (x *. x)) 0. m /. float_of_int draws in
  v /. (sd_of w events ** 2.)
;;

let beliefs =
  [ "independent", Fz_depend.independent
  ; "planning", Fz_depend.planning
  ; "adverse", Fz_depend.adverse
  ]
;;

let table ~seed ~draws events =
  List.concat_map
    (fun (truth, w) ->
       let m = means ~seed ~draws w events in
       List.map
         (fun (belief, b) ->
            let sd = sd_of b events in
            let passing shift =
              let hits =
                Array.fold_left
                  (fun k x -> if (x +. shift) /. sd > 2.1280452341849 then k + 1 else k)
                  0
                  m
              in
              float_of_int hits /. float_of_int draws
            in
            { truth
            ; belief
            ; false_positive = passing 0.
            ; power = passing (Fz_screen.multiplier *. sd)
            })
         beliefs)
    beliefs
;;

let render cells =
  String.concat
    "\n"
    ("true dependence  assumed         passes with no effect  passes at its own smallest \
      effect"
     :: List.map
          (fun c ->
             Printf.sprintf
               "%-16s %-15s %20.1f%% %34.0f%%"
               c.truth
               c.belief
               (100. *. c.false_positive)
               (100. *. c.power))
          cells)
  ^ "\n"
;;
