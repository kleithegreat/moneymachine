(* Test support only. A hand-made source run over the registered 137 sessions: invented
   taker tapes, structural checks and grid points go through the real matcher, admission
   and design code, and are written with the handoff's row formats. It stands in for a
   source run in unit tests of the reader and the join; it is not an archive and shows
   nothing about support. *)

module A = Ibit_admit
module M = Ibit_match
module S = Ibit_support
module D = Ibit_design
module Mf = Ibit_manifest
module H = Hl_flow_shock

let missing =
  List.map
    (fun (m, d) -> H.days_of_civil 2026 m d)
    [ 7, 8; 7, 13; 7, 14; 7, 15; 7, 16; 7, 17; 8, 24; 9, 4; 9, 17 ]
;;

let sessions =
  let first = H.days_of_civil 2026 4 3 in
  List.init 211 (fun i -> first + i)
  |> List.filter (fun d ->
    let wd = H.weekday d in
    wd <> 0
    && wd <> 6
    && (not (List.mem d H.nyse_2026_closed))
    && not (List.mem d missing))
;;

(* Uniform in [0, 1) from a label. *)
let unit label =
  let h =
    Digestif.SHA256.(to_raw_string (digest_string ("ibit-design-fixture|" ^ label)))
  in
  let v = ref 0 in
  for i = 0 to 5 do
    v := (!v lsl 8) lor Char.code h.[i]
  done;
  float !v /. 281474976710656.
;;

let et day h m s =
  A.session_open_ms day + ((((h - 9) * 60) + m - 30) * 60_000) + (s * 1000)
;;

(* The price alternates between two levels each minute, so every trailing volatility is
   near 6.5 bp (bin 2), with noise that moves every control column. *)
let tape day =
  let lo, hi = M.required_span day in
  let first = (lo + 999) / 1000 * 1000 in
  let level minute =
    let sgn = if minute mod 2 = 0 then 1. else -1. in
    let e = 3. +. (0.5 *. unit (Printf.sprintf "p%d" minute)) in
    100_000. *. exp (1e-4 *. sgn *. e)
  in
  let rec go t acc =
    if t > hi
    then List.rev acc
    else (
      let usd = 20_000. +. (30_000. *. unit (Printf.sprintf "u%d" t)) in
      let aggr = if unit (Printf.sprintf "a%d" t) < 0.6 then 1 else -1 in
      go (t + 5_000) ({ M.tk = t; px = level (t / 60_000); usd; aggr } :: acc))
  in
  Result.get_ok (M.tape ~lo ~hi (go first []))
;;

let levels usd = Array.init 5 (fun i -> { M.lpx = 100_000. +. float i; lsz = usd /. 5e5 })

(* A check at [d]: triggered 10.5 to 14.5 s earlier. *)
let structural ~sid ~d ~depleted =
  let r tag = unit (Printf.sprintf "%s%d" tag d) in
  let prior = 200_000. in
  { M.sid
  ; u = d - 10_500 - (100 * int_of_float (40. *. r "lag"))
  ; d
  ; ssign = A.Up
  ; flow_usd = 3.2e6 *. (1. +. (0.8 *. r "flow"))
  ; ratio = 16.5 *. (1. +. (0.8 *. r "ratio"))
  ; opp_prior = levels prior
  ; opp_now = levels (prior *. if depleted then 0.4 else 1.)
  ; fresh = true
  ; aligned = true
  }
;;

let e_b1 (x : M.structural) =
  x.d - 200 - (100 * int_of_float (30. *. unit (string_of_int x.d)))
;;

type event =
  { x : M.structural
  ; is_s : bool
  }

(* One session: a buy confirmation and a sell shock in each block, replenished checks an
   hour later, grid points for both baselines. *)
let am_s day = et day 10 0 7
let pm_s day = et day 13 30 7
let am_r day = et day 11 0 7
let pm_r day = et day 14 30 7
let am_sell day = et day 12 0 7
let pm_sell day = et day 15 0 7
let am_b0 day = et day 10 30 0
let am_b1 day = et day 11 30 0
let pm_b0 day = et day 14 0 0
let pm_b1 day = et day 14 50 0
let ic = Mf.int_cell

let iso d =
  let y, m, dd = H.civil_of_days d in
  Printf.sprintf "%04d-%02d-%02d" y m dd
;;

