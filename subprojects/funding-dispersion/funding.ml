(* Study E, funding dispersion: point-in-time gating of cross-venue predicted
   funding on synthetic messages. Pure library: no file, network or clock
   access. Cadences, caps, delays and field mappings are test parameters, not
   verified venue facts; times are ms after an arbitrary synthetic day start.
   Protocol and open questions: wiki/research/funding-dispersion/feasibility.md. *)

type venue =
  | Binance
  | Okx
  | Bybit

let all_venues = [ Binance; Okx; Bybit ]

let venue_name = function
  | Binance -> "binance"
  | Okx -> "okx"
  | Bybit -> "bybit"
;;

(** One clock reading. [Fallback] = a value copied or derived from another clock
    by the venue, vendor or normaliser; it fails the clock rules. *)
type stamp =
  | Native of int
  | Fallback of int
  | Missing

type field =
  | Predicted of float (** candidate predicted rate, bps/interval; mapping unverified *)
  | Predicted_blank (** predicted field present but empty: missing, never filled *)
  | Okx_next of float (** OKX nextFundingRate: documented unsupported *)
  | Okx_settled of float (** OKX settFundingRate: settlement rate *)
  | Final of float (** realised or final funding from any venue *)

type provenance =
  | Original (** the message that carried the field as published *)
  | Carried (** value repeated from an earlier row: CSV forward-fill or delta merge *)

(** Effective funding rule as published alongside the rate. *)
type rule =
  { interval_h : int (** N *)
  ; cap_bps : float
  ; formula : string
  }

type funding_pub =
  { field : field
  ; provenance : provenance
  ; rule : rule
  }

type status =
  | Normal
  | Disconnect
  | Auction
  | Suspended
  | Error_flag

type msg =
  { venue : venue
  ; sym : string
  ; seq : int (** venue-wide sequence number *)
  ; ts_exch_ms : stamp (** exchange event time *)
  ; ts_cap_ms : stamp (** vendor capture time *)
  ; ts_recv_ms : stamp (** lab receipt time *)
  ; quote : bool (** carries a fresh top-of-book quote *)
  ; funding : funding_pub option (** None = field omitted, e.g. a ticker delta *)
  ; status : status
  }

type reason =
  | Missing_clock
  | Fallback_clock
  | Clock_order
  | Field_omitted
  | Carried_value
  | Unsupported_next
  | Settlement_rate
  | Final_substitution
  | Outage
  | No_quote
  | Quote_stale
  | Missing_predicted
  | Funding_stale
  | Rule_unreconciled
  | Binance_invalid
  | No_valid_peer
  | Endpoint_unmatched
  | Peer_set_changed
  | Rule_straddle
  | Unrefreshed

let reason_name = function
  | Missing_clock -> "missing_clock"
  | Fallback_clock -> "fallback_clock"
  | Clock_order -> "clock_order"
  | Field_omitted -> "field_omitted"
  | Carried_value -> "carried_value"
  | Unsupported_next -> "unsupported_next"
  | Settlement_rate -> "settlement_rate"
  | Final_substitution -> "final_substitution"
  | Outage -> "outage"
  | No_quote -> "no_quote"
  | Quote_stale -> "quote_stale"
  | Missing_predicted -> "missing_predicted"
  | Funding_stale -> "funding_stale"
  | Rule_unreconciled -> "rule_unreconciled"
  | Binance_invalid -> "binance_invalid"
  | No_valid_peer -> "no_valid_peer"
  | Endpoint_unmatched -> "endpoint_unmatched"
  | Peer_set_changed -> "peer_set_changed"
  | Rule_straddle -> "rule_straddle"
  | Unrefreshed -> "unrefreshed"
;;

let gate_of = function
  | Missing_clock | Fallback_clock | Clock_order -> "ingest.clocks"
  | Field_omitted
  | Carried_value
  | Unsupported_next
  | Settlement_rate
  | Final_substitution -> "ingest.funding_field"
  | Outage -> "leg.venue_status"
  | No_quote | Quote_stale -> "leg.quote_age"
  | Missing_predicted -> "leg.funding_present"
  | Funding_stale -> "leg.funding_age"
  | Rule_unreconciled -> "leg.rule"
  | Binance_invalid -> "pair.binance"
  | No_valid_peer -> "pair.peer"
  | Endpoint_unmatched -> "change.endpoints"
  | Peer_set_changed -> "change.peer_set"
  | Rule_straddle -> "change.rule"
  | Unrefreshed -> "change.age_skew"
