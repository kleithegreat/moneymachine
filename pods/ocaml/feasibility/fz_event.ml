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
  ; event : int
  ; hold : int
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

(* Plain decimals only: [float_of_string] also reads hexadecimal, "nan" and
   "1_000". *)
let decimal s =
  if s <> "" && String.for_all (fun c -> (c >= '0' && c <= '9') || c = '.') s
  then float_of_string_opt s
  else None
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
  let number c =
    match cell c with
    | "?" -> None
    | v ->
      (match decimal v with
       | Some x when Float.is_finite x -> Some x
       | Some _ | None -> refuse "%s: %s is not a plain non-negative decimal" at c)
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
  ; event = date "event_date"
  ; hold =
      (match cell "hold_sessions" with
       | v when digits v && String.length v <= 4 && int_of_string ("0u" ^ v) >= 1 ->
         int_of_string ("0u" ^ v)
       | _ -> refuse "%s: hold_sessions is not a whole number from 1 to 9999" at)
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

let parse ~file text =
  match String.split_on_char '\n' text with
  | first :: rest when String.equal first header ->
    let n = List.length rest in
    combine
      [ List.concat
          (List.mapi
             (fun i line ->
                if String.equal line "" && i = n - 1
                then []
                else [ parse_line ~at:(Printf.sprintf "%s line %d" file (i + 2)) line ])
             rest)
      ]
  | _ -> refuse "%s: the header row is not the agreed one" file
;;

let to_line e =
  let key = Option.value ~default:"?" in
  let num = function
    | None -> "?"
    | Some x -> Printf.sprintf "%.6f" x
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
    ; string_of_day e.event
    ; string_of_int e.hold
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

let known_in_time e =
  match e.known with
  | Unknown_time -> Unknown
  | Date d -> if d < e.entry then Yes else No
  | Instant s -> if s < (e.entry * 86400) + (13 * 3600) + (30 * 60) then Yes else No
;;

let outside_hold e =
  (* Day 0 was a Thursday. *)
  let weekday d = (d + 3) mod 7 < 5 in
  let passed =
    List.length
      (List.filter
         weekday
         (List.init (max 0 (e.event - e.entry)) (fun i -> e.entry + 1 + i)))
  in
  (* A payment dated on a weekend trades in the next session. *)
  let missed = List.init (max 0 (e.entry - e.event)) (fun i -> e.event + i) in
  List.exists weekday missed || passed > e.hold
;;