type options =
  { sessions : int list
  ; holds : (string * string) list
  ; keep_r : int -> bool (** whether a session's replenished checks exist *)
  ; keep_b1 : int -> bool (** whether a session's afternoon B1 grid point exists *)
  ; keep_s : int -> bool (** whether a session's afternoon buy confirmation exists *)
  ; pool : D.pool_options
  }

let default =
  { sessions
  ; holds = []
  ; keep_r = (fun _ -> true)
  ; keep_b1 = (fun _ -> true)
  ; keep_s = (fun _ -> true)
  ; pool = { D.default_pool with step_ms = 600_000 }
  }
;;

let code =
  { Mf.rev = "0123456789abcdef0123456789abcdef01234567"
  ; target = ".#mmpods"
  ; dirty = false
  }
;;

let build o =
  let fl x = Option.get (Mf.float_cell x) in
  let next = ref 0 in
  let confirmations =
    List.concat_map
      (fun day ->
         List.map
           (fun (d, sign) ->
              let cid = !next in
              incr next;
              { A.cid; decision_ms = d; sign })
           ([ am_s day, A.Up; am_sell day, A.Down ]
            @ (if o.keep_s day then [ pm_s day, A.Up ] else [])
            @ [ pm_sell day, A.Down ]))
      o.sessions
  in
  let u = Result.get_ok (A.universe o.sessions) in
  let admitted = (Result.get_ok (A.admit u confirmations)).admitted in
  let r_all =
    List.concat_map
      (fun day -> if o.keep_r day then [ am_r day; pm_r day ] else [])
      o.sessions
    |> List.mapi (fun sid d -> structural ~sid ~d ~depleted:false)
  in
  let r_by_id = Hashtbl.create 512 in
  List.iter (fun (x : M.structural) -> Hashtbl.replace r_by_id x.sid (e_b1 x)) r_all;
  let point t = { M.t; sign = A.Up; bin = Some 2 } in
  let per_session =
    List.map
      (fun day ->
         let tp = tape day in
         let s =
           List.filter_map
             (fun (a : A.admission) ->
                if a.session = day
                then
                  Some (structural ~sid:a.conf.cid ~d:a.conf.decision_ms ~depleted:true)
                else None)
             admitted
         in
         let j sid = sid mod 3 <> 0 in
         let r = List.filter (fun (x : M.structural) -> H.et_day x.d = day) r_all in
         let mr =
           Result.get_ok
             (M.match_session
                M.registered
                tp
                ~day
                ~s
                ~b0:[ point (am_b0 day); point (pm_b0 day) ]
                ~b1:
                  (point (am_b1 day)
                   :: (if o.keep_b1 day then [ point (pm_b1 day) ] else []))
                ~r)
         in
         let s_check sid =
           List.find_opt (fun (x : M.structural) -> x.sid = sid) s
           |> Option.map (fun x -> e_b1 x, j sid)
         in
         let part =
           Result.get_ok
             (D.session o.pool tp ~s_check ~r_e_b1:(Hashtbl.find_opt r_by_id) ~r mr)
         in
         mr, part, List.map (fun (x : M.structural) -> x.sid, j x.sid) s)
      o.sessions
  in
  let results = List.concat_map (fun ((mr : M.report), _, _) -> mr.results) per_session in
  let events = List.concat_map (fun ((mr : M.report), _, _) -> mr.support) per_session in
  let slow =
    List.filter
      (fun (sid, _) ->
         let a = List.find (fun (a : A.admission) -> a.conf.cid = sid) admitted in
         A.era_of_date a.session = Some A.Slow)
      (List.concat_map (fun (_, _, js) -> js) per_session)
  in
  let m =
    { S.accepted_triggers = 3 * List.length slow
    ; timely_fresh = 2 * List.length slow
    ; admitted = List.length slow
    ; admitted_j = List.length (List.filter snd slow)
    }
  in
  let match_rows (x : M.s_result) =
    List.map
      (fun (name, (c : M.comparison)) ->
         let f = c.funnel in
         let funnel =
           List.map
             ic
             [ f.in_cell; f.in_bin; f.unused; f.non_overlapping; f.within_calipers ]
         in
         match c.pairing with
         | M.Matched k ->
           [ "match"
           ; ic x.s.sid
           ; name
           ; "matched"
           ; ic k.cid
           ; ic k.ctime
           ; (match k.side with
              | M.Earlier -> "earlier"
              | M.Later -> "later")
           ; fl k.dist
           ]
           @ funnel
         | M.Unmatched w ->
           [ "match"; ic x.s.sid; name; "unmatched"; M.unmatched_name w ] @ funnel)
      [ "b0", x.b0; "b1", x.b1; "r", x.r ]
  in
  let policy name am pm =
    List.concat_map
      (fun day ->
         [ [ name; ic (am day); iso day; "AM" ]; [ name; ic (pm day); iso day; "PM" ] ])
      o.sessions
  in
  let design_rows =
    List.map
      (fun (e : S.event) ->
         [ "event"
         ; ic e.eid
         ; iso e.date
         ; ic (A.week_of_date e.date)
         ; (if A.era_of_date e.date = Some A.Fast then "fast" else "slow")
         ; string_of_bool e.b0
         ; string_of_bool e.b1
         ; string_of_bool e.r
         ])
      events
    @ [ "slow_measurement"
        :: List.map ic [ m.accepted_triggers; m.timely_fresh; m.admitted; m.admitted_j ]
      ]
    @ List.map
        (fun (e : S.endpoint_support) ->
           "endpoint"
           :: S.endpoint_name e.endpoint
           :: List.map ic [ e.n; e.dates; e.weeks; e.slow_dates ])
        (S.assess m events).endpoints
    @ D.rows
        o.pool
        ~holds:o.holds
        ~sells:(Result.to_option (D.admit_sells u confirmations))
        (List.map (fun (_, p, _) -> p) per_session)
  in
  let hour_ms = 3_600_000 in
  let first_ms = H.days_of_civil 2026 4 3 * 24 * hour_ms in
  Mf.make
    code
    [ { Mf.path = "fills/20260403/00"
      ; sha256 = String.make 64 'a'
      ; bytes = 1
      ; license = "synthetic"
      ; first_ms
      ; last_ms = first_ms + hour_ms - 1
      }
    ]
    Mf.
      [ Config, [ [ "coin"; "BTC" ] ]
      ; ( Calendar
        , List.map
            (fun d ->
               [ "session"
               ; iso d
               ; (if A.era_of_date d = Some A.Fast then "fast" else "slow")
               ; ic (A.week_of_date d)
               ])
            o.sessions )
      ; ( Events
        , List.map
            (fun (c : A.confirmation) ->
               [ "signal"
               ; ic c.cid
               ; iso (c.decision_ms / 86_400_000)
               ; ic c.decision_ms
               ; ic (c.decision_ms - 11_000)
               ; (if c.sign = A.Up then "1" else "-1")
               ; "x"
               ; "x"
               ; "x"
               ; "x"
               ; ic c.decision_ms
               ; "x"
               ; "x"
               ; "x"
               ])
            confirmations
          @ List.map
              (fun (a : A.admission) ->
                 [ "admitted"
                 ; ic a.conf.cid
                 ; iso a.session
                 ; A.block_name a.block
                 ; ic a.offset_ms
                 ])
              admitted )
      ; Policies, policy "b0_admitted" am_b0 pm_b0 @ policy "b1_admitted" am_b1 pm_b1
      ; ( Matches
        , List.map
            (fun (x : M.structural) -> [ "shadow"; ic x.sid; ic x.u; ic x.d; "up"; "R" ])
            r_all
          @ List.concat_map match_rows results )
      ; ( Exclusions
        , [ [ "witness"; "matches"; "12000" ]
          ; [ "witness"; "dates"; "137" ]
          ; [ "witness"; "buys"; "6000" ]
          ; [ "witness"; "sells"; "6000" ]
          ; [ "witness"; "fast"; "5000" ]
          ; [ "witness"; "slow"; "7000" ]
          ; [ "witness_verdict"; "pass" ]
          ; [ "witness_match_digest"; String.make 64 'c' ]
          ; [ "replay"; "valid" ]
          ] )
      ; Design, design_rows
      ]
  |> Result.get_ok
;;

(* The manifest with one section's rows rewritten: what an edited file would hold. *)
let edit m kind f =
  Mf.make
    (Mf.code m)
    (Mf.inputs m)
    (List.filter_map
       (fun k ->
          if k = Mf.Code || k = Mf.Inputs
          then None
          else Some (k, if k = kind then f (Mf.rows m k) else Mf.rows m k))
       Mf.kinds)
  |> Result.get_ok
;;
