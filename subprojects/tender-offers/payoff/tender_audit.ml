type event =
  { id : string
  ; group : string
  ; launched : string
  ; expiry : string option
  ; price : float option
  ; size : float option
  ; size_shares : float option
  ; tendered : float option
  ; accepted : float option
  ; rate : float option
  ; cancelled : bool
  }

exception Refused of string

let decimal f =
  if f = 0.
  then "0"
  else (
    let digits = max 0 (11 - int_of_float (floor (log10 (abs_float f)))) in
    let s = Printf.sprintf "%.*f" digits f in
    if not (String.contains s '.')
    then s
    else (
      let n = ref (String.length s) in
      while s.[!n - 1] = '0' do
        decr n
      done;
      if s.[!n - 1] = '.' then decr n;
      String.sub s 0 !n))
;;

(* A row of a table, by column name. "?" is unknown. *)
type row =
  { text : string -> string
  ; known : string -> string option
  ; number : string -> float option
  }

let rows path =
  let lines =
    In_channel.with_open_bin path In_channel.input_all
    |> String.split_on_char '\n'
    |> List.filter (( <> ) "")
  in
  match lines with
  | [] -> raise (Refused "empty table")
  | header :: rows ->
    let names = String.split_on_char '\t' header in
    let width = List.length names in
    let at name =
      match List.find_index (( = ) name) names with
      | Some i -> i
      | None -> raise (Refused ("no column " ^ name))
    in
    List.mapi
      (fun i line ->
         let cells = Array.of_list (String.split_on_char '\t' line) in
         if Array.length cells <> width
         then raise (Refused (Printf.sprintf "row %d has the wrong width" (i + 2)));
         let text name = cells.(at name) in
         let known name = if text name = "?" then None else Some (text name) in
         let number name =
           Option.map
             (fun s ->
                match float_of_string_opt s with
                | Some f when Float.is_finite f && f >= 0. -> f
                | _ ->
                  raise (Refused (Printf.sprintf "row %d holds a bad number" (i + 2))))
             (known name)
         in
         { text; known; number })
      rows
;;

let nav_share price =
  Option.bind price (fun s ->
    match String.split_on_char ':' s with
    | [ "nav"; f ] -> float_of_string_opt f
    | _ -> None)
;;

let read path =
  List.map
    (fun row ->
       { id = row.text "event_id"
       ; group = row.text "group"
       ; launched = row.text "launched"
       ; expiry =
           Option.map
             (fun s -> String.sub s 0 (min 10 (String.length s)))
             (row.known "expiry")
       ; price = nav_share (row.known "price")
       ; size = Option.map (fun p -> p /. 100.) (row.number "size_percent")
       ; size_shares = row.number "size_shares"
       ; tendered = row.number "tendered"
       ; accepted = row.number "accepted"
       ; rate = row.number "accept_rate"
       ; cancelled = row.known "cancelled" = Some "yes"
       })
    (rows path)
;;

(* Days from the calendar by counting: year, month and day of an ISO date. *)
let serial s =
  Scanf.sscanf s "%4d-%2d-%2d" (fun y m d ->
    let leap y = (y mod 4 = 0 && y mod 100 <> 0) || y mod 400 = 0 in
    let days = [| 31; 28; 31; 30; 31; 30; 31; 31; 30; 31; 30; 31 |] in
    let before = ref (d - 1) in
    for k = 0 to m - 2 do
      before := !before + days.(k) + if k = 1 && leap y then 1 else 0
    done;
    for k = 1970 to y - 1 do
      before := !before + if leap k then 366 else 365
    done;
    !before)
;;

(* January 1, 1970 was a Thursday. *)
let business_days a b =
  let n = ref 0 in
  for k = serial a + 1 to serial b do
    if (k + 4) mod 7 <> 0 && (k + 4) mod 7 <> 6 then incr n
  done;
  !n
;;

(* A rate may be printed to the nearest percent. *)
let rounding = 0.0051

let problems e =
  let both a b f =
    match a, b with
    | Some a, Some b -> f a b
    | _ -> false
  in
  let implied =
    match e.accepted, e.tendered with
    | Some a, Some t when t > 0. -> Some (a /. t)
    | _ -> None
  in
  let rate = if e.rate <> None then e.rate else implied in
  List.filter_map
    (fun (failed, name) -> if failed then Some name else None)
    [ ( both e.rate implied (fun r i -> abs_float (r -. i) > rounding)
      , "rate differs from shares taken over tendered" )
    ; both e.accepted e.tendered (fun a t -> a > t), "more taken than tendered"
      (* With every share tendered the rate equals the size sought, so it can never be lower. *)
    ; ( both rate e.size (fun r s -> r < s -. rounding)
      , "more tendered than the stock outstanding" )
    ; ( both e.tendered e.size_shares (fun t s -> t <= s)
        && Option.fold ~none:false ~some:(fun r -> r < 1. -. rounding) rate
      , "prorated though not oversubscribed" )
      (* A fund may add up to 2% of its outstanding stock without extending. *)
    ; ( (match e.accepted, e.size_shares, e.size with
         | Some a, Some s, Some p when p > 0. -> a > s *. (1. +. (0.0201 /. p))
         | Some a, Some s, None -> a > 1.5 *. s
         | _ -> false)
      , "more taken than sought" )
    ; e.cancelled && rate <> None, "cancelled, yet shares were taken"
    ; ( Option.fold ~none:false ~some:(fun p -> p < 0.8 || p > 1.02) e.price
      , "price far from NAV" )
    ; ( (match e.expiry with
         | Some x -> business_days e.launched x < 19 && not e.cancelled
         | None -> false)
      , "open for less than 20 business days" )
    ]
;;

(* Returned shares lose 1.5 points of discount from entry, so the limit solves for the entry. *)
let limit terms acceptance =
  let base = List.hd Payoff.scenarios in
  let rec go entry k =
    let path = { base.path with entry; residual = entry -. 0.015; acceptance } in
    let next = Payoff.entry_limit terms path base.costs in
    if k = 0 || abs_float (next -. entry) < 1e-9 then next else go next (k - 1)
  in
  go terms.Payoff.price 500
;;

let hindsight_limit e =
  match e.price, e.size, e.rate with
  | Some price, Some size, Some rate when size < 1. && not e.cancelled ->
    Some (limit { Payoff.price; size } rate)
  | _ -> None
;;

type entry =
  { event : string
  ; listed : bool
  ; date : string
  ; tender_price : float option
  ; sought : float option
  ; gone : bool
  ; priority : string
  }

let read_entries path =
  List.map
    (fun row ->
       { event = row.text "event_id"
       ; listed = row.text "group" = "listed_closed_end_fund"
       ; date = row.text "entry_date"
       ; tender_price = nav_share (row.known "price")
       ; sought = Option.map (fun p -> p /. 100.) (row.number "size_percent")
       ; gone = row.known "cancelled" = Some "yes"
       ; priority = row.text "priority"
       })
    (rows path)
;;

let floor_limit ?(senior = 0.) e =
  match e.tender_price, e.sought with
  | Some price, Some size when size < 1. && not e.gone ->
    let terms = { Payoff.price; size } in
    Some (limit terms (Payoff.ordinary_acceptance terms ~participation:1. ~senior))
  | _ -> None
;;
