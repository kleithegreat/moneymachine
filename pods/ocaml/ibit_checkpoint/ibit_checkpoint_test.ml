(* Synthetic checks for the checkpoint: bindings, damage, locking, and a real SIGKILL at
   every step of a save. *)

module Ck = Ibit_checkpoint

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let temp () = Filename.temp_dir "ibit_checkpoint" ""
let binding = [ "input", "abc"; "code", "123"; "options", "x\n\ty:7" ]

let get = function
  | Ok x -> x
  | Error r -> failwith (Ck.refusal_name r)
;;

let read p = In_channel.with_open_bin p In_channel.input_all
let write p s = Out_channel.with_open_bin p (fun oc -> output_string oc s)

let in_child f =
  flush_all ();
  match Unix.fork () with
  | 0 ->
    (match f () with
     | () -> Unix._exit 0
     | exception _ -> Unix._exit 9)
  | pid -> snd (Unix.waitpid [] pid)
;;

let resumed dir =
  Result.map
    (fun (c, p) ->
       Ck.close c;
       p)
    (Ck.resume ~dir binding)
;;

let test_round_trip () =
  let dir = temp () in
  check "nothing to resume in an empty directory" (resumed dir = Error Ck.Missing);
  let c = get (Ck.start ~dir binding) in
  Ck.close c;
  check "a run stopped before its first save resumes from the start" (resumed dir = Ok "");
  let payload = String.init 5000 (fun i -> Char.chr (i mod 256)) in
  let c, _ = get (Ck.resume ~dir binding) in
  Ck.save c "first";
  Ck.save c payload;
  Ck.close c;
  check "the last payload comes back" (resumed dir = Ok payload);
  check
    "a new run is refused where a checkpoint stands"
    (match Ck.start ~dir binding with
     | Error (Ck.Occupied _) -> true
     | _ -> false);
  let c, _ = get (Ck.resume ~dir binding) in
  write (Filename.concat (Ck.spool c) (Ck.file_prefix c ^ "t-00000001.run")) "x";
  write (Ck.temporary c "report.json") "x";
  Ck.finish c;
  check "finishing leaves only the lock file" (Sys.readdir dir = [| "lock" |]);
  Ck.close (get (Ck.start ~dir binding));
  check "and the directory can be used again" (resumed dir = Ok "")
;;

let test_binding () =
  let dir = temp () in
  Ck.close (get (Ck.start ~dir binding));
  let mixed b names =
    match Ck.resume ~dir b with
    | Error (Ck.Mixed l) -> List.map (fun (n, _, _) -> n) l = names
    | _ -> false
  in
  check
    "every changed, missing or added value is refused and named"
    (mixed [ "input", "abd"; "code", "123"; "options", "x\n\ty:7" ] [ "input" ]
     && mixed [ "input", "abc"; "options", "x\n\ty:7" ] [ "code" ]
     && mixed (binding @ [ "new", "1" ]) [ "new" ]
     && mixed [ "input", ""; "code", "124"; "options", "" ] [ "input"; "code"; "options" ]
    );
  check "and the checkpoint is untouched" (resumed dir = Ok "")
;;

let test_damage () =
  let dir = temp () in
  let c = get (Ck.start ~dir binding) in
  Ck.save c (String.make 300 'p');
  Ck.close c;
  let path = Filename.concat dir "checkpoint" in
  let whole = read path in
  let refused s =
    write path s;
    match resumed dir with
    | Error (Ck.Damaged _) -> true
    | _ -> false
  in
  let n = String.length whole in
  check
    "every proper prefix is refused"
    (List.for_all (fun i -> refused (String.sub whole 0 i)) (List.init n Fun.id));
  check
    "every altered byte is refused"
    (List.for_all
       (fun i ->
          refused
            (String.mapi
               (fun j c -> if i = j then Char.chr (Char.code c lxor 1) else c)
               whole))
       (List.init n Fun.id));
  check "appended bytes are refused" (refused (whole ^ "x"));
  write path whole;
  check "the whole file is accepted" (resumed dir = Ok (String.make 300 'p'))
