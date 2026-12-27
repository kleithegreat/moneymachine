(* See forced_sim.mli. *)

open Nport_io
module W = Nport_world
module FR = Forced_rules

let total = Array.fold_left ( +. ) 0.

let normalise w =
  let s = total w in
  Array.map (fun x -> x /. s) w
;;

let cap_weights ~cap w =
  let held = Array.fold_left (fun n x -> if x > 0. then n + 1 else n) 0 w in
  if cap *. float held < 1. then refuse "a cap of %g cannot hold %d names" cap held;
  let w = normalise w in
  let at_cap = Array.map (fun _ -> false) w in
  let rec go w =
    let over = ref false in
    Array.iteri
      (fun i x ->
         if (not at_cap.(i)) && x > cap +. 1e-12
         then (
           at_cap.(i) <- true;
           over := true))
      w;
    if not !over
    then w
    else (
      let fixed =
        cap *. float (Array.fold_left (fun n b -> if b then n + 1 else n) 0 at_cap)
      in
      let free = ref 0. in
      Array.iteri (fun i x -> if not at_cap.(i) then free := !free +. x) w;
      go
        (Array.mapi
           (fun i x -> if at_cap.(i) then cap else x *. (1. -. fixed) /. !free)
           w))
  in
  go w
;;

let members ~enter ~keep ~size held =
  let order = Array.init (Array.length size) Fun.id in
  Array.stable_sort (fun i j -> compare size.(j) size.(i)) order;
  let out = Array.map (fun _ -> false) held in
  Array.iteri (fun rank i -> out.(i) <- rank < enter || (held.(i) && rank < keep)) order;
  out
;;

type spec =
  { seed : int
  ; funds : int
  ; names : int
  ; universe : int
  ; first : int
  ; last : int
  ; method_ : FR.method_
  ; stated : bool
  ; ownership : float
  ; drift : float
  ; reference_drift : float
  ; flow : float
  ; date_groups : int
  ; sessions : int
  ; round_trip : bool
  ; share_counts : bool
  ; seldom : float
  }

let base =
  { seed = 1
  ; funds = 40
  ; names = 40
  ; universe = 800
  ; first = 12
  ; last = 24
  ; method_ = Cap 0.05
  ; stated = true
  ; ownership = 0.02
  ; drift = 0.2
  ; reference_drift = 0.
  ; flow = 0.15
  ; date_groups = 3
  ; sessions = 1
  ; round_trip = false
  ; share_counts = false
  ; seldom = 0.
  }
;;

type truth =
  { t_series : string
  ; t_event : string
  ; t_security : string
  ; t_traded : float
  ; t_share : float
  }

type files =
  { archives : string list
  ; rules : string
  ; funds_file : string
  ; securities : string
  ; shares_out : string
  ; flows : string option
  }

let security i = Printf.sprintf "SYN%05dZ" i
let series f = Printf.sprintf "S9%08d" f

let gauss rng =
  let u = 1. -. Random.State.float rng 1. in
  sqrt (-2. *. log u) *. cos (2. *. Float.pi *. Random.State.float rng 1.)
;;

let shock rng sd = exp (sd *. gauss rng)
let weekday = Forced_decision.weekday

type fund =
  { id : int
  ; pool : int array (* securities the fund could hold *)
  ; mutable shares : float array (* over [pool] *)
  }

