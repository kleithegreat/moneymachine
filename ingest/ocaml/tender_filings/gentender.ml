(* gentender DIR [SEED] [ISSUERS] [FILLER]: an invented corpus for mmtender, with its answers in
   DIR/truth.tsv. FILLER adds that many unrelated index rows per quarter, to measure size. *)

let () =
  let arg i d = if Array.length Sys.argv > i then int_of_string Sys.argv.(i) else d in
  let dir = Sys.argv.(1) in
  let w, truth = Tender_world.population ~seed:(arg 2 1) ~issuers:(arg 3 300) in
  (* One unrelated row on every weekday, so that the calendar has no gap. *)
  let rec daily d acc =
    if d > "2026-10-30"
    then List.rev acc
    else
      daily
        (Clock.next_weekday d)
        (( "0000000042"
         , "UNRELATED CO"
         , "8-K"
         , d
         , "0000000042-" ^ String.sub d 2 2 ^ "-000001" )
         :: acc)
  in
  let filler = arg 4 0 in
  let extra =
    List.concat_map
      (fun q ->
         let d = Printf.sprintf "%d-%02d-15" (2016 + (q / 4)) ((q mod 4 * 3) + 1) in
         let d = if Clock.is_weekday d then d else Clock.next_weekday d in
         List.init filler (fun i ->
           ( Printf.sprintf "%010d" (1000000 + (i mod 400000))
           , Printf.sprintf "UNRELATED FILER NUMBER %d" i
           , (match i mod 5 with
              | 0 -> "10-Q"
              | 1 -> "8-K"
              | 2 -> "N-CSR"
              | _ -> "4")
           , d
           , Printf.sprintf "%010d-%s-%06d" (q + 1) (String.sub d 2 2) (i mod 1000000) )))
      (List.init (if filler = 0 then 0 else 43) Fun.id)
  in
  Tender_world.write ~dir { w with rows = (daily "2014-10-01" [] @ w.rows) @ extra };
  Out_channel.with_open_bin (Filename.concat dir "truth.tsv") (fun oc ->
    output_string oc "event_id\tgroup\texpiry\taccept_rate\tcancelled\n";
    List.iter
      (fun (t : Tender_world.truth) ->
         Printf.fprintf
           oc
           "%s\t%s\t%s\t%s\t%b\n"
           t.event
           t.kind
           t.expiry
           (Option.value ~default:"?" t.rate)
           t.cancelled)
      truth)
;;
