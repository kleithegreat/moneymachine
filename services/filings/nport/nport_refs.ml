(* See nport_refs.mli. *)

open Nport_io

type reader =
  { bad : 'a. string -> 'a
  ; date : string -> string
  ; get : string -> string
  }

(* Rows by key. The last row public at [at] wins; two rows public together must agree, or the fact is unknown. *)
let load name cols f path =
  let tbl = Hashtbl.create 256 in
  let _ =
    with_file path (fun next ->
      table
        ~name
        ~need:(cols @ [ "KNOWN_AT"; "SOURCE" ])
        ~want:[]
        next
        (fun line get ok ->
           if not ok then refuse "%s line %d: malformed row" name line;
           if get "SOURCE" = "" then refuse "%s line %d: no source" name line;
           let bad what = refuse "%s line %d: unreadable %s" name line what in
           let date c =
             match guarded_date ~name ~line (get c) with
             | Ok d -> d
             | Error () -> bad c
           in
           let known = known_at ~name ~line (get "KNOWN_AT") in
           let key, v = f { bad; date; get } in
           if key = "" then bad (List.hd cols);
           Hashtbl.replace
             tbl
             key
             ((known, v) :: Option.value ~default:[] (Hashtbl.find_opt tbl key))))
  in
  tbl
;;

let rows tbl ~at key =
  List.filter
    (fun (k, _) -> k <= at)
    (Option.value ~default:[] (Hashtbl.find_opt tbl key))
;;

let latest rows =
  match List.fold_left (fun m (k, _) -> max m k) min_int rows with
  | m when m = min_int -> None
  | m ->
    (match
       List.sort_uniq
         compare
         (List.filter_map (fun (k, v) -> if k = m then Some v else None) rows)
     with
     | [ v ] -> Some v
     | _ -> None)
;;

type kind =
  | Thematic
  | Sector
  | Broad
  | Other

type fund =
  { family : string
  ; kind : kind
  }

type funds = (string, (int * fund) list) Hashtbl.t

let load_funds =
  load "funds" [ "SERIES"; "FAMILY"; "KIND" ] (fun { bad; get; _ } ->
    ( String.uppercase_ascii (get "SERIES")
    , { family = (if get "FAMILY" = "" then bad "FAMILY" else get "FAMILY")
      ; kind =
          (match String.lowercase_ascii (get "KIND") with
           | "thematic" -> Thematic
           | "sector" -> Sector
           | "broad" -> Broad
           | "other" -> Other
           | _ -> bad "KIND")
      } ))
;;

let fund t ~at s = latest (rows t ~at s)

let fund_series (t : funds) ~at =
  Hashtbl.fold
    (fun series _ acc -> if rows t ~at series = [] then acc else series :: acc)
    t
    []
  |> List.sort compare
;;

type security =
  { issuer : string
  ; sector : string
  }

type securities = (string, (int * security) list) Hashtbl.t

let load_securities =
  load "securities" [ "SECURITY"; "ISSUER"; "SECTOR" ] (fun { bad; get; _ } ->
    ( String.uppercase_ascii (get "SECURITY")
    , { issuer = (if get "ISSUER" = "" then bad "ISSUER" else get "ISSUER")
      ; sector = (if get "SECTOR" = "" then "?" else get "SECTOR")
      } ))
;;

let security t ~at s = latest (rows t ~at s)

type action_kind =
  | Split
  | Identifier_change
  | Merger
  | Delisting

type action =
  { kind : action_kind
  ; next : string (* "" when delisted *)
  ; num : int
  ; den : int
  ; effective : string
  }

type actions = (string, (int * action) list) Hashtbl.t

let no_actions : actions = Hashtbl.create 1

let load_actions =
  load
    "actions"
    [ "SECURITY"; "KIND"; "NEW_SECURITY"; "RATIO"; "EFFECTIVE" ]
    (fun { bad; date; get } ->
       let old = String.uppercase_ascii (get "SECURITY")
       and next = String.uppercase_ascii (get "NEW_SECURITY") in
       let num, den =
         match String.split_on_char ':' (get "RATIO") with
         | [ "" ] -> 1, 1
         | [ a; b ] ->
           (match int_of_string_opt a, int_of_string_opt b with
            | Some a, Some b when a > 0 && b > 0 && a <= 100_000 && b <= 100_000 -> a, b
            | _ -> bad "RATIO")
         | _ -> bad "RATIO"
       in
       let kind =
         match String.lowercase_ascii (get "KIND") with
         | "split" -> Split
         | "identifier_change" -> Identifier_change
         | "merger" -> Merger
         | "delisting" -> Delisting
         | _ -> bad "KIND"
       in
       let next =
         match kind with
         | Delisting -> if next = "" then "" else bad "NEW_SECURITY"
         | Split -> if next = "" then old else next
         | Identifier_change | Merger ->
           if next = "" || next = old then bad "NEW_SECURITY" else next
       in
       old, { kind; next; num; den; effective = date "EFFECTIVE" })