;;

let ingest_gates = [ "ingest.clocks"; "ingest.funding_field" ]

let leg_gates =
  [ "leg.venue_status"
  ; "leg.quote_age"
  ; "leg.funding_present"
  ; "leg.funding_age"
  ; "leg.rule"
  ]
;;

let pair_gates = [ "pair.binance"; "pair.peer" ]

let change_gates =
  [ "change.endpoints"; "change.peer_set"; "change.rule"; "change.age_skew" ]
;;

let gate_names = ingest_gates @ leg_gates @ pair_gates @ change_gates

type config =
  { quote_cap_ms : int (** exclude quote age >= cap; 2000 baseline, 1000 stress *)
  ; funding_cap_ms : int (** exclude original-publication age >= cap *)
  ; age_skew_ms : int (** change is unrefreshed if leg funding ages differ by >= this *)
  ; clock_skew_ms : int (** tolerated backward step exchange -> capture -> receipt *)
  ; silence_ms : int (** venue-wide quote silence that starts an outage *)
  ; recovery_ms : int (** continuous sequenced normal traffic needed to (re-)enter *)
  ; error_run : int (** consecutive error flags that start an outage *)
  ; feed_shift_ms : int (** full-feed shift: every message known later *)
  ; funding_delay_ms : (venue * int) list (** funding-field-only delay per venue *)
  ; reconciled : (venue * rule) list (** rules whose rate/N scaling is verified *)
  ; peers : venue list
  ; step_ms : int (** change horizon: 15 minutes *)
  }

let default_config =
  { quote_cap_ms = 2_000
  ; funding_cap_ms = 120_000
  ; age_skew_ms = 60_000
  ; clock_skew_ms = 1_000
  ; silence_ms = 5_000
  ; recovery_ms = 60_000
  ; error_run = 2
  ; feed_shift_ms = 0
  ; funding_delay_ms = []
  ; reconciled = []
  ; peers = [ Okx; Bybit ]
  ; step_ms = 900_000
  }
;;

let stress_quote_cap_ms = 1_000
let symmetric_delays_ms = [ 500; 2_000; 10_000 ]
let asymmetric_delay_ms = 5_000

let with_symmetric_delay c d =
  { c with funding_delay_ms = List.map (fun v -> v, d) (Binance :: c.peers) }
;;

let with_peer_delay c v d = { c with funding_delay_ms = [ v, d ] }

let rules =
  [ "clocks: every message needs native exchange, vendor-capture and lab-receipt stamps; \
     a missing or fallback stamp rejects it; capture < exchange - skew or receipt < \
     capture - skew rejects it as clock_order"
  ; "known = max(exchange, capture, receipt) + feed shift; a funding field is known a \
     further funding delay later; nothing unknown at t is used"
  ; "a funding publication is an original message carrying the predicted field; age = t \
     - its exchange time; omitted delta fields and carried (forward-filled) values never \
     refresh age or value"
  ; "OKX nextFundingRate, OKX settFundingRate and final funding never substitute; a \
     blank predicted field is missing, not the previous value"
  ; "leg gates in order: venue status, quote age < quote cap, predicted present, \
     publication age < funding cap, rule (N, cap, formula) reconciled"
  ; "venue status is causal: disconnect, auction, suspension, error_run consecutive \
     errors or >= silence_ms venue-wide quote silence exclude; first entry and re-entry \
     need recovery_ms of continuous sequenced normal messages"
  ; "pair: Binance and >= 1 valid peer; dispersion = Binance rate/N minus mean peer \
     rate/N, bp/h"
  ; "change over step_ms: both endpoints matched, same peer set, same rules (interval \
     and rule changes isolated), funding-age skew < age_skew_ms at both endpoints"
  ; "every gate reports available, matched and excluded by reason before any metric; the \
     first gate with zero matched is a coverage failure, never a zero metric"
  ]
