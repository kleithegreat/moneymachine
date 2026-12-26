(* Two-clock facts; see pref_ledger.mli. *)

module H = Hl_flow_shock

type day = int

type conversion =
  | Not_convertible
  | Change_of_control_only
  | Convertible

type listing =
  | Listed of string
  | Otc
  | Delisted
  | Absent

type redemption =
  | Full
  | Partial
  | Withdrawn

type coupon =
  | Fixed of int
  | Reset of string * int
  | Floating of string * int

type kind =
  | Preferred
  | Trust_preferred
  | Exchange_traded_debt
  | Other_security

type bankruptcy =
  | No_petition
  | Petition
  | Emerged

type value =
  | Unstated
  | Issuer of string
  | Symbol of string
  | Kind of kind
  | Listing of listing
  | Conversion of conversion
  | Paying of bool
  | Redemption of redemption
  | Notices_searched
  | Liquidation of int
  | Rank of string
  | Cumulative of bool
  | Coupon of coupon
  | First_call of day option
  | Ex_dividend of int option
  | Successor of string
  | Terms_amended
  | Parent of string option
  | Sector of string
  | Bankruptcy of bankruptcy

type entity =
  | Series of string
  | Issuer_entity of string

type fact =
  { entity : entity
  ; field : string
  ; value : value
  ; effective : day
  ; known : int
  ; source : string
  ; sha256 : string
  ; locator : string
  }

let header = "entity\tfield\tvalue\teffective\tknown_at\tsource\tsha256\tlocator"

let day_opt s =
  if String.length s <> 10
  then None
  else (
    match H.days_of_date s with
    | Some d ->
      (* Reject dates that only normalise into the calendar, such as 2026-02-30. *)
      let y, m, dd = H.civil_of_days d in
      if Printf.sprintf "%04d-%02d-%02d" y m dd = s then Some d else None
    | None -> None)
;;

let day s =
  match day_opt s with
  | Some d -> d
  | None -> invalid_arg ("Pref_ledger.day: " ^ s)
;;

let show_day d =
  let y, m, dd = H.civil_of_days d in
  Printf.sprintf "%04d-%02d-%02d" y m dd
;;

let ms_per_day = 86_400_000

(* A New York wall-clock hour as an instant. Noon UTC picks the day's offset,
   which is right for any hour from 03:00 to midnight. *)
let ny d hours =
  let noon = (d * ms_per_day) + (ms_per_day / 2) in
  (d * ms_per_day) + (hours * 3_600_000) - H.et_offset_ms noon
;;

let decision d = ny d 9
let ( let* ) = Result.bind

(* Digits with at most [places] decimals, as an integer number of 10^-places. *)
let decimal places s =
  let whole, frac =
    match String.split_on_char '.' s with
    | [ w ] -> w, "0"
    | [ w; f ] -> w, f
    | _ -> "", ""
  in
  let digits x = x <> "" && String.for_all (fun c -> c >= '0' && c <= '9') x in
  if
    digits whole
    && digits frac
    && String.length whole < 10
    && String.length frac <= places
  then
    Some
      (int_of_string
         ("0u" ^ whole ^ frac ^ String.make (places - String.length frac) '0'))
  else None
;;

let undecimal places n =
  let unit = int_of_float (10. ** float_of_int places) in
  Printf.sprintf "%d.%0*d" (n / unit) places (n mod unit)
;;

let benchmark s =
  match String.index_opt s '+' with
  | Some i when i > 0 ->
    Option.map
      (fun bp -> String.sub s 0 i, bp)
      (decimal 2 (String.sub s (i + 1) (String.length s - i - 1)))
  | _ -> None
;;

let tagged s =
  match String.index_opt s ':' with
  | Some i -> String.sub s 0 i, Some (String.sub s (i + 1) (String.length s - i - 1))
  | None -> s, None
;;

