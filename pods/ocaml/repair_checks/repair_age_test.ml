(* Item 3, quote age: the limit is exactly 2 s, in the judge itself. Pages, export and
   judging as an operator runs them, on worlds where every quote, or one, sits at the
   limit. *)

open Repair_kit
open Repair_path

let limit = 2_000_000_000
let m = Fx.build Fx.default

(* Done legs in all coverage cells of the judge's report, and how many were due. *)
let coverage ~age_ns =
  let t = make () in
  let ok name (code, _) =
    if code <> 0 then failwith (Printf.sprintf "%s: exit %d" name code)
  in
  ok "freeze" (seal (source_run m) ~out:t.freeze, []);
  write t.approval (approval (identity t));
  ok "plan" (plan t);
  respond t m ~age_ns;
  ok "normalize" (normalize t);
  sign t;
  ok "export" (export t);
  let _ = judge t in
  if field t [ "target"; "sessions_refused" ] <> `Int 0
  then failwith "a session was refused";
  Yojson.Safe.Util.(
    to_list (field t [ "coverage" ])
    |> List.map (fun c ->
      let i k = to_int (member k c) in
      ( (to_string (member "strategy" c), i "latency_ms")
      , (i "eligible_pairs", i "executed_pairs") )))
;;

let () =
  let full = List.for_all (fun (_, (due, got)) -> due > 0 && got = due) in
  let at = coverage ~age_ns:(fun _ _ -> limit) in
  check "every quote exactly 2 s old is used, in every cell" (at <> [] && full at);
  let over = coverage ~age_ns:(fun _ _ -> limit + 1) in
  (* The 500 ms entry reads the quote made for the 2 s one, half a second old. *)
  check
    "one nanosecond more and only the 500 ms entries are left"
    (List.for_all
       (fun ((_, lat), (due, got)) -> due > 0 && got = if lat = 500 then due else 0)
       over);
  (* One S event whose only quote near its entry is made at the decision itself or a
     nanosecond before; everything else is fresh. *)
  let day = List.nth Fx.sessions 40 in
  let decision = Fx.am_s day in
  let one extra d at =
    let after = at - decision in
    if d = day && (after = 500 || after = Ibit_quotes.primary_latency_ms)
    then (after * 1_000_000) + extra
    else 1_000_000
  in
  check "one entry at 2 s keeps every leg" (full (coverage ~age_ns:(one 0)));
  let lost =
    List.filter_map
      (fun ((_, lat), (due, got)) -> if got = due then None else Some (lat, due - got))
      (coverage ~age_ns:(one 1))
  in
  check
    "one entry a nanosecond older costs that event alone, at that latency alone"
    (lost <> []
     && List.for_all (fun (lat, n) -> lat = Ibit_quotes.primary_latency_ms && n = 1) lost
    );
  finish ()
;;