;;

let test_lock () =
  let dir = temp () in
  let c = get (Ck.start ~dir binding) in
  let status =
    in_child (fun () ->
      let locked = function
        | Error Ck.Locked -> true
        | _ -> false
      in
      if
        not
          (locked (Ck.resume ~dir binding)
           && locked (Ck.start ~dir binding)
           && locked (Ck.clear ~dir))
      then failwith "not locked")
  in
  check "another process can neither resume, start nor clear" (status = Unix.WEXITED 0);
  Ck.close c;
  check "a dead or closed holder leaves no lock behind" (resumed dir = Ok "")
;;

let test_clear () =
  let dir = temp () in
  let c = get (Ck.start ~dir binding) in
  write (Filename.concat (Ck.spool c) (Ck.file_prefix c ^ "t-00000001.run")) "x";
  write (Ck.temporary c "report.json") "x";
  Ck.close c;
  get (Ck.clear ~dir);
  check "clear removes the run's files" (Sys.readdir dir = [| "lock" |]);
  check "clearing an empty or a cleared directory is no error" (Ck.clear ~dir = Ok ());
  let empty = temp () in
  check
    "and writes nothing"
    (Ck.clear ~dir:empty = Ok ()
     && Sys.readdir empty = [||]
     && resumed empty = Error Missing)
;;

let rec tree dir =
  List.concat_map
    (fun n ->
       let p = Filename.concat dir n in
       if Sys.is_directory p then (n ^ "/") :: tree p else [ n ^ "=" ^ read p ])
    (List.sort compare (Array.to_list (Sys.readdir dir)))
;;

(* Every entry point against a directory holding something that is not the run's: refused,
   and not one byte or name changes. *)
let test_foreign () =
  let ( / ) = Filename.concat in
  let refused name dir =
    let before = tree dir in
    let foreign = function
      | Error (Ck.Foreign _) -> true
      | _ -> false
    in
    check
      ("not ours: " ^ name)
      (foreign (Ck.start ~dir binding)
       && foreign (Ck.start ~replace:true ~dir binding)
       && foreign (Ck.resume ~dir binding)
       && foreign (Ck.clear ~dir)
       && tree dir = before)
  in
  let fresh f =
    let dir = temp () in
    f dir;
    dir
  in
  let run f =
    fresh (fun dir ->
      let c = get (Ck.start ~dir binding) in
      f dir c;
      Ck.close c)
  in
  refused "one file" (fresh (fun d -> write (d / "notes.txt") "mine"));
  refused
    "a spool with a run file, no lock"
    (fresh (fun d ->
       Sys.mkdir (d / "spool") 0o755;
       write (d / "spool" / "unrelated.run") "mine"));
  refused "a checkpoint, no lock" (fresh (fun d -> write (d / "checkpoint") "mine"));
  refused
    "an unfinished checkpoint, no lock"
    (fresh (fun d -> write (d / "checkpoint.tmp") "mine"));
  refused "another program's lock file" (fresh (fun d -> write (d / "lock") "1234\n"));
  refused
    "an empty lock file beside others"
    (fresh (fun d ->
       write (d / "lock") "";
       write (d / "checkpoint") "mine"));
  refused "a file beside a real run" (run (fun d _ -> write (d / "notes.txt") "mine"));
  refused
    "a run file in a real spool without the run's token"
    (run (fun _ c -> write (Ck.spool c / "legs-00000001.run") "mine"));
  refused
    "a directory under a run file's name"
    (run (fun _ c -> Sys.mkdir (Ck.spool c / (Ck.file_prefix c ^ "a.run")) 0o755));
  let target = temp () / "kept" in
  write target "mine";
  refused
    "a link under the checkpoint's temporary name"
    (run (fun d _ -> Unix.symlink target (d / "checkpoint.tmp")));
  let elsewhere = temp () in
  write (elsewhere / "unrelated.run") "mine";
  refused
    "a link in place of the spool"
    (run (fun d c ->
       Sys.rmdir (Ck.spool c);
       Unix.symlink elsewhere (d / "spool")));
  check
    "nor is anything lost behind it"
    (read (elsewhere / "unrelated.run") = "mine" && read target = "mine");
  (* Appearing while the run is open: finishing leaves it. *)
  let dir = temp () in
  let c = get (Ck.start ~dir binding) in
  write (Ck.spool c / "late.run") "mine";
  Ck.finish c;
  check
    "a stranger that appears in the spool during the run survives its end"
    (read (dir / "spool" / "late.run") = "mine"
     && not (Sys.file_exists (dir / "checkpoint")))