let vocabulary = function
  | "issuer" -> Some (`S, fun s -> Some (Issuer s))
  | "symbol" -> Some (`S, fun s -> Some (Symbol s))
  | "kind" ->
    Some
      ( `S
      , function
        | "preferred" -> Some (Kind Preferred)
        | "trust_preferred" -> Some (Kind Trust_preferred)
        | "exchange_traded_debt" -> Some (Kind Exchange_traded_debt)
        | "other" -> Some (Kind Other_security)
        | _ -> None )
  | "listing" ->
    Some
      ( `S
      , fun s ->
          match tagged s with
          | "listed", Some x when x <> "" -> Some (Listing (Listed x))
          | "otc", None -> Some (Listing Otc)
          | "delisted", None -> Some (Listing Delisted)
          | "absent", None -> Some (Listing Absent)
          | _ -> None )
  | "conversion" ->
    Some
      ( `S
      , function
        | "none" -> Some (Conversion Not_convertible)
        | "change_of_control_only" -> Some (Conversion Change_of_control_only)
        | "convertible" -> Some (Conversion Convertible)
        | _ -> None )
  | "dividends" ->
    Some
      ( `S
      , function
        | "paying" -> Some (Paying true)
        | "suspended" -> Some (Paying false)
        | _ -> None )
  | "redemption" ->
    Some
      ( `S
      , function
        | "full" -> Some (Redemption Full)
        | "partial" -> Some (Redemption Partial)
        | "withdrawn" -> Some (Redemption Withdrawn)
        | _ -> None )
  | "notices" ->
    Some
      ( `S
      , function
        | "searched" -> Some Notices_searched
        | _ -> None )
  | "liquidation" -> Some (`S, fun s -> Option.map (fun c -> Liquidation c) (decimal 2 s))
  | "rank" -> Some (`S, fun s -> Some (Rank s))
  | "cumulative" ->
    Some
      ( `S
      , function
        | "yes" -> Some (Cumulative true)
        | "no" -> Some (Cumulative false)
        | _ -> None )
  | "coupon" ->
    Some
      ( `S
      , fun s ->
          match tagged s with
          | "fixed", Some r -> Option.map (fun r -> Coupon (Fixed r)) (decimal 2 r)
          | "reset", Some r ->
            Option.map (fun (b, x) -> Coupon (Reset (b, x))) (benchmark r)
          | "floating", Some r ->
            Option.map (fun (b, x) -> Coupon (Floating (b, x))) (benchmark r)
          | _ -> None )
  | "first_call" ->
    Some
      ( `S
      , function
        | "never" -> Some (First_call None)
        | s -> Option.map (fun d -> First_call (Some d)) (day_opt s) )
  | "ex_dividend" ->
    Some
      ( `S
      , function
        | "cancelled" -> Some (Ex_dividend None)
        | s -> Option.map (fun c -> Ex_dividend (Some c)) (decimal 4 s) )
  | "successor" -> Some (`S, fun s -> Some (Successor s))
  | "terms" ->
    Some
      ( `S
      , function
        | "amended" -> Some Terms_amended
        | _ -> None )
  | "parent" ->
    Some
      ( `I
      , function
        | "self" -> Some (Parent None)
        | s -> Some (Parent (Some s)) )
  | "sector" -> Some (`I, fun s -> Some (Sector s))
  | "bankruptcy" ->
    Some
      ( `I
      , function
        | "none" -> Some (Bankruptcy No_petition)
        | "petition" -> Some (Bankruptcy Petition)
        | "emerged" -> Some (Bankruptcy Emerged)
        | _ -> None )
  | _ -> None
;;

let print_value = function
  | Unstated -> "?"
  | Issuer s | Symbol s | Rank s | Successor s | Sector s -> s
  | Kind Preferred -> "preferred"
  | Kind Trust_preferred -> "trust_preferred"
  | Kind Exchange_traded_debt -> "exchange_traded_debt"
  | Kind Other_security -> "other"
  | Listing (Listed x) -> "listed:" ^ x
  | Listing Otc -> "otc"
  | Listing Delisted -> "delisted"
  | Listing Absent -> "absent"
  | Conversion Not_convertible -> "none"
  | Conversion Change_of_control_only -> "change_of_control_only"
  | Conversion Convertible -> "convertible"
  | Paying b -> if b then "paying" else "suspended"
  | Redemption Full -> "full"
  | Redemption Partial -> "partial"
  | Redemption Withdrawn -> "withdrawn"
  | Notices_searched -> "searched"
  | Liquidation c -> undecimal 2 c
  | Cumulative b -> if b then "yes" else "no"
  | Coupon (Fixed r) -> "fixed:" ^ undecimal 2 r
  | Coupon (Reset (b, x)) -> "reset:" ^ b ^ "+" ^ undecimal 2 x
  | Coupon (Floating (b, x)) -> "floating:" ^ b ^ "+" ^ undecimal 2 x
  | First_call None -> "never"
  | First_call (Some d) -> show_day d
  | Ex_dividend None -> "cancelled"
  | Ex_dividend (Some c) -> undecimal 4 c
  | Terms_amended -> "amended"
  | Parent None -> "self"
  | Parent (Some p) -> p
  | Bankruptcy No_petition -> "none"
  | Bankruptcy Petition -> "petition"
  | Bankruptcy Emerged -> "emerged"
;;

let known_of s =
  if String.length s = 10
  then Option.map (fun d -> ny d 24) (day_opt s)
  else if
    String.length s > 10
    && s.[String.length s - 1] = 'Z'
    && day_opt (String.sub s 0 10) <> None
  then H.ms_of_iso s
  else None
;;

let print_known ms =
  let d = if ms >= 0 then ms / ms_per_day else ((ms + 1) / ms_per_day) - 1 in
  let r = ms - (d * ms_per_day) in
  Printf.sprintf
    "%sT%02d:%02d:%02d.%03dZ"
    (show_day d)
    (r / 3_600_000)
    (r / 60_000 mod 60)
    (r / 1000 mod 60)
    (r mod 1000)
;;

let is_sha s =
  String.length s = 64
  && String.for_all (fun c -> (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) s
;;

let need what = function
  | Some x -> Ok x
  | None -> Error what
;;

let parse line =
  match String.split_on_char '\t' line with
  | [ entity; field; value; effective; known; source; sha256; locator ] ->
    let* side, entity =
      match tagged entity with
      | "series", Some k when k <> "" -> Ok (`S, Series k)
      | "issuer", Some k when k <> "" -> Ok (`I, Issuer_entity k)
      | _ -> Error ("entity " ^ entity)
    in
    let* wanted, read = need ("unknown field " ^ field) (vocabulary field) in
    let* () = if side = wanted then Ok () else Error (field ^ " on the wrong entity") in
    let* value =
      match value with
      | "" -> Error (field ^ " is blank; write ? when unsettled")
      | "?" -> Ok Unstated
      | v -> need (Printf.sprintf "%s value %s" field v) (read v)
    in
    let* effective = need ("effective date " ^ effective) (day_opt effective) in
    let* known = need ("known_at " ^ known) (known_of known) in
    let* () =
      if known >= H.embargo_ms
      then Error "became public inside or after the protected window"
      else Ok ()
    in
    let* () = if source = "" then Error "no source" else Ok () in
    let* () = if is_sha sha256 then Ok () else Error "sha256 is not 64 hex digits" in
    Ok { entity; field; value; effective; known; source; sha256; locator }
  | cells -> Error (Printf.sprintf "%d columns, want 8" (List.length cells))
;;

let print f =
  String.concat
    "\t"
    [ (match f.entity with
       | Series k -> "series:" ^ k
       | Issuer_entity k -> "issuer:" ^ k)
    ; f.field
    ; print_value f.value
    ; show_day f.effective
    ; print_known f.known
    ; f.source
    ; f.sha256
    ; f.locator
    ]
;;

let of_lines = function
  | h :: rows when h = header ->
    let rec go n acc = function
      | [] -> Ok (List.rev acc)
      | "" :: rest -> go (n + 1) acc rest
      | row :: rest ->
        (match parse row with
         | Ok f -> go (n + 1) (f :: acc) rest
         | Error e -> Error (Printf.sprintf "line %d: %s" n e))
    in
    go 2 [] rows
  | _ -> Error "line 1: header does not match"
;;

(* Facts of one entity and field, sorted by effective day, then by [known]. *)
type t = (entity * string, fact list) Hashtbl.t

let of_facts facts =
  let t = Hashtbl.create 1024 in
  List.iter
    (fun f ->
       let k = f.entity, f.field in
       Hashtbl.replace t k (f :: Option.value ~default:[] (Hashtbl.find_opt t k)))
    facts;
  Hashtbl.filter_map_inplace
    (fun _ fs ->
       Some
         (List.sort_uniq
            (fun a b -> compare (a.effective, a.known, a) (b.effective, b.known, b))
            fs))
    t;
  t
;;

let series t ~known =
  Hashtbl.fold
    (fun (e, _) fs acc ->
       match e with
       | Series k when List.exists (fun f -> f.known <= known) fs -> k :: acc
       | _ -> acc)
    t
    []
  |> List.sort_uniq compare
;;

type gap =
  | Missing
  | Conflict
  | Stale
  | Unreadable

type 'a answer =
  | Known of 'a
  | Unknown of gap

let gap_name = function
  | Missing -> "missing"
  | Conflict -> "conflict"
  | Stale -> "stale"
  | Unreadable -> "unreadable"
;;

type statement =
  { effective : day
  ; known : int
  ; answer : value answer
  }

(* The latest-known statement for each effective day, oldest day first. Facts are
   sorted by effective day and then by [known], so one pass suffices. *)
let schedule (t : t) entity field ~known =
  let settle effective known values =
    let answer =
      match List.sort_uniq compare values with
      | [ Unstated ] -> Unknown Unreadable
      | [ v ] -> Known v
      | _ -> Unknown Conflict
    in
    { effective; known; answer }
  in
  let rec go acc = function
    | [] -> List.rev acc
    | (f : fact) :: _ as fs ->
      let same, rest = List.partition (fun (g : fact) -> g.effective = f.effective) fs in
      let last = List.fold_left (fun k (g : fact) -> max k g.known) min_int same in
      let values =
        List.filter_map
          (fun (g : fact) -> if g.known = last then Some g.value else None)
          same
      in
      go (settle f.effective last values :: acc) rest
  in
  go
    []
    (List.filter
       (fun (f : fact) -> f.known <= known)
       (Option.value ~default:[] (Hashtbl.find_opt t (entity, field))))
;;

let in_force t entity field ~on ~known =
  List.fold_left
    (fun acc s -> if s.effective <= on then Some s else acc)
    None
    (schedule t entity field ~known)
;;