;;

let validate c =
  if c.quote_cap_ms <= 0 || c.funding_cap_ms <= 0 || c.age_skew_ms <= 0
  then Error "quote, funding and age-skew caps must be positive"
  else if c.silence_ms <= 0 || c.recovery_ms < 0 || c.error_run < 1
  then Error "silence_ms > 0, recovery_ms >= 0 and error_run >= 1 required"
  else if
    c.clock_skew_ms < 0
    || c.feed_shift_ms < 0
    || List.exists (fun (_, d) -> d < 0) c.funding_delay_ms
  then Error "clock skew, feed shift and funding delays must be nonnegative"
  else if c.step_ms <= 0
  then Error "step_ms must be positive"
  else if c.peers = [] || List.mem Binance c.peers
  then Error "peers must be nonempty and exclude Binance"
  else Ok ()
;;

(* Gate accounting *)

type gate =
  { name : string
  ; available : int
  ; matched : int
  ; excluded : (reason * int) list
  }

let tally name rs =
  let bump acc e =
    let n = Option.value ~default:0 (List.assoc_opt e acc) in
    (e, n + 1) :: List.remove_assoc e acc
  in
  let excluded =
    List.fold_left
      (fun acc r ->
         match r with
         | Ok () -> acc
         | Error e -> bump acc e)
      []
      rs
  in
  { name
  ; available = List.length rs
  ; matched = List.length (List.filter Result.is_ok rs)
  ; excluded = List.sort compare excluded
  }
;;

let index_of x l =
  let rec go i = function
    | [] -> max_int
    | y :: r -> if y = x then i else go (i + 1) r
  in
  go 0 l
;;

(* Ordered gates: an item reaches gate i unless it failed at an earlier one, so
   each gate's available equals the previous gate's matched. *)
let staged names rs =
  List.mapi
    (fun i name ->
       tally
         name
         (List.filter_map
            (function
              | Ok _ -> Some (Ok ())
              | Error e ->
                let j = index_of (gate_of e) names in
                if j > i then Some (Ok ()) else if j = i then Some (Error e) else None)
            rs))
    names
;;

(* Ingest *)

let clock_check c m =
  match m.ts_exch_ms, m.ts_cap_ms, m.ts_recv_ms with
  | Native e, Native k, Native r ->
    if k < e - c.clock_skew_ms || r < k - c.clock_skew_ms
    then Error Clock_order
    else Ok (e, max e (max k r))
  | Missing, _, _ | _, Missing, _ | _, _, Missing -> Error Missing_clock
  | _ -> Error Fallback_clock
;;

let field_use f =
  match f.field, f.provenance with
  | Okx_next _, _ -> Error Unsupported_next
  | Okx_settled _, _ -> Error Settlement_rate
  | Final _, _ -> Error Final_substitution
  | (Predicted _ | Predicted_blank), Carried -> Error Carried_value
  | Predicted x, Original -> Ok (Some x)
  | Predicted_blank, Original -> Ok None
;;

let funding_delay c v = Option.value ~default:0 (List.assoc_opt v c.funding_delay_ms)

type obs =
  { m : msg
  ; exch : int
  ; known : int (** max of the three clocks + feed shift *)
  }

type pub =
  { p_venue : venue
  ; p_sym : string
  ; p_seq : int
  ; p_exch : int (** original publication time *)
  ; p_known : int (** known + funding delay *)
  ; p_rate : float option (** None = blank predicted field *)
  ; p_rule : rule
  }

type prepared =
  { obs : obs list (** clock-valid messages, by known time *)
  ; pubs : pub list (** original predicted-field publications only *)
  ; ingest : gate list
  }

