module H = Hl_flow_shock

let day_ms = 86_400_000
let hour_ms = 3_600_000

let floor_div a b =
  let q = a / b in
  if a mod b < 0 then q - 1 else q
;;

let h1_config : H.config =
  { window_ms = 60_000
  ; ratio_min = 16.
  ; min_usd = 3_000_000.
  ; imbalance_min = 0.20
  ; refill_ms = 10_000
  ; refill_frac = 0.80
  ; stale_ms = 6_000
  ; cooldown_ms = 900_000
  ; lag_ms = 0
  }
;;

let shadow_config = { h1_config with cooldown_ms = 60_000 }

(* ---- Traces ----

   An independent re-implementation of Hl_flow_shock's detector rules, evaluated per
   known-time group in the same order and with the same float operations, so that the
   registered trace reproduces the detector's shocks bit for bit. It records what the
   detector keeps private. Only [policy] changes how a fresh check is classified. *)

type policy =
  | Registered
  | Shadow

type label =
  | S
  | R

type check =
  { d : int
  ; e_b1 : int
  ; age_ms : int
  ; opp_now_usd : float
  ; same_now_usd : float
  ; imbalance : float
  ; depth_ratio : float
  ; mid : float
  ; spread_bps : float
  }

type outcome =
  | Event of label
  | Refilled
  | Misaligned
  | Stale_check
  | Cross_day_check
  | Expired
  | Conflict_dropped
  | Day_reset of { deadline_passed : bool }

type trigger =
  { u : int
  ; sign : int
  ; flow_usd : float
  ; ratio : float
  ; opp_prior_usd : float
  ; b0_known : int
  ; e_b0 : int
  ; intermediate_known : int list
  ; check : check option
  ; outcome : outcome
  }

let timely_fresh (cfg : H.config) t =
  match t.check with
  | Some c -> c.age_ms <= cfg.stale_ms
  | None -> false
;;

type trace_tally =
  { groups : int
  ; books : int
  ; bad_book : int
  ; trades : int
  ; dup_tid : int
  ; dup_conflict : int
  ; bad_trade : int
  ; stale_prior : int
  ; cross_day_prior : int
  ; ambiguous_blocked : int
  }

