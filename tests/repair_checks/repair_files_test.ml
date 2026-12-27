(* Files that ibit_handoff does not own must survive it: strangers in --work and --out,
   the same directory under two names, links out of a directory, and a second run beside a
   first. A refused command leaves every byte where it was. Synthetic input only. *)

open Repair_kit

let exe = Sys.argv.(1)
let day = date 2026 6 15
let days = [ day; day + 1 ]
let input = store Plain days (fun _ -> [])
let sessions = sessions [ day ]
let args ?(input = input) out = input @ identity ~sessions ~out

(* Finished outputs of an earlier run, as they would lie in a used --out. *)
let used_out () =
  let out = temp () in
  let r = run exe (args out) in
  if r.code <> 3 then failwith r.err;
  out
;;

(* Refused, with nothing under [dirs] changed; a lock file may be new. *)
let refused name dirs args =
  let snap () =
    List.map
      (fun d ->
         List.filter (fun (p, _) -> not (String.ends_with ~suffix:"lock" p)) (snapshot d))
      dirs
  in
  let before = snap () in
  let r = run exe args in
  let after = snap () in
  let show (p, s) =
    Printf.printf
      " %s: %s\n"
      p
      (String.escaped (String.sub s 0 (min 40 (String.length s))))
  in
  if r.code <> 2 then Printf.printf "     exit %d %s\n" r.code (String.trim r.err);
  if before <> after
  then
    List.iter2
      (fun b a ->
         List.iter
           (fun x ->
              if not (List.mem x a)
              then (
                print_string "     lost";
                show x))
           b)
      before
      after;
  check (name ^ ": refused") (r.code = 2);
  check (name ^ ": nothing was touched") (before = after)
;;

(* Refused or finished, every file that was there is still there with its bytes. *)
let survives name dirs args =
  let before = List.map snapshot dirs in
  let r = run exe args in
  let after = List.map snapshot dirs in
  check
    name
    ((r.code = 2 || r.code = 3)
     && List.for_all2 (fun b a -> List.for_all (fun x -> List.mem x a) b) before after)
;;

(* ---- The reported cases ---- *)