let prepare c msgs =
  let checked =
    List.map
      (fun m -> m, Result.map (fun (e, k) -> e, k + c.feed_shift_ms) (clock_check c m))
      msgs
  in
  let obs =
    List.filter_map
      (fun (m, r) ->
         match r with
         | Ok (exch, known) -> Some { m; exch; known }
         | Error _ -> None)
      checked
    |> List.sort (fun a b ->
      compare (a.known, a.m.venue, a.m.seq) (b.known, b.m.venue, b.m.seq))
  in
  let pubs =
    List.filter_map
      (fun o ->
         match o.m.funding with
         | None -> None
         | Some f ->
           (match field_use f with
            | Error _ -> None
            | Ok rate ->
              Some
                { p_venue = o.m.venue
                ; p_sym = o.m.sym
                ; p_seq = o.m.seq
                ; p_exch = o.exch
                ; p_known = o.known + funding_delay c o.m.venue
                ; p_rate = rate
                ; p_rule = f.rule
                }))
      obs
  in
  let ingest =
    List.map
      (fun (m, r) ->
         match r, m.funding with
         | Error e, _ -> Error e
         | Ok _, None -> Error Field_omitted
         | Ok _, Some f -> Result.map ignore (field_use f))
      checked
  in
  { obs; pubs; ingest = staged ingest_gates ingest }
;;

(* Causal venue status: only messages known by t. *)

type vstate =
  | Up
  | Down
  | Recovering of int (** start of the current clean run *)

let venue_state c p v t =
  let step (st, lq, ls, errs) o =
    let k = o.known
    and m = o.m in
    let st =
      match st, lq with
      | (Up | Recovering _), Some q when k - q >= c.silence_ms -> Down
      | _ -> st
    in
    let gap =
      match ls with
      | Some s -> m.seq <> s + 1
      | None -> true
    in
    let errs = if m.status = Error_flag then errs + 1 else 0 in
    let st =
      match m.status, st with
      | (Disconnect | Auction | Suspended), _ -> Down
      | Error_flag, Recovering _ -> Down
      | Error_flag, _ -> if errs >= c.error_run then Down else st
      | Normal, Down -> if m.quote then Recovering k else Down
      | Normal, Recovering _ -> if gap then Recovering k else st
      | Normal, Up -> Up
    in
    let st =
      match st with
      | Recovering s when k - s >= c.recovery_ms -> Up
      | _ -> st
    in
    st, (if m.quote then Some k else lq), Some m.seq, errs
  in
  let st, lq, _, _ =
    List.filter (fun o -> o.m.venue = v && o.known <= t) p.obs
    |> List.fold_left step (Down, None, None, 0)
  in
  match st, lq with
  | (Up | Recovering _), Some q when t - q >= c.silence_ms -> Down
  | (Up | Recovering _), None -> Down
  | Recovering s, _ when t - s >= c.recovery_ms -> Up
  | _ -> st
;;

let venue_up c p v t = venue_state c p v t = Up

(* Legs *)

type leg =
  { l_venue : venue
  ; l_quote_age : int
  ; l_funding_age : int (** age of the original predicted-field publication *)
  ; l_rate : float (** bps per interval *)
  ; l_rule : rule
  ; l_pub_seq : int
  }

let bph l = l.l_rate /. float_of_int l.l_rule.interval_h
let mean xs = List.fold_left ( +. ) 0. xs /. float_of_int (List.length xs)

(* Latest by exchange time among known messages, never the latest arrival. *)
let latest_quote p v sym t =
  List.fold_left
    (fun acc o ->
       let m = o.m in
       if m.venue = v && m.sym = sym && m.quote && m.status = Normal && o.known <= t
       then (
         match acc with
         | Some a when (a.exch, a.m.seq) >= (o.exch, m.seq) -> acc
         | _ -> Some o)
       else acc)
    None
    p.obs
;;

let latest_pub p v sym t =
  List.fold_left
    (fun acc b ->
       if b.p_venue = v && b.p_sym = sym && b.p_known <= t
       then (
         match acc with
         | Some a when (a.p_exch, a.p_seq) >= (b.p_exch, b.p_seq) -> acc
         | _ -> Some b)
       else acc)
    None
    p.pubs
;;

