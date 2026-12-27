open Tender_filings.Clauses

let terms = [ Security; Listing; Price; Odd_lots ]

let value = function
  | Found (v, _) -> v
  | Conflict _ -> "!"
  | Absent -> "?"
;;

let candidate = function
  | [ "common"; exchange; price; "yes" ] ->
    String.starts_with ~prefix:"listed:" exchange
    && String.starts_with ~prefix:"usd:" price
  | _ -> false
;;

let score path ~unresolved =
  let seen = Hashtbl.create 24 in
  let counts = Array.make_matrix 4 3 0 in
  let failures = ref [] in
  let cases = In_channel.with_open_text path In_channel.input_lines in
  let hits = ref 0
  and positives = ref 0 in
  print_endline path;
  List.iter
    (fun line ->
       match String.split_on_char '\t' line with
       | [ id; security; listing; price; priority; text ] ->
         if id = "" || text = "" || Hashtbl.mem seen id then failwith line;
         Hashtbl.add seen id ();
         let expected = [ security; listing; price; priority ] in
         let readings = read Original [ "SC TO-I", text ] in
         let actual = List.map (fun f -> value (List.assoc f readings)) terms in
         if candidate expected
         then (
           incr positives;
           if candidate actual then incr hits);
         List.iteri
           (fun i got ->
              let want = List.nth expected i in
              let k = if got = want then 0 else if got = "?" || got = "!" then 1 else 2 in
              counts.(i).(k) <- counts.(i).(k) + 1;
              let field = List.nth terms i in
              if k <> 0
              then (
                Printf.printf "%s %s: %s vs %s\n" id (name field) got want;
                if got <> "?" || not (List.mem (id, field) unresolved)
                then failures := (id ^ ":" ^ name field) :: !failures))
           actual;
         if candidate actual && not (candidate expected)
         then failures := (id ^ ":candidate") :: !failures
       | _ -> failwith line)
    cases;
  if Hashtbl.length seen <> 24 then failwith "expected 24 synthetic issuers";
  List.iteri
    (fun i f ->
       let c = counts.(i) in
       Printf.printf "%s exact=%d unresolved=%d wrong=%d\n" (name f) c.(0) c.(1) c.(2))
    terms;
  Printf.printf "complete candidates=%d/%d\n" !hits !positives;
  if !failures <> [] then failwith ("issuer regression: " ^ String.concat ", " !failures)
;;

let () =
  score "issuer.tsv" ~unresolved:[];
  (* Permit only known abstentions. Resolving one must agree with the original label. *)
  score
    "issuer_second.tsv"
    ~unresolved:
      [ "SYN04", Price
      ; "SYN04", Odd_lots
      ; "SYN13", Odd_lots
      ; "SYN15", Odd_lots
      ; "SYN16", Odd_lots
      ; "SYN18", Listing
      ; "SYN18", Odd_lots
      ; "SYN21", Odd_lots
      ]
;;
