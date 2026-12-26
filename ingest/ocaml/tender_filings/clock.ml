let protected_from = "2026-11-01"

(* Howard Hinnant's civil-date conversion. *)
let of_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let doy = (((153 * if m > 2 then m - 3 else m + 9) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

let of_day z =
  let z = z + 719468 in
  let era = (if z >= 0 then z else z - 146096) / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let d = doy - (((153 * mp) + 2) / 5) + 1 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  let y = yoe + (era * 400) + if m <= 2 then 1 else 0 in
  Printf.sprintf "%04d-%02d-%02d" y m d
;;

let digits s =
  s <> ""
  && String.for_all
       (function
         | '0' .. '9' -> true
         | _ -> false)
       s
;;

let day s =
  if String.length s <> 10 || s.[4] <> '-' || s.[7] <> '-'
  then None
  else (
    let part a n = String.sub s a n in
    if not (digits (part 0 4) && digits (part 5 2) && digits (part 8 2))
    then None
    else (
      let n =
        of_civil
          (int_of_string (part 0 4))
          (int_of_string (part 5 2))
          (int_of_string (part 8 2))
      in
      if of_day n = s then Some n else None))
;;

let day_exn s =
  match day s with
  | Some n -> n
  | None -> invalid_arg ("not a date: " ^ s)
;;

(* 1970-01-01 was a Thursday. 0 is Sunday. *)
let weekday n = (((n + 4) mod 7) + 7) mod 7
let weekday_n n = weekday n <> 0 && weekday n <> 6
let is_weekday s = weekday_n (day_exn s)
let add_days s n = of_day (day_exn s + n)
let days_between a b = day_exn b - day_exn a

let weekdays_between a b =
  let rec go n last acc =
    if n > last then acc else go (n + 1) last (if weekday_n n then acc + 1 else acc)
  in
  go (day_exn a + 1) (day_exn b) 0
;;

let next_weekday s =
  let rec go n = if weekday_n n then of_day n else go (n + 1) in
  go (day_exn s + 1)
;;

let parse_date s =
  let s =
    if String.length s = 8 && digits s
    then String.concat "-" [ String.sub s 0 4; String.sub s 4 2; String.sub s 6 2 ]
    else s
  in
  Option.map (fun _ -> s) (day s)
;;

let parse_stamp s =
  if String.length s <> 14 || not (digits s)
  then None
  else (
    let p a = String.sub s a 2 in
    match parse_date (String.sub s 0 8) with
    | Some d when p 8 < "24" && p 10 < "60" && p 12 < "60" ->
      Some (Printf.sprintf "%sT%s:%s:%s" d (p 8) (p 10) (p 12))
    | _ -> None)
;;

let date_of i = String.sub i 0 10

let to_utc i =
  let y = int_of_string (String.sub i 0 4) in
  let nth_sunday m n =
    let first = of_civil y m 1 in
    let shift = (7 - weekday first) mod 7 in
    of_day (first + shift + (7 * (n - 1)))
  in
  let dst = i >= nth_sunday 3 2 ^ "T02:00:00" && i < nth_sunday 11 1 ^ "T02:00:00" in
  let hour = int_of_string (String.sub i 11 2) + if dst then 4 else 5 in
  let d = if hour >= 24 then add_days (date_of i) 1 else date_of i in
  Printf.sprintf "%sT%02d%sZ" d (hour mod 24) (String.sub i 13 6)
;;
