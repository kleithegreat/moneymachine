(* Cover pages to facts; see pref_cover.mli. *)

module H = Hl_flow_shock
module L = Pref_ledger

type stats =
  { reports : int
  ; reports_with_titles : int
  ; amendments : int
  ; after_cutoff : int
  ; preferred : int
  ; unclear : int
  }

type title =
  { kind : L.kind option
  ; converts : bool option
  ; cumulative : bool option
  }

(* Upper-case words separated by single spaces, so "NON-CUMULATIVE" is two. *)
let words s =
  let s =
    String.map
      (fun c ->
         match Char.uppercase_ascii c with
         | ('A' .. 'Z' | '0' .. '9' | '%' | '.') as c -> c
         | _ -> ' ')
      s
  in
  List.filter (( <> ) "") (String.split_on_char ' ' s)
;;

let rec starts a b =
  match a, b with
  | [], _ -> true
  | x :: a, y :: b when x = y -> starts a b
  | _ -> false
;;

let rec has phrase = function
  | [] -> false
  | _ :: rest as ws -> starts phrase ws || has phrase rest
;;

let any phrases ws = List.exists (fun p -> has (String.split_on_char ' ' p) ws) phrases

let classify s =
  let ws = words s in
  let preferred = any [ "PREFERRED"; "PREFERENCE"; "PREFERREDS"; "PFD"; "PREF" ] ws in
  let kind =
    if any [ "RIGHT"; "RIGHTS"; "WARRANT"; "WARRANTS"; "GUARANTEE"; "GUARANTEES" ] ws
    then `Is L.Other_security
    else if any [ "TRUST PREFERRED"; "PREFERRED SECURITIES"; "CAPITAL SECURITIES" ] ws
    then `Is L.Trust_preferred
    else if preferred && any [ "UNITS"; "UNIT" ] ws
    then `Unclear
    else if preferred
    then `Is L.Preferred
    else if any [ "NOTE"; "NOTES"; "DEBENTURE"; "DEBENTURES"; "BOND"; "BONDS" ] ws
    then `Is L.Exchange_traded_debt
    else if
      any [ "DEPOSITARY"; "SERIES"; "PERPETUAL" ] ws
      && not (any [ "COMMON"; "ORDINARY"; "AMERICAN DEPOSITARY" ] ws)
    then `Unclear
    else `Unrelated
  in
  let title kind =
    Some
      { kind
      ; converts =
          (if any [ "NON CONVERTIBLE"; "NONCONVERTIBLE"; "NOT CONVERTIBLE" ] ws
           then Some false
           else if any [ "CONVERTIBLE" ] ws
           then Some true
           else None)
      ; cumulative =
          (if any [ "NON CUMULATIVE"; "NONCUMULATIVE" ] ws
           then Some false
           else if any [ "CUMULATIVE" ] ws
           then Some true
           else None)
      }
  in
  match kind with
  | `Is k -> title (Some k)
  | `Unclear -> title None
  | `Unrelated -> None
;;

type report =
  { adsh : string
  ; cik : string
  ; sic : string
  ; known : int
  ; day : L.day (** acceptance day in New York *)
  ; accepted : int
  ; sha256 : string (** of the file holding its text *)
  }

type file =
  { name : string
  ; sha256 : string
  ; next : unit -> string option
  }

(* One security on one cover. *)
type entry =
  { mutable title : string option
  ; mutable symbol : string option
  ; mutable exchange : string option
  }

let ( let* ) = Result.bind

let columns name wanted header =
  let cells = String.split_on_char '\t' header in
  let index w =
    let rec go i = function
      | [] -> Error (Printf.sprintf "%s: no column %s" name w)
      | c :: _ when c = w -> Ok i
      | _ :: rest -> go (i + 1) rest
    in
    go 0 cells
  in
  let rec all = function
    | [] -> Ok []
    | w :: rest ->
      let* i = index w in
      let* tail = all rest in
      Ok (i :: tail)
  in
  let* is = all wanted in
  Ok (Array.of_list is, List.length cells)
;;

let strip_cr s =
  let n = String.length s in
  if n > 0 && s.[n - 1] = '\r' then String.sub s 0 (n - 1) else s
;;

(* Applies [row] to the wanted cells of each line. A line of another width stops
   the run: a shifted column would misattribute a security. *)