(* Shares the rule asks for, given each name's value and the size used for ranking. *)
let target spec ~value ~size shares =
  let worth = Array.mapi (fun i s -> s *. value.(i)) shares in
  let nav = total worth in
  let weights =
    match spec.method_ with
    | FR.Cap cap -> cap_weights ~cap worth
    | Equal | Unstated ->
      normalise (Array.map (fun s -> if s > 0. then 1. else 0.) shares)
    | Reconstitution { enter; keep } ->
      let m = members ~enter ~keep ~size (Array.map (fun s -> s > 0.) shares) in
      normalise (Array.mapi (fun i x -> if m.(i) then x else 0.) size)
  in
  Array.mapi (fun i w -> w *. nav /. value.(i)) weights
;;

(* Runs the market. [report k fund] is called with each fund's holdings at quarter [k], [trade] after each rebalance
   with the shares just before and after it, and [flow] with the money ratio of each interval. *)
let run spec ~report ~trade ~flow =
  let rng = Random.State.make [| spec.seed |] in
  let value = Array.init spec.universe (fun _ -> shock rng 1.) in
  let size_of = Array.init spec.universe (fun _ -> shock rng 0.8) in
  let outstanding = Array.make spec.universe 0. in
  let pool_size =
    match spec.method_ with
    | Reconstitution { keep; _ } -> max (2 * keep) spec.names
    | _ -> spec.names
  in
  let funds =
    Array.init spec.funds (fun id ->
      let pool = Array.make pool_size (-1) in
      let used = Hashtbl.create 64 in
      Array.iteri
        (fun i _ ->
           let rec draw () =
             let s = Random.State.int rng spec.universe in
             if Hashtbl.mem used s then draw () else s
           in
           let s = draw () in
           Hashtbl.replace used s ();
           pool.(i) <- s)
        pool;
      let at a = Array.map (fun s -> a.(s)) pool in
      let start =
        Array.mapi
          (fun i s ->
             1e6 *. size_of.(s) /. value.(s) *. if i < spec.names then 1. else 0.)
          pool
      in
      let f = { id; pool; shares = start } in
      (* Starts just after a rebalance. *)
      f.shares <- target spec ~value:(at value) ~size:(at size_of) start;
      f)
  in
  Array.iter
    (fun f ->
       Array.iteri
         (fun i s ->
            if outstanding.(s) = 0.
            then (
              let position =
                if f.shares.(i) > 0.
                then f.shares.(i)
                else 1e6 *. size_of.(s) /. value.(s)
              in
              outstanding.(s)
              <- Float.round (position /. (spec.ownership *. shock rng 0.5))))
         f.pool)
    funds;
  Array.iter (fun f -> report spec.first f value) funds;
  for k = spec.first to spec.last - 1 do
    (* Two halves of the quarter around the reference date, then the days to the trade. *)
    let move sd =
      Array.iteri
        (fun i v ->
           let x = shock rng sd in
           value.(i) <- v *. x;
           size_of.(i) <- size_of.(i) *. x)
        value
    in
    move (spec.drift /. sqrt 2.);
    let at_reference = Array.copy value
    and size_reference = Array.copy size_of in
    if spec.reference_drift > 0. then move spec.reference_drift;
    Array.iter
      (fun f ->
         let m1 = shock rng (spec.flow /. sqrt 2.)
         and m2 = shock rng (spec.flow /. sqrt 2.) in
         let pick a = Array.map (fun s -> a.(s)) f.pool in
         let before = Array.map (fun s -> s *. m1) f.shares in
         let rebalances = Random.State.float rng 1. >= spec.seldom in
         let after =
           if rebalances
           then target spec ~value:(pick at_reference) ~size:(pick size_reference) before
           else before
         in
         if rebalances then trade k f ~value ~before ~after ~later:m2;
         flow k f (m1 *. m2);
         f.shares
         <- Array.map (fun s -> s *. m2) (if spec.round_trip then before else after))
      funds;
    move (spec.drift /. sqrt 2.);
    Array.iter (fun f -> report (k + 1) f value) funds
  done;
  outstanding, size_of
;;

let trade_date spec k f =
  weekday (add_days (W.quarter_end (k + 1)) (-10 - (28 * (f mod spec.date_groups))))
;;

let write ~dir spec =
  Sys.mkdir dir 0o755;
  let path f = Filename.concat dir f in
  let reports = Hashtbl.create 32
  and truth = ref []
  and flow_rows = ref []
  and notices = ref [] in
  let report k f _ =
    let holdings =
      Array.to_list f.shares
      |> List.mapi (fun i s -> i, Float.round s)
      |> List.filter (fun (_, s) -> s >= 1.)
      |> List.map (fun (i, s) -> W.stock (security f.pool.(i)) (Printf.sprintf "%.0f" s))
    in
    let date = W.quarter_end k in
    Hashtbl.add
      reports
      k
      { W.accession = Printf.sprintf "%010d-%02d-%06d" 9 k f.id
      ; form = "NPORT-P"
      ; filed = add_days date 60
      ; report_date = date
      ; series = series f.id
      ; cik = string_of_int (9000 + (f.id / 5))
      ; final = false
      ; holdings
      }
  in
  let event k f = Printf.sprintf "%s-q%02d" (series f.id) k in
  let trade k f ~value:_ ~before ~after ~later =
    let d = trade_date spec k f.id in
    let r = add_days d (-7) in
    let m, cap, enter, keep =
      match spec.method_ with
      | _ when not spec.stated -> "unstated", "?", "?", "?"
      | FR.Cap c -> "cap", Printf.sprintf "%g" c, "?", "?"
      | Equal -> "equal", "?", "?", "?"
      | Reconstitution { enter; keep } ->
        "reconstitution", "?", string_of_int enter, string_of_int keep
      | Unstated -> "unstated", "?", "?", "?"
    in
    notices
    := [ event k f
       ; series f.id
       ; d
       ; string_of_int spec.sessions
       ; r
       ; m
       ; cap
       ; enter
       ; keep
       ; "scheduled"
       ; add_days d (-60)
       ; "synthetic"
       ]
       :: !notices;
    if not spec.round_trip
    then
      Array.iteri
        (fun i b ->
           let t = (after.(i) -. b) *. later in
           if Float.abs t >= 1.
           then
             truth
             := { t_series = series f.id
                ; t_event = event k f
                ; t_security = security f.pool.(i)
                ; t_traded = t
                ; t_share = (if b > 0. then (after.(i) /. b) -. 1. else 1.)
                }
                :: !truth)
        before
  in
  let flow k f m =
    flow_rows
    := [ series f.id
       ; W.quarter_end k
       ; W.quarter_end (k + 1)
       ; Printf.sprintf "%.12g" m
       ; W.quarter_end (k + 1)
       ; "synthetic"
       ]
       :: !flow_rows
  in
  let outstanding, _ = run spec ~report ~trade ~flow in
  let file name header rows =
    let w = create (path name) in
    write_line w (String.concat "\t" header);
    List.iter (fun r -> write_line w (String.concat "\t" r)) rows;
    ignore (finish w);
    path name
  in
  let archives =
    List.init
      (spec.last - spec.first + 1)
      (fun i ->
         let k = spec.first + i in
         let d = path (Printf.sprintf "q%02d" k) in
         W.write ~dir:d (List.to_seq (List.rev (Hashtbl.find_all reports k)));
         d)
  in
  let names =
    List.filter (fun i -> outstanding.(i) > 0.) (List.init spec.universe Fun.id)
  in
  let rules =
    file
      "rules.tsv"
      [ "event"
      ; "series"
      ; "trade_date"
      ; "sessions"
      ; "reference_date"
      ; "method"
      ; "cap"
      ; "enter_rank"
      ; "keep_rank"
      ; "status"
      ; "known_at"
      ; "source"
      ]
      (List.rev !notices)
  in
  let funds_file =
    file
      "funds.tsv"
      [ "series"; "family"; "kind"; "known_at"; "source" ]
      (List.init spec.funds (fun f ->
         [ series f
         ; Printf.sprintf "Sponsor%d" (f mod 8)
         ; "thematic"
         ; "2020-01-01"
         ; "synthetic"
         ]))
  in
  let securities =
    file
      "securities.tsv"
      [ "security"; "issuer"; "sector"; "known_at"; "source" ]
      (List.map
         (fun i ->
            [ security i
            ; Printf.sprintf "Issuer%d" i
            ; Printf.sprintf "sector%d" (i mod 10)
            ; "2020-01-01"
            ; "synthetic"
            ])
         names)
  in
  let shares_out =
    file
      "shares_out.tsv"
      [ "security"; "as_of"; "shares"; "known_at"; "source" ]
      (List.concat_map
         (fun i ->
            List.map
              (fun year ->
                 [ security i
                 ; Printf.sprintf "%d-12-31" year
                 ; Printf.sprintf "%.0f" outstanding.(i)
                 ; Printf.sprintf "%d-02-15" (year + 1)
                 ; "synthetic"
                 ])
              [ 2021; 2022; 2023; 2024 ])
         names)
  in
  let flows =
    if spec.share_counts
    then
      Some
        (file
           "flows.tsv"
           [ "series"; "from"; "until"; "ratio"; "known_at"; "source" ]
           (List.rev !flow_rows))
    else None
  in
  { archives; rules; funds_file; securities; shares_out; flows }, List.rev !truth
;;

type foresight =
  { fresh : int * int * int
  ; stale : int * int * int
  }

let foresight spec =
  (* The report public at a decision near the end of quarter k+1 is the one for quarter k at best (60 days), and k-1
     for the earliest trade dates. *)
  let held = Hashtbl.create 256 in
  let fresh = ref (0, 0, 0)
  and stale = ref (0, 0, 0) in
  let report k f value =
    Hashtbl.replace
      held
      (k, f.id)
      (Array.copy f.shares, Array.map (fun s -> value.(s)) f.pool)
  in
  let trade k f ~value ~before ~after ~later:_ =
    let d = trade_date spec k f.id in
    let at = end_of_day (add_days d (-6)) in
    let public j = end_of_day (add_days (W.quarter_end j) 60) <= at in
    let j = if public k then k else k - 1 in
    match Hashtbl.find_opt held (j, f.id) with
    | None -> ()
    | Some (shares, old) ->
      let now = Array.map (fun s -> value.(s)) f.pool in
      let score acc value =
        (* Ranking sizes are not in a report, so only weight rules can be foreseen this way. *)
        let want = target spec ~value ~size:(Array.map2 ( *. ) shares value) shares in
        Array.iteri
          (fun i b ->
             let real = if b > 0. then (after.(i) /. b) -. 1. else 0. in
             let guess = if shares.(i) > 0. then (want.(i) /. shares.(i)) -. 1. else 0. in
             let n, ok, all = !acc in
             let big x = Float.abs x >= 0.02 in
             acc
             := ( (n + if big guess then 1 else 0)
                , (ok + if big guess && big real && real *. guess > 0. then 1 else 0)
                , all + if big real then 1 else 0 ))
          before
      in
      score fresh now;
      score stale old
  in
  ignore (run spec ~report ~trade ~flow:(fun _ _ _ -> ()));
  { fresh = !fresh; stale = !stale }
;;