let eval_leg c p sym t v =
  if not (venue_up c p v t)
  then Error Outage
  else (
    match latest_quote p v sym t with
    | None -> Error No_quote
    | Some q when t - q.exch >= c.quote_cap_ms -> Error Quote_stale
    | Some q ->
      (match latest_pub p v sym t with
       | None | Some { p_rate = None; _ } -> Error Missing_predicted
       | Some b when t - b.p_exch >= c.funding_cap_ms -> Error Funding_stale
       | Some b when not (List.mem (v, b.p_rule) c.reconciled) -> Error Rule_unreconciled
       | Some ({ p_rate = Some r; _ } as b) ->
         Ok
           { l_venue = v
           ; l_quote_age = t - q.exch
           ; l_funding_age = t - b.p_exch
           ; l_rate = r
           ; l_rule = b.p_rule
           ; l_pub_seq = b.p_seq
           }))
;;

(* Decisions and changes *)

type pair =
  { pr_binance : leg
  ; pr_peers : leg list
  ; pr_disp : float (** Binance bp/h minus mean valid-peer bp/h *)
  }

type decision =
  { d_sym : string
  ; d_t : int
  ; legs : (venue * (leg, reason) result) list
  ; pair : (pair, reason) result
  }

let decide c p sym t =
  let legs = List.map (fun v -> v, eval_leg c p sym t v) (Binance :: c.peers) in
  let pair =
    match List.assoc Binance legs with
    | Error _ -> Error Binance_invalid
    | Ok b ->
      (match
         List.filter_map
           (fun (v, r) -> if v = Binance then None else Result.to_option r)
           legs
       with
       | [] -> Error No_valid_peer
       | ps ->
         Ok { pr_binance = b; pr_peers = ps; pr_disp = bph b -. mean (List.map bph ps) })
  in
  { d_sym = sym; d_t = t; legs; pair }
;;

let change c d0 d1 =
  match d0.pair, d1.pair with
  | Ok a, Ok b ->
    let all x = x.pr_binance :: x.pr_peers in
    let peer_set x = List.map (fun l -> l.l_venue) x.pr_peers in
    let rules_of x = List.map (fun l -> l.l_venue, l.l_rule) (all x) in
    let skew x =
      let ages = List.map (fun l -> l.l_funding_age) (all x) in
      List.fold_left max min_int ages - List.fold_left min max_int ages
    in
    if peer_set a <> peer_set b
    then Error Peer_set_changed
    else if rules_of a <> rules_of b
    then Error Rule_straddle
    else if max (skew a) (skew b) >= c.age_skew_ms
    then Error Unrefreshed
    else Ok (b.pr_disp -. a.pr_disp)
  | _ -> Error Endpoint_unmatched
;;

(* Rule-change log: first time each new (N, cap, formula) became known. *)

type rule_change =
  { rc_venue : venue
  ; rc_sym : string
  ; rc_known : int
  ; rc_from : rule
  ; rc_to : rule
  ; rc_reconciled : bool
  }

let rule_changes c p t =
  let known =
    List.filter (fun b -> b.p_known <= t) p.pubs
    |> List.sort (fun a b -> compare (a.p_known, a.p_seq) (b.p_known, b.p_seq))
  in
  let _, log =
    List.fold_left
      (fun (last, log) b ->
         let key = b.p_venue, b.p_sym in
         match List.assoc_opt key last with
         | Some r when r <> b.p_rule ->
           ( (key, b.p_rule) :: List.remove_assoc key last
           , { rc_venue = b.p_venue
             ; rc_sym = b.p_sym
             ; rc_known = b.p_known
             ; rc_from = r
             ; rc_to = b.p_rule
             ; rc_reconciled = List.mem (b.p_venue, b.p_rule) c.reconciled
             }
             :: log )
         | Some _ -> last, log
         | None -> (key, b.p_rule) :: last, log)
      ([], [])
      known
  in
  List.rev log
;;

(* Naive design, kept only to reproduce the feasibility counterexamples: age =
   last message of any kind for the instrument, value = latest predicted field
   of any provenance, rate/N with no rule log. Returns (age_ms, bp/h). *)
