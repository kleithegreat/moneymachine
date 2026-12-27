(* F3 sample-size arithmetic; see f3_power.mli. *)

let z2 = F3_reset.z_wall *. F3_reset.z_wall
let need ok m = if not ok then invalid_arg ("F3_power." ^ m)
let positive v = Float.is_finite v && v > 0.
let share v = v >= 0. && v <= 1.

(* mu^2 (q N / z^2 - (1 - q)) >= sigma^2. *)
let conditional_mde ~n_eff ~q ~sigma =
  need (positive n_eff && share q && positive sigma) "conditional_mde";
  let slack = (q *. n_eff /. z2) -. (1. -. q) in
  if slack <= 0. then None else Some (sigma /. sqrt slack)
;;

let n_eff_needed ~q ~mean ~sigma =
  need (q > 0. && share q && positive mean && positive sigma) "n_eff_needed";
  let s = sigma /. mean in
  z2 *. ((s *. s) +. 1. -. q) /. q
;;

type unchecked =
  | Excluded
  | Zero_difference

type collection =
  { checked_share : float
  ; units_per_session : float
  ; design_effect : float
  ; unchecked : unchecked
  }

let valid c m =
  need
    (c.checked_share > 0.
     && share c.checked_share
     && positive c.units_per_session
     && positive c.design_effect)
    m
;;

(* Effective observations per scheduled session, and the factor that turns the
   frequency among checked observations into the one inside the endpoint. *)
let rate c =
  let all = c.units_per_session /. c.design_effect in
  match c.unchecked with
  | Excluded -> all *. c.checked_share, 1.
  | Zero_difference -> all, c.checked_share
;;

let sessions_needed c ~q ~mean ~sigma =
  valid c "sessions_needed";
  let per_session, dilute = rate c in
  n_eff_needed ~q:(q *. dilute) ~mean ~sigma /. per_session
;;

let q_min_after c ~sessions =
  valid c "q_min_after";
  need (positive sessions) "q_min_after";
  let per_session, dilute = rate c in
  F3_reset.q_min (sessions *. per_session) /. dilute
;;

let sessions_in_days days =
  need (days >= 0. && Float.is_finite days) "sessions_in_days";
  days *. 252. /. 365.25
;;

(* Terms by recurrence from the largest side; n is at most a few thousand. *)
let binomial_tail ~n ~k ~q =
  need (n >= 0 && share q) "binomial_tail";
  if k <= 0
  then 1.
  else if k > n || q = 0.
  then 0.
  else if q = 1.
  then 1.
  else (
    let log_term i =
      let rec choose acc j =
        if j > i
        then acc
        else choose (acc +. log (float_of_int (n - i + j) /. float_of_int j)) (j + 1)
      in
      choose 0. 1 +. (float_of_int i *. log q) +. (float_of_int (n - i) *. log1p (-.q))
    in
    let odds = q /. (1. -. q) in
    let rec go acc term i =
      if i > n
      then acc
      else (
        let acc = acc +. term in
        go acc (term *. odds *. float_of_int (n - i) /. float_of_int (i + 1)) (i + 1))
    in
    Float.min 1. (go 0. (exp (log_term k)) k))
;;

let count_reaching ~n ~threshold =
  need (n >= 1 && share threshold) "count_reaching";
  let rec go k =
    if float_of_int k /. float_of_int n >= threshold then k else go (k + 1)
  in
  go 0
;;

let pass_probability ~n ~threshold ~q =
  binomial_tail ~n ~k:(count_reaching ~n ~threshold) ~q
;;

let bisect f =
  let rec go lo hi i =
    if i = 0
    then (lo +. hi) /. 2.
    else (
      let mid = (lo +. hi) /. 2. in
      if f mid then go mid hi (i - 1) else go lo mid (i - 1))
  in
  go 0. 1. 60
;;

let level_ok level = level > 0. && level < 1.

(* P (K <= k) = 1 - tail (k + 1) falls as q grows. *)
let upper_bound ~n ~k ~level =
  need (n >= 1 && k >= 0 && k <= n && level_ok level) "upper_bound";
  if k = n then 1. else bisect (fun q -> 1. -. binomial_tail ~n ~k:(k + 1) ~q > level)
;;

let lower_bound ~n ~k ~level =
  need (n >= 1 && k >= 0 && k <= n && level_ok level) "lower_bound";
  if k = 0 then 0. else bisect (fun q -> binomial_tail ~n ~k ~q < level)
;;

let agreeing_run_to_reject ~threshold ~level =
  need (threshold > 0. && threshold < 1. && level_ok level) "agreeing_run_to_reject";
  int_of_float (Float.ceil (log level /. log1p (-.threshold)))
;;
