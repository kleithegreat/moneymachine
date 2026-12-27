open Core

type t = int [@@deriving sexp, compare, equal]

let micros_per_second = 1_000_000
let seconds_per_day = 86_400

(* Howard Hinnant's days_from_civil, valid for the proleptic Gregorian calendar. *)
let days_from_civil ~year ~month ~day =
  let y = if month <= 2 then year - 1 else year in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let mp = (month + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + day - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146_097) + doe - 719_468
;;

let civil_from_days z =
  let z = z + 719_468 in
  let era = (if z >= 0 then z else z - 146_096) / 146_097 in
  let doe = z - (era * 146_097) in
  let yoe = (doe - (doe / 1460) + (doe / 36_524) - (doe / 146_096)) / 365 in
  let y = yoe + (era * 400) in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let day = doy - (((153 * mp) + 2) / 5) + 1 in
  let month = if mp < 10 then mp + 3 else mp - 9 in
  let year = if month <= 2 then y + 1 else y in
  year, month, day
;;

let of_civil ~year ~month ~day ~hour ~minute ~second ~micro =
  let days = days_from_civil ~year ~month ~day in
  let secs = (days * seconds_per_day) + (hour * 3600) + (minute * 60) + second in
  (secs * micros_per_second) + micro
;;

let days_in_month ~year ~month =
  match month with
  | 2 -> if (year mod 4 = 0 && year mod 100 <> 0) || year mod 400 = 0 then 29 else 28
  | 4 | 6 | 9 | 11 -> 30
  | _ -> 31
;;

let to_iso t =
  let days = Int.( /% ) t (seconds_per_day * micros_per_second) in
  let rem = t - (days * seconds_per_day * micros_per_second) in
  let year, month, day = civil_from_days days in
  let secs = rem / micros_per_second in
  let micro = rem mod micros_per_second in
  let base =
    sprintf
      "%04d-%02d-%02dT%02d:%02d:%02d"
      year
      month
      day
      (secs / 3600)
      (secs / 60 mod 60)
      (secs mod 60)
  in
  if micro = 0 then base ^ "+00:00" else sprintf "%s.%06d+00:00" base micro
;;

exception Bad of string

let of_iso s =
  let n = String.length s in
  let fail what = raise (Bad (sprintf "invalid ISO-8601 timestamp %S: %s" s what)) in
  let digits pos len =
    if pos + len > n then fail "truncated";
    let v = ref 0 in
    for i = pos to pos + len - 1 do
      match s.[i] with
      | '0' .. '9' as c -> v := (!v * 10) + Char.to_int c - Char.to_int '0'
      | _ -> fail "expected digit"
    done;
    !v
  in
  let expect pos c =
    if pos >= n || not (Char.equal s.[pos] c) then fail "bad separator"
  in
  try
    if n < 10 then fail "expected YYYY-MM-DD";
    let year = digits 0 4 in
    expect 4 '-';
    let month = digits 5 2 in
    expect 7 '-';
    let day = digits 8 2 in
    if year < 1 || month < 1 || month > 12 then fail "date out of range";
    if day < 1 || day > days_in_month ~year ~month then fail "day out of range";
    let pos = ref 10 in
    let hour = ref 0
    and minute = ref 0
    and second = ref 0
    and micro = ref 0 in
    let parse_time () =
      hour := digits !pos 2;
      pos := !pos + 2;
      if !pos < n && Char.equal s.[!pos] ':'
      then (
        minute := digits (!pos + 1) 2;
        pos := !pos + 3;
        if !pos < n && Char.equal s.[!pos] ':'
        then (
          second := digits (!pos + 1) 2;
          pos := !pos + 3;
          if !pos < n && (Char.equal s.[!pos] '.' || Char.equal s.[!pos] ',')
          then (
            incr pos;
            let start = !pos in
            while !pos < n && Char.is_digit s.[!pos] do
              incr pos
            done;
            let len = !pos - start in
            if len = 0 then fail "empty fraction";
            let kept = Int.min len 6 in
            micro := digits start kept * Int.pow 10 (6 - kept))))
    in
    if !pos < n
    then (
      match s.[!pos] with
      | 'T' | 't' | ' ' ->
        incr pos;
        parse_time ()
      | _ -> fail "expected T or space before the time");
    if !hour > 23 || !minute > 59 || !second > 59 then fail "time out of range";
    let offset_seconds =
      if !pos >= n
      then 0
      else (
        match s.[!pos] with
        | 'Z' when !pos + 1 = n -> 0
        | ('+' | '-') as sign ->
          let p = !pos + 1 in
          let hh, mm, ss =
            match n - p with
            | 2 -> digits p 2, 0, 0
            | 4 -> digits p 2, digits (p + 2) 2, 0
            | 5 ->
              expect (p + 2) ':';
              digits p 2, digits (p + 3) 2, 0
            | 8 ->
              expect (p + 2) ':';
              expect (p + 5) ':';
              digits p 2, digits (p + 3) 2, digits (p + 6) 2
            | _ -> fail "unsupported UTC offset"
          in
          if hh > 23 || mm > 59 || ss > 59 then fail "UTC offset out of range";
          let off = (hh * 3600) + (mm * 60) + ss in
          if Char.equal sign '-' then -off else off
        | _ -> fail "trailing characters")
    in
    Ok
      (of_civil
         ~year
         ~month
         ~day
         ~hour:!hour
         ~minute:!minute
         ~second:!second
         ~micro:!micro
       - (offset_seconds * micros_per_second))
  with
  | Bad msg -> Error msg
;;

let of_iso_exn s =
  match of_iso s with
  | Ok t -> t
  | Error msg -> invalid_arg msg
;;