let naive_leg c p sym t v =
  let mine =
    List.filter (fun o -> o.m.venue = v && o.m.sym = sym && o.known <= t) p.obs
  in
  let last = List.fold_left (fun acc o -> max acc o.exch) min_int mine in
  let value =
    List.fold_left
      (fun acc o ->
         match o.m.funding, acc with
         | Some { field = Predicted x; rule; _ }, None -> Some (o.exch, x, rule)
         | Some { field = Predicted x; rule; _ }, Some (e, _, _) when o.exch >= e ->
           Some (o.exch, x, rule)
         | _ -> acc)
      None
      mine
  in
  match value with
  | Some (_, x, rule) when t - last < c.funding_cap_ms ->
    Some (t - last, x /. float_of_int rule.interval_h)
  | _ -> None
;;

let naive_dispersion c p sym t =
  match naive_leg c p sym t Binance, List.filter_map (naive_leg c p sym t) c.peers with
  | Some (_, b), (_ :: _ as ps) -> Some (b -. mean (List.map snd ps))
  | _ -> None
;;

(* Report *)

type summary =
  { n_changes : int
  ; mean_change_bph : float
  ; max_abs_change_bph : float
  }

type outcome =
  | Computed of summary
  | Coverage_failure of string (** first gate with zero matched *)

type report =
  { gates : gate list
  ; decisions : decision list
  ; changes : (string * int * (float, reason) result) list
  ; rule_log : rule_change list
  ; outcome : outcome
  }

(* [p] must come from [prepare c]. *)
let run c p ~syms ~times =
  match validate c with
  | Error e -> Error e
  | Ok () ->
    let times = List.sort_uniq compare times in
    let decisions = List.concat_map (fun s -> List.map (decide c p s) times) syms in
    let find s t = List.find_opt (fun d -> d.d_sym = s && d.d_t = t) decisions in
    let changes =
      List.concat_map
        (fun s ->
           List.filter_map
             (fun t ->
                match find s (t - c.step_ms), find s t with
                | Some d0, Some d1 -> Some (s, t, change c d0 d1)
                | _ -> None)
             times)
        syms
    in
    let gates =
      p.ingest
      @ staged leg_gates (List.concat_map (fun d -> List.map snd d.legs) decisions)
      @ staged pair_gates (List.map (fun d -> d.pair) decisions)
      @ staged change_gates (List.map (fun (_, _, r) -> r) changes)
    in
    let outcome =
      match List.find_opt (fun g -> g.matched = 0) gates with
      | Some g -> Coverage_failure g.name
      | None ->
        let xs = List.filter_map (fun (_, _, r) -> Result.to_option r) changes in
        let max_abs = List.fold_left (fun a x -> Float.max a (Float.abs x)) 0. xs in
        Computed
          { n_changes = List.length xs
          ; mean_change_bph = mean xs
          ; max_abs_change_bph = max_abs
          }
    in
    Ok
      { gates
      ; decisions
      ; changes
      ; rule_log = rule_changes c p (List.fold_left max min_int times)
      ; outcome
      }
;;

let gate_line g =
  Printf.sprintf
    "gate %-20s available=%d matched=%d excluded=[%s]"
    g.name
    g.available
    g.matched
    (String.concat
       ";"
       (List.map (fun (e, n) -> Printf.sprintf "%s=%d" (reason_name e) n) g.excluded))
;;

let outcome_line = function
  | Computed s ->
    Printf.sprintf
      "metric n_changes=%d mean_change_bph=%+.4f max_abs_change_bph=%.4f"
      s.n_changes
      s.mean_change_bph
      s.max_abs_change_bph
  | Coverage_failure g ->
    Printf.sprintf "coverage-failure gate=%s (machinery or coverage, not a zero metric)" g
;;

let render r =
  let rule_line x =
    Printf.sprintf
      "rule-change %s %s known=%d N=%dh->%dh cap=%.2f->%.2f formula=%s->%s %s"
      (venue_name x.rc_venue)
      x.rc_sym
      x.rc_known
      x.rc_from.interval_h
      x.rc_to.interval_h
      x.rc_from.cap_bps
      x.rc_to.cap_bps
      x.rc_from.formula
      x.rc_to.formula
      (if x.rc_reconciled then "reconciled" else "isolated")
  in
  List.map gate_line r.gates @ List.map rule_line r.rule_log @ [ outcome_line r.outcome ]
;;