type depth =
  { known : int
  ; event : int
  ; bid : float
  ; ask : float
  ; dmid : float
  ; dspread : float
  ; dbids : H.level array (* levels as parsed, for PR 19's exact refill test *)
  ; dasks : H.level array
  }

(* Validity and five-level depth are PR 19's own ({!H.book_depth}); freshness and the
   UTC-day rule are applied here. *)
let depth_of (b : H.book) ~known =
  match H.book_depth b with
  | None -> None
  | Some (bu, au) ->
    let bb = b.bids.(0).lpx
    and ba = b.asks.(0).lpx in
    let m = (bb +. ba) /. 2. in
    Some
      { known
      ; event = b.bevent_ms
      ; bid = bu
      ; ask = au
      ; dmid = m
      ; dspread = (ba -. bb) /. m *. 1e4
      ; dbids = b.bids
      ; dasks = b.asks
      }
;;

(* What entered one day's flow, whatever the order within a known time. *)
type flow_id =
  { trades : int
  ; hash : int
  }

let no_flow = { trades = 0; hash = 0 }

let add_flow id k (t : H.trade) =
  { trades = id.trades + 1
  ; hash = id.hash + Hashtbl.hash (k, t.event_ms, t.tid, t.px, t.sz, t.aggressor)
  }
;;

type pend =
  { pu : int
  ; psign : int
  ; pflow : float
  ; pratio : float
  ; popp : float
  ; popp_levels : H.level array (* prior book's opposite side *)
  ; pb0 : depth
  ; mutable pinter : int list (* newest first *)
  }

type trace =
  { pol : policy
  ; cfg : H.config
  ; flow : (int * float) Queue.t
  ; mutable flow_sum : float
  ; mutable flow_ps : H.Exact_sum.t
  ; mutable latest : depth option (* latest valid book known by the reference instant *)
  ; later : depth Queue.t (* valid books known after it, in order *)
  ; mutable open_k : int option
  ; mutable open_rs : H.record list (* newest first *)
  ; mutable sealed : int
  ; mutable first_k : int option
  ; mutable pending : pend option
  ; mutable cool_until : int
  ; mutable amb_until : int
  ; dedup : H.dedup
  ; mutable done_rev : trigger list
  ; lv : (int, H.level array * H.level array) Hashtbl.t
    (* per checked trigger [u]: prior and check books' opposite levels *)
  ; mutable tl : trace_tally
  ; mutable fid : flow_id
  }

let trace ?(reuse = []) ?(lv = Hashtbl.create 64) pol cfg =
  { pol
  ; cfg
  ; flow = Queue.create ()
  ; flow_sum = 0.
  ; flow_ps = H.Exact_sum.empty
  ; latest = None
  ; later = Queue.create ()
  ; open_k = None
  ; open_rs = []
  ; sealed = min_int
  ; first_k = None
  ; pending = None
  ; cool_until = min_int
  ; amb_until = min_int
  ; dedup = H.new_dedup ~reuse ()
  ; done_rev = []
  ; lv
  ; tl =
      { groups = 0
      ; books = 0
      ; bad_book = 0
      ; trades = 0
      ; dup_tid = 0
      ; dup_conflict = 0
      ; bad_trade = 0
      ; stale_prior = 0
      ; cross_day_prior = 0
      ; ambiguous_blocked = 0
      }
  ; fid = no_flow
  }
;;

let finish_pending tr p check outcome =
  tr.pending <- None;
  tr.done_rev
  <- { u = p.pu
     ; sign = p.psign
     ; flow_usd = p.pflow
     ; ratio = p.pratio
     ; opp_prior_usd = p.popp
     ; b0_known = p.pb0.known
     ; e_b0 = p.pb0.event
     ; intermediate_known = List.rev p.pinter
     ; check
     ; outcome
     }
     :: tr.done_rev
;;

(* The first valid book known at or after [u + refill_ms] is definitive. *)
(* PR 19's guard: a book confirms trigger [u] only if its event and known times are both
   on [u]'s UTC day. *)
let same_utc_day (b : depth) ~known u =
  let day t = floor_div t day_ms in
  day b.event = day u && day known = day u
;;

let classify tr p k (b : depth) =
  let c = tr.cfg in
  let opp, same = if p.psign > 0 then b.ask, b.bid else b.bid, b.ask in
  let imb = (same -. opp) /. (same +. opp) in
  let chk =
    { d = k
    ; e_b1 = b.event
    ; age_ms = k - b.event
    ; opp_now_usd = opp
    ; same_now_usd = same
    ; imbalance = imb
    ; depth_ratio = opp /. p.popp
    ; mid = b.dmid
    ; spread_bps = b.dspread
    }
  in
  (* PR 19's exact decimal test: strictly below 4/5 of the prior depth is depleted;
     exactly 4/5 is replenished, refilled or R. *)
  let depleted =
    H.depleted c ~opp:(if p.psign > 0 then b.dasks else b.dbids) ~prior:p.popp_levels
  in
  let outcome =
    if not (same_utc_day b ~known:b.known p.pu)
    then Cross_day_check
    else if k - b.event > c.stale_ms
    then Stale_check
    else (
      match tr.pol with
      | Registered ->
        if not depleted
        then Refilled
        else if imb < c.imbalance_min
        then Misaligned
        else Event S
      | Shadow ->
        if imb < c.imbalance_min then Misaligned else Event (if depleted then S else R))
  in
  (match outcome with
   | Event _ -> tr.cool_until <- k + c.cooldown_ms
   | _ -> ());
  Hashtbl.replace tr.lv p.pu (p.popp_levels, if p.psign > 0 then b.dasks else b.dbids);
  finish_pending tr p (Some chk) outcome
;;

let on_book tr k b =
  match tr.pending with
  | Some p when k >= p.pu + tr.cfg.refill_ms -> classify tr p k b
  | Some p when k > p.pu -> p.pinter <- k :: p.pinter
  | _ -> ()
;;

let push_depth tr b =
  match tr.latest with
  | None -> tr.latest <- Some b
  | Some _ -> Queue.add b tr.later
;;

(* Advance [latest] to the newest valid book known by [p]; [p] never decreases. *)
let advance tr p =
  while (not (Queue.is_empty tr.later)) && (Queue.peek tr.later).known <= p do
    tr.latest <- Some (Queue.take tr.later)
  done
;;

let prior_at tr p =
  match tr.latest with
  | Some b when b.known <= p && p - b.event <= tr.cfg.stale_ms -> Some b
  | _ -> None
;;

let refold tr =
  if not (H.Exact_sum.finite tr.flow_ps)
  then
    tr.flow_ps
    <- H.Exact_sum.of_list (List.rev (Queue.fold (fun acc (_, x) -> x :: acc) [] tr.flow));
  tr.flow_sum <- H.Exact_sum.total tr.flow_ps
;;

let evict_flow tr k =
  let dropped = ref false in
  while
    (not (Queue.is_empty tr.flow)) && fst (Queue.peek tr.flow) <= k - tr.cfg.window_ms
  do
    tr.flow_ps <- H.Exact_sum.add tr.flow_ps (-.snd (Queue.take tr.flow));
    dropped := true
  done;
  (* As in PR 19: the window sum is the exact sum of the entries still in it
     ({!H.Exact_sum}), so it depends only on those entries. *)
  if !dropped then refold tr
;;

let bump tr f = tr.tl <- f tr.tl

let try_trigger tr k =
  let c = tr.cfg in
  let warm =
    match tr.first_k with
    | Some f -> k - f >= c.window_ms
    | None -> false
  in
  if
    tr.pending = None
    && k >= tr.cool_until
    && warm
    && Float.is_finite tr.flow_sum
    && Float.abs tr.flow_sum >= c.min_usd
    && tr.flow_sum <> 0.
  then
    if k < tr.amb_until
    then bump tr (fun t -> { t with ambiguous_blocked = t.ambiguous_blocked + 1 })
    else (
      let sign = if tr.flow_sum > 0. then 1 else -1 in
      match prior_at tr (k - c.window_ms) with
      | None -> bump tr (fun t -> { t with stale_prior = t.stale_prior + 1 })
      | Some b0 when not (same_utc_day b0 ~known:b0.known k) ->
        bump tr (fun t -> { t with cross_day_prior = t.cross_day_prior + 1 })
      | Some b0 ->
        let opp = if sign > 0 then b0.ask else b0.bid in
        let ratio = Float.abs tr.flow_sum /. opp in
        if ratio >= c.ratio_min
        then
          tr.pending
          <- Some
               { pu = k
               ; psign = sign
               ; pflow = tr.flow_sum
               ; pratio = ratio
               ; popp = opp
               ; popp_levels = (if sign > 0 then b0.dasks else b0.dbids)
               ; pb0 = b0
               ; pinter = []
               })
;;

let signed_usd (t : H.trade) =
  (match t.aggressor with
   | Buy -> 1.
   | Sell -> -1.)
  *. t.px
  *. t.sz
;;

(* Pending checks and expiries resolve first, then books (event time, ties in arrival
   order), then the group's trades as one flow entry and at most one trigger evaluation. *)
let process tr k rs =
  let c = tr.cfg in
  bump tr (fun t -> { t with groups = t.groups + 1 });
  if tr.first_k = None then tr.first_k <- Some k;
  (match tr.pending with
   | Some p when k > p.pu + c.refill_ms + c.stale_ms -> finish_pending tr p None Expired
   | _ -> ());
  advance tr (k - c.window_ms);
  evict_flow tr k;
  let books, trades =
    List.partition_map
      (function
        | H.Book b -> Left b
        | H.Trade t -> Right t)
      rs
  in
  List.iter
    (fun (b : H.book) ->
       bump tr (fun t -> { t with books = t.books + 1 });
       match depth_of b ~known:k with
       | None -> bump tr (fun t -> { t with bad_book = t.bad_book + 1 })
       | Some d ->
         push_depth tr d;
         on_book tr k d)
    (List.stable_sort (fun (a : H.book) b -> compare a.bevent_ms b.bevent_ms) books);
  let n = List.length trades in
  bump tr (fun t -> { t with trades = t.trades + n });
  let trades, bad = List.partition H.trade_ok trades in
  let nb = List.length bad in
  bump tr (fun t -> { t with bad_trade = t.bad_trade + nb });
  let a =
    H.admit_trades
      tr.dedup
      (List.stable_sort (fun a b -> compare (H.trade_key a, a) (H.trade_key b, b)) trades)
  in
  bump tr (fun t ->
    { t with
      dup_tid = t.dup_tid + a.repeats + List.length a.earlier
    ; dup_conflict = t.dup_conflict + List.length a.conflicted
    });
  if a.conflicts <> []
  then (
    tr.amb_until <- max tr.amb_until (k + c.window_ms);
    match tr.pending with
    | Some p -> finish_pending tr p None Conflict_dropped
    | None -> ());
  match a.fresh with
  | [] -> ()
  | ts ->
    (* one entry per trade, as in PR 19 *)
    List.iter
      (fun t ->
         let v = signed_usd t in
         Queue.add (k, v) tr.flow;
         tr.fid <- add_flow tr.fid k t;
         tr.flow_ps <- H.Exact_sum.add tr.flow_ps v)
      ts;
    refold tr;
    try_trigger tr k
;;

let close tr =
  match tr.open_k with
  | None -> ()
  | Some k ->
    let rs = List.rev tr.open_rs in
    tr.open_k <- None;
    tr.open_rs <- [];
    tr.sealed <- k;
    process tr k rs
;;

(* Records arrive in known order from the driver; anything else is a driver bug. *)
let trace_step tr k r =
  match tr.open_k with
  | _ when k <= tr.sealed -> invalid_arg "Ibit_replay: record out of known order"
  | Some g when k < g -> invalid_arg "Ibit_replay: record out of known order"
  | Some g when k = g -> tr.open_rs <- r :: tr.open_rs
  | Some _ ->
    close tr;
    tr.open_k <- Some k;
    tr.open_rs <- [ r ]
  | None ->
    tr.open_k <- Some k;
    tr.open_rs <- [ r ]
;;

(* End of the day's stream: the open group is evaluated, then the reset at [reset_ms]
   ends any pending trigger. *)
let trace_end tr ~reset_ms =
  close tr;
  (match tr.pending with
   | Some p ->
     let deadline = p.pu + tr.cfg.refill_ms + tr.cfg.stale_ms in
     finish_pending tr p None (Day_reset { deadline_passed = deadline < reset_ms })
   | None -> ());
  List.rev tr.done_rev
;;

(* ---- Equivalence with the registered detector ---- *)

let same_shock (s : H.shock) t =
  match t.check, t.outcome with
  | Some c, Event S ->
    s.decision_ms = c.d
    && s.trigger_ms = t.u
    && s.sign = t.sign
    && Float.equal s.signed_usd t.flow_usd
    && Float.equal s.ratio t.ratio
    && Float.equal s.opp_prior_usd t.opp_prior_usd
    && Float.equal s.opp_now_usd c.opp_now_usd
    && Float.equal s.imbalance_now c.imbalance
    && Float.equal s.mid c.mid
    && Float.equal s.spread_bps c.spread_bps
  | _ -> false
;;

let count p l = List.length (List.filter p l)

(* Exact agreement of shocks and every shared counter. The detector discards its state
   at the reset, so day-reset fates are the trace's alone. *)
(* PR 19's own record of the same trigger: prior and check book times and how the check
   ended must match the trace exactly. *)
let same_trace (h : H.trace) t =
  let result : H.check_result =
    match t.outcome with
    | Event _ -> Confirmed
    | Refilled -> Refilled
    | Misaligned -> Not_aligned
    | Stale_check -> Stale_check
    | Cross_day_check -> Cross_day_check
    | Expired -> No_book_by_deadline
    | Conflict_dropped -> Cancelled_by_conflict
    | Day_reset _ -> Open_at_end
  in
  h.trigger_ms = t.u
  && h.trigger_sign = t.sign
  && h.prior_known_ms = t.b0_known
  && h.prior_event_ms = t.e_b0
  && h.check_known_ms = Option.map (fun c -> c.d) t.check
  && h.check_event_ms = Option.map (fun c -> c.e_b1) t.check
  && h.result = result
;;

let outcome_of_check ~(cfg : H.config) ~reset_ms (h : H.trace) =
  match h.result with
  | Confirmed -> Event S
  | Refilled -> Refilled
  | Not_aligned -> Misaligned
  | Stale_check -> Stale_check
  | Cross_day_check -> Cross_day_check
  | No_book_by_deadline -> Expired
  | Cancelled_by_conflict -> Conflict_dropped
  | Open_at_end ->
    Day_reset { deadline_passed = h.trigger_ms + cfg.refill_ms + cfg.stale_ms < reset_ms }
;;

let agrees (dt : H.dtally) shocks htraces triggers (tt : trace_tally) =
  let is o t = t.outcome = o in
  let events = List.filter (is (Event S)) triggers in
  List.length shocks = List.length events
  && List.length htraces = List.length triggers
  && List.for_all2 same_trace htraces triggers
  && List.for_all2 same_shock shocks events
  && dt.candidates = List.length triggers
  && dt.shocks = List.length events
  && dt.refilled = count (is Refilled) triggers
  && dt.not_aligned = count (is Misaligned) triggers
  && dt.no_check_book = count (is Stale_check) triggers + count (is Expired) triggers
  && dt.pending_at_end
     = count
         (fun t ->
            match t.outcome with
            | Day_reset _ -> true
            | _ -> false)
         triggers
  && dt.ambiguous = tt.ambiguous_blocked + count (is Conflict_dropped) triggers
  && dt.stale_prior = tt.stale_prior
  && dt.cross_day_prior = tt.cross_day_prior
  && dt.cross_day_check = count (is Cross_day_check) triggers
  && dt.groups = tt.groups
  && dt.books = tt.books
  && dt.bad_book = tt.bad_book
  && dt.bad_trade = tt.bad_trade
  && dt.trades = tt.trades
  && dt.dup_tid = tt.dup_tid
  && dt.dup_conflict = tt.dup_conflict
;;

(* ---- Inputs ---- *)

type kind =
  | Fills
  | Books

type file =
  { kind : kind
  ; date : int
  ; hour : int
  }

type error =
  | Bad_file of file * string
  | Duplicate_file of file
  | Hour_regressed of file
  | Boundary of
      { file : file
      ; line : int
      ; known_ms : int
      }
  | Finished

let kind_name = function
  | Fills -> "fills"
  | Books -> "books"
;;

let file_name (f : file) =
  let y, m, d = H.civil_of_days f.date in
  Printf.sprintf "%s/%04d%02d%02d/%02d" (kind_name f.kind) y m d f.hour
;;

let error_name = function
  | Bad_file (f, why) -> Printf.sprintf "bad_file %s: %s" (file_name f) why
  | Duplicate_file f -> "duplicate_file " ^ file_name f
  | Hour_regressed f -> "hour_regressed " ^ file_name f
  | Boundary { file; line; known_ms } ->
    Printf.sprintf "boundary %s line %d known %d" (file_name file) line known_ms
  | Finished -> "finished"
;;

let check_file (f : file) =
  if f.hour < 0 || f.hour > 23
  then Error (Bad_file (f, "hour out of range"))
  else if Ibit_admit.era_of_date f.date = None
  then Error (Bad_file (f, "date outside [2026-04-03, 2026-11-01)"))
  else Ok ()
;;

let rank = function
  | Fills -> 0
  | Books -> 1
;;

let hour_start (f : file) = (f.date * day_ms) + (f.hour * hour_ms)

(* H-1 order: known, event, source (fills before books), UTC date, hour, line,
   within-line sequence. Unique per record. *)
type key =
  { kk : int
  ; ke : int
  ; ksrc : int
  ; kdate : int
  ; khour : int
  ; kline : int
  ; kseq : int
  }

module Kmap = Map.Make (struct
    type t = key

    let compare = compare
  end)

(* ---- Output ---- *)

type signal =
  { cid : int
  ; date : int
  ; shock : H.shock
  ; trace : trigger
  }

type day =
  { date : int
  ; shocks : H.shock list
  ; dtally : H.dtally
  ; registered : trigger list
  ; registered_tally : trace_tally
  ; shadow : trigger list
  ; shadow_tally : trace_tally
  ; flow : flow_id
  }

type issue =
  | Conflicts of H.conflict list
  | Embargoed_lines of int
  | Malformed_lines of int
  | Detector_mismatch of int list

let issue_name = function
  | Conflicts cs -> Printf.sprintf "conflicts %d" (List.length cs)
  | Embargoed_lines n -> Printf.sprintf "embargoed_lines %d" n
  | Malformed_lines n -> Printf.sprintf "malformed_lines %d" n
  | Detector_mismatch ds ->
    "detector_mismatch " ^ String.concat "," (List.map string_of_int ds)
;;

type report =
  { days : day list
  ; tally : H.tally
  ; never_known : int
  ; cross_midnight : int
  ; max_buffered : int
  ; leading_trades : int
  ; late_copies : int
  ; documented_trades : (int * H.trade) list
  ; signals : signal list
  ; validity : (unit, issue list) result
  ; registered_levels : (int, H.level array * H.level array) Hashtbl.t
  ; shadow_levels : (int, H.level array * H.level array) Hashtbl.t
  }

let check_levels r ~shadow u =
  Hashtbl.find_opt (if shadow then r.shadow_levels else r.registered_levels) u
;;

(* ---- Driver: known-ordered records to per-day detector and traces ---- *)

type today =
  { tdate : int
  ; det : H.detector
  ; reg : trace
  ; sh : trace
  ; mutable got_rev : H.shock list
  }

type driver =
  { dcfg : H.config
  ; dreuse : H.trade_key list
  ; mutable cur : today option
  ; mutable days_rev : day list
  ; mutable mismatched_rev : int list
  ; reg_lv : (int, H.level array * H.level array) Hashtbl.t
  ; sh_lv : (int, H.level array * H.level array) Hashtbl.t
  }

let new_today dv date =
  { tdate = date
  ; det = H.detector ~reuse:dv.dreuse dv.dcfg
  ; reg = trace ~reuse:dv.dreuse ~lv:dv.reg_lv Registered dv.dcfg
  ; sh =
      trace
        ~reuse:dv.dreuse
        ~lv:dv.sh_lv
        Shadow
        { dv.dcfg with cooldown_ms = shadow_config.cooldown_ms }
  ; got_rev = []
  }
;;

let end_day dv =
  match dv.cur with
  | None -> ()
  | Some t ->
    let reset_ms = (t.tdate + 1) * day_ms in
    let shocks = List.rev (Option.to_list (H.finish t.det) @ t.got_rev) in
    let registered = trace_end t.reg ~reset_ms in
    let htraces = H.traces t.det in
    let shadow = trace_end t.sh ~reset_ms in
    let dtally = H.dtally t.det in
    let ok = agrees dtally shocks htraces registered t.reg.tl in
    if not ok then dv.mismatched_rev <- t.tdate :: dv.mismatched_rev;
    (* Each registered trigger's outcome is PR 19's own; the trace adds only the check
       book's depth and imbalance and the books between trigger and check. *)
    let registered =
      if List.length htraces = List.length registered
      then
        List.map2
          (fun h tr -> { tr with outcome = outcome_of_check ~cfg:dv.dcfg ~reset_ms h })
          htraces
          registered
      else registered
    in
    dv.days_rev
    <- { date = t.tdate
       ; shocks
       ; dtally
       ; registered
       ; registered_tally = t.reg.tl
       ; shadow
       ; shadow_tally = t.sh.tl
       ; flow = t.reg.fid
       }
       :: dv.days_rev;
    dv.cur <- None
;;

let drive dv k r =
  let date = floor_div k day_ms in
  (match dv.cur with
   | Some t when t.tdate = date -> ()
   | _ ->
     end_day dv;
     dv.cur <- Some (new_today dv date));
  let t = Option.get dv.cur in
  (match H.step t.det r with
   | Some s -> t.got_rev <- s :: t.got_rev
   | None -> ());
  trace_step t.reg k r;
  trace_step t.sh k r
;;

(* ---- Hour ingest ---- *)

type state =
  { cfg : H.config
  ; reuse : H.trade_key list
  ; tally : H.tally
  ; mutable dedup_date : int
  ; mutable dedup : H.dedup (* identities from the previous and current file dates *)
  ; mutable dedup_today : H.dedup (* identities from the current file date only *)
  ; scratch : H.tally (* absorbs [dedup_today]'s second ingest; never reported *)
  ; late : (H.trade_key, (key * H.trade) list) Hashtbl.t
    (* trades handed on that are known on a later UTC date than their file's *)
  ; mutable superseded : key list (* handed on, to be withdrawn: see [supersede] *)
  ; leading : bool (* leave out April 2 trades of the archive's first fill file *)
  ; documented : (string * string, unit) Hashtbl.t (* retransmitted blocks *)
  ; kept : (H.trade_key, int * H.trade) Hashtbl.t
    (* trades of documented blocks, never dropped: file date and earliest known copy *)
  ; mutable leading_trades : int
  ; mutable late_copies : int
  ; mutable never_known : int
  ; mutable cross_midnight : int
  ; mutable max_buffered : int
  }

let new_state ?(leading = false) ?(documented = []) ~reuse ~cfg () =
  let blocks = Hashtbl.create 16 in
  List.iter (fun b -> Hashtbl.replace blocks b ()) documented;
  { cfg
  ; reuse
  ; tally = H.new_tally ()
  ; dedup_date = min_int
  ; dedup = H.new_dedup ~reuse ()
  ; dedup_today = H.new_dedup ~reuse ()
  ; scratch = H.new_tally ()
  ; late = Hashtbl.create 64
  ; superseded = []
  ; leading
  ; documented = blocks
  ; kept = Hashtbl.create 16
  ; leading_trades = 0
  ; late_copies = 0
  ; never_known = 0
  ; cross_midnight = 0
  ; max_buffered = 0
  }
;;

(* The ingest hands on a copy known earlier than the one it already passed and leaves the
   detector to keep the earliest. Each known date has its own detector, so when the two
   copies are known on different dates neither would see the other and the fill would
   count on both: the later-known copy is withdrawn here. It is still held, because the
   earlier copy is known no earlier than the open hour's start. *)
let supersede st key (t : H.trade) =
  let id = H.trade_key t in
  let day (k : key) = floor_div k.kk day_ms in
  let gone, kept =
    List.partition
      (fun (old, (o : H.trade)) ->
         day old > day key
         && Float.equal o.px t.px
         && Float.equal o.sz t.sz
         && o.aggressor = t.aggressor)
      (Option.value (Hashtbl.find_opt st.late id) ~default:[])
  in
  let n = List.length gone in
  if n > 0
  then (
    st.superseded <- List.rev_append (List.map fst gone) st.superseded;
    st.tally.dup_tid <- st.tally.dup_tid + n;
    st.tally.records <- st.tally.records - n;
    st.cross_midnight <- st.cross_midnight - n);
  if day key > key.kdate
  then Hashtbl.replace st.late id ((key, t) :: kept)
  else if n > 0
  then Hashtbl.replace st.late id kept
;;

let first_day = H.days_of_civil 2026 4 3

(* The archive's first fill file opens with blocks of the evening before (see
   [Ibit_handoff.leading]). They leave before any identity table sees them. The line is
   parsed whole first, so a malformed or protected one is still counted as such, and a
   fill known before the file's hour stays, to be refused as [Boundary]. *)
let without_leading st (f : file) parsed =
  if not (st.leading && f = { kind = Fills; date = first_day; hour = 0 })
  then parsed
  else
    Result.map
      (List.filter (function
         | H.Trade t as r
           when floor_div t.event_ms day_ms = first_day - 1
                && H.known_ms ~lag_ms:st.cfg.lag_ms r >= Some (hour_start f) ->
           st.leading_trades <- st.leading_trades + 1;
           false
         | _ -> true))
      parsed
;;

(* H-1 counts a documented retransmission once, at its earliest known time, however late
   the copy is filed. The identity tables forget after two file dates, so a documented
   block's trades are put back before a copy of them is admitted. *)
let recall st (f : file) line parsed =
  match parsed with
  | Ok rs when f.kind = Fills && Hashtbl.length st.documented > 0 ->
    (match H.block_identity line with
     | Some b when Hashtbl.mem st.documented b ->
       List.iter
         (function
           | H.Book _ -> ()
           | H.Trade t as r ->
             let id = H.trade_key t in
             let known = H.known_ms ~lag_ms:st.cfg.lag_ms in
             (match Hashtbl.find_opt st.kept id with
              | None -> Hashtbl.replace st.kept id (f.date, t)
              | Some (_, old) ->
                if not (H.dedup_has st.dedup t) then st.late_copies <- st.late_copies + 1;
                (* Even when a nearer copy is held: it may be known later than this. *)
                ignore (H.admit_trades st.dedup [ old ]);
                ignore (H.admit_trades st.dedup_today [ old ]);
                if known r < known (H.Trade old)
                then Hashtbl.replace st.kept id (f.date, t)))
         rs
     | _ -> ())
  | _ -> ()
;;

(* One closed hour: files in canonical order (fills, then books), every line through the
   shared ingest, each record keyed. A record known before its hour started breaks the
   release bound, so it is an error, never a reordering. *)
let ingest_hour st (files : (file * string list) list) =
  let files =
    List.sort (fun (a, _) (b, _) -> compare (rank a.kind) (rank b.kind)) files
  in
  let rec go acc = function
    | [] -> Ok acc
    | ((f : file), lines) :: rest ->
      (* The identity table spans two file dates, so a retransmission filed just after
         midnight still meets the copy filed just before it (PR 43); memory stays
         bounded by two days of identities. *)
      if f.date <> st.dedup_date
      then (
        st.dedup
        <- (if f.date = st.dedup_date + 1
            then st.dedup_today
            else H.new_dedup ~reuse:st.reuse ());
        st.dedup_today <- H.new_dedup ~reuse:st.reuse ();
        st.dedup_date <- f.date);
      let rec lines_go acc i = function
        | [] -> Ok acc
        | line :: more ->
          let parsed = without_leading st f (H.parse_line ~coin:"BTC" line) in
          recall st f line parsed;
          let rs = H.ingest_parsed st.tally ~dedup:st.dedup parsed in
          ignore (H.ingest_parsed st.scratch ~dedup:st.dedup_today parsed);
          let rec recs acc j = function
            | [] -> Ok acc
            | r :: tl ->
              (match H.known_ms ~lag_ms:st.cfg.lag_ms r with
               | None ->
                 st.never_known <- st.never_known + 1;
                 recs acc (j + 1) tl
               | Some k when k < hour_start f ->
                 Error (Boundary { file = f; line = i; known_ms = k })
               | Some k ->
                 if floor_div k day_ms > f.date
                 then st.cross_midnight <- st.cross_midnight + 1;
                 let ev =
                   match r with
                   | H.Trade t -> t.event_ms
                   | H.Book b -> b.bevent_ms
                 in
                 let key =
                   { kk = k
                   ; ke = ev
                   ; ksrc = rank f.kind
                   ; kdate = f.date
                   ; khour = f.hour
                   ; kline = i
                   ; kseq = j
                   }
                 in
                 (match r with
                  | H.Trade t -> supersede st key t
                  | H.Book _ -> ());
                 recs ((key, r) :: acc) (j + 1) tl)
          in
          (match recs acc 0 rs with
           | Ok acc -> lines_go acc (i + 1) more
           | Error e -> Error e)
      in
      (match lines_go acc 0 lines with
       | Ok acc -> go acc rest
       | Error e -> Error e)
  in
  go [] files
;;

let build_report st dv =
  end_day dv;
  let days = List.rev dv.days_rev in
  let signals =
    List.concat_map
      (fun (d : day) ->
         let events = List.filter (fun t -> t.outcome = Event S) d.registered in
         (* [agrees] guarantees equal lengths on a valid day; pair what exists otherwise. *)
         let rec pair acc ss ts =
           match ss, ts with
           | s :: ss, t :: ts -> pair ((s, t) :: acc) ss ts
           | _ -> List.rev acc
         in
         pair [] d.shocks events)
      days
    |> List.mapi (fun cid ((s : H.shock), t) ->
      { cid; date = floor_div s.decision_ms day_ms; shock = s; trace = t })
  in
  let dtallies = List.map (fun (d : day) -> d.dtally) days in
  let detector_tally = H.new_tally () in
  let conflicts =
    List.concat_map
      (fun dt ->
         match H.replay_check detector_tally dt with
         | Ok () -> []
         | Error cs -> cs)
      dtallies
  in
  let conflicts =
    match H.replay_check st.tally (H.dtally (H.detector st.cfg)) with
    | Ok () -> conflicts
    | Error cs -> cs @ conflicts
  in
  let issues =
    (if conflicts = [] then [] else [ Conflicts conflicts ])
    @ (if st.tally.embargoed = 0 then [] else [ Embargoed_lines st.tally.embargoed ])
    @ (if st.tally.malformed = 0 then [] else [ Malformed_lines st.tally.malformed ])
    @
    match dv.mismatched_rev with
    | [] -> []
    | ds -> [ Detector_mismatch (List.rev ds) ]
  in
  { days
  ; tally = st.tally
  ; never_known = st.never_known
  ; cross_midnight = st.cross_midnight
  ; max_buffered = st.max_buffered
  ; leading_trades = st.leading_trades
  ; late_copies = st.late_copies
  ; documented_trades =
      Hashtbl.fold (fun _ v l -> v :: l) st.kept [] |> List.sort Stdlib.compare
  ; signals
  ; validity = (if issues = [] then Ok () else Error issues)
  ; registered_levels = dv.reg_lv
  ; shadow_levels = dv.sh_lv
  }
;;

(* ---- Streaming ---- *)

type t =
  { st : state
  ; dv : driver
  ; mutable hour : (int * int) option (* (date, hour) open *)
  ; mutable files : (file * string list ref) list (* this hour's lines, newest first *)
  ; mutable buf : H.record Kmap.t
  ; mutable failed : error option
  ; mutable finished : bool
  }

let create ?leading ?documented ?(reuse = []) ?(config = h1_config) () =
  { st = new_state ?leading ?documented ~reuse ~cfg:config ()
  ; dv =
      { dcfg = config
      ; dreuse = reuse
      ; cur = None
      ; days_rev = []
      ; mismatched_rev = []
      ; reg_lv = Hashtbl.create 64
      ; sh_lv = Hashtbl.create 64
      }
  ; hour = None
  ; files = []
  ; buf = Kmap.empty
  ; failed = None
  ; finished = false
  }
;;

let release t ~before =
  let rec go () =
    match Kmap.min_binding_opt t.buf with
    | Some (k, r) when k.kk < before ->
      t.buf <- Kmap.remove k t.buf;
      drive t.dv k.kk r;
      go ()
    | _ -> ()
  in
  go ()
;;

(* Every record of a later file is known at or after that file's hour start, which is at
   or after this hour's end: everything known before the end can go. *)
let close_hour t =
  match t.hour with
  | None -> Ok ()
  | Some (date, hour) ->
    let files = List.rev_map (fun (f, ls) -> f, List.rev !ls) t.files in
    t.files <- [];
    (match ingest_hour t.st files with
     | Error e -> Error e
     | Ok recs ->
       List.iter (fun (k, r) -> t.buf <- Kmap.add k r t.buf) recs;
       List.iter (fun k -> t.buf <- Kmap.remove k t.buf) t.st.superseded;
       t.st.superseded <- [];
       t.st.max_buffered <- max t.st.max_buffered (Kmap.cardinal t.buf);
       release t ~before:((date * day_ms) + ((hour + 1) * hour_ms));
       Ok ())
;;

let fail t e =
  t.failed <- Some e;
  Error e
;;

let push t f line =
  match t.failed with
  | Some e -> Error e
  | None when t.finished -> fail t Finished
  | None ->
    (match check_file f with
     | Error e -> fail t e
     | Ok () ->
       let here = f.date, f.hour in
       let opened =
         match t.hour with
         | Some h when compare here h < 0 -> Error (Hour_regressed f)
         | Some h when here = h -> Ok ()
         | _ ->
           (match close_hour t with
            | Error e -> Error e
            | Ok () ->
              t.hour <- Some here;
              Ok ())
       in
       (match opened with
        | Error e -> fail t e
        | Ok () ->
          (match List.assoc_opt f t.files with
           | Some ls -> ls := line :: !ls
           | None -> t.files <- (f, ref [ line ]) :: t.files);
          Ok ()))
;;

let finish t =
  match t.failed with
  | Some e -> Error e
  | None when t.finished -> fail t Finished
  | None ->
    (match close_hour t with
     | Error e -> fail t e
     | Ok () ->
       t.finished <- true;
       release t ~before:max_int;
       Ok (build_report t.st t.dv))
;;

(* ---- Batch reference ---- *)

(* Every record of [files] in H-1 order, ingested hour by hour as the stream does. *)
let ingest_all st files =
  let fs = List.map fst files in
  let rec dup = function
    | a :: (b :: _ as tl) -> if a = b then Some a else dup tl
    | _ -> None
  in
  let bad f = Result.fold ~ok:(fun () -> None) ~error:Option.some (check_file f) in
  match List.find_map bad fs, dup (List.sort compare fs) with
  | Some e, _ -> Error e
  | None, Some f -> Error (Duplicate_file f)
  | None, None ->
    let hours = List.sort_uniq compare (List.map (fun (f : file) -> f.date, f.hour) fs) in
    let rec go acc = function
      | [] ->
        let gone = st.superseded in
        st.superseded <- [];
        Ok
          (List.filter (fun (k, _) -> not (List.mem k gone)) acc
           |> List.sort (fun (a, _) (b, _) -> compare a b))
      | h :: rest ->
        let these = List.filter (fun ((f : file), _) -> (f.date, f.hour) = h) files in
        (match ingest_hour st these with
         | Error e -> Error e
         | Ok recs -> go (List.rev_append recs acc) rest)
    in
    go [] hours
;;

let batch ?leading ?documented ?(reuse = []) ?(config = h1_config) files =
  let st = new_state ?leading ?documented ~reuse ~cfg:config () in
  match ingest_all st files with
  | Error e -> Error e
  | Ok recs ->
    st.max_buffered <- List.length recs;
    let dv =
      { dcfg = config
      ; dreuse = reuse
      ; cur = None
      ; days_rev = []
      ; mismatched_rev = []
      ; reg_lv = Hashtbl.create 64
      ; sh_lv = Hashtbl.create 64
      }
    in
    List.iter (fun (k, r) -> drive dv k.kk r) recs;
    Ok (build_report st dv)
;;

let file_order (a : file) (b : file) =
  compare (a.date, a.hour, rank a.kind) (b.date, b.hour, rank b.kind)
;;

type session =
  { sdate : int
  ; sreuse : H.trade_key list
  ; sst : state
  ; mutable slast : file option
  ; mutable skept : (key * H.trade) list (* known on [sdate], in no order *)
  }

let session
      ?leading
      ?documented
      ?(earlier = [])
      ?(reuse = [])
      ?(config = h1_config)
      ~date
      ()
  =
  let st = new_state ?leading ?documented ~reuse ~cfg:config () in
  (* Copies filed on the dates this session reads speak for themselves. *)
  List.iter
    (fun (filed, t) ->
       if filed < date - 1 then Hashtbl.replace st.kept (H.trade_key t) (filed, t))
    earlier;
  { sdate = date; sreuse = reuse; sst = st; slast = None; skept = [] }
;;

let session_file s (f : file) lines =
  match check_file f, s.slast with
  | Error e, _ -> Error e
  | Ok (), Some last when last = f -> Error (Duplicate_file f)
  | Ok (), Some last when file_order last f > 0 -> Error (Hour_regressed f)
  | Ok (), _ ->
    s.slast <- Some f;
    (match ingest_hour s.sst [ f, lines ] with
     | Error e -> Error e
     | Ok recs ->
       List.iter
         (fun ((k : key), r) ->
            match r with
            | H.Trade t when floor_div k.kk day_ms = s.sdate && H.trade_ok t ->
              s.skept <- (k, t) :: s.skept
            | _ -> ())
         recs;
       Ok ())
;;

let session_flow s =
  let gone = s.sst.superseded in
  let known =
    List.filter (fun (k, _) -> not (List.mem k gone)) s.skept
    |> List.sort (fun (a, _) (b, _) -> compare a b)
    |> List.map (fun ((k : key), t) -> k.kk, t)
  in
  (* Admission by known-time group with one day's table, as [process] does. *)
  let dedup = H.new_dedup ~reuse:s.sreuse () in
  let rec groups out id = function
    | [] -> List.rev out, id
    | (k, _) :: _ as l ->
      let rec split acc = function
        | (k', t) :: tl when k' = k -> split (t :: acc) tl
        | tl -> List.rev acc, tl
      in
      let here, rest = split [] l in
      let fresh = (H.admit_trades dedup here).fresh in
      groups
        (List.rev_append (List.map (fun t -> k, t) fresh) out)
        (List.fold_left (fun id t -> add_flow id k t) id fresh)
        rest
  in
  groups [] no_flow known
;;

let session_trades ?leading ?documented ?earlier ?reuse ?config ~date files =
  let s = session ?leading ?documented ?earlier ?reuse ?config ~date () in
  let rec go = function
    | [] -> Ok (session_flow s)
    | (f, lines) :: tl -> Result.bind (session_file s f lines) (fun () -> go tl)
  in
  go (List.sort (fun (a, _) (b, _) -> file_order a b) files)
;;

(* ---- Hand-offs ---- *)

let confirmations r =
  List.map
    (fun s ->
       { Ibit_admit.cid = s.cid
       ; decision_ms = s.shock.decision_ms
       ; sign = (if s.shock.sign > 0 then Ibit_admit.Up else Ibit_admit.Down)
       })
    r.signals
;;

let check_times s : Ibit_support.check_times =
  let c = Option.get s.trace.check in
  { u = s.trace.u
  ; d = c.d
  ; e_b0 = s.trace.e_b0
  ; e_b1 = c.e_b1
  ; intermediate_known = s.trace.intermediate_known
  }
;;

let slow_measurement ?(config = h1_config) r (adm : Ibit_admit.report)
  : Ibit_support.measurement
  =
  let slow d = Ibit_admit.era_of_date d = Some Ibit_admit.Slow in
  let triggers =
    List.concat_map (fun (d : day) -> if slow d.date then d.registered else []) r.days
  in
  let admitted =
    List.filter_map
      (fun (a : Ibit_admit.admission) ->
         let s = List.find (fun s -> s.cid = a.conf.cid) r.signals in
         if slow s.date then Some s else None)
      adm.admitted
  in
  { accepted_triggers = List.length triggers
  ; timely_fresh = count (timely_fresh config) triggers
  ; admitted = List.length admitted
  ; admitted_j = count (fun s -> Ibit_support.strict_j (check_times s)) admitted
  }
;;

let shadow_events r =
  List.concat_map
    (fun (d : day) ->
       List.filter_map
         (fun t ->
            match t.outcome with
            | Event l -> Some (d.date, l, t)
            | _ -> None)
         d.shadow)
    r.days
;;

type expiries =
  { stale_check : int
  ; cross_day_check : int
  ; expired : int
  ; conflict_dropped : int
  ; day_reset_open : int
  ; day_reset_closed : int
  }

let expiries pol r =
  let all =
    List.concat_map
      (fun (d : day) ->
         match pol with
         | Registered -> d.registered
         | Shadow -> d.shadow)
      r.days
  in
  let n o = count (fun t -> t.outcome = o) all in
  { stale_check = n Stale_check
  ; cross_day_check = n Cross_day_check
  ; expired = n Expired
  ; conflict_dropped = n Conflict_dropped
  ; day_reset_open = n (Day_reset { deadline_passed = false })
  ; day_reset_closed = n (Day_reset { deadline_passed = true })
  }
;;
