type t = int

let is_leap y = (y mod 4 = 0 && y mod 100 <> 0) || y mod 400 = 0

let days_in_month y = function
  | 2 -> if is_leap y then 29 else 28
  | 4 | 6 | 9 | 11 -> 30
  | _ -> 31
;;

(* H. Hinnant's civil-date algorithms. *)
let days_from_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = y / 400 in
  let yoe = y - (era * 400) in
  let mp = (m + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

let make y m d =
  if y >= 1900 && y <= 2200 && m >= 1 && m <= 12 && d >= 1 && d <= days_in_month y m
  then Some (days_from_civil y m d)
  else None
;;

let digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s

let of_string s =
  if
    String.length s = 10
    && s.[4] = '-'
    && s.[7] = '-'
    && digits (String.sub s 0 4 ^ String.sub s 5 2 ^ String.sub s 8 2)
  then
    make
      (int_of_string (String.sub s 0 4))
      (int_of_string (String.sub s 5 2))
      (int_of_string (String.sub s 8 2))
  else None
;;

let to_string z =
  let z = z + 719468 in
  let era = z / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let d = doy - (((153 * mp) + 2) / 5) + 1 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  Printf.sprintf "%04d-%02d-%02d" (yoe + (era * 400) + if m <= 2 then 1 else 0) m d
;;

let add t n = t + n
let protected_from = days_from_civil 2026 11 1
let protected_instant = (protected_from * 86400) - (14 * 3600)

let instant_of_string s =
  if String.length s = 20 && s.[10] = 'T' && s.[13] = ':' && s.[16] = ':' && s.[19] = 'Z'
  then (
    let two i =
      if digits (String.sub s i 2) then int_of_string (String.sub s i 2) else 99
    in
    match of_string (String.sub s 0 10) with
    | Some d when two 11 < 24 && two 14 < 60 && two 17 < 60 ->
      Some ((d * 86400) + (two 11 * 3600) + (two 14 * 60) + two 17)
    | _ -> None)
  else None
;;

let day_of_instant i = i / 86400

let instant_to_string i =
  let s = i mod 86400 in
  Printf.sprintf
    "%sT%02d:%02d:%02dZ"
    (to_string (i / 86400))
    (s / 3600)
    (s / 60 mod 60)
    (s mod 60)
;;

let ymd t = Scanf.sscanf (to_string t) "%d-%d-%d" (fun y m d -> y, m, d)

(* 0 is Sunday. *)
let weekday t = (((t + 4) mod 7) + 7) mod 7

(* The Gregorian computus (Meeus, Jones and Butcher). *)
let easter y =
  let a = y mod 19
  and b = y / 100
  and c = y mod 100 in
  let h = ((19 * a) + b - (b / 4) - ((b - ((b + 8) / 25) + 1) / 3) + 15) mod 30 in
  let l = (32 + (2 * (b mod 4)) + (2 * (c / 4)) - h - (c mod 4)) mod 7 in
  let m = (a + (11 * h) + (22 * l)) / 451 in
  let n = h + l - (7 * m) + 114 in
  days_from_civil y (n / 31) ((n mod 31) + 1)
;;

let good_friday t =
  let y, _, _ = ymd t in
  t = easter y - 2
;;

let holiday t =
  let y, m, d = ymd t in
  let w = weekday t in
  let monday k = w = 1 && (d - 1) / 7 = k - 1 in
  (* A fixed holiday on a Sunday closes Monday, and on a Saturday closes Friday. *)
  let fixed m' d' =
    let on = days_from_civil y m' d' in
    t
    =
    match weekday on with
    | 0 -> on + 1
    | 6 -> on - 1
    | _ -> on
  in
  (* New Year's Day on a Saturday doesn't close the Friday before it. *)
  (m = 1 && ((d = 1 && w <> 6) || (d = 2 && w = 1)))
  || (m = 1 && monday 3)
  || (m = 2 && monday 3)
  || (m = 5 && w = 1 && d > 24)
  || (y >= 2022 && fixed 6 19)
  || fixed 7 4
  || (m = 9 && monday 1)
  || (m = 11 && w = 4 && (d - 1) / 7 = 3)
  || fixed 12 25
;;

let weekend t = weekday t = 0 || weekday t = 6
let mourning = [ days_from_civil 2018 12 5; days_from_civil 2025 1 9 ]
let business t = not (weekend t || holiday t)
let session t = business t && (not (good_friday t)) && not (List.mem t mourning)
let rec session_from t = if session t then t else session_from (t + 1)
