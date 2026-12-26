type range =
  { low : float option
  ; high : float option
  }

type hypothesis =
  | H24B
  | H24C
  | H24D
  | H24F
  | H24H

type tri =
  | Yes
  | No
  | Unknown

type known =
  | Date of int
  | Instant of int
  | Unknown_time

type t =
  { id : string
  ; hypothesis : hypothesis
  ; issuer : string option
  ; family : string option
  ; sector : string option
  ; batch : string option
  ; known : known
  ; entry : int
  ; event : int option
  ; hold : int option
  ; size : range
  ; ceiling : range
  ; fill : range
  ; cost : range
  ; executable : tri
  ; synthetic : bool
  }

exception Refused of string

let all = [ H24B; H24C; H24D; H24F; H24H ]

let name = function
  | H24B -> "24B"
  | H24C -> "24C"
  | H24D -> "24D"
  | H24F -> "24F"
  | H24H -> "24H"
;;

let hypothesis_of_name s = List.find_opt (fun h -> String.equal (name h) s) all

let columns =
  [ "event_id"
  ; "hypothesis"
  ; "issuer_key"
  ; "family_key"
  ; "sector"
  ; "batch_key"
  ; "known_at"
  ; "entry_date"
  ; "event_date"
  ; "hold_sessions"
  ; "size_over_volume_low"
  ; "size_over_volume_high"
  ; "ceiling_bp_low"
  ; "ceiling_bp_high"
  ; "fill_low"
  ; "fill_high"
  ; "cost_bp_low"
  ; "cost_bp_high"
  ; "executable"
  ; "synthetic"
  ]
;;

let header = String.concat "\t" columns

