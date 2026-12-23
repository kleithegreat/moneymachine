(* The ibit_handoff command under interruption: real child processes, killed with SIGKILL
   before each checkpoint, spill and output step in turn, then resumed. The outputs must be
   the bytes of an uninterrupted run. Also the refusals that keep runs apart. Synthetic
   hours only. *)

module G = Ibit_handoff_gen
module S = Ibit_source
module Cli = Ibit_handoff_cli

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let ( / ) = Filename.concat
let read p = In_channel.with_open_bin p In_channel.input_all
let write p s = Out_channel.with_open_bin p (fun oc -> output_string oc s)
let temp () = Filename.temp_dir "ibit_restart" ""

(* ---- Fixture: two June days with one session, as a tree and as tars ---- *)

let shape =
  { G.small with btc_trades = 60; quiet_trades = 3; other_trades = 4; book_ms = 60_000 }
;;

let first = Hl_flow_shock.days_of_civil 2026 6 15
let hours = G.hours ~first ~days:2
let root = temp ()

let () =
  let rec mk p =
    if not (Sys.file_exists p)
    then (
      mk (Filename.dirname p);
      Sys.mkdir p 0o755)
  in
  List.iter
    (fun h ->
       let p = root / S.canonical_path h in
       mk (Filename.dirname p);
       write p (G.text shape h))
    hours;
  write (root / "sessions.txt") "2026-06-15\n";
  write (root / "other_sessions.txt") "2026-06-16\n";
  write (root / "reuse.txt") "BTC\t1\t2\n";
  write (root / "documented.txt") "7\t2026-06-15T14:00:00.000Z\n"
;;

let tar_dir = temp ()

let tars =
  Ibit_archive_synth.write
    ~part_bytes:60_000
    ~dir:tar_dir
    ~coin:"BTC"
    ~hours
    (G.text shape)
;;

let tree = [ "--root"; root ]
let archive = List.concat_map (fun parts -> [ "--tar"; String.concat "," parts ]) tars

let common out =
  [ "--sessions"
  ; root / "sessions.txt"
  ; "--out"
  ; out
  ; "--rev"
  ; "0123456789abcdef0123456789abcdef01234567"
  ; "--target"
  ; ".#mmpods"
  ; "--license"
  ; "synthetic"
  ]
;;

(* ---- Runs in child processes ---- *)

type ending =
  | Exit of int
  | Killed

(* [kill_at n]: SIGKILL before the n-th step, 0 for never. *)
let spawn ?(kill_at = 0) args =
  flush_all ();
  match Unix.fork () with
  | 0 ->
    let null = Unix.openfile "/dev/null" [ O_WRONLY ] 0 in
    Unix.dup2 null Unix.stdout;
    Unix.dup2 null Unix.stderr;
    let n = ref 0 in
    let on_event _ =
      incr n;
      if !n = kill_at then Unix.kill (Unix.getpid ()) Sys.sigkill
    in
    let code =
      try Cli.run ~on_event (Array.of_list ("ibit_handoff" :: args)) with
      | _ -> 99
    in
    flush_all ();
    Unix._exit code
  | pid -> pid
;;

let wait pid =
  match snd (Unix.waitpid [] pid) with
  | Unix.WEXITED c -> Exit c
  | _ -> Killed
;;

let run ?kill_at args = wait (spawn ?kill_at args)
let files = [ "manifest.txt"; "report.json"; "source.json" ]

let outputs out =
  List.map
    (fun f ->
       ( f
       , try Some (read (out / f)) with
         | Sys_error _ -> None ))
    files
;;

(* Tiny spill runs, so that killing hits merges as well as saves. *)
let small_work work =
  [ "--work"; work; "--spill"; "40"; "--fan-in"; "3"; "--checkpoint-hours"; "7" ]
;;

let reference input =
  let out = temp () in
  let code = run (input @ common out) in
  code, outputs out
;;

let tree_code, tree_out = reference tree
let tar_code, tar_out = reference archive

