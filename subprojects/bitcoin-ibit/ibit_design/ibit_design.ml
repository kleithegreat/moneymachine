module A = Ibit_admit
module M = Ibit_match
module S = Ibit_support
module I = Ibit_infer
module Mf = Ibit_manifest
module H = Hl_flow_shock

(* ---- Control vector ---- *)

let columns =
  [ "momentum_u"
  ; "momentum_d"
  ; "log_flow_u"
  ; "asinh_flow_d"
  ; "imbalance_flow_d"
  ; "log_ratio_u"
  ; "return_u_d"
  ; "log_vol_u"
  ; "delay_s"
  ; "check_age_s"
  ]
;;

let flow_unit = 3_000_000.
let ratio_unit = 16.

let controls tp ~e_b1 (x : M.structural) =
  let s =
    match x.ssign with
    | A.Up -> 1.
    | A.Down -> -1.
  in
  let ( let* ) = Option.bind in
  let* m_u = M.m60 tp x.u in
  let* v_u = M.vol tp x.u in
  let* m_d = M.m60 tp x.d in
  let* v_d = M.vol tp x.d in
  let* p_u = M.price tp x.u in
  let* p_d = M.price tp x.d in
  let* f_d = M.v60 tp x.d in
  let fu = M.vol_floor v_u
  and fd = M.vol_floor v_d in
  Some
    [| s *. m_u /. fu
     ; s *. m_d /. fd
     ; Float.log (x.flow_usd /. flow_unit)
     ; Float.asinh (s *. M.f60 tp x.d /. flow_unit)
     ; s *. f_d
     ; Float.log (x.ratio /. ratio_unit)
     ; 1e4 *. s *. Float.log (p_d /. p_u) /. fu
     ; Float.log fu
     ; float_of_int (x.d - x.u) /. 1000.
     ; float_of_int (x.d - e_b1) /. 1000.
    |]
;;

(* ---- Pools ---- *)

type direction =
  | Trade_direction
  | Momentum_up

type pool_options =
  { step_ms : int
  ; direction : direction
  }

let default_pool = { step_ms = 60_000; direction = Trade_direction }

let direction_name = function
  | Trade_direction -> "trade_direction"
  | Momentum_up -> "momentum_up"
;;

let check_options o =
  if o.step_ms <= 0 || o.step_ms mod 1_000 <> 0
  then invalid_arg "Ibit_design: pool step must be a positive multiple of 1000 ms"
;;

let overlaps a b = a <= b + M.holding_ms && b <= a + M.holding_ms

let pool_member ~close_ms ~s_holdings t =
  A.fits_before_close ~close_ms t && not (List.exists (overlaps t) s_holdings)
;;

let pool o tp ~s_holdings ~decision_ms =
  check_options o;
  match A.block_of decision_ms, M.vol tp decision_ms with
  | Some block, Some v ->
    let day = H.et_day decision_ms in
    let bin = M.vol_bin v in
    let start = A.block_start_ms day block in
    let close_ms = A.session_close_ms day in
    List.init
      ((M.block_ms + o.step_ms - 1) / o.step_ms)
      (fun i -> start + (i * o.step_ms))
    |> List.filter (fun t ->
      pool_member ~close_ms ~s_holdings t
      && (match M.vol tp t with
          | Some v -> M.vol_bin v = bin
          | None -> false)
      &&
      match o.direction with
      | Trade_direction -> true
      | Momentum_up ->
        (match M.m60 tp t with
         | Some m -> m > 0.
         | None -> false))
  | _ -> []
;;

(* ---- Building ---- *)