;;

type carried =
  | Carried of
      { security : string
      ; shares : int
      ; applied : action_kind list
      }
  | Gone
  | Unclear of string

let carry t ~at ~from ~until security shares =
  let rec go security shares applied after steps =
    if steps > 16
    then Unclear "the chain of actions does not end"
    else (
      (* Versions of one action: the latest public statement for each effective date. *)
      let due =
        rows t ~at security
        |> List.filter (fun (_, a) -> a.effective > after && a.effective <= until)
        |> List.sort (fun (_, a) (_, b) -> compare a.effective b.effective)
      in
      match due with
      | [] -> Carried { security; shares; applied = List.rev applied }
      | (_, first) :: _ ->
        (match latest (List.filter (fun (_, a) -> a.effective = first.effective) due) with
         | None -> Unclear "two actions of one day disagree"
         | Some { kind = Delisting; _ } -> Gone
         | Some a ->
           if shares > max_int / a.num
           then Unclear "balance too large"
           else
             go a.next (shares * a.num / a.den) (a.kind :: applied) a.effective (steps + 1)))
  in
  go security shares [] from 0
;;

type fund_event =
  | Closure
  | Absorbed of string
  | Renamed of string

type fund_events = (string, (int * (fund_event * string)) list) Hashtbl.t

let no_fund_events : fund_events = Hashtbl.create 1

let load_fund_events =
  load
    "fund_events"
    [ "SERIES"; "KIND"; "SUCCESSOR"; "EFFECTIVE" ]
    (fun { bad; date; get } ->
       let s = String.uppercase_ascii (get "SERIES")
       and next = String.uppercase_ascii (get "SUCCESSOR") in
       let need () = if next = "" || next = s then bad "SUCCESSOR" else next in
       ( s
       , ( (match String.lowercase_ascii (get "KIND") with
            | "closure" -> if next = "" then Closure else bad "SUCCESSOR"
            | "merger" -> Absorbed (need ())
            | "successor" -> Renamed (need ())
            | _ -> bad "KIND")
         , date "EFFECTIVE" ) ))
;;

let within ~from ~until d = d > from && d <= until

let events t ~at ~from ~until s =
  List.filter_map
    (fun (_, (e, d)) -> if within ~from ~until d then Some e else None)
    (rows t ~at s)
  |> List.sort_uniq compare
;;

let absorbed_another t ~at ~from ~until s =
  Hashtbl.fold
    (fun _ l acc ->
       acc
       || List.exists
            (fun (k, (e, d)) -> k <= at && e = Absorbed s && within ~from ~until d)
            l)
    t
    false
;;

let renames t ~at =
  Hashtbl.fold
    (fun s l acc ->
       List.filter_map
         (function
           | k, (Renamed n, _) when k <= at -> Some (s, n)
           | _ -> None)
         l
       @ acc)
    t
    []
  |> List.sort_uniq compare
;;

type shares_out = (string, (int * (string * int)) list) Hashtbl.t

let load_shares_out =
  load "shares_out" [ "SECURITY"; "AS_OF"; "SHARES" ] (fun { bad; date; get } ->
    match micro (get "SHARES") with
    | Some (n, _) when n > 0 -> String.uppercase_ascii (get "SECURITY"), (date "AS_OF", n)
    | _ -> bad "SHARES")
;;

let shares_out t ~at ~on s =
  let due = List.filter (fun (_, (d, _)) -> d <= on) (rows t ~at s) in
  match List.fold_left (fun m (_, (d, _)) -> max m d) "" due with
  | "" -> None
  | d ->
    Option.map
      (fun (d, n) -> n, d)
      (latest (List.filter (fun (_, (d', _)) -> d' = d) due))
;;
