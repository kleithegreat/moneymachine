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

let read path =
  let lines =
    In_channel.with_open_bin path In_channel.input_all
    |> String.split_on_char '\n'
    |> List.filter (( <> ) "")
  in
  match lines with
  | [] -> raise (Refused "empty table")
  | header :: rows ->
    let names = String.split_on_char '\t' header in
    let at name =
      match List.find_index (( = ) name) names with
      | Some i -> i
      | None -> raise (Refused ("no column " ^ name))
    in
    let id = at "event_id"
    and group = at "group"
    and launched = at "launched"
    and expiry = at "expiry"
    and price = at "price"
    and percent = at "size_percent"
    and shares = at "size_shares"
    and tendered = at "tendered"
    and accepted = at "accepted"
    and rate = at "accept_rate"
    and cancelled = at "cancelled" in
    let width = List.length names in
    List.mapi
      (fun i row ->
         let cells = Array.of_list (String.split_on_char '\t' row) in
         if Array.length cells <> width
         then raise (Refused (Printf.sprintf "row %d has the wrong width" (i + 2)));
         let text k = if cells.(k) = "?" then None else Some cells.(k) in
         let number k =
           Option.map
             (fun s ->
                match float_of_string_opt s with
                | Some f when Float.is_finite f && f >= 0. -> f
                | _ ->
                  raise (Refused (Printf.sprintf "row %d holds a bad number" (i + 2))))
             (text k)
         in
         { id = cells.(id)
         ; group = cells.(group)
         ; launched = cells.(launched)
         ; expiry =
             Option.map (fun s -> String.sub s 0 (min 10 (String.length s))) (text expiry)
         ; price =
             Option.bind (text price) (fun s ->
               match String.split_on_char ':' s with
               | [ "nav"; f ] -> float_of_string_opt f
               | _ -> None)
         ; size = Option.map (fun p -> p /. 100.) (number percent)
         ; size_shares = number shares
         ; tendered = number tendered
         ; accepted = number accepted
         ; rate = number rate
         ; cancelled = text cancelled = Some "yes"
         })
      rows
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

let entry_limits e =
  match e.price, e.size with
  | Some price, Some size when size < 1. ->
    let base = List.hd Payoff.scenarios in
    let terms = { Payoff.price; size } in
    let limit acceptance =
      (* Returned shares lose 1.5 points of discount from entry, so solve for the entry. *)
      let rec go entry k =
        let path = { base.path with entry; residual = entry -. 0.015; acceptance } in
        let next = Payoff.entry_limit terms path base.costs in
        if k = 0 || abs_float (next -. entry) < 1e-9 then next else go next (k - 1)
      in
      go price 500
    in
    Some
      ( limit (Payoff.floor_acceptance terms)
      , Option.map limit (if e.cancelled then None else e.rate) )
  | _ -> None
;;
