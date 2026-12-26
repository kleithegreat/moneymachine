(* ibit_market: the synthetic exchange market on disk or straight through Ibit_handoff.
     ibit_market write --root DIR [--from YYYYMMDD] [--to YYYYMMDD]
     ibit_market handoff [--json PATH] [--manifest PATH] [--from ..] [--to ..] [--fault F]
   Synthetic only: no output is evidence about any market. *)

module Mk = Ibit_market
module H = Hl_flow_shock
module R = Ibit_replay
module Hd = Ibit_handoff

let usage =
  "ibit_market (write --root DIR | handoff [--json PATH] [--manifest PATH]) [--from \
   YYYYMMDD] [--to YYYYMMDD] [--sparse] [--seed N] [--fast-gap S] [--fault \
   missing|swapped|protected|conflict|truncated]"
;;

let fail m =
  prerr_endline ("ibit_market: " ^ m);
  exit 2
;;

let write_file p s =
  Out_channel.with_open_bin p (fun oc -> Out_channel.output_string oc s)
;;

let rec mkdir_p d =
  if not (Sys.file_exists d)
  then (
    mkdir_p (Filename.dirname d);
    Sys.mkdir d 0o755)
;;

let peak_rss () =
  try
    In_channel.with_open_text "/proc/self/status" In_channel.input_all
    |> String.split_on_char '\n'
    |> List.find (String.starts_with ~prefix:"VmHWM:")
  with
  | _ -> "VmHWM: unavailable"
;;

let () =
  let cmd = if Array.length Sys.argv > 1 then Sys.argv.(1) else "" in
  let root = ref ""
  and json = ref ""
  and manifest = ref ""
  and first = ref "20260403"
  and last = ref "20261031"
  and sparse = ref false
  and seed = ref Mk.default.seed
  and gap = ref Mk.default.book_gap_fast_s
  and fault = ref "" in
  (try
     Arg.parse_argv
       ~current:(ref 1)
       Sys.argv
       [ "--root", Arg.Set_string root, "DIR to write fills/ and books/ under"
       ; "--json", Arg.Set_string json, "PATH for the handoff report"
       ; "--manifest", Arg.Set_string manifest, "PATH for the handoff manifest"
       ; "--from", Arg.Set_string first, "YYYYMMDD first UTC date"
       ; "--to", Arg.Set_string last, "YYYYMMDD last UTC date"
       ; "--sparse", Arg.Set sparse, " three metaorders a session"
       ; "--seed", Arg.Set_int seed, "N market seed"
       ; "--fast-gap", Arg.Set_float gap, "S fast-era book spacing"
       ; "--fault", Arg.Set_string fault, "NAME one altered archive fact"
       ]
       (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
       usage
   with
   | Arg.Bad m -> fail m
   | Arg.Help m ->
     print_string m;
     exit 0);
  let date s =
    match H.days_of_date s with
    | Some d -> d
    | None -> fail ("bad date " ^ s)
  in
  let p =
    { (if !sparse then Mk.sparse else Mk.default) with
      seed = !seed
    ; book_gap_fast_s = !gap
    }
  in
  let src = Mk.between (date !first) (date !last) (Mk.archive p) in
  let day = H.days_of_civil 2026 6 10 in
  let file kind = { R.kind; date = day; hour = 15 } in
  let src =
    match !fault with
    | "" -> src
    | "missing" -> Mk.with_fault (Mk.Missing_file (file R.Books)) src
    | "swapped" -> Mk.with_fault (Mk.Swapped_sides day) src
    | "protected" -> Mk.with_fault (Mk.Protected_fill (file R.Fills)) src
    | "conflict" -> Mk.with_fault (Mk.Conflicting_copy (file R.Fills)) src
    | "truncated" -> Mk.with_fault (Mk.Truncated_line (file R.Fills)) src
    | f -> fail ("unknown fault " ^ f)
  in
  let started = Unix.gettimeofday () in
  match cmd with
  | "write" ->
    if !root = "" then fail usage;
    List.iter
      (fun (f : R.file) ->
         let path = Filename.concat !root (Hd.canonical_path f) in
         mkdir_p (Filename.dirname path);
         write_file path (src.read f))
      src.files;
    write_file
      (Filename.concat !root "sessions.txt")
      (String.concat
         ""
         (List.map
            (fun d ->
               let y, m, dd = H.civil_of_days d in
               Printf.sprintf "%04d-%02d-%02d\n" y m dd)
            Mk.candidates));
    Printf.printf
      "%d files, %.1f s\n"
      (List.length src.files)
      (Unix.gettimeofday () -. started)
  | "handoff" ->
    let options =
      { Hd.coin = "BTC"
      ; lag_ms = 0
      ; documented = []
      ; reuse = []
      ; candidates = Mk.candidates
      ; code =
          { Ibit_manifest.rev = String.make 40 '0'; target = ".#mmpods"; dirty = false }
      ; license = "synthetic-market"
      }
    in
    (match Hd.run options src with
     | Error e ->
       prerr_endline (Hd.error_name e);
       exit 1
     | Ok o ->
       if !json <> "" then write_file !json (Yojson.Safe.pretty_to_string o.report ^ "\n");
       (match o.manifest with
        | Some m when !manifest <> "" -> write_file !manifest (Ibit_manifest.render m)
        | _ -> ());
       Printf.printf "%.1f s, peak %s\n" (Unix.gettimeofday () -. started) (peak_rss ());
       (match o.stage with
        | Hd.Ready_for_target_join -> print_endline "ready_for_target_join"
        | Hd.Hold hs ->
          List.iter
            (fun h -> Printf.printf "hold %s: %s\n" (Hd.hold_name h) (Hd.hold_detail h))
            hs;
          exit 3))
  | _ -> fail usage
;;