let table { name; next; _ } wanted row =
  match next () with
  | None -> Error (name ^ ": empty")
  | Some header ->
    let* at, width = columns name wanted (strip_cr header) in
    let rec go n =
      match next () with
      | None -> Ok ()
      | Some line ->
        let cells = Array.of_list (String.split_on_char '\t' (strip_cr line)) in
        if Array.length cells <> width
        then
          Error
            (Printf.sprintf
               "%s line %d: %d columns, want %d"
               name
               n
               (Array.length cells)
               width)
        else
          let* () =
            Result.map_error
              (Printf.sprintf "%s line %d: %s" name n)
              (row (Array.map (fun i -> cells.(i)) at))
          in
          go (n + 1)
    in
    go 2
;;

let ms_per_day = 86_400_000
let ms_per_hour = 3_600_000

(* "YYYY-MM-DD HH:MM:SS[.f]" in New York, as an instant and its local parts. *)
let accepted s =
  match String.index_opt s ' ' with
  | Some 10 ->
    let iso = String.sub s 0 10 ^ "T" ^ String.sub s 11 (String.length s - 11) ^ "Z" in
    Option.map
      (fun local ->
         let guess = local + (5 * ms_per_hour) in
         local - H.et_offset_ms guess, local)
      (H.ms_of_iso iso)
  | _ -> None
;;

let public_at instant local =
  let day = local / ms_per_day in
  let late = local mod ms_per_day >= (17 * ms_per_hour) + (ms_per_hour / 2) in
  let weekend d = H.weekday d = 0 || H.weekday d = 6 in
  if (not late) && not (weekend day)
  then instant
  else (
    let rec next d = if weekend d then next (d + 1) else d in
    (* [decision] is 09:00 in New York. *)
    L.decision (next (day + 1)) - (3 * ms_per_hour))
;;

let forms = [ "10-K"; "10-Q"; "10-KT"; "10-QT"; "20-F"; "40-F" ]

let key_of cik symbol title =
  let clean s =
    String.concat
      ""
      (List.filter_map
         (fun c ->
            match Char.uppercase_ascii c with
            | ('A' .. 'Z' | '0' .. '9') as c -> Some (String.make 1 c)
            | _ -> None)
         (List.of_seq (String.to_seq s)))
  in
  match Option.map clean symbol with
  | Some s when s <> "" -> cik ^ "/" ^ s
  | _ ->
    cik
    ^ "/t-"
    ^ String.sub
        Digestif.SHA256.(to_hex (digest_string (String.concat " " (words title))))
        0
        12
;;

