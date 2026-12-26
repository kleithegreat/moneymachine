type t = int

let of_ymd y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = y / 400 in
  let yoe = y - (era * 400) in
  let doy = (((153 * (m + if m > 2 then -3 else 9)) + 2) / 5) + d - 1 in
  (era * 146097) + (yoe * 365) + (yoe / 4) - (yoe / 100) + doy - 719468
;;

let to_ymd t =
  let z = t + 719468 in
  let era = z / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  (yoe + (era * 400) + if m <= 2 then 1 else 0), m, doy - (((153 * mp) + 2) / 5) + 1
;;

let to_string t =
  let y, m, d = to_ymd t in
  Printf.sprintf "%04d-%02d-%02d" y m d
;;

let months =
  [ "JAN"; "FEB"; "MAR"; "APR"; "MAY"; "JUN"; "JUL"; "AUG"; "SEP"; "OCT"; "NOV"; "DEC" ]
;;

let of_string s =
  let digits x =
    if x <> "" && String.for_all (fun c -> c >= '0' && c <= '9') x
    then int_of_string_opt x
    else None
  in
  let checked y m d =
    match y, m, d with
    | Some y, Some m, Some d when y >= 1900 && y < 2200 && m >= 1 && m <= 12 ->
      let t = of_ymd y m d in
      if to_ymd t = (y, m, d) then Some t else None
    | _ -> None
  in
  match String.split_on_char '-' s with
  | [ d; m; y ] when String.length m = 3 && String.length y = 4 ->
    checked
      (digits y)
      (Option.map succ (List.find_index (( = ) (String.uppercase_ascii m)) months))
      (digits d)
  | [ y; m; d ] when String.length y = 4 -> checked (digits y) (digits m) (digits d)
  | _ -> None
;;

let month_end y m =
  let y, m = if m = 12 then y + 1, 1 else y, m + 1 in
  of_ymd y m 1 - 1
;;

let previous_quarter_end t =
  let y, m, _ = to_ymd t in
  if m mod 3 <> 0 || month_end y m <> t
  then None
  else Some (if m = 3 then month_end (y - 1) 12 else month_end y (m - 3))
;;

let archive_window ~prior ~period =
  let py, pm, _ = to_ymd prior
  and y, m, _ = to_ymd period in
  let y', m' = if m + 2 > 12 then y + 1, m - 10 else y, m + 2 in
  of_ymd py pm 1, month_end y' m'
;;
