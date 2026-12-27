(* Attacks on the interrupted source run: many kills in a row at random steps, a damaged,
   rolled-back or transplanted checkpoint, exchanged spill files, and inputs edited while
   the run is down. A resumed run must give the bytes of an uninterrupted one or refuse.
   Synthetic hours only; see wiki/systems/red-team-w23.md. *)

module G = Ibit_handoff_gen
module S = Ibit_source
module Cli = Ibit_handoff_cli
module Ck = Ibit_checkpoint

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
let temp () = Filename.temp_dir "rt_restart" ""

(* ---- Fixture: two days with one session, and faults for the run to carry ---- *)

let shape seed =
  { G.small with
    seed
  ; btc_trades = 60
  ; quiet_trades = 3
  ; other_trades = 4
  ; book_ms = 60_000
  }
;;

let hours = G.hours ~first:(Hl_flow_shock.days_of_civil 2026 6 15) ~days:2

let tree seed =
  let root = temp () in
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
       write p (G.text (shape seed) h))
    hours;
  write (root / "sessions.txt") "2026-06-15\n";
  root
;;

let args root out work =
  [ "--root"
  ; root
  ; "--sessions"
  ; root / "sessions.txt"
  ; "--out"
  ; out
  ; "--rev"
  ; String.make 40 'a'
  ; "--target"
  ; ".#mmpods"
  ; "--license"
  ; "synthetic"
  ; "--spill"
  ; "40"
  ; "--fan-in"
  ; "3"
  ]
  @
  match work with
  | None -> []
  | Some w -> [ "--work"; w; "--checkpoint-hours"; "5" ]
;;

type ending =
  | Exit of int
  | Killed

(* SIGKILL before the n-th file-system step, 0 for never. *)
let run ?(kill_at = 0) args =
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
    Unix._exit
      (try Cli.run ~on_event (Array.of_list ("ibit_handoff" :: args)) with
       | _ -> 99)
  | pid ->
    (match snd (Unix.waitpid [] pid) with
     | Unix.WEXITED c -> Exit c
     | _ -> Killed)
;;

let outputs out =
  List.map
    (fun f ->
       try Some (read (out / f)) with
       | Sys_error _ -> None)
    [ "manifest.txt"; "report.json"; "source.json" ]
;;

let nothing = [ None; None; None ]

let fresh root =
  let out = temp () in
  let code = run (args root out None) in
  code, outputs out
;;

let copy a b =
  Array.iter (fun n -> if n <> "spool" then write (b / n) (read (a / n))) (Sys.readdir a);
  Sys.mkdir (b / "spool") 0o700;
  Array.iter
    (fun n -> write (b / "spool" / n) (read (a / "spool" / n)))
    (Sys.readdir (a / "spool"))
;;

(* ---- Many kills in a row ---- *)

