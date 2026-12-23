module Q = Ibit_quotes

let file_name d =
  let y, m, dd = Hl_flow_shock.civil_of_days d in
  Printf.sprintf "%04d-%02d-%02d.jsonl" y m dd
;;

(* Micro-dollars as the shortest exact decimal: "43.12", "43". *)
let price p =
  let m = Ibit_cost.micros p in
  let whole = string_of_int (m / 1_000_000) in
  match m mod 1_000_000 with
  | 0 -> whole
  | f ->
    let s = Printf.sprintf "%06d" f in
    let rec trim n = if s.[n - 1] = '0' then trim (n - 1) else n in
    whole ^ "." ^ String.sub s 0 (trim 6)
;;

let opt = function
  | None -> "null"
  | Some n -> string_of_int n
;;

let quote_fields (q : Q.quote) =
  Printf.sprintf
    {|"bid":"%s","ask":"%s","bid_size":%s,"ask_size":%s,"executable":%b|}
    (price q.bid)
    (price q.ask)
    (opt q.bid_size)
    (opt q.ask_size)
    q.executable
;;

let to_line ~event_ns (e : Q.event) =
  let head kind =
    Printf.sprintf
      {|{"seq":%d,"event_ms":%d,"event_ns":%d,"avail_ms":%s,"kind":"%s"|}
      e.seq
      e.event_ms
      event_ns
      (opt e.avail_ms)
      kind
  in
  match e.kind with
  | Q.Quote q -> head "quote" ^ "," ^ quote_fields q ^ "}"
  | Q.Withdrawal -> head "withdrawal" ^ "}"
  | Q.Halt -> head "halt" ^ "}"
  | Q.Resume -> head "resume" ^ "}"
  | Q.Correction { target; replacement } ->
    Printf.sprintf
      {|%s,"target":%d,"replacement":%s}|}
      (head "correction")
      target
      (match replacement with
       | None -> "null"
       | Some q -> "{" ^ quote_fields q ^ "}")
;;

exception Bad of string

let bad s = raise (Bad s)

(* Fields of an object, each exactly once and none unexpected. *)
let fields names l =
  let keys = List.map fst l in
  if List.sort compare keys <> List.sort compare names
  then bad ("expected fields " ^ String.concat "," names);
  fun k -> List.assoc k l
;;

let int = function
  | `Int n -> n
  | _ -> bad "expected an integer"
;;

let int_opt = function
  | `Null -> None
  | j -> Some (int j)
;;

let quote_names = [ "bid"; "ask"; "bid_size"; "ask_size"; "executable" ]

let quote f =
  let px k =
    match f k with
    | `String s ->
      (match Ibit_cost.price_of_string s with
       | Ok p -> p
       | Error e -> bad (Ibit_cost.price_error_name e))
    | _ -> bad (k ^ " is not a decimal string")
  in
  { Q.bid = px "bid"
  ; ask = px "ask"
  ; bid_size = int_opt (f "bid_size")
  ; ask_size = int_opt (f "ask_size")
  ; executable =
      (match f "executable" with
       | `Bool b -> b
       | _ -> bad "executable is not a boolean")
  }
;;

let of_line s =
  match Yojson.Safe.from_string s with
  | exception _ -> Error "not JSON"
  | `Assoc l ->
    (try
       let base = [ "seq"; "event_ms"; "event_ns"; "avail_ms"; "kind" ] in
       let kind, f =
         match List.assoc_opt "kind" l with
         | Some (`String "quote") ->
           let f = fields (base @ quote_names) l in
           Q.Quote (quote f), f
         | Some (`String "withdrawal") -> Q.Withdrawal, fields base l
         | Some (`String "halt") -> Q.Halt, fields base l
         | Some (`String "resume") -> Q.Resume, fields base l
         | Some (`String "correction") ->
           let f = fields (base @ [ "target"; "replacement" ]) l in
           ( Q.Correction
               { target = int (f "target")
               ; replacement =
                   (match f "replacement" with
                    | `Null -> None
                    | `Assoc r -> Some (quote (fields quote_names r))
                    | _ -> bad "bad replacement")
               }
           , f )
         | _ -> bad "unknown kind"
       in
       let event_ms = int (f "event_ms")
       and event_ns = int (f "event_ns") in
       (* Milliseconds are the exact time rounded up. *)
       if
         event_ns < 0
         || (event_ns / 1_000_000) + Bool.to_int (event_ns mod 1_000_000 > 0) <> event_ms
       then bad "event_ms is not event_ns rounded up";
       Ok
         ( { Q.seq = int (f "seq"); event_ms; avail_ms = int_opt (f "avail_ms"); kind }
         , event_ns )
     with
     | Bad e -> Error e)
  | _ -> Error "not an object"
;;

type day =
  { events : Q.event list
  ; event_ns : int list
  ; sha256 : string
  }

let time_ns d =
  let t = Hashtbl.create 4096 in
  List.iter2 (fun (e : Q.event) ns -> Hashtbl.replace t e.seq ns) d.events d.event_ns;
  Hashtbl.find t
;;

let of_bytes s =
  let rec go n acc = function
    | [] | [ "" ] ->
      let events, event_ns = List.split (List.rev acc) in
      Ok { events; event_ns; sha256 = Digestif.SHA256.(to_hex (digest_string s)) }
    | l :: rest ->
      (match of_line l with
       | Ok e -> go (n + 1) (e :: acc) rest
       | Error e -> Error (Printf.sprintf "line %d: %s" n e))
  in
  go 1 [] (String.split_on_char '\n' s)
;;

let of_events ?sha256 events =
  let event_ns = List.map (fun (e : Q.event) -> e.event_ms * 1_000_000) events in
  let hash () =
    let ctx =
      List.fold_left2
        (fun ctx e event_ns ->
           Digestif.SHA256.feed_string ctx (to_line ~event_ns e ^ "\n"))
        Digestif.SHA256.empty
        events
        event_ns
    in
    Digestif.SHA256.(to_hex (get ctx))
  in
  { events
  ; event_ns
  ; sha256 =
      (match sha256 with
       | Some s -> s
       | None -> hash ())
  }
;;
