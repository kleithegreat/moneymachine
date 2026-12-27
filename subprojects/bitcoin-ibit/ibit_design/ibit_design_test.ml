(* Synthetic checks: the control vector against a direct evaluation, pools against a brute
   force, sell admissions, exact reading back, and one edit per consistency rule. *)

module A = Ibit_admit
module M = Ibit_match
module S = Ibit_support
module I = Ibit_infer
module D = Ibit_design
module Mf = Ibit_manifest
module F = Ibit_design_fixture

let failures = ref 0

let check name ok =
  if not ok
  then (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let close a b = Float.abs (a -. b) <= 1e-9 *. Float.max 1. (Float.abs b)
let day = List.nth F.sessions 60

let test_controls () =
  let tp = F.tape day in
  let x = F.structural ~sid:1 ~d:(F.am_s day) ~depleted:true in
  let e_b1 = x.d - 1_500 in
  let v = Option.get (D.controls tp ~e_b1 x) in
  let g f t = Option.get (f tp t) in
  let fl t = Float.max 1. (g M.vol t) in
  let want =
    [ g M.m60 x.u /. fl x.u
    ; g M.m60 x.d /. fl x.d
    ; log (x.flow_usd /. 3e6)
    ; (let z = M.f60 tp x.d /. 3e6 in
       log (z +. sqrt ((z *. z) +. 1.)))
    ; g M.v60 x.d
    ; log (x.ratio /. 16.)
    ; 1e4 *. log (g M.price x.d /. g M.price x.u) /. fl x.u
    ; log (fl x.u)
    ; float (x.d - x.u) /. 1e3
    ; 1.5
    ]
  in
  check "ten columns" (Array.length v = 10 && List.length D.columns = 10);
  List.iteri
    (fun i w -> check (Printf.sprintf "column %s" (List.nth D.columns i)) (close v.(i) w))
    want;
  (* The signed columns flip with the direction; the unsigned ones do not. *)
  let w = Option.get (D.controls tp ~e_b1 { x with ssign = A.Down }) in
  List.iter (fun i -> check "signed column" (w.(i) = -.v.(i))) [ 0; 1; 3; 4; 6 ];
  List.iter (fun i -> check "unsigned column" (w.(i) = v.(i))) [ 2; 5; 7; 8; 9 ];
  (* Trades known after the decision cannot move a control. *)
  let lo, hi = M.required_span day in
  let upto =
    Result.get_ok
      (M.tape
         ~lo
         ~hi
         (List.init 400 (fun i ->
            let t = ((x.d - ((400 - i) * 5_000)) / 1000 * 1000) + 5_000 in
            { M.tk = min t x.d; px = 100. +. float (i mod 7); usd = 1e4; aggr = 1 })))
  in
  let more =
    Result.get_ok
      (M.tape
         ~lo
         ~hi
         (List.init 401 (fun i ->
            if i = 400
            then { M.tk = x.d + 1; px = 900.; usd = 9e6; aggr = -1 }
            else (
              let t = ((x.d - ((400 - i) * 5_000)) / 1000 * 1000) + 5_000 in
              { M.tk = min t x.d; px = 100. +. float (i mod 7); usd = 1e4; aggr = 1 }))))
  in
  check
    "future trades do not change the controls"
    (D.controls upto ~e_b1 x = D.controls more ~e_b1 x && D.controls upto ~e_b1 x <> None)
;;

let test_pool () =
  let tp = F.tape day in
  let d = F.am_s day in
  let other = F.et day 12 38 0 in
  let bin t = Option.map M.vol_bin (M.vol tp t) in
  let start = A.block_start_ms day A.Am in
  let brute step dir =
    List.filter
      (fun t ->
         (t - start) mod step = 0
         && bin t = bin d
         && Option.is_some (bin t)
         && t + 725_000 < A.session_close_ms day
         && List.for_all (fun s -> abs (t - s) > 725_000) [ d; other ]
         && ((not dir) || Option.get (M.m60 tp t) > 0.))
      (List.init (185 * 60) (fun i -> start + (i * 1000)))
  in
  let pool step_ms direction =
    D.pool { D.step_ms; direction } tp ~s_holdings:[ d; other ] ~decision_ms:d
  in
  let p1 = pool 1_000 D.Trade_direction in
  check "one-second pool is the brute force" (p1 = brute 1_000 false && p1 <> []);
  check "60 s pool is the brute force" (pool 60_000 D.Trade_direction = brute 60_000 false);
  let up = pool 1_000 D.Momentum_up in
  check
    "momentum pool is a strict subset"
    (up = brute 1_000 true && List.length up < List.length p1);
  check
    "a step that is not whole seconds is refused"
    (match pool 1_500 D.Trade_direction with
     | exception Invalid_argument _ -> true
     | _ -> false)
;;

let frozen = F.build F.default

let test_read () =
  let m = frozen in
  match D.of_manifest m with
  | Error l -> List.iter (fun e -> check ("reads back: " ^ e) false) l
  | Ok f ->
    check "137 registered sessions" (f.inventory = Ok () && List.length f.sessions = 137);
    check "274 S events" (List.length f.s = 274);
    check "274 sells" (List.length f.sells = 274);
    check "support adequate" (f.support.verdict = S.Support_adequate);
    check "ready" (f.holds = []);
    (match f.design with
     | Ok d -> check "full rank 11" (d.rank = 11 && d.cols = 11)
     | Error e -> check e false);
    check
      "every S matched to each comparator"
      (List.for_all
         (fun (e : D.s_event) ->
            e.b0 <> None && e.b1 <> None && e.r <> None && e.dx <> None)
         f.s);
    check "pools present" (List.for_all (fun (e : D.s_event) -> e.pool <> []) f.s);
    (* The text alone carries it all. *)
    (match Mf.parse (Mf.render m) with
     | Error e -> check e false
     | Ok m' -> check "same design from the rendered text" (D.of_manifest m' = Ok f));
    (* The rows hold the pairs' exact differences. *)
    let e = List.hd f.s in
    let tp = F.tape e.session in
    let xs =
      let x = F.structural ~sid:e.sid ~d:e.decision_ms ~depleted:true in
      Option.get (D.controls tp ~e_b1:(F.e_b1 x) x)
    and xr =
      let x = F.structural ~sid:0 ~d:(Option.get e.r).time ~depleted:false in
      Option.get (D.controls tp ~e_b1:(F.e_b1 x) x)
    in
    check "dx exact" (e.dx = Some (Array.map2 ( -. ) xs xr))
;;

let test_edits () =
  let refused name kind f =
    match D.of_manifest (F.edit frozen kind f) with
    | Ok _ -> check (name ^ " refused") false
    | Error _ -> ()
  in
  let first tag f rows =
    let hit = ref false in
    List.concat_map
      (fun r ->
         if (not !hit) && List.hd r = tag
         then (
           hit := true;
           f r)
         else [ r ])
      rows
  in
  let cell i f r = List.mapi (fun k c -> if k = i then f c else c) r in
  let set tag i f = first tag (fun r -> [ cell i f r ]) in
  let bump n c = string_of_int (int_of_string c + n) in
  let drop tag = first tag (fun _ -> []) in
  let twice tag = first tag (fun r -> [ r; r ]) in
  let d = Mf.Design in
  refused "moved decision" Mf.Events (set "signal" 3 (bump 1_000));
  refused "flipped signal" Mf.Events (set "signal" 5 (fun _ -> "-1"));
  refused "dropped admission" Mf.Events (drop "admitted");
  refused "moved baseline control" Mf.Matches (set "match" 5 (bump 1_000));
  refused "dropped match" Mf.Matches (drop "match");
  refused "repeated match" Mf.Matches (twice "match");
  refused "relabelled shadow check" Mf.Matches (set "shadow" 5 (fun _ -> "S"));
  refused "moved shadow check" Mf.Matches (set "shadow" 3 (bump 1));
  refused "policy outside its block" Mf.Policies (set "b0_admitted" 1 (bump 18_000_000));
  refused "second policy admission in a cell" Mf.Policies (twice "b0_admitted");
  refused "session in the wrong era" Mf.Calendar (set "session" 2 (fun _ -> "slow"));
  refused "dropped session" Mf.Calendar (drop "session");
  refused "dropped control vector" d (drop "x");
  refused
    "short control vector"
    d
    (first "x" (fun r -> [ List.rev (List.tl (List.rev r)) ]));
  refused "non-canonical float" d (set "x" 4 (fun _ -> "0.5"));
  (* Only slow-era J flags are cross-checked, against the slow measurement. *)
  refused "slow J flipped" d (fun rows ->
    set "j" 2 (fun c -> if c = "true" then "false" else "true") (List.rev rows)
    |> List.rev);
  refused
    "pool off its grid"
    d
    (set "pool" 3 (fun c ->
       match String.split_on_char ':' c with
       | [ f; n ] -> bump 1_000 f ^ ":" ^ n
       | _ -> c));
  refused "pool count" d (set "pool" 2 (bump 1));
  refused "pool dropped" d (drop "pool");
  refused "pair to another check" d (set "pair" 2 (bump 1));
  refused "sell admission dropped" d (drop "sell_admitted");
  refused "sell admission moved" d (set "sell_admitted" 2 (bump 1));
  refused "endpoint count" d (set "endpoint" 2 (bump 1));
  refused "support flag" d (set "event" 7 (fun _ -> "false"));
  refused "slow admissions" d (set "slow_measurement" 3 (bump 1));
  refused "rank" d (set "design_rank" 3 (bump (-1)));
  (* The factorization is bound whole, so a control vector cannot change alone. *)
  let ten c = Option.get (Mf.float_cell (10. *. float_of_string c)) in
  refused "changed control value" d (set "x" 4 ten);
  refused "changed leverage" d (set "pair" 4 ten);
  refused "changed intercept weight" d (set "pair" 5 ten);
  refused "changed condition number" d (set "design_rank" 4 ten);
  refused "changed column scale" d (set "design_scales" 2 ten);
  refused "singular values dropped" d (drop "design_singular_values");
  refused "stage without its holds" d (set "source_stage" 1 (fun _ -> "hold"));
  refused "stage dropped" d (drop "source_stage");
  refused "unknown row" d (fun rows -> rows @ [ [ "outcome"; "1" ] ]);
  refused "pool step dropped" d (drop "design_config")
;;

let test_short () =
  (* 76 pairs on 38 dates: every count is honest and the recomputed support holds. *)
  let kept = List.filteri (fun i _ -> i mod 3 = 0) F.sessions in
  let kept = List.filteri (fun i _ -> i < 38) kept in
  let m = F.build { F.default with keep_r = (fun d -> List.mem d kept) } in
  (match D.of_manifest m with
   | Error l -> check (String.concat "; " l) false
   | Ok f ->
     (match f.support.verdict with
      | S.Hold hs -> check "38 pair dates" (List.mem (S.Few_pair_dates 38) hs)
      | S.Support_adequate -> check "76 pairs on 38 dates must hold" false));
  let m = F.build { F.default with holds = [ "witness_hold", "unexplained=1" ] } in
  (match D.of_manifest m with
   | Ok f -> check "holds are carried" (f.holds = [ "witness_hold", "unexplained=1" ])
   | Error l -> check (String.concat "; " l) false);
  let m = F.build { F.default with sessions = List.tl F.sessions } in
  match D.of_manifest m with
  | Ok f -> check "136 sessions are not the inventory" (Result.is_error f.inventory)
  | Error l -> check (String.concat "; " l) false
;;

let test_design_of () =
  let rows = [ [| 1.; 2. |]; [| 2.; 4. |]; [| 3.; 6. |]; [| 4.; 8. |] ] in
  (match I.design_of rows with
   | Ok d ->
     check "collinear columns lose rank" (d.rank = 2 && d.cols = 3);
     check "and are unmeasurable" (I.design_gate d <> I.Met)
   | Error e -> check (I.failure_to_string e) false);
  (* Same factorization as the regression's, whatever the outcome. *)
  let dx = List.init 30 (fun i -> [| sin (float i); cos (float (i * i)) |]) in
  let pairs =
    List.mapi
      (fun i dx ->
         let day = 20_000 + i in
         { I.d = float (i mod 5)
         ; dx
         ; pday = day
         ; pweek = I.week_of_day day
         ; pera = I.Fast
         })
      dx
  in
  match I.design_of dx, I.structural_regression pairs with
  | Ok d, Ok r -> check "design_of equals the regression's design" (d = r.design)
  | _ -> check "regression runs" false
;;

let () =
  test_controls ();
  test_pool ();
  test_read ();
  test_edits ();
  test_short ();
  test_design_of ();
  if !failures > 0 then exit 1;
  print_endline "ibit_design: all tests passed"
;;
