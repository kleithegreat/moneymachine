module H = Hl_flow_shock

type era =
  | Fast
  | Slow

let fast_lo = H.days_of_civil 2026 4 3
let slow_lo = H.days_of_civil 2026 6 16
let slow_hi = H.days_of_civil 2026 10 31

let era_of_date d =
  if d >= fast_lo && d < slow_lo
  then Some Fast
  else if d >= slow_lo && d <= slow_hi
  then Some Slow
  else None
;;

(* 1970-01-01 was a Thursday, so day 4 (1970-01-05) is the first Monday. *)
let week_of_date d =
  let x = d - 4 in
  if x >= 0 then x / 7 else -((-x + 6) / 7)
;;

type check_times =
  { u : int
  ; d : int
  ; e_b0 : int
  ; e_b1 : int
  ; intermediate_known : int list
  }

let strict_j c =
  c.e_b1 >= c.u + 10_000
  && c.e_b1 - c.e_b0 >= 70_000
  && List.exists (fun k -> c.u < k && k < c.d) c.intermediate_known
;;

type event =
  { eid : int
  ; date : int
  ; b0 : bool
  ; b1 : bool
  ; r : bool
  }

type endpoint =
  | Net_s
  | Baselines
  | Replenished

let endpoint_name = function
  | Net_s -> "net_s"
  | Baselines -> "s_minus_b0_b1_common"
  | Replenished -> "s_minus_r"
;;

type endpoint_support =
  { endpoint : endpoint
  ; n : int
  ; dates : int
  ; weeks : int
  ; slow_dates : int
  }

type measurement =
  { accepted_triggers : int
  ; timely_fresh : int
  ; admitted : int
  ; admitted_j : int
  }

type hold =
  | Invalid_event of int
  | Invalid_measurement
  | Few_admissions of int
  | Few_admission_dates of int
  | Baseline_share of
      { both : int
      ; admitted : int
      }
  | Replenished_share of
      { matched : int
      ; admitted : int
      }
  | Few_pairs of int
  | Few_pair_dates of int
  | Few_slow_pair_dates of int
  | Few_endpoint_dates of endpoint * int
  | Few_endpoint_weeks of endpoint * int
  | Empty_slow_triggers
  | Slow_timely_share of
      { timely : int
      ; triggers : int
      }
  | Empty_slow_admissions
  | Slow_j_share of
      { j : int
      ; admitted : int
      }

let hold_name = function
  | Invalid_event e -> Printf.sprintf "invalid_event eid=%d" e
  | Invalid_measurement -> "invalid_measurement"
  | Few_admissions n -> Printf.sprintf "few_admissions %d<100" n
  | Few_admission_dates n -> Printf.sprintf "few_admission_dates %d<70" n
  | Baseline_share { both; admitted } ->
    Printf.sprintf "baseline_share %d/%d<70%%" both admitted
  | Replenished_share { matched; admitted } ->
    Printf.sprintf "replenished_share %d/%d<50%%" matched admitted
  | Few_pairs n -> Printf.sprintf "few_pairs %d<75" n
  | Few_pair_dates n -> Printf.sprintf "few_pair_dates %d<50" n
  | Few_slow_pair_dates n -> Printf.sprintf "few_slow_pair_dates %d<25" n
  | Few_endpoint_dates (e, n) ->
    Printf.sprintf "few_endpoint_dates %s %d<50" (endpoint_name e) n
  | Few_endpoint_weeks (e, n) ->
    Printf.sprintf "few_endpoint_weeks %s %d<20" (endpoint_name e) n
  | Empty_slow_triggers -> "empty_slow_triggers"
  | Slow_timely_share { timely; triggers } ->
    Printf.sprintf "slow_timely_share %d/%d<50%%" timely triggers
  | Empty_slow_admissions -> "empty_slow_admissions"
  | Slow_j_share { j; admitted } -> Printf.sprintf "slow_j_share %d/%d<25%%" j admitted
;;

type verdict =
  | Support_adequate
  | Hold of hold list

type report =
  { endpoints : endpoint_support list
  ; verdict : verdict
  }

let distinct xs = List.length (List.sort_uniq compare xs)

let support endpoint evs =
  let dates = List.map (fun e -> e.date) evs in
  { endpoint
  ; n = List.length evs
  ; dates = distinct dates
  ; weeks = distinct (List.map week_of_date dates)
  ; slow_dates = distinct (List.filter (fun d -> era_of_date d = Some Slow) dates)
  }
;;

let assess m evs =
  let ids = List.map (fun e -> e.eid) evs in
  let rec dup = function
    | a :: (b :: _ as tl) -> if a = b then Some a else dup tl
    | _ -> None
  in
  let invalid =
    (match dup (List.sort compare ids) with
     | Some e -> [ Invalid_event e ]
     | None -> [])
    @ List.filter_map
        (fun e -> if era_of_date e.date = None then Some (Invalid_event e.eid) else None)
        evs
  in
  let net = support Net_s evs
  and base = support Baselines (List.filter (fun e -> e.b0 && e.b1) evs)
  and repl = support Replenished (List.filter (fun e -> e.r) evs) in
  let endpoints = [ net; base; repl ] in
  let gate cond h = if cond then [] else [ h ] in
  let n = net.n in
  let identification =
    gate (n >= 100) (Few_admissions n)
    @ gate (net.dates >= 70) (Few_admission_dates net.dates)
    @ gate (10 * base.n >= 7 * n) (Baseline_share { both = base.n; admitted = n })
    @ gate (2 * repl.n >= n) (Replenished_share { matched = repl.n; admitted = n })
    @ gate (repl.n >= 75) (Few_pairs repl.n)
    @ gate (repl.dates >= 50) (Few_pair_dates repl.dates)
    @ gate (repl.slow_dates >= 25) (Few_slow_pair_dates repl.slow_dates)
    @ List.concat_map
        (fun s ->
           gate (s.dates >= 50) (Few_endpoint_dates (s.endpoint, s.dates))
           @ gate (s.weeks >= 20) (Few_endpoint_weeks (s.endpoint, s.weeks)))
        endpoints
  in
  let measurement =
    if
      m.accepted_triggers < 0
      || m.timely_fresh < 0
      || m.admitted < 0
      || m.admitted_j < 0
      || m.timely_fresh > m.accepted_triggers
      || m.admitted_j > m.admitted
    then [ Invalid_measurement ]
    else
      (if m.accepted_triggers = 0
       then [ Empty_slow_triggers ]
       else
         gate
           (2 * m.timely_fresh >= m.accepted_triggers)
           (Slow_timely_share { timely = m.timely_fresh; triggers = m.accepted_triggers }))
      @
      if m.admitted = 0
      then [ Empty_slow_admissions ]
      else
        gate
          (4 * m.admitted_j >= m.admitted)
          (Slow_j_share { j = m.admitted_j; admitted = m.admitted })
  in
  let holds = invalid @ identification @ measurement in
  { endpoints; verdict = (if holds = [] then Support_adequate else Hold holds) }
;;
