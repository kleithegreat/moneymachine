(* See forced_rules.mli. *)

open Nport_io

type method_ =
  | Cap of float
  | Equal
  | Reconstitution of
      { enter : int
      ; keep : int
      }
  | Unstated

type notice =
  { event : string
  ; series : string
  ; trade_date : string
  ; sessions : int
  ; sessions_stated : bool
  ; reference_date : string option
  ; method_ : method_
  ; cancelled : bool
  ; known_at : int
  ; source : string
  ; weights_source : string option
  }

type t = notice list (* by series, event, known_at *)

type change =
  { before : notice
  ; after : notice
  }

let load path =
  let out = ref [] in
  let name = "rules" in
  ignore
    (with_file path (fun next ->
       table
         ~name
         ~need:
           [ "EVENT"
           ; "SERIES"
           ; "TRADE_DATE"
           ; "SESSIONS"
           ; "REFERENCE_DATE"
           ; "METHOD"
           ; "CAP"
           ; "ENTER_RANK"
           ; "KEEP_RANK"
           ; "STATUS"
           ; "KNOWN_AT"
           ; "SOURCE"
           ]
         ~want:[ "WEIGHTS_SOURCE" ]
         next
         (fun line get ok ->
            if not ok then refuse "%s line %d: malformed row" name line;
            let bad c = refuse "%s line %d: unreadable %s" name line c in
            let some c =
              match get c with
              | "" -> bad c
              | "?" -> None
              | s -> Some s
            in
            let must c =
              match some c with
              | Some s -> s
              | None -> bad c
            in
            let date c s =
              match guarded_date ~name ~line s with
              | Ok d -> d
              | Error () -> bad c
            in
            let int c =
              match some c with
              | None -> None
              | Some s ->
                (match int_of_string_opt s with
                 | Some n when n >= 1 && n <= 10_000 -> Some n
                 | _ -> bad c)
            in
            let method_ =
              match String.lowercase_ascii (must "METHOD") with
              | "cap" ->
                (match float_of_string_opt (must "CAP") with
                 | Some c when c > 0. && c < 1. -> Cap c
                 | _ -> bad "CAP")
              | "equal" -> Equal
              | "reconstitution" ->
                (match int "ENTER_RANK", int "KEEP_RANK" with
                 | Some enter, Some keep when keep >= enter ->
                   Reconstitution { enter; keep }
                 | _ -> bad "KEEP_RANK")
              | "unstated" -> Unstated
              | _ -> bad "METHOD"
            in
            let trade_date = date "TRADE_DATE" (must "TRADE_DATE") in
            let reference_date =
              Option.map (date "REFERENCE_DATE") (some "REFERENCE_DATE")
            in
            (match reference_date with
             | Some r when r > trade_date -> bad "REFERENCE_DATE"
             | _ -> ());
            let sessions = int "SESSIONS" in
            out
            := { event = must "EVENT"
               ; series = String.uppercase_ascii (must "SERIES")
               ; trade_date
               ; sessions = Option.value ~default:1 sessions
               ; sessions_stated = sessions <> None
               ; reference_date
               ; method_
               ; cancelled =
                   (match String.lowercase_ascii (must "STATUS") with
                    | "scheduled" -> false
                    | "cancelled" -> true
                    | _ -> bad "STATUS")
               ; known_at = known_at ~name ~line (get "KNOWN_AT")
               ; source = must "SOURCE"
               ; weights_source =
                   (match get "WEIGHTS_SOURCE" with
                    | "" | "?" -> None
                    | s -> Some s)
               }
               :: !out)));
  let key n = n.series, n.event, n.known_at in
  let l = List.sort (fun a b -> compare (key a) (key b)) !out in
  let rec check = function
    | a :: (b :: _ as rest) ->
      if key a = key b
      then refuse "%s: two versions of %s %s are known at one time" name a.series a.event;
      check rest
    | _ -> ()
  in
  check l;
  l
;;

let latest t ~at =
  let rec go acc = function
    | [] -> List.rev acc
    | n :: rest ->
      (match acc with
       | p :: tl when p.series = n.series && p.event = n.event -> go (n :: tl) rest
       | _ -> go (n :: acc) rest)
  in
  go [] (List.filter (fun n -> n.known_at <= at) t)
;;

let in_force t ~at = List.filter (fun n -> not n.cancelled) (latest t ~at)

let versions t =
  List.sort
    (fun a b -> compare (a.known_at, a.series, a.event) (b.known_at, b.series, b.event))
    t
;;

let changes t ~at =
  let rec go = function
    | a :: (b :: _ as rest) ->
      if
        a.series = b.series
        && a.event = b.event
        && { b with known_at = a.known_at; source = a.source } <> a
      then { before = a; after = b } :: go rest
      else go rest
    | _ -> []
  in
  go (List.filter (fun n -> n.known_at <= at) t)
;;

let announced_late n = n.known_at > end_of_day (add_days n.trade_date (-1))
