(* bench13f: time and heap of the mm13f pipeline (pipeline13f.mli) on a synthetic 13F input. Not part of the default
   checks. Synthetic only; no network.

   bench13f [generator options as gen13f] [--no-splits]
     generates the input in process, a filing group at a time, so no extract is materialized on disk or in memory;
   bench13f --dir DIR [--no-splits]
     reads DIR/submissions.tsv, DIR/holdings.tsv and DIR/splits.tsv, as mm13f would.

   Prints one JSON object: input and output line counts, seconds per phase, the OCaml heap after loading
   submissions and at its peak, the process's peak resident set (Linux), GC counts, and SHA-256 of the three outputs
   (equal to sha256sum of mm13f's output files for the same input). *)

let peak_rss_kb () =
  match In_channel.with_open_text "/proc/self/status" In_channel.input_all with
  | exception Sys_error _ -> None
  | s ->
    List.find_map
      (fun l ->
         if String.starts_with ~prefix:"VmHWM:" l
         then
           Scanf.sscanf_opt (String.sub l 6 (String.length l - 6)) " %d kB" (fun n -> n)
         else None)
      (String.split_on_char '\n' s)
;;

let mib words = float_of_int (words * (Sys.word_size / 8)) /. 1048576.

type digest_sink =
  { mutable ctx : Digestif.SHA256.ctx
  ; mutable bytes : int
  ; mutable lines : int
  }

let digest_sink () = { ctx = Digestif.SHA256.empty; bytes = 0; lines = 0 }

let feed d s =
  d.ctx <- Digestif.SHA256.feed_string d.ctx s;
  d.bytes <- d.bytes + String.length s;
  if s = "\n" then d.lines <- d.lines + 1
;;

let () =
  let c = ref Synth13f.default
  and dir = ref ""
  and no_splits = ref false in
  let int f = Arg.Int (fun n -> c := f !c n) in
  Arg.parse
    [ "--dir", Arg.Set_string dir, "read an extract from DIR instead of generating one"
    ; "--no-splits", Arg.Set no_splits, "run without a split calendar"
    ; "--seed", int (fun c n -> { c with seed = n }), "seed"
    ; "--managers", int (fun c n -> { c with managers = n }), "filers"
    ; "--quarters", int (fun c n -> { c with quarters = n }), "report periods (<= 70)"
    ; ( "--mean-rows"
      , int (fun c n -> { c with mean_rows = n })
      , "mean rows per holdings report" )
    ; "--max-rows", int (fun c n -> { c with max_rows = n }), "rows cap per filing"
    ; "--cusips", int (fun c n -> { c with cusips = n }), "CUSIP universe size"
    ; ( "--clean"
      , Arg.Unit (fun () -> c := { !c with anomalies = false })
      , "no planted anomalies" )
    ; ( "--amendment-overflow"
      , Arg.Unit (fun () -> c := { !c with amendment_overflow = true })
      , "some amendment numbers too long for an int, or zero-padded" )
    ]
    (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
    "bench13f [--dir DIR | generator options] [--no-splits]";
  let input_lines = ref 0 in
  let counted src () =
    match src () with
    | Some _ as l ->
      incr input_lines;
      l
    | None -> None
  in
  let channels = ref [] in
  let file name =
    let ic = In_channel.open_text (Filename.concat !dir name) in
    channels := ic :: !channels;
    Thirteenf.source_of_channel ic
  in
  let submissions, holdings, splits =
    if !dir <> ""
    then
      ( file "submissions.tsv"
      , file "holdings.tsv"
      , if !no_splits || not (Sys.file_exists (Filename.concat !dir "splits.tsv"))
        then None
        else Some (file "splits.tsv") )
    else (
      let split_src () =
        let ls = ref (Synth13f.split_header :: Synth13f.split_lines !c) in
        fun () ->
          match !ls with
          | [] -> None
          | l :: tl ->
            ls := tl;
            Some l
      in
      ( Synth13f.submission_source !c
      , Synth13f.holding_source !c
      , if !no_splits then None else Some (split_src ()) ))
  in
  let h = digest_sink ()
  and x = digest_sink ()
  and s = digest_sink () in
  let clock = Unix.gettimeofday in
  let t0 = clock () in
  let marks = ref [] in
  let after p =
    let st = Gc.quick_stat () in
    marks
    := ( (match p with
          | Pipeline13f.Submissions_loaded -> "submissions"
          | Pipeline13f.Splits_loaded -> "splits")
       , clock ()
       , st.heap_words
       , !input_lines )
       :: !marks
  in
  let refused =
    match
      Pipeline13f.run
        ~after
        ?splits
        ~submissions:(counted submissions)
        ~holdings:(counted holdings)
        { holdings = feed h; exclusions = feed x; summary = feed s }
    with
    | () -> None
    | exception Thirteenf.Fatal m -> Some m
  in
  let t1 = clock () in
  List.iter close_in !channels;
  let st = Gc.quick_stat () in
  let marks = List.rev !marks in
  let time_of name =
    match List.find_opt (fun (n, _, _, _) -> n = name) marks with
    | Some (_, t, _, _) -> t
    | None -> t1
  in
  let t_sub = time_of "submissions"
  and t_split = time_of "splits" in
  let sub_lines, sub_heap =
    match List.find_opt (fun (n, _, _, _) -> n = "submissions") marks with
    | Some (_, _, w, l) -> l, mib w
    | None -> 0, 0.
  in
  let holding_lines = !input_lines - sub_lines in
  let hex d = Digestif.SHA256.(to_hex (get d.ctx)) in
  let f x = `Float (Float.round (x *. 1000.) /. 1000.) in
  let json =
    `Assoc
      [ ( "input"
        , if !dir <> ""
          then `Assoc [ "dir", `String !dir ]
          else
            `Assoc
              [ "seed", `Int !c.seed
              ; "managers", `Int !c.managers
              ; "quarters", `Int !c.quarters
              ; "mean_rows", `Int !c.mean_rows
              ; "max_rows", `Int !c.max_rows
              ; "cusips", `Int !c.cusips
              ; "anomalies", `Bool !c.anomalies
              ; "amendment_overflow", `Bool !c.amendment_overflow
              ] )
      ; ( "refused"
        , match refused with
          | None -> `Null
          | Some m -> `String m )
      ; "lines_read", `Int !input_lines
      ; "holdings_out_lines", `Int h.lines
      ; "exclusion_lines", `Int x.lines
      ; ( "seconds"
        , `Assoc
            [ "submissions", f (t_sub -. t0)
            ; "splits", f (t_split -. t_sub)
            ; "holdings", f (t1 -. t_split)
            ; "total", f (t1 -. t0)
            ] )
      ; ( "holding_lines_per_second"
        , if t1 > t_split
          then `Int (int_of_float (float_of_int holding_lines /. (t1 -. t_split)))
          else `Null )
      ; "heap_mib_after_submissions", f sub_heap
      ; "heap_mib_peak", f (mib st.top_heap_words)
      ; ( "peak_rss_mib"
        , match peak_rss_kb () with
          | Some k -> f (float_of_int k /. 1024.)
          | None -> `Null )
      ; "minor_collections", `Int st.minor_collections
      ; "major_collections", `Int st.major_collections
      ; ( "sha256"
        , `Assoc
            [ "holdings", `String (hex h)
            ; "exclusions", `String (hex x)
            ; "summary", `String (hex s)
            ] )
      ; "output_bytes", `Int (h.bytes + x.bytes + s.bytes)
      ]
  in
  print_endline (Yojson.Safe.pretty_to_string json);
  if refused <> None then exit 2
;;
