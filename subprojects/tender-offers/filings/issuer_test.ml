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

let () =
  let seen = Hashtbl.create 24 in
  let counts = Array.make_matrix 4 3 0 in
  let unsafe = ref [] in
  let cases = In_channel.with_open_text "issuer.tsv" In_channel.input_lines in
  List.iter
    (fun line ->
       match String.split_on_char '\t' line with
       | [ id; security; listing; price; priority; text ] ->
         if id = "" || text = "" || Hashtbl.mem seen id then failwith line;
         Hashtbl.add seen id ();
         let expected = [ security; listing; price; priority ] in
         let readings = read Original [ "SC TO-I", text ] in
         let actual = List.map (fun f -> value (List.assoc f readings)) terms in
         List.iteri
           (fun i got ->
              let want = List.nth expected i in
              let k = if got = want then 0 else if got = "?" || got = "!" then 1 else 2 in
              counts.(i).(k) <- counts.(i).(k) + 1;
              if k <> 0
              then Printf.printf "%s %s: %s vs %s\n" id (name (List.nth terms i)) got want)
           actual;
         if
           (List.nth actual 3 = "yes" && priority <> "yes")
           || (candidate actual && not (candidate expected))
         then unsafe := id :: !unsafe
       | _ -> failwith line)
    cases;
  if Hashtbl.length seen <> 24 then failwith "expected 24 synthetic issuers";
  List.iteri
    (fun i f ->
       let c = counts.(i) in
       Printf.printf "%s exact=%d unresolved=%d wrong=%d\n" (name f) c.(0) c.(1) c.(2))
    terms;
  if !unsafe <> [] then failwith ("unsupported positives: " ^ String.concat ", " !unsafe)
;;
