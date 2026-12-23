(* Attacks on the SIP quote adapter: the label it gives against a second reading of the
   registered text on random sessions, whatever arrives after the exit mark, however the
   rows are paged, and rows built to slip past a check. Every quote, name and document is
   invented; see wiki/systems/red-team-w23.md. *)

module S = Ibit_sip
module F = Ibit_sip.Fetch
module Q = Ibit_quotes

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let get = function
  | Ok v -> v
  | Error e -> failwith e
;;

(* ---- Invented provider ---- *)

let wire =
  { S.doc_sha256 = String.make 64 'd'
  ; endpoint = "https://quotes.example.invalid/v0/IBIT/tape"
  ; symbol_param = None
  ; sort_param = "ordering"
  ; sort_ascending = "up"
  ; limit_param = "rows_max"
  ; page_limit = 1_000
  ; token_param = "resume"
  ; quotes_key = "rows"
  ; symbol_key = "sym"
  ; next_token_key = "more"
  }
;;

let config =
  { S.wire
  ; policy = { S.calls_per_minute = 200; backoff_ms = [ 1_000 ]; max_pages = 500 }
  }
;;

let win = S.regular_session (Hl_flow_shock.days_of_civil 2026 6 1)
let plan = get (Result.map_error (String.concat ",") (S.plan config [ win ]))
let request = List.hd (S.requests plan)
let t0 = Option.get (S.ns_of_rfc3339 "2026-06-01T14:00:00Z")
let ms = 1_000_000
let ev = { S.doc = "synthetic document"; sha256 = String.make 64 'e' }
let doc value = { S.evidence = ev; value }

(* ---- Random sessions ---- *)

type state =
  | Shown of
      { bid : int (** cents *)
      ; ask : int
      ; bs : int
      ; as_ : int
      ; firm : bool
      }
  | Gone

type item =
  { at : int (** ns *)
  ; avail : int
  ; state : state
  }

type fix =
  { target : int (** index of a shown item *)
  ; f_at : int
  ; f_avail : int
  ; next : state option
  }

type tape =
  { items : item array
  ; fixes : fix list
  ; stops : (int * int * bool) list (** at, avail, halted *)
  }

let int = Random.State.full_int

let shown r =
  let bid = 9_990 + int r 20 in
  Shown
    { bid
    ; ask = (bid + if int r 12 = 0 then 0 else 1 + int r 3)
    ; bs = (if int r 10 = 0 then 40 else 100 * (1 + int r 5))
    ; as_ = (if int r 10 = 0 then 99 else 100 * (1 + int r 5))
    ; firm = int r 15 > 0
    }
;;

(* Around two marks 720 s apart, dense enough that ties, staleness and late availability
   all matter. Whole and odd nanoseconds are mixed. *)
let random_tape r =
  let near base n =
    List.init n (fun _ ->
      let at = base + (int r 9_000 * ms) + if int r 3 = 0 then 0 else int r ms in
      let late =
        match int r 4 with
        | 0 -> 0
        | 1 -> int r ms
        | 2 -> int r (50 * ms)
        | _ -> int r 3_000 * ms
      in
      { at; avail = at + late; state = (if int r 15 = 0 then Gone else shown r) })
  in
  let items =
    near t0 (5 + int r 25) @ near (t0 + (720_000 * ms)) (5 + int r 25)
    |> List.sort_uniq (fun a b -> compare a.at b.at)
    |> Array.of_list
  in
  let taken at = Array.exists (fun i -> i.at = at) items in
  let after at =
    let rec go () =
      let t = at + 1 + int r (2_000 * ms) in
      if taken t then go () else t
    in
    go ()
  in
  let fixes =
    List.init (int r 4) (fun _ -> int r (Array.length items))
    |> List.sort_uniq compare
    |> List.filter_map (fun target ->
      match items.(target).state with
      | Gone -> None
      | Shown _ ->
        let f_at = after items.(target).at in
        Some
          { target
          ; f_at
          ; f_avail = f_at + int r (1_000 * ms)
          ; next = (if Random.State.bool r then None else Some (shown r))
          })
    |> List.sort (fun a b -> compare a.f_at b.f_at)
  in
  let stops =
    if int r 4 > 0
    then []
    else (
      let base = if Random.State.bool r then t0 else t0 + (720_000 * ms) in
      let a = after (base + (int r 6_000 * ms)) in
      let b = after a in
      [ a, a + int r (100 * ms), true; b, b + int r (100 * ms), false ])
  in
  { items; fixes; stops }