let chains r =
  let kills = ref 0
  and longest = ref 0
  and bad = ref 0
  and early = ref 0 in
  for seed = 1 to 2 do
    let root = tree seed in
    let want = fresh root in
    for _ = 1 to 4 do
      let out = temp ()
      and work = temp () in
      let a = args root out (Some work) in
      (* The first save must land, or there is nothing to resume. *)
      let rec go n first =
        let kill_at = (if first then 8 else 0) + 1 + Random.State.int r 120 in
        match run ~kill_at (if first then a else a @ [ "--resume" ]) with
        | Killed when n < 60 ->
          incr kills;
          (* Killed inside publication: source.json, then manifest.txt, then
             report.json. *)
          if
            not
              (match outputs out, snd want with
               | [ m; r; s ], [ m'; r'; s' ] ->
                 (s = None || s = s')
                 && (m = None || (m = m' && s <> None))
                 && (r = None || (r = r' && m <> None))
               | _ -> false)
          then incr early;
          go (n + 1) false
        | Exit 3 -> n, outputs out = snd want
        | Exit 2 ->
          (* Killed while clearing up after complete outputs. *)
          n, outputs out = snd want
        | _ -> n, false
      in
      let n, same = go 0 true in
      longest := max !longest n;
      if not same then incr bad
    done
  done;
  check
    (Printf.sprintf
       "8 runs killed %d times in all, up to %d times each, end in the same bytes"
       !kills
       !longest)
    (!bad = 0 && !kills > 12);
  check "none left outputs that are wrong or out of publication order" (!early = 0)
;;

(* ---- A checkpoint that is not the one the run left ---- *)

let binding work =
  (* What the checkpoint says it belongs to, through the refusal of an empty binding. *)
  match Ck.resume ~dir:work [] with
  | Error (Ck.Mixed l) -> List.map (fun (n, was, _) -> n, was) l
  | _ -> failwith "no checkpoint"
;;

let stopped root kill_at =
  let out = temp ()
  and work = temp () in
  match run ~kill_at (args root out (Some work)) with
  | Killed -> out, work
  | Exit _ -> failwith "the run ended before the kill"
;;

let damage r root =
  let _, work = stopped root 60 in
  let b = binding work in
  let path = work / "checkpoint" in
  let whole = read path in
  let opened () =
    match Ck.resume ~dir:work b with
    | Ok (t, _) ->
      Ck.close t;
      true
    | Error _ -> false
  in
  check "the untouched checkpoint opens" (opened ());
  let n = String.length whole in
  let let_in = ref 0 in
  let tries = 600 in
  for i = 1 to tries do
    (* Every byte of the head, then anywhere. *)
    let at = if i <= 200 then i - 1 else Random.State.int r n in
    let b = Bytes.of_string whole in
    Bytes.set b at (Char.chr (Char.code whole.[at] lxor (1 lsl Random.State.int r 8)));
    write path (Bytes.to_string b);
    if opened () then incr let_in;
    write path (String.sub whole 0 (Random.State.int r n));
    if opened () then incr let_in
  done;
  check
    (Printf.sprintf
       "%d flipped bits and %d cuts of the checkpoint are all refused"
       tries
       tries)
    (!let_in = 0)
;;

let safe root want out work =
  match run (args root out (Some work) @ [ "--resume" ]) with
  | Exit 3 -> outputs out = want, "same bytes"
  | Exit (1 | 2) -> outputs out = nothing, "refused"
  | _ -> false, "died"
;;

let rolled_back root want =
  let _, old = stopped root 60 in
  let keep = temp () in
  copy old keep;
  let results =
    List.map
      (fun kill_at ->
         let work = temp () in
         copy keep work;
         let out = temp () in
         let again = run ~kill_at (args root out (Some work) @ [ "--resume" ]) in
         write (work / "checkpoint") (read (keep / "checkpoint"));
         again = Killed, safe root want out work)
      [ 10; 40; 80; 120 ]
  in
  check
    ("an older checkpoint over newer spill files: "
     ^ String.concat ", " (List.map (fun (_, (_, how)) -> how) results))
    (List.exists fst results && List.for_all (fun (_, (ok, _)) -> ok) results)
;;

let exchanged root want =
  let out, work = stopped root 90 in
  let spool = work / "spool" in
  let runs =
    List.filter
      (fun n -> Filename.check_suffix n ".run")
      (Array.to_list (Sys.readdir spool))
    |> List.sort compare
  in
  match runs with
  | a :: b :: _ ->
    let ta = read (spool / a)
    and tb = read (spool / b) in
    write (spool / a) tb;
    write (spool / b) ta;
    let ok, how = safe root want out work in
    check ("two spill files with their contents exchanged: " ^ how) (ta <> tb && ok)
  | _ -> check "two spill files to exchange" false
;;

let transplanted root =
  (* The checkpoint of one archive in the directory of a run over another. *)
  let other = tree 9 in
  let _, work = stopped other 60 in
  let out = temp () in
  check
    "another archive's checkpoint is refused"
    (run (args root out (Some work) @ [ "--resume" ]) = Exit 2 && outputs out = nothing)
;;

(* ---- Inputs edited while the run is down ---- *)

(* Two digits exchanged inside a price or size: the same length, still valid JSON. *)
let nudge text =
  let key = {|"sz":"|} in
  let k = String.length key in
  let rec at i =
    if i + k + 3 > String.length text
    then None
    else if String.sub text i k = key && text.[i + k] >= '1' && text.[i + k] <= '8'
    then Some (i + k)
    else at (i + 1)
  in
  Option.map
    (fun i ->
       let b = Bytes.of_string text in
       Bytes.set b i (Char.chr (Char.code text.[i] + 1));
       Bytes.to_string b)
    (at 0)
;;

let edited root want =
  let mixed = ref []
  and refused = ref 0
  and whole = ref 0 in
  List.iter
    (fun (kill_at, hour) ->
       let path =
         root
         / S.canonical_path (List.nth hours (Stdlib.( / ) (hour * List.length hours) 10))
       in
       let before = read path in
       match nudge before with
       | None -> ()
       | Some after ->
         let out, work = stopped root kill_at in
         write path after;
         let edited_want = snd (fresh root) in
         (match run (args root out (Some work) @ [ "--resume" ]) with
          | Exit (1 | 2) when outputs out = nothing -> incr refused
          | Exit 3 when outputs out = edited_want && edited_want <> want -> incr whole
          | _ -> mixed := (kill_at, hour) :: !mixed);
         write path before)
    (List.concat_map
       (fun k -> List.map (fun h -> k, h) [ 0; 2; 4; 6; 8; 9 ])
       [ 20; 70; 130 ]);
  check
    (Printf.sprintf
       "a file edited at equal size while down: %d refused, %d read as an uninterrupted \
        run on the edited tree would"
       !refused
       !whole)
    (!mixed = [] && !refused > 0 && !whole > 0)
;;

let () =
  let r = Random.State.make [| 23; 16 |] in
  chains r;
  let root = tree 1 in
  let want = snd (fresh root) in
  damage r root;
  rolled_back root want;
  exchanged root want;
  transplanted root;
  edited root want;
  if !failures > 0 then exit 1
;;
