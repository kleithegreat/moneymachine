(* The binding moves a fed state into Lean (see Machine.feed). A state used
   after the move raises; [finish] keeps its state readable and [finish_last]
   consumes it. Synthetic data only. *)
open Events_support

let consumed f =
  match f () with
  | _ -> false
  | exception Invalid_argument _ -> true
;;

let () =
  let first = get (M.start program (header ())) in
  let state, _ = M.feed first (chunk [ quote base; quote (at 1000) ]) in
  check "a fed state cannot be fed again" (consumed (fun () -> M.feed first (chunk [])));
  check "a fed state cannot be read" (consumed (fun () -> M.count first));
  check "a fed state cannot be finished" (consumed (fun () -> M.finish first));
  let count = M.count state in
  let rows, summary = M.finish state in
  check "finish keeps its state" (M.count state = count);
  let last_rows, last_summary = M.finish_last state in
  check "finish_last gives finish's rows" (last_rows = rows && last_summary = summary);
  check "finish_last consumes its state" (consumed (fun () -> M.snapshot state));
  check "a consumed state cannot be finished" (consumed (fun () -> M.finish_last state));
  Gc.full_major ();
  print_endline "machine move: ok"
;;