;;

(* ---- As a provider's pages and documents ---- *)

let price c = Printf.sprintf "%d.%02d" (c / 100) (c mod 100)

let row i =
  let f bid ask bs as_ code =
    Printf.sprintf
      {|{"t":"%s","ax":"V","ap":%s,"as":%d,"bx":"W","bp":%s,"bs":%d,"c":["%s"],"z":"C"}|}
      (S.rfc3339_of_ns i.at)
      (price ask)
      as_
      (price bid)
      bs
      code
  in
  match i.state with
  | Shown { bid; ask; bs; as_; firm } -> f bid ask bs as_ (if firm then "X" else "I")
  | Gone -> f 9_999 10_001 300 300 "W"
;;

let page next rows =
  Printf.sprintf
    {|{"rows":[%s],"sym":"IBIT","more":%s}|}
    (String.concat "," rows)
    (match next with
     | None -> "null"
     | Some n -> Printf.sprintf {|"p%d"|} n)
;;

(* Rows cut into pages of [size]. *)
let pages size rows =
  let rec go n rows =
    let here = List.filteri (fun i _ -> i < size) rows
    and rest = List.filteri (fun i _ -> i >= size) rows in
    if rest = [] then [ page None here ] else page (Some n) here :: go (n + 1) rest
  in
  go 1 rows
;;

let quote_of = function
  | Shown { bid; ask; bs; as_; firm } ->
    { Q.bid = Result.get_ok (Ibit_cost.price_of_string (price bid))
    ; ask = Result.get_ok (Ibit_cost.price_of_string (price ask))
    ; bid_size = Some bs
    ; ask_size = Some as_
    ; executable = firm
    }
  | Gone -> assert false
;;

let supplement t =
  let avail = Hashtbl.create 64 in
  Array.iter (fun i -> Hashtbl.replace avail i.at i.avail) t.items;
  let covering list = doc { S.from_ns = win.start_ns; to_ns = win.end_ns; list } in
  { S.nbbo = Some ev
  ; time_semantics = Some ev
  ; tie_order = None
  ; absent_side = None
  ; conditions =
      Some (doc [ ("C", "X"), S.Firm; ("C", "I"), Non_firm; ("C", "W"), Withdraws ])
  ; availability = Some (doc (Hashtbl.find_opt avail))
  ; halts =
      Some
        (covering
           (List.map
              (fun (at_ns, a, halted) ->
                 { S.at_ns
                 ; avail_ns = Some a
                 ; status = (if halted then S.Halted else Resumed)
                 })
              t.stops))
  ; corrections =
      Some
        (covering
           (List.map
              (fun f ->
                 { S.target_ns = t.items.(f.target).at
                 ; at_ns = f.f_at
                 ; avail_ns = Some f.f_avail
                 ; replacement = Option.map quote_of f.next
                 })
              t.fixes))
  }
;;

let session sup bodies =
  let start = (win.end_ns / ms) + (30 * 86_400_000) in
  let attempts =
    List.mapi
      (fun page body ->
         let sent_ms = start + (page * 1_000) in
         { S.request_id = request.id
         ; page
         ; attempt = 1
         ; sent_ms
         ; done_ms = sent_ms + 5
         ; outcome = (fun () -> F.Response { status = 200; body })
         })
      bodies
  in
  let got = ref None in
  let (_ : S.run) =
    get (S.replay plan sup (List.to_seq attempts) ~on_session:(fun s -> got := Some s))
  in
  Option.get !got
;;

type told =
  | Filled of string * string * string * string (** entry bid and ask, exit bid and ask *)
  | Not_filled
  | Open_exit
[@@warning "-37"]

let label sup bodies schedule =
  match S.join (session sup bodies) with
  | Error l -> failwith (String.concat "," l)
  | Ok j ->
    (match S.label j ~additions:[] schedule with
     | Ok (Q.Complete { entry; exit; _ }) ->
       let p x = string_of_int (Ibit_cost.micros x / 10_000) in
       Filled (p entry.quote.bid, p entry.quote.ask, p exit.quote.bid, p exit.quote.ask)
     | Ok (No_fill _) -> Not_filled
     | Ok (Unresolved_exit _) -> Open_exit
     | Error _ -> failwith "label")
;;

(* ---- A second reading of the text, in nanoseconds throughout ---- *)

let mark t ~sale x_ms =
  let x = x_ms * ms in
  let known at avail = max at avail <= x in
  let halt = List.filter (fun (at, a, _) -> known at a) t.stops |> List.rev in
  match halt with
  | (_, _, true) :: _ -> None
  | _ ->
    let last = ref None in
    Array.iteri (fun i (e : item) -> if known e.at e.avail then last := Some i) t.items;
    (match !last with
     | None -> None
     | Some i ->
       let e = t.items.(i) in
       let resumed =
         match halt with
         | (at, _, false) :: _ -> at
         | _ -> min_int
       in
       if e.at < resumed || x - e.at > 2_000 * ms
       then None
       else (
         let fixed =
           List.filter (fun f -> f.target = i && known f.f_at f.f_avail) t.fixes
           |> List.rev
         in
         let state =
           match fixed with
           | [] -> Some e.state
           | f :: _ -> f.next
         in
         match state with
         | Some (Shown q)
           when q.firm && q.ask > q.bid && (if sale then q.bs else q.as_) >= 100 ->
           Some (string_of_int q.bid, string_of_int q.ask)
         | _ -> None))
;;

let expected t (s : Q.schedule) =
  match mark t ~sale:false (Q.entry_ms s) with
  | None -> Not_filled
  | Some (a, b) ->
    (match mark t ~sale:true (Q.exit_ms s) with
     | None -> Open_exit
     | Some (c, d) -> Filled (a, b, c, d))
;;

let random_sessions n =
  let r = Random.State.make [| 23; 15 |] in
  let wrong = ref 0
  and late = ref 0
  and paged = ref 0
  and kinds = Hashtbl.create 3 in
  for _ = 1 to n do
    let t = random_tape r in
    let sup = supplement t in
    let rows = List.map row (Array.to_list t.items) in
    for _ = 1 to 4 do
      let s =
        { Q.decision_ms = (t0 / ms) - 2_000 + 500 + int r 9_000
        ; latency_ms = 2_000
        ; horizon_ms = 720_000
        }
      in
      let got = label sup (pages 1_000 rows) s in
      let k =
        match got with
        | Filled _ -> 0
        | Not_filled -> 1
        | Open_exit -> 2
      in
      Hashtbl.replace kinds k (1 + Option.value ~default:0 (Hashtbl.find_opt kinds k));
      if got <> expected t s then incr wrong;
      if label sup (pages (1 + int r 9) rows) s <> got then incr paged;
      (* Everything not yet known at the exit mark takes another price. *)
      let x = Q.exit_ms s * ms in
      let other state =
        match state with
        | Shown q -> Shown { q with bid = q.bid + 700; ask = q.ask + 700 }
        | Gone -> Gone
      in
      let t' =
        { t with
          items =
            Array.map
              (fun i ->
                 if max i.at i.avail > x then { i with state = other i.state } else i)
              t.items
        ; fixes =
            List.map
              (fun f ->
                 if max f.f_at f.f_avail > x
                 then { f with next = Option.map other f.next }
                 else f)
              t.fixes
        }
      in
      let again =
        label (supplement t') (pages 1_000 (List.map row (Array.to_list t'.items))) s
      in
      if again <> got then incr late
    done
  done;
  let c k = Option.value ~default:0 (Hashtbl.find_opt kinds k) in
  let of_ = c 0 + c 1 + c 2 in
  check
    (Printf.sprintf
       "%d labels equal a second reading of the text (%d filled, %d no fill, %d open)"
       of_
       (c 0)
       (c 1)
       (c 2))
    (!wrong = 0 && min (c 0) (min (c 1) (c 2)) > of_ / 20);
  check "none depends on how the rows were paged" (!paged = 0);
  check "none moves when quotes not yet known at the exit are repriced" (!late = 0)