;;

let test_reserve () =
  let ( / ) = Filename.concat in
  let parent = temp () in
  write (parent / "report.json") "mine";
  let a = get (Ck.reserve parent) in
  write (Ck.spool a / (Ck.file_prefix a ^ "x.run")) "x";
  let locked =
    in_child (fun () ->
      match Ck.reserve parent with
      | Error Ck.Locked -> ()
      | _ -> failwith "not locked")
  in
  check "one live run a directory" (locked = Unix.WEXITED 0);
  check
    "and the one refused leaves nothing"
    (Array.length (Sys.readdir parent) = 2 && Sys.file_exists (Ck.spool a));
  Ck.release a;
  check
    "released, only the owner's files remain"
    (Sys.readdir parent = [| "report.json" |]);
  (* Left by a killed run; and one with a stranger inside. *)
  let killed stranger =
    ignore
      (in_child (fun () ->
         let t = get (Ck.reserve parent) in
         write (Ck.spool t / (Ck.file_prefix t ^ "x.run")) "x";
         if stranger then write (Ck.spool t / "mine.run") "mine";
         Unix.kill (Unix.getpid ()) Sys.sigkill))
  in
  killed true;
  killed false;
  let before = Array.length (Sys.readdir parent) in
  let t = get (Ck.reserve parent) in
  Ck.remove_leftovers t;
  Ck.release t;
  let after = Sys.readdir parent in
  check
    "leftovers go, except one that holds a stranger's file"
    (before = 3
     && Array.length after = 2
     && Array.exists
          (fun n ->
             n <> "report.json" && read (parent / n / "spool" / "mine.run") = "mine")
          after)
;;

(* SIGKILL before each step of the second save. *)
let test_kill () =
  let rec go n old fresh =
    let dir = temp () in
    let c = get (Ck.start ~dir binding) in
    Ck.save c "old";
    Ck.close c;
    let status =
      in_child (fun () ->
        let k = ref 0 in
        let on_event _ =
          incr k;
          if !k = n then Unix.kill (Unix.getpid ()) Sys.sigkill
        in
        let c, _ = get (Ck.resume ~on_event ~dir binding) in
        Ck.save c "new")
    in
    match status, resumed dir with
    | Unix.WEXITED 0, Ok "new" -> n - 1, old, fresh
    | Unix.WSIGNALED _, Ok "old" -> go (n + 1) (old + 1) fresh
    | Unix.WSIGNALED _, Ok "new" -> go (n + 1) old (fresh + 1)
    | _ -> -1, old, fresh
  in
  let steps, old, fresh = go 1 0 0 in
  check
    (Printf.sprintf
       "killed at each of %d steps: %d times the old payload, %d the new"
       steps
       old
       fresh)
    (steps >= 4 && old >= 3 && fresh >= 1)
;;

let () =
  test_round_trip ();
  test_binding ();
  test_damage ();
  test_lock ();
  test_clear ();
  test_foreign ();
  test_reserve ();
  test_kill ();
  check
    "the executable's hash is stable"
    (String.length (Ck.executable_sha256 ()) = 64
     && Ck.executable_sha256 () = Ck.executable_sha256 ());
  if !failures > 0
  then (
    Printf.printf "%d ibit_checkpoint checks FAILED\n" !failures;
    exit 1)
  else print_endline "all ibit_checkpoint checks passed"
;;