type built =
  { sid : int
  ; j : bool
  ; date : int
  ; xs : float array option
  ; pair : (int * float array) option (* R's id and X *)
  ; members : int list
  }

type part = built list

let session o tp ~s_check ~r_e_b1 ~(r : M.structural list) (mr : M.report) =
  let ( let* ) = Result.bind in
  let s_holdings = List.map (fun (x : M.s_result) -> x.s.d) mr.results in
  List.fold_left
    (fun acc (x : M.s_result) ->
       let* acc = acc in
       let sid = x.s.sid in
       let* e_b1, j =
         Option.to_result
           ~none:(Printf.sprintf "S %d has no confirming check" sid)
           (s_check sid)
       in
       let xs = controls tp ~e_b1 x.s in
       let* pair =
         match x.r.pairing with
         | M.Unmatched _ -> Ok None
         | M.Matched m ->
           let c =
             match List.find_opt (fun (c : M.structural) -> c.sid = m.cid) r with
             | None -> None
             | Some c -> Option.bind (r_e_b1 m.cid) (fun e_b1 -> controls tp ~e_b1 c)
           in
           (match xs, c with
            | Some _, Some xr -> Ok (Some (m.cid, xr))
            | _ -> Error (Printf.sprintf "pair S %d, R %d lacks controls" sid m.cid))
       in
       Ok
         ({ sid
          ; j
          ; date = x.date
          ; xs
          ; pair
          ; members = pool o tp ~s_holdings ~decision_ms:x.s.d
          }
          :: acc))
    (Ok [])
    mr.results
  |> Result.map List.rev
;;

let flip (c : A.confirmation) =
  { c with
    sign =
      (match c.sign with
       | A.Up -> A.Down
       | A.Down -> A.Up)
  }
;;

let admit_sells u confs = A.admit u (List.map flip confs)
let ic = Mf.int_cell
let fc x = Option.value ~default:"nonfinite" (Mf.float_cell x)

let iso_date d =
  let y, m, dd = H.civil_of_days d in
  Printf.sprintf "%04d-%02d-%02d" y m dd
;;

(* Members as runs [first:count] on the step grid. *)
let runs step ts =
  let close first last acc = (first, ((last - first) / step) + 1) :: acc in
  let rec go acc cur = function
    | [] ->
      (match cur with
       | None -> List.rev acc
       | Some (f, l) -> List.rev (close f l acc))
    | t :: rest ->
      (match cur with
       | Some (f, l) when t = l + step -> go acc (Some (f, t)) rest
       | Some (f, l) -> go (close f l acc) (Some (t, t)) rest
       | None -> go acc (Some (t, t)) rest)
  in
  go [] None ts |> List.map (fun (f, n) -> Printf.sprintf "%d:%d" f n)
;;

let diff a b = Array.map2 ( -. ) a b

(* The factorization as frozen: each pair's leverage and intercept weight, then the whole
   design's. [pairs] are (S, R, date) in the design's row order. A pure function of the
   frozen X, so the reader rebuilds these rows and compares them whole. *)
let design_rows (design : (I.design, I.failure) result) pairs =
  let floats a = List.map fc (Array.to_list a) in
  List.mapi
    (fun i (s, r, date) ->
       let lev, w =
         match design with
         | Ok d -> fc d.leverage.(i), fc d.intercept_weights.(i)
         | Error _ -> "none", "none"
       in
       [ "pair"; ic s; ic r; iso_date date; lev; w ])
    pairs
  @
  match design with
  | Error e -> [ [ "design_rank"; "none"; I.failure_to_string e ] ]
  | Ok d ->
    [ [ "design_rank"
      ; ic d.rows
      ; ic d.cols
      ; ic d.rank
      ; fc d.condition
      ; fc d.max_leverage
      ; fc d.max_abs_weight
      ; fc d.negative_weight_sum
      ]
    ; "design_scales" :: floats d.scales
    ; "design_singular_values" :: floats d.singular_values
    ]
;;

let rows o ~holds ~(sells : A.report option) parts =
  check_options o;
  let all = List.concat parts in
  let pairs =
    List.filter_map
      (fun b ->
         match b.xs, b.pair with
         | Some xs, Some (r, xr) -> Some (b, r, diff xs xr)
         | _ -> None)
      all
  in
  let design = I.design_of (List.map (fun (_, _, d) -> d) pairs) in
  let floats a = List.map fc (Array.to_list a) in
  [ [ "design_config"; "pool_step_ms"; ic o.step_ms ]
  ; [ "design_config"; "pool_direction"; direction_name o.direction ]
  ; [ "design_config"; "pool_overlap"; "all_s_holdings" ]
  ; "design_config" :: "columns" :: columns
  ]
  @ [ [ "source_stage"; (if holds = [] then "ready" else "hold") ] ]
  @ List.map (fun (k, d) -> [ "source_hold"; k; d ]) holds
  @ List.concat_map
      (fun b ->
         [ [ "j"; ic b.sid; string_of_bool b.j ] ]
         @ (match b.xs with
            | Some x -> [ "x" :: "s" :: ic b.sid :: floats x ]
            | None -> [ [ "x_missing"; ic b.sid ] ])
         @ (match b.pair with
            | Some (r, x) -> [ "x" :: "r" :: ic r :: floats x ]
            | None -> [])
         @ [ "pool" :: ic b.sid :: ic (List.length b.members) :: runs o.step_ms b.members
           ])
      all
  @ design_rows design (List.map (fun ((b : built), r, _) -> b.sid, r, b.date) pairs)
  @
  match sells with
  | None -> []
  | Some ar ->
    List.map
      (fun (ad : A.admission) ->
         [ "sell_admitted"
         ; ic ad.conf.cid
         ; ic ad.conf.decision_ms
         ; iso_date ad.session
         ; A.block_name ad.block
         ])
      ar.admitted
;;

(* ---- Reading ---- *)

type control =
  { time : int
  ; cid : int
  }

type s_event =
  { sid : int
  ; session : int
  ; block : A.block
  ; decision_ms : int
  ; j : bool
  ; b0 : control option
  ; b1 : control option
  ; r : control option
  ; dx : float array option
  ; pool : int list
  }

type admission =
  { at_ms : int
  ; a_session : int
  ; a_block : A.block
  }

type frozen =
  { digest : string
  ; holds : (string * string) list
  ; sessions : int list
  ; inventory : (unit, string list) result
  ; s : s_event list
  ; b0_policy : admission list
  ; b1_policy : admission list
  ; sells : admission list
  ; measurement : S.measurement
  ; support : S.report
  ; design : (I.design, string) result
  ; pool_options : pool_options
  }

exception Bad of string

let bad fmt = Printf.ksprintf (fun s -> raise (Bad s)) fmt

let int_of c =
  match int_of_string_opt c with
  | Some n when ic n = c -> n
  | _ -> bad "not a canonical integer: %S" c
;;

let float_of c =
  match float_of_string_opt c with
  | Some x when Float.is_finite x && fc x = c -> x
  | _ -> bad "not a canonical finite float: %S" c
;;

let date_of c =
  match H.days_of_date c with
  | Some d when iso_date d = c -> d
  | _ -> bad "not a date: %S" c
;;

let bool_of = function
  | "true" -> true
  | "false" -> false
  | c -> bad "not a boolean: %S" c
;;

let block_named = function
  | "AM" -> A.Am
  | "PM" -> A.Pm
  | c -> bad "not a block: %S" c
;;

let of_manifest m =
  let errors = ref [] in
  let err fmt = Printf.ksprintf (fun s -> errors := s :: !errors) fmt in
  (* Rows of a section under one tag, each parsed; a malformed row is an error. *)
  let tagged kind tag f =
    List.filter_map
      (function
        | t :: cells when t = tag ->
          (match f cells with
           | v -> Some v
           | exception Bad e ->
             err "%s row in %s: %s" tag (Mf.kind_name kind) e;
             None)
        | _ -> None)
      (Mf.rows m kind)
  in
  let shape tag = bad "wrong number of cells in a %s row" tag in
  let table name key l =
    let t = Hashtbl.create 256 in
    List.iter
      (fun v ->
         let k = key v in
         if Hashtbl.mem t k then err "repeated %s %s" name k else Hashtbl.add t k v)
      l;
    t
  in
  let find t k = Hashtbl.find_opt t k in
  let known_design_tags =
    [ "event"
    ; "slow_measurement"
    ; "endpoint"
    ; "design_config"
    ; "source_stage"
    ; "source_hold"
    ; "j"
    ; "x"
    ; "x_missing"
    ; "pool"
    ; "pair"
    ; "design_rank"
    ; "design_scales"
    ; "design_singular_values"
    ; "sell_admitted"
    ]
  in
  List.iter
    (fun row ->
       match row with
       | t :: _ when List.mem t known_design_tags -> ()
       | t :: _ -> err "unknown design row %S" t
       | [] -> err "empty design row")
    (Mf.rows m Mf.Design);
  (* Calendar. *)
  let sessions =
    tagged Mf.Calendar "session" (function
      | [ d; era; week ] ->
        let d = date_of d in
        let want =
          match A.era_of_date d with
          | Some A.Fast -> "fast"
          | Some A.Slow -> "slow"
          | None -> bad "session %s outside the archive" (iso_date d)
        in
        if era <> want then bad "session %s era %s" (iso_date d) era;
        if int_of week <> A.week_of_date d then bad "session %s week" (iso_date d);
        d
      | _ -> shape "session")
  in
  let universe =
    match A.universe sessions with
    | Ok u ->
      if A.sessions u <> sessions then err "sessions are not in ascending order";
      Some u
    | Error es ->
      List.iter (fun e -> err "%s" (A.universe_error_name e)) es;
      None
  in
  let inventory =
    let inv = A.intersect ~fill_days:sessions ~book_days:sessions ~candidates:sessions in
    match A.registered_inventory inv with
    | Ok _ -> Ok ()
    | Error (`Inventory l) -> Error (List.map A.inventory_error_name l)
    | Error (`Universe l) -> Error (List.map A.universe_error_name l)
  in
  (* Source stage. *)
  let holds =
    tagged Mf.Design "source_hold" (function
      | [ k; d ] -> k, d
      | _ -> shape "source_hold")
  in
  (match
     tagged Mf.Design "source_stage" (function
       | [ s ] -> s
       | _ -> shape "source_stage")
   with
   | [ "ready" ] when holds = [] -> ()
   | [ "hold" ] when holds <> [] -> ()
   | [ _ ] -> err "source_stage disagrees with the source_hold rows"
   | l -> err "%d source_stage rows" (List.length l));
  (* Options. *)
  let config =
    tagged Mf.Design "design_config" (function
      | k :: v -> k, v
      | [] -> shape "design_config")
    |> table "design_config" fst
  in
  let option k = Option.map snd (find config k) in
  let pool_options =
    let step_ms =
      match option "pool_step_ms" with
      | Some [ n ] ->
        (match int_of n with
         | n when n > 0 && n mod 1_000 = 0 -> n
         | _ | (exception Bad _) ->
           err "bad pool_step_ms";
           default_pool.step_ms)
      | _ ->
        err "missing pool_step_ms";
        default_pool.step_ms
    in
    let direction =
      match option "pool_direction" with
      | Some [ "trade_direction" ] -> Trade_direction
      | Some [ "momentum_up" ] -> Momentum_up
      | _ ->
        err "missing or unknown pool_direction";
        Trade_direction
    in
    { step_ms; direction }
  in
  if option "pool_overlap" <> Some [ "all_s_holdings" ] then err "unknown pool_overlap";
  if option "columns" <> Some columns then err "control columns are not §7.4's";
  (* Admissions, re-derived from the frozen signals. *)
  let signals =
    tagged Mf.Events "signal" (function
      | [ cid; date; dec; u; sign; _; _; _; _; d; _; _; _ ] ->
        let dec = int_of dec in
        if d <> "none" && int_of d <> dec
        then bad "signal %s: decision is not its check" cid;
        if dec / 86_400_000 <> date_of date then bad "signal %s: date" cid;
        if int_of u >= dec then bad "signal %s: trigger not before decision" cid;
        { A.cid = int_of cid
        ; decision_ms = dec
        ; sign =
            (match sign with
             | "1" -> A.Up
             | "-1" -> A.Down
             | s -> bad "signal %s: sign %s" cid s)
        }
      | _ -> shape "signal")
  in
  ignore (table "signal" (fun (c : A.confirmation) -> ic c.cid) signals);
  let admitted name f =
    match universe with
    | None -> []
    | Some u ->
      (match f u signals with
       | Ok (r : A.report) -> r.admitted
       | Error e ->
         err "%s re-derivation: %s" name (A.input_error_name e);
         [])
  in
  let s_admitted = admitted "admission" A.admit in
  let sells = admitted "sell admission" admit_sells in
  let stored_s =
    tagged Mf.Events "admitted" (function
      | [ cid; date; block; off ] ->
        int_of cid, date_of date, block_named block, int_of off
      | _ -> shape "admitted")
  in
  if
    stored_s
    <> List.map
         (fun (a : A.admission) -> a.conf.cid, a.session, a.block, a.offset_ms)
         s_admitted
  then err "stored admissions are not the ones the frozen signals give";
  let stored_sells =
    tagged Mf.Design "sell_admitted" (function
      | [ cid; dec; date; block ] ->
        int_of cid, int_of dec, date_of date, block_named block
      | _ -> shape "sell_admitted")
  in
  if
    stored_sells
    <> List.map
         (fun (a : A.admission) -> a.conf.cid, a.conf.decision_ms, a.session, a.block)
         sells
  then err "stored sell admissions are not the ones the frozen signals give";
  let public (a : A.admission) =
    { at_ms = a.conf.decision_ms; a_session = a.session; a_block = a.block }
  in
  let policy tag =
    let l =
      tagged Mf.Policies tag (function
        | [ t; date; block ] ->
          let at_ms = int_of t in
          let a = { at_ms; a_session = date_of date; a_block = block_named block } in
          if
            H.et_day at_ms <> a.a_session
            || A.block_of at_ms <> Some a.a_block
            || not (List.mem a.a_session sessions)
          then bad "%s outside its session or block" t;
          a
        | _ -> shape tag)
    in
    ignore (table tag (fun a -> iso_date a.a_session ^ " " ^ A.block_name a.a_block) l);
    l
  in
  let b0_policy = policy "b0_admitted" in
  let b1_policy = policy "b1_admitted" in
  (* Matches. *)
  let shadow =
    tagged Mf.Matches "shadow" (function
      | [ sid; u; d; sign; label ] -> int_of sid, int_of u, int_of d, sign, label
      | _ -> shape "shadow")
    |> table "shadow check" (fun (sid, _, _, _, _) -> ic sid)
  in
  let matches =
    tagged Mf.Matches "match" (function
      | [ sid; name; "matched"; cid; ctime; side; _; _; _; _; _; _ ] ->
        sid, name, Some ({ time = int_of ctime; cid = int_of cid }, side)
      | [ sid; name; "unmatched"; _; _; _; _; _; _ ] -> sid, name, None
      | _ -> shape "match")
    |> table "match" (fun (sid, name, _) -> sid ^ " " ^ name)
  in
  let xs =
    tagged Mf.Design "x" (function
      | arm :: id :: cells when arm = "s" || arm = "r" ->
        if List.length cells <> List.length columns then bad "%s %s: columns" arm id;
        arm, id, Array.of_list (List.map float_of cells)
      | _ -> shape "x")
    |> table "x" (fun (arm, id, _) -> arm ^ " " ^ id)
  in
  let js =
    tagged Mf.Design "j" (function
      | [ sid; b ] -> sid, bool_of b
      | _ -> shape "j")
    |> table "j" fst
  in
  let step = pool_options.step_ms in
  let pools =
    tagged Mf.Design "pool" (function
      | sid :: n :: rs ->
        let members =
          List.concat_map
            (fun r ->
               match String.split_on_char ':' r with
               | [ f; k ] ->
                 let f = int_of f
                 and k = int_of k in
                 if k < 1 || k > M.block_ms / 1_000 then bad "pool %s: run length" sid;
                 List.init k (fun i -> f + (i * step))
               | _ -> bad "pool %s: run %S" sid r)
            rs
        in
        if List.length members <> int_of n then bad "pool %s: count" sid;
        sid, members
      | _ -> shape "pool")
    |> table "pool" fst
  in
  let pair_rows =
    tagged Mf.Design "pair" (function
      | [ s; r; date; _; _ ] -> s, (int_of r, date_of date)
      | _ -> shape "pair")
    |> table "pair" fst
  in
  (* Uniqueness and non-overlap within a comparator are per session. *)
  let taken = Hashtbl.create 256 in
  let s =
    List.map
      (fun (a : A.admission) ->
         let sid = ic a.conf.cid in
         let d = a.conf.decision_ms in
         let s_holdings =
           List.filter_map
             (fun (b : A.admission) ->
                if b.session = a.session then Some b.conf.decision_ms else None)
             s_admitted
         in
         let control name =
           match find matches (sid ^ " " ^ name) with
           | None ->
             err "S %s has no %s match row" sid name;
             None
           | Some (_, _, None) -> None
           | Some (_, _, Some (c, side)) ->
             let bad_if cond what = if cond then err "S %s %s match: %s" sid name what in
             bad_if
               (H.et_day c.time <> a.session || A.block_of c.time <> Some a.block)
               "outside its session or block";
             bad_if (List.exists (overlaps c.time) s_holdings) "overlaps an S holding";
             bad_if (side <> if c.time < d then "earlier" else "later") "side";
             let key = name, a.session in
             let before = Option.value ~default:[] (find taken key) in
             bad_if
               (List.exists (fun (t, cid) -> cid = c.cid || overlaps t c.time) before)
               "reuses or overlaps an earlier control";
             Hashtbl.replace taken key ((c.time, c.cid) :: before);
             if name <> "r"
             then bad_if (c.cid <> c.time) "grid id"
             else (
               match find shadow (ic c.cid) with
               | Some (_, _, sd, "up", "R") -> bad_if (sd <> c.time) "decision time"
               | Some _ -> bad_if true "not a replenished buy check"
               | None -> bad_if true "no shadow row");
             Some c
         in
         let b0 = control "b0" in
         let b1 = control "b1" in
         let r = control "r" in
         let dx =
           match r, find pair_rows sid with
           | None, None -> None
           | None, Some _ ->
             err "pair row for unmatched S %s" sid;
             None
           | Some _, None ->
             err "matched S %s has no pair row" sid;
             None
           | Some c, Some (_, (rid, date)) ->
             if rid <> c.cid || date <> a.session then err "pair row of S %s" sid;
             (match find xs ("s " ^ sid), find xs ("r " ^ ic c.cid) with
              | Some (_, _, a), Some (_, _, b) -> Some (diff a b)
              | _ ->
                err "pair of S %s lacks a control vector" sid;
                None)
         in
         let j =
           match find js sid with
           | Some (_, j) -> j
           | None ->
             err "S %s has no j row" sid;
             false
         in
         let pool =
           match find pools sid with
           | None ->
             err "S %s has no pool row" sid;
             []
           | Some (_, ms) ->
             let start = A.block_start_ms a.session a.block in
             let close_ms = A.session_close_ms a.session in
             let rec ascending = function
               | x :: (y :: _ as tl) -> x < y && ascending tl
               | _ -> true
             in
             if
               not
                 (ascending ms
                  && List.for_all
                       (fun t ->
                          A.block_of t = Some a.block
                          && H.et_day t = a.session
                          && (t - start) mod step = 0
                          && pool_member ~close_ms ~s_holdings t)
                       ms)
             then err "pool of S %s breaks its grid, block or overlap rule" sid;
             ms
         in
         { sid = a.conf.cid
         ; session = a.session
         ; block = a.block
         ; decision_ms = d
         ; j
         ; b0
         ; b1
         ; r
         ; dx
         ; pool
         })
      s_admitted
  in
  let n = List.length s in
  let expect what got want =
    if got <> want then err "%d %s rows for %d events" got what want
  in
  expect "match" (Hashtbl.length matches) (3 * n);
  expect "j" (Hashtbl.length js) n;
  expect "pool" (Hashtbl.length pools) n;
  let s_vectors =
    Hashtbl.fold (fun _ (arm, _, _) k -> if arm = "s" then k + 1 else k) xs 0
    + List.length (tagged Mf.Design "x_missing" (fun _ -> ()))
  in
  expect "x" s_vectors n;
  let n_r = List.length (List.filter (fun e -> Option.is_some e.r) s) in
  expect "pair" (Hashtbl.length pair_rows) n_r;
  (* Stored counts must equal recomputed ones. *)
  let events =
    List.map
      (fun e ->
         { S.eid = e.sid
         ; date = e.session
         ; b0 = Option.is_some e.b0
         ; b1 = Option.is_some e.b1
         ; r = Option.is_some e.r
         })
      s
  in
  let stored_events =
    tagged Mf.Design "event" (function
      | [ eid; date; _; _; b0; b1; r ] ->
        { S.eid = int_of eid
        ; date = date_of date
        ; b0 = bool_of b0
        ; b1 = bool_of b1
        ; r = bool_of r
        }
      | _ -> shape "event")
  in
  if stored_events <> events then err "stored support events differ from the matches";
  let slow = List.filter (fun e -> A.era_of_date e.session = Some A.Slow) s in
  let measurement =
    match
      tagged Mf.Design "slow_measurement" (function
        | [ a; b; c; d ] ->
          { S.accepted_triggers = int_of a
          ; timely_fresh = int_of b
          ; admitted = int_of c
          ; admitted_j = int_of d
          }
        | _ -> shape "slow_measurement")
    with
    | [ x ] ->
      if
        x.admitted <> List.length slow
        || x.admitted_j <> List.length (List.filter (fun e -> e.j) slow)
      then err "slow_measurement differs from the admissions and j rows";
      x
    | l ->
      err "%d slow_measurement rows" (List.length l);
      { S.accepted_triggers = 0; timely_fresh = 0; admitted = 0; admitted_j = 0 }
  in
  let support = S.assess measurement events in
  let stored_endpoints =
    tagged Mf.Design "endpoint" (function
      | [ name; n; d; w; sd ] -> name, int_of n, int_of d, int_of w, int_of sd
      | _ -> shape "endpoint")
  in
  if
    stored_endpoints
    <> List.map
         (fun (e : S.endpoint_support) ->
            S.endpoint_name e.endpoint, e.n, e.dates, e.weeks, e.slow_dates)
         support.endpoints
  then err "stored endpoint counts differ from recomputed ones";
  let factored = I.design_of (List.filter_map (fun e -> e.dx) s) in
  let stored_design =
    List.filter
      (function
        | ("pair" | "design_rank" | "design_scales" | "design_singular_values") :: _ ->
          true
        | _ -> false)
      (Mf.rows m Mf.Design)
  in
  if
    stored_design
    <> design_rows
         factored
         (List.filter_map
            (fun e ->
               match e.r, e.dx with
               | Some (c : control), Some _ -> Some (e.sid, c.cid, e.session)
               | _ -> None)
            s)
  then err "stored design rows are not the ones the frozen control vectors give";
  let design = Result.map_error I.failure_to_string factored in
  match List.rev !errors with
  | _ :: _ as l -> Error l
  | [] ->
    Ok
      { digest = Mf.digest m
      ; holds
      ; sessions
      ; inventory
      ; s
      ; b0_policy
      ; b1_policy
      ; sells = List.map public sells
      ; measurement
      ; support
      ; design
      ; pool_options
      }
;;