let test_reference () =
  check
    "uninterrupted runs end in a HOLD with all outputs"
    (tree_code = Exit 3
     && tar_code = Exit 3
     && List.for_all (fun (_, s) -> s <> None) (tree_out @ tar_out));
  check
    "report and manifest are the same bytes from the tree and the tars"
    (List.assoc "report.json" tree_out = List.assoc "report.json" tar_out
     && List.assoc "manifest.txt" tree_out = List.assoc "manifest.txt" tar_out);
  let out = temp () in
  let work = temp () in
  check
    "with checkpoints the outputs do not change"
    (run (tree @ common out @ small_work work) = Exit 3 && outputs out = tree_out);
  check "and the work directory is empty again" (Sys.readdir work = [| "lock" |])
;;

(* Kill before step n, resume, and compare; every [stride]-th step, on four children at a
   time. *)
let test_kill name input want stride =
  let steps = ref 0 in
  let bad = ref [] in
  let twice = ref 0 in
  let one n =
    let out = temp () in
    let work = temp () in
    let args = input @ common out @ small_work work in
    n, out, args, spawn ~kill_at:n args
  in
  let finish (n, out, args, pid) =
    match wait pid with
    | Exit _ -> false
    | Killed ->
      incr steps;
      let clean = List.for_all (fun (_, s) -> s = None) (outputs out) in
      let ordered = clean || outputs out = want in
      (* Kill the resumed run too, a few steps in, then resume again. *)
      let again = run ~kill_at:(1 + (n mod 11)) (args @ [ "--resume" ]) in
      if again = Killed then incr twice;
      let final = if again = Killed then run (args @ [ "--resume" ]) else again in
      let ok =
        match final with
        | Exit 3 -> outputs out = want
        | Exit 2 when outputs out = want -> true (* killed after the outputs, finishing *)
        | Exit 2 ->
          (* killed inside the very first save: nothing to resume *)
          n <= 4 && run (args @ [ "--restart" ]) = Exit 3 && outputs out = want
        | _ -> false
      in
      if not (ordered && ok) then bad := n :: !bad;
      true
  in
  let rec go n =
    let batch = List.init 4 (fun i -> one (n + (i * stride))) in
    let alive = List.map finish batch in
    if List.for_all Fun.id alive then go (n + (4 * stride))
  in
  go 1;
  check
    (Printf.sprintf
       "%s: killed at %d steps, %d of them killed again on resuming: same bytes %s"
       name
       !steps
       !twice
       (String.concat "," (List.map string_of_int !bad)))
    (!bad = [] && !steps > 10 && !twice > 5)
;;

(* ---- Refusals ---- *)

(* A run killed halfway, for each refusal to start from. *)
let half ?(input = tree) () =
  let out = temp () in
  let work = temp () in
  let args = input @ common out @ small_work work in
  assert (run ~kill_at:60 args = Killed);
  out, work, args
;;

let replace flag value args =
  let rec go = function
    | f :: _ :: rest when f = flag -> f :: value :: rest
    | x :: rest -> x :: go rest
    | [] -> [ flag; value ]
  in
  go args
;;

let test_mixed () =
  let out, work, args = half () in
  let before = read (work / "checkpoint") in
  let resume args = run (args @ [ "--resume" ]) in
  check "without --resume or --restart an unfinished run is refused" (run args = Exit 2);
  List.iter
    (fun (flag, value) ->
       check
         (Printf.sprintf "resuming with another %s is refused" flag)
         (resume (replace flag value args) = Exit 2))
    [ "--lag-ms", "5"
    ; "--coin", "ETH"
    ; "--license", "other"
    ; "--rev", "1123456789abcdef0123456789abcdef01234567"
    ; "--target", ".#other"
    ; "--documented", root / "documented.txt"
    ; "--sessions", root / "other_sessions.txt"
    ; "--reuse", root / "reuse.txt"
    ; "--spill", "41"
    ; "--fan-in", "4"
    ; "--witness", "memory"
    ; "--leading-legs", "exclude"
    ; "--pool-step-ms", "5000"
    ];
  check
    "resuming on the tars a run that began on the tree is refused"
    (resume (archive @ common out @ small_work work) = Exit 2);
  check "none of these touched the checkpoint" (read (work / "checkpoint") = before);
  check
    "and the right command still finishes"
    (resume args = Exit 3 && outputs out = tree_out);
  check
    "after which there is nothing to resume, and the outputs stay"
    (resume args = Exit 2 && outputs out = tree_out)