let read sets =
  let reports = Hashtbl.create 8192 in
  let entries : (string * string * string * string, entry) Hashtbl.t =
    Hashtbl.create 8192
  in
  let amendments = ref 0
  and after = ref 0 in
  let sub_row sha256 = function
    | [| adsh; cik; _name; sic; form; at |] ->
      if List.mem form forms
      then (
        match accepted at with
        | None -> Error ("accepted " ^ at)
        | Some (instant, local) ->
          let known = public_at instant local in
          if known >= H.embargo_ms
          then (
            incr after;
            Ok ())
          else if Hashtbl.mem reports adsh
          then Error ("report listed twice: " ^ adsh)
          else (
            Hashtbl.replace
              reports
              adsh
              { adsh
              ; cik
              ; sic
              ; known
              ; day = local / ms_per_day
              ; accepted = instant
              ; sha256
              };
            Ok ()))
      else (
        if List.exists (fun f -> form = f ^ "/A") forms then incr amendments;
        Ok ())
    | _ -> assert false
  in
  let txt_row = function
    | [| adsh; tag; ddate; dimh; coreg; value |] ->
      let set f =
        if value <> "" && Hashtbl.mem reports adsh
        then (
          let k = adsh, coreg, dimh, ddate in
          let e =
            match Hashtbl.find_opt entries k with
            | Some e -> e
            | None ->
              let e = { title = None; symbol = None; exchange = None } in
              Hashtbl.replace entries k e;
              e
          in
          f e);
        Ok ()
      in
      (match tag with
       | "Security12bTitle" -> set (fun e -> e.title <- Some value)
       | "TradingSymbol" -> set (fun e -> e.symbol <- Some value)
       | "SecurityExchangeName" -> set (fun e -> e.exchange <- Some value)
       | _ -> Ok ())
    | _ -> assert false
  in
  let rec each f = function
    | [] -> Ok ()
    | x :: rest ->
      let* () = f x in
      each f rest
  in
  let* () =
    each
      (fun (sub, (txt : file)) ->
         table
           sub
           [ "adsh"; "cik"; "name"; "sic"; "form"; "accepted" ]
           (sub_row txt.sha256))
      sets
  in
  let* () =
    each
      (fun (_, txt) ->
         table txt [ "adsh"; "tag"; "ddate"; "dimh"; "coreg"; "value" ] txt_row)
      sets
  in
  (* Titled entries by report, in a fixed order. *)
  let covers = Hashtbl.create 1024 in
  Hashtbl.iter
    (fun (adsh, coreg, dimh, ddate) e ->
       match e.title with
       | None -> ()
       | Some title ->
         Hashtbl.replace
           covers
           adsh
           ((coreg, dimh, ddate, title, e)
            :: Option.value ~default:[] (Hashtbl.find_opt covers adsh)))
    entries;
  let ordered =
    List.sort
      (fun a b -> compare (a.known, a.accepted, a.adsh) (b.known, b.accepted, b.adsh))
      (Hashtbl.fold (fun _ r acc -> r :: acc) reports [])
  in
  let preferred = ref 0
  and unclear = ref 0 in
  (* Series on each registrant's latest tagged cover. *)
  let named : (string, string list) Hashtbl.t = Hashtbl.create 1024 in
  let facts_of r =
    match Hashtbl.find_opt covers r.adsh with
    | None -> []
    | Some cover ->
      let fact entity field value locator =
        { L.entity
        ; field
        ; value
        ; effective = r.day
        ; known = r.known
        ; source = r.adsh
        ; sha256 = r.sha256
        ; locator
        }
      in
      let one (coreg, _, _, title, e) =
        match classify title with
        | None -> None
        | Some c ->
          (match c.kind with
           | None -> incr unclear
           | Some L.Preferred -> incr preferred
           | Some _ -> ());
          let issuer = if coreg = "" then r.cik else r.cik ^ ":" ^ coreg in
          let key = key_of issuer e.symbol title in
          let clause =
            String.map
              (fun ch -> if ch = '\t' || ch = '\n' || ch = '\r' then ' ' else ch)
              ("cover: " ^ title)
          in
          let s field value = fact (L.Series key) field value clause in
          let optional field f = function
            | None -> []
            | Some x -> [ s field (f x) ]
          in
          let i field value = fact (L.Issuer_entity issuer) field value clause in
          Some
            ( key
            , [ s "issuer" (L.Issuer issuer)
              ; s
                  "kind"
                  (match c.kind with
                   | Some k -> L.Kind k
                   | None -> L.Unstated)
              ]
              @ optional "symbol" (fun x -> L.Symbol x) e.symbol
              @ optional "listing" (fun x -> L.Listing (L.Listed x)) e.exchange
              @ optional
                  "conversion"
                  (fun b -> L.Conversion (if b then L.Convertible else L.Not_convertible))
                  c.converts
              @ optional "cumulative" (fun b -> L.Cumulative b) c.cumulative
              @ (if r.sic = "" then [] else [ i "sector" (L.Sector r.sic) ])
              @
              (* A co-registrant files with, and so belongs to, the filer. *)
              if coreg = "" then [] else [ i "parent" (L.Parent (Some r.cik)) ] )
      in
      let now = List.sort compare (List.filter_map one (List.sort compare cover)) in
      let keys = List.sort_uniq compare (List.map fst now) in
      let gone =
        List.filter
          (fun k -> not (List.mem k keys))
          (Option.value ~default:[] (Hashtbl.find_opt named r.cik))
      in
      Hashtbl.replace named r.cik keys;
      List.concat_map snd now
      @ List.map
          (fun k ->
             fact (L.Series k) "listing" (L.Listing L.Absent) "cover: no longer named")
          gone
  in
  let facts = List.concat_map facts_of ordered in
  Ok
    ( facts
    , { reports = List.length ordered
      ; reports_with_titles = Hashtbl.length covers
      ; amendments = !amendments
      ; after_cutoff = !after
      ; preferred = !preferred
      ; unclear = !unclear
      } )
;;