;;

(* ---- Rows built to slip past a check ---- *)

let plain =
  { items =
      [| { at = t0
         ; avail = t0
         ; state = Shown { bid = 9_999; ask = 10_001; bs = 300; as_ = 300; firm = true }
         }
      |]
  ; fixes = []
  ; stops = []
  }
;;

let base = row plain.items.(0)

let swap a b s =
  let n = String.length a in
  let rec at i =
    if i + n > String.length s
    then failwith ("no " ^ a)
    else if String.sub s i n = a
    then i
    else at (i + 1)
  in
  let i = at 0 in
  String.sub s 0 i ^ b ^ String.sub s (i + n) (String.length s - i - n)
;;

let held rows =
  let s = session (supplement plain) (pages 1_000 rows) in
  s.holds <> [] && s.events = []
;;

let disguises () =
  check "the plain row is accepted" (not (held [ base ]));
  List.iter
    (fun (name, rows) ->
       check
         ("held: " ^ name)
         (match held rows with
          | b -> b
          | exception Failure _ -> true))
    [ ( "a second time under an escaped key"
      , [ swap {|"ax"|} {|"\u0074":"2026-06-01T14:00:09Z","ax"|} base ] )
    ; "a price as text", [ swap "100.01" {|"100.01"|} base ]
    ; "a price in exponent form", [ swap "100.01" "1.0001e2" base ]
    ; "a negative price", [ swap "99.99" "-99.99" base ]
    ; "a size with a fraction", [ swap {|"as":300|} {|"as":300.5|} base ]
    ; "an unlisted sequence number", [ swap {|"z"|} {|"q":7,"z"|} base ]
    ; "another symbol", [ swap {|"z"|} {|"S":"IBITX","z"|} base ]
    ; ( "November in UTC written as October in New York"
      , [ base; swap "2026-06-01T14:00:00.000000000Z" "2026-10-31T21:00:00-04:00" base ] )
    ; ( "a time in the next session"
      , [ base; swap "2026-06-01T14:00:00.000000000Z" "2026-06-02T14:00:00Z" base ] )
    ; ( "a time running back by one nanosecond"
      , [ swap "14:00:00.000000000Z" "14:00:00.000000001Z" base; base ] )
    ; "two prices at one instant", [ base; swap "100.01" "100.02" base ]
    ; "a condition code nobody documented", [ swap {|"X"|} {|"Q"|} base ]
    ; "one documented and one undocumented code", [ swap {|["X"]|} {|["X","Q"]|} base ]
    ; "no condition code", [ swap {|["X"]|} "[]" base ]
    ; "another tape", [ swap {|"z":"C"|} {|"z":"A"|} base ]
    ]
;;

let () =
  let n = if Array.length Sys.argv > 1 then int_of_string Sys.argv.(1) else 400 in
  random_sessions n;
  disguises ();
  if !failures > 0 then exit 1
;;