;;

let test_inputs () =
  (* The first hour was consumed long before the kill. *)
  let consumed = root / "books/20260615/00.jsonl" in
  let whole = read consumed in
  let with_file p s f =
    let old = read p in
    write p s;
    Fun.protect ~finally:(fun () -> write p old) f
  in
  let out, _, args = half () in
  let resume () = run (args @ [ "--resume" ]) in
  with_file
    consumed
    (String.map (fun c -> if c = '1' then '2' else c) whole)
    (fun () ->
       check
         "a consumed file altered at equal size stops the resumed run"
         (resume () = Exit 1));
  with_file consumed (whole ^ "\n") (fun () ->
    check "a file of another size is another input" (resume () = Exit 2));
  check
    "with the file restored the run finishes"
    (resume () = Exit 3 && outputs out = tree_out);
  let out, work, args = half () in
  let spool = work / "spool" in
  let runs =
    List.filter
      (fun n -> Filename.check_suffix n ".run")
      (Array.to_list (Sys.readdir spool))
  in
  (* Every run the checkpoint names must be whole; others are leftovers and are swept. *)
  let victim =
    List.find_opt
      (fun n ->
         let name = n in
         let s = read (work / "checkpoint") in
         let rec has i =
           i + String.length name <= String.length s
           && (String.sub s i (String.length name) = name || has (i + 1))
         in
         has 0)
      runs
  in
  match victim with
  | None -> check "the checkpoint names spill files" false
  | Some n ->
    let s = read (spool / n) in
    write (spool / n) (String.sub s 0 (String.length s - 1));
    check "a damaged spill file is refused" (run (args @ [ "--resume" ]) = Exit 2);
    check
      "and --restart starts over, to the same bytes"
      (run (args @ [ "--restart" ]) = Exit 3 && outputs out = tree_out)
;;

let test_arguments () =
  let out = temp () in
  let refused l = run (l @ common out) = Exit 2 in
  check
    "contradictory or missing arguments are refused"
    (refused []
     && refused (tree @ archive)
     && refused (tree @ [ "--resume" ])
     && refused (tree @ [ "--sums"; root / "sessions.txt" ])
     && refused (tree @ [ "--work"; temp (); "--resume"; "--restart" ])
     && refused (tree @ [ "--work"; out ])
     && refused (tree @ [ "--spill"; "0" ])
     && refused (tree @ [ "--fan-in"; "1" ])
     && refused (tree @ [ "--checkpoint-hours"; "0" ])
     && refused (tree @ [ "--work"; temp (); "--resume" ]));
  let sums = temp () / "SHA256SUMS" in
  let line p =
    Digestif.SHA256.(to_hex (digest_string (read p))) ^ "  " ^ Filename.basename p ^ "\n"
  in
  let parts = List.concat tars in
  write sums (String.concat "" (List.map line parts));
  check
    "parts that match their published hashes run"
    (run (archive @ [ "--sums"; sums ] @ common out) = Exit 3);
  write sums (String.concat "" (List.map line (List.tl parts)));
  check
    "a part without a published hash is refused"
    (refused (archive @ [ "--sums"; sums ]))
;;

let () =
  test_reference ();
  test_kill "tree" tree tree_out 7;
  test_kill "tars" archive tar_out 19;
  test_mixed ();
  test_inputs ();
  test_arguments ();
  if !failures > 0
  then (
    Printf.printf "%d ibit_handoff_restart checks FAILED\n" !failures;
    exit 1)
  else print_endline "all ibit_handoff_restart checks passed"
;;