(* Days from the civil calendar and back (Hinnant's algorithms), valid here for
   any year from 0. *)
let days_of_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = y / 400 in
  let yoe = y - (era * 400) in
  let doy = (((153 * (m + if m > 2 then -3 else 9)) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

let string_of_day z =
  let z = z + 719468 in
  let era = z / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let d = doy - (((153 * mp) + 2) / 5) + 1 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  let y = yoe + (era * 400) + if m <= 2 then 1 else 0 in
  Printf.sprintf "%04d-%02d-%02d" y m d
;;

let digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s

let day_of_string s =
  if
    String.length s = 10
    && s.[4] = '-'
    && s.[7] = '-'
    && digits (String.sub s 0 4 ^ String.sub s 5 2 ^ String.sub s 8 2)
  then (
    let int pos len = int_of_string ("0u" ^ String.sub s pos len) in
    let y, m, d = int 0 4, int 5 2, int 8 2 in
    if y < 1970 || m < 1 || m > 12 || d < 1
    then None
    else (
      let day = days_of_civil y m d in
      (* An impossible day such as February 30 lands on another date. *)
      if String.equal (string_of_day day) s then Some day else None))
  else None
;;

let instant_of_string s =
  if String.length s = 20 && s.[10] = 'T' && s.[13] = ':' && s.[16] = ':' && s.[19] = 'Z'
  then (
    let part pos = String.sub s pos 2 in
    match day_of_string (String.sub s 0 10) with
    | Some day when digits (part 11 ^ part 14 ^ part 17) ->
      let int pos = int_of_string ("0u" ^ part pos) in
      let h, m, sec = int 11, int 14, int 17 in
      if h < 24 && m < 60 && sec < 60
      then Some ((day * 86400) + (h * 3600) + (m * 60) + sec)
      else None
    | Some _ | None -> None)
  else None
;;

let protected day = day >= days_of_civil 2026 11 1 && day < days_of_civil 2027 1 31
let refuse fmt = Printf.ksprintf (fun s -> raise (Refused s)) fmt

(* Decimals with an optional exponent, as [%g] prints them. [float_of_string] also
   reads hexadecimal, "nan", signs and "1_000". A value too small for a float would
   turn into zero, so it is refused. *)
let decimal s =
  let plain s =
    match String.split_on_char '.' s with
    | [ a ] -> digits a
    | [ a; b ] -> digits a && digits b
    | _ -> false
  in
  let exponent e =
    let n = String.length e in
    digits e || (n > 1 && (e.[0] = '-' || e.[0] = '+') && digits (String.sub e 1 (n - 1)))
  in
  let number =
    match String.split_on_char 'e' s with
    | [ m ] when plain m -> Some m
    | [ m; e ] when plain m && exponent e -> Some m
    | _ -> None
  in
  match number, float_of_string_opt s with
  | Some m, Some x when x > 0. || String.for_all (fun c -> c = '0' || c = '.') m -> Some x
  | _ -> None
;;

let parse_line ~at line =
  let cells = String.split_on_char '\t' line in
  if List.length cells <> List.length columns
  then refuse "%s: %d columns, expected %d" at (List.length cells) (List.length columns);
  let cell =
    let table = List.combine columns cells in
    fun c ->
      let v = List.assoc c table in
      if String.equal v "" || not (String.equal v (String.trim v))
      then refuse "%s: %s is blank or padded; write ? for unknown" at c;
      v
  in
  let key c =
    match cell c with
    | "?" -> None
    | v -> Some v
  in
  let id = cell "event_id" in
  if String.equal id "?" then refuse "%s: event_id is unknown" at;
  let guard c day =
    if protected day then refuse "%s: %s is inside the protected window" at c;
    day
  in
  let date c =
    match day_of_string (cell c) with
    | Some day -> guard c day
    | None -> refuse "%s: %s is not YYYY-MM-DD" at c
  in
  let or_unknown read c = if String.equal (cell c) "?" then None else Some (read c) in
  let number c =
    match cell c with
    | "?" -> None
    | v ->
      (match decimal v with
       | Some x when Float.is_finite x -> Some x
       | Some _ | None -> refuse "%s: %s is not a non-negative decimal" at c)
  in
  let range ?(most = Float.infinity) c =
    let low = number (c ^ "_low")
    and high = number (c ^ "_high") in
    (match low, high with
     | Some l, Some h when l > h -> refuse "%s: %s low is above high" at c
     | _ -> ());
    List.iter
      (function
        | Some x when x > most -> refuse "%s: %s is above %g" at c most
        | _ -> ())
      [ low; high ];
    { low; high }
  in
  let tri c =
    match cell c with
    | "yes" -> Yes
    | "no" -> No
    | "?" -> Unknown
    | _ -> refuse "%s: %s is not yes, no or ?" at c
  in
  { id
  ; hypothesis =
      (match hypothesis_of_name (cell "hypothesis") with
       | Some h -> h
       | None -> refuse "%s: unknown hypothesis" at)
  ; issuer = key "issuer_key"
  ; family = key "family_key"
  ; sector = key "sector"
  ; batch = key "batch_key"
  ; known =
      (match cell "known_at" with
       | "?" -> Unknown_time
       | v ->
         (match day_of_string v, instant_of_string v with
          | Some d, _ -> Date (guard "known_at" d)
          | None, Some i ->
            ignore (guard "known_at" (i / 86400) : int);
            Instant i
          | None, None -> refuse "%s: known_at is not a date or a UTC time" at))
  ; entry = date "entry_date"
  ; event = or_unknown date "event_date"
  ; hold =
      or_unknown
        (fun c ->
           match cell c with
           | v when digits v && String.length v <= 4 && int_of_string ("0u" ^ v) >= 1 ->
             int_of_string ("0u" ^ v)
           | _ -> refuse "%s: %s is not a whole number from 1 to 9999" at c)
        "hold_sessions"
  ; size = range "size_over_volume"
  ; ceiling = range "ceiling_bp"
  ; fill = range ~most:1. "fill"
  ; cost = range "cost_bp"
  ; executable = tri "executable"
  ; synthetic =
      (match tri "synthetic" with
       | Yes -> true
       | No -> false
       | Unknown -> refuse "%s: synthetic must be yes or no" at)
  }
;;

let combine files =
  let rows = List.concat files in
  let ids = Hashtbl.create 1024
  and origin = Hashtbl.create 8 in
  List.iter
    (fun e ->
       if Hashtbl.mem ids e.id then refuse "event_id %s is used twice" e.id;
       Hashtbl.add ids e.id ();
       match Hashtbl.find_opt origin e.hypothesis with
       | None -> Hashtbl.add origin e.hypothesis e.synthetic
       | Some s when Bool.equal s e.synthetic -> ()
       | Some _ -> refuse "%s mixes synthetic and real rows" (name e.hypothesis))
    rows;
  rows
;;

type exclusion =
  { family : hypothesis
  ; reason : string
  ; count : int
  }

type file =
  { events : t list
  ; excluded : exclusion list
  }

(* "#excluded", family, reason, count, between the header and the first row. *)
let exclusion ~at line =
  match String.split_on_char '\t' line with
  | [ "#excluded"; family; reason; count ] ->
    let family =
      match hypothesis_of_name family with
      | Some h -> h
      | None -> refuse "%s: unknown hypothesis" at
    in
    if
      reason = ""
      || not (String.for_all (fun c -> (c >= 'a' && c <= 'z') || c = '_') reason)
    then refuse "%s: the reason is not lowercase letters and underscores" at;
    if not (digits count && count.[0] <> '0' && String.length count <= 9)
    then refuse "%s: the count is not a whole number above zero" at;
    { family; reason; count = int_of_string count }
  | _ -> refuse "%s: not an #excluded line with a family, a reason and a count" at
;;

let read ~file text =
  let at i = Printf.sprintf "%s line %d" file (i + 2) in
  match String.split_on_char '\n' text with
  | first :: rest when String.equal first header ->
    let n = List.length rest in
    let rec go i excluded events = function
      | [] -> { events = combine [ List.rev events ]; excluded = List.rev excluded }
      | [ "" ] when i = n - 1 -> go (i + 1) excluded events []
      | line :: rest when String.starts_with ~prefix:"#" line ->
        if events <> [] then refuse "%s: an #excluded line after the first row" (at i);
        let x = exclusion ~at:(at i) line in
        if List.exists (fun y -> y.family = x.family && y.reason = x.reason) excluded
        then refuse "%s: %s is given twice for %s" (at i) x.reason (name x.family);
        go (i + 1) (x :: excluded) events rest
      | line :: rest -> go (i + 1) excluded (parse_line ~at:(at i) line :: events) rest
    in
    go 0 [] [] rest
  | _ -> refuse "%s: the header row is not the agreed one" file
;;

let join files =
  let add sum x =
    match List.partition (fun y -> y.family = x.family && y.reason = x.reason) sum with
    | [ y ], others -> { y with count = y.count + x.count } :: others
    | _ -> x :: sum
  in
  { events = combine (List.map (fun f -> f.events) files)
  ; excluded =
      List.sort
        compare
        (List.fold_left add [] (List.concat_map (fun f -> f.excluded) files))
  }
;;

let parse ~file text =
  match read ~file text with
  | { events; excluded = [] } -> events
  | _ ->
    refuse
      "%s: events were left out of this file, and only a full read keeps their counts"
      file
;;

(* The fewest places that read back as the same number, so a small one never prints
   as zero. *)
let show_decimal x =
  let rec go places =
    let s = Printf.sprintf "%.*f" places x in
    if places > 1100 || Float.equal (float_of_string s) x then s else go (places + 1)
  in
  go 0
;;

let to_line e =
  let key = Option.value ~default:"?" in
  let num = function
    | None -> "?"
    | Some x -> show_decimal x
  in
  let tri = function
    | Yes -> "yes"
    | No -> "no"
    | Unknown -> "?"
  in
  let known =
    match e.known with
    | Unknown_time -> "?"
    | Date d -> string_of_day d
    | Instant s ->
      let t = s mod 86400 in
      Printf.sprintf
        "%sT%02d:%02d:%02dZ"
        (string_of_day (s / 86400))
        (t / 3600)
        (t / 60 mod 60)
        (t mod 60)
  in
  String.concat
    "\t"
    [ e.id
    ; name e.hypothesis
    ; key e.issuer
    ; key e.family
    ; key e.sector
    ; key e.batch
    ; known
    ; string_of_day e.entry
    ; key (Option.map string_of_day e.event)
    ; key (Option.map string_of_int e.hold)
    ; num e.size.low
    ; num e.size.high
    ; num e.ceiling.low
    ; num e.ceiling.high
    ; num e.fill.low
    ; num e.fill.high
    ; num e.cost.low
    ; num e.cost.high
    ; tri e.executable
    ; (if e.synthetic then "yes" else "no")
    ]
;;

type clock =
  { earliest : int
  ; latest : int
  }

(* Hours to add to New York time in the middle of [day], as the least and the most they
   can be. The rule of 2007 starts daylight time on the second Sunday of March and ends it
   on the first of November. Earlier years are left open. *)
let hours_to_utc day =
  let year = int_of_string (String.sub (string_of_day day) 0 4) in
  if year < 2007
  then 4, 5
  else (
    let sunday_from d = d + ((10 - (d mod 7)) mod 7) in
    let summer =
      day >= sunday_from (days_of_civil year 3 8)
      && day < sunday_from (days_of_civil year 11 1)
    in
    if summer then 4, 4 else 5, 5)
;;

let known_in_time clock e =
  let least, most = hours_to_utc e.entry in
  let at minutes hours = (e.entry * 86400) + (minutes * 60) + (hours * 3600) in
  match e.known with
  | Unknown_time -> Unknown
  | Date d when d < e.entry -> Yes
  | Date d when d > e.entry -> No
  | Date _ -> Unknown
  | Instant s when s < at clock.earliest least -> Yes
  | Instant s when s >= at clock.latest most -> No
  | Instant _ -> Unknown
;;

let dated e = e.event <> None && e.hold <> None

let outside_hold e =
  match e.event, e.hold with
  | Some event, Some hold ->
    (* Day 0 was a Thursday. *)
    let weekday d = (d + 3) mod 7 < 5 in
    let from day n = List.init (max 0 n) (fun i -> day + i) in
    let passed =
      List.length (List.filter weekday (from (e.entry + 1) (event - e.entry)))
    in
    (* A payment dated on a weekend trades in the next session. *)
    List.exists weekday (from event (e.entry - event)) || passed > hold
  | _ -> false
;;