let foreign_spool ?(name = "unrelated.run") under =
  let d = temp () in
  Sys.mkdir (d // under) 0o755;
  write (d // under // name) "mine\n";
  d
;;

let reported () =
  let out = used_out ()
  and work = foreign_spool "spool" in
  refused
    "--restart over a spool with a stranger and no checkpoint"
    [ work; out ]
    (args out @ [ "--work"; work; "--restart" ]);
  let out = foreign_spool "spool" in
  survives "no --work: a stranger in the output's spool survives" [ out ] (args out);
  let out = used_out ()
  and work = temp () in
  write (work // "notes.txt") "mine\n";
  refused
    "a new run in a --work that is not empty"
    [ work; out ]
    (args out @ [ "--work"; work ])
;;

(* ---- Near them ---- *)

let strangers () =
  let work_with f =
    let out = used_out ()
    and work = temp () in
    f work;
    out, work
  in
  List.iter
    (fun (name, f) ->
       let out, work = work_with f in
       refused name [ work; out ] (args out @ [ "--work"; work; "--restart" ]))
    [ ( "--restart over a file called checkpoint that is not one"
      , fun w -> write (w // "checkpoint") "my own checkpoint\n" )
    ; ( "--restart over a file called checkpoint.tmp alone"
      , fun w -> write (w // "checkpoint.tmp") "my own draft\n" )
    ; ("--restart over a plain file", fun w -> write (w // "notes.txt") "mine\n")
    ];
  (* A real checkpoint, then a stranger beside its runs. *)
  let interrupted () =
    let out = temp ()
    and work = temp () in
    let r = temp () in
    (* A file of the second day that cannot be read as an hour stops the run after its
       first save. *)
    let input =
      store Plain days (fun h ->
        if h = { Ibit_replay.kind = Fills; date = day + 1; hour = 3 }
        then
          [ block
              ~k:((day * day_ms) + 5)
              ~e:((day * day_ms) + 1)
              [ trade ((day * day_ms) + 1) 5 ]
          ]
        else [])
    in
    ignore r;
    let a = args ~input out @ [ "--work"; work; "--checkpoint-hours"; "2" ] in
    let r = run exe a in
    if not (r.code = 1 && Sys.file_exists (work // "checkpoint")) then failwith r.err;
    out, work, a
  in
  List.iter
    (fun (name, f) ->
       let out, work, a = interrupted () in
       f work;
       refused name [ work; out ] (a @ [ "--restart" ]))
    [ ( "--restart over a checkpoint with a stranger in its spool"
      , fun w -> write (w // "spool" // "unrelated.run") "mine\n" )
    ; ( "--restart over a checkpoint with a stranger beside it"
      , fun w -> write (w // "notes.txt") "mine\n" )
    ];
  let _, work, a = interrupted () in
  let r = run exe (a @ [ "--restart" ]) in
  check
    "--restart over its own interrupted run still starts again"
    (r.code = 1 && Sys.file_exists (work // "checkpoint"));
  let out, work, a = interrupted () in
  write (work // "spool" // "unrelated.run") "mine\n";
  let r = run exe (a @ [ "--resume" ]) in
  ignore out;
  if r.code <> 1 then Printf.printf "     resume: exit %d %s\n" r.code r.err;
  check
    "--resume never deletes a stranger in its spool"
    (read_opt (work // "spool" // "unrelated.run") = Some "mine\n")
;;

let outputs_not_ours () =
  (* A report that this command did not write. *)
  let out = temp () in
  write (out // "report.json") "{\"my\": \"analysis\"}\n";
  refused "an --out whose report.json is someone else's" [ out ] (args out);
  let out = temp () in
  write (out // "notes.txt") "mine\n";
  let r = run exe (args out) in
  check
    "a stranger beside the outputs survives, whether or not the run is refused"
    ((r.code = 3 || r.code = 2) && read_opt (out // "notes.txt") = Some "mine\n");
  let out = used_out () in
  let r = run exe (args out) in
  check "an --out used before can be used again" (r.code = 3)
;;

let bad_inputs () =
  (* Refused for another reason: finished outputs stay. *)
  List.iter
    (fun (name, a) ->
       let out = used_out () in
       refused name [ out ] (a out))
    [ ( "an input directory that does not exist"
      , fun out -> args ~input:[ "--root"; "/nonexistent/tree" ] out )
    ; ( "a tar that does not exist"
      , fun out -> args ~input:[ "--tar"; "/nonexistent/part" ] out )
    ; ( "--resume with nothing to resume"
      , fun out -> args out @ [ "--work"; temp (); "--resume" ] )
    ; ("a dirty tree", fun out -> args out @ [ "--dirty" ])
    ; ("a dirty tree with --work", fun out -> args out @ [ "--work"; temp (); "--dirty" ])
    ]
;;

(* ---- One directory under two names ---- *)

let aliases () =
  let linked p =
    let l = temp () // "link" in
    Unix.symlink p l;
    l
  in
  List.iter
    (fun (name, work_of) ->
       let out = used_out () in
       refused name [ out ] (args out @ [ "--work"; work_of out ]);
       refused
         (name ^ ", --restart")
         [ out ]
         (args out @ [ "--work"; work_of out; "--restart" ]))
    [ ("--work is --out with a slash", fun out -> out ^ "/")
    ; ( "--work is --out through its parent"
      , fun out -> out // ".." // Filename.basename out )
    ; "--work is a link to --out", linked
    ];
  let work = temp () in
  Sys.mkdir (work // "out") 0o755;
  refused "--out inside --work" [ work ] (args (work // "out") @ [ "--work"; work ]);
  let root = List.nth input 1 in
  let r = run exe (args root) in
  let left =
    List.filter (fun n -> n <> "fills" && n <> "books") (Array.to_list (Sys.readdir root))
  in
  if r.code <> 2 || left <> []
  then Printf.printf "     exit %d, left %s\n" r.code (String.concat " " left);
  check "--out is the input tree: refused, nothing written" (r.code = 2 && left = []);
  (* An input named like an output. *)
  let out = temp () in
  let p = out // "report.json" in
  write p (read sessions);
  let r = run exe (input @ identity ~sessions:p ~out) in
  check
    "an input that an output would replace: refused, unchanged"
    (r.code = 2 && read p = read sessions)
;;

let links () =
  let elsewhere () =
    let d = temp () in
    write (d // "a.run") "mine\n";
    d
  in
  let theirs = elsewhere () in
  let out = temp () in
  Unix.symlink theirs (out // "spool");
  survives
    "--out's spool is a link elsewhere: link and target survive"
    [ theirs; out ]
    (args out);
  let work = temp () in
  Unix.symlink theirs (work // "spool");
  refused
    "--work's spool is a link elsewhere, --restart"
    [ theirs; work ]
    (args (temp ()) @ [ "--work"; work; "--restart" ]);
  (* An output name that is a link: neither the link nor its target is ours. *)
  let mine = theirs // "mine.json" in
  write mine "{}\n";
  List.iter
    (fun n ->
       let out = temp () in
       Unix.symlink mine (out // n);
       refused ("--out's " ^ n ^ " is a link") [ theirs; out ] (args out))
    [ "report.json"; "manifest.txt"; "source.json" ];
  let out = temp () in
  List.iter
    (fun n -> Unix.symlink mine (out // (n ^ ".tmp")))
    [ "report.json"; "manifest.txt"; "source.json" ];
  let r = run exe (args out) in
  check
    "links under temporary names are neither followed nor removed"
    ((r.code = 3 || r.code = 2)
     && read mine = "{}\n"
     && Array.exists (( = ) "report.json.tmp") (Sys.readdir out));
  let work = temp () in
  List.iter (fun n -> Unix.symlink mine (work // n)) [ "lock" ];
  refused "--work's lock is a link" [ theirs; work ] (args (temp ()) @ [ "--work"; work ]);
  let work = temp () in
  write (work // "lock") "their lock\n";
  refused
    "--work's lock is someone else's"
    [ work ]
    (args (temp ()) @ [ "--work"; work; "--restart" ])
;;

(* ---- Two runs at once ---- *)

let busy =
  lazy
    (store Plain days (fun h ->
       if h.kind = Ibit_replay.Fills
       then (
         let start = (h.date * day_ms) + (h.hour * 3_600_000) in
         List.init 1_500 (fun i ->
           let e = start + (i * 2_000) in
           block ~number:(e / 1000) ~k:(e + 100) ~e [ trade ~sz:"0.1" e ((e / 1000) + i) ]))
       else []))
;;

(* Killed at many instants, with a stranger in each directory: what is left never blocks
   the next run, and the strangers stay. *)
let killed () =
  let input = Lazy.force busy in
  let out = temp () in
  write (out // "notes.txt") "mine\n";
  let kills = ref 0 in
  List.iter
    (fun delay ->
       let d = temp () in
       let pid = start exe (args ~input out) ~out:(d // "o") ~err:(d // "e") in
       Unix.sleepf delay;
       (try Unix.kill pid Sys.sigkill with
        | Unix.Unix_error _ -> ());
       match snd (Unix.waitpid [] pid) with
       | WSIGNALED _ -> incr kills
       | _ -> ())
    [ 0.02; 0.05; 0.1; 0.2; 0.4; 0.6 ];
  let r = run exe (args ~input out) in
  let names = List.sort compare (Array.to_list (Sys.readdir out)) in
  if r.code <> 3 then Printf.printf "     exit %d %s\n" r.code r.err;
  check
    (Printf.sprintf
       "after %d kills without --work the next run finishes and leaves no litter"
       !kills)
    (r.code = 3
     && !kills > 2
     && names = [ "manifest.txt"; "notes.txt"; "report.json"; "source.json" ])
;;

let together name shared =
  let input = Lazy.force busy in
  let mk () = temp () in
  let work = mk ()
  and out1 = mk () in
  let out2 = if shared = `Work then mk () else out1 in
  let a out = args ~input out @ if shared = `Work then [ "--work"; work ] else [] in
  let d = mk () in
  let one = start exe (a out1) ~out:(d // "o") ~err:(d // "e") in
  Unix.sleepf 0.3;
  let still = fst (Unix.waitpid [ WNOHANG ] one) = 0 in
  let r = run exe (a out2 @ if shared = `Work then [ "--restart" ] else []) in
  let first = code_of (snd (Unix.waitpid [] one)) in
  if not (r.code = 2 && first = 3)
  then
    Printf.printf
      "     second: exit %d %s     first: exit %d %s\n"
      r.code
      r.err
      first
      (read (d // "e"));
  check (name ^ ": the first was running") still;
  check (name ^ ": the second is refused") (r.code = 2);
  check
    (name ^ ": the first finishes")
    (first = 3 && not (List.mem None (List.map snd (outputs out1))))
;;

let () =
  reported ();
  strangers ();
  outputs_not_ours ();
  bad_inputs ();
  aliases ();
  links ();
  killed ();
  together "two runs with one --work" `Work;
  together "two runs with one --out" `Out;
  finish ()
;;
