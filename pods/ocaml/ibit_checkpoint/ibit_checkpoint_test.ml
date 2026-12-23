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
  write (Filename.concat (Ck.spool c) "t-00000001.run") "x";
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
  write (Filename.concat (Ck.spool c) "t-00000001.run") "x";
  Ck.close c;
  write (Filename.concat dir "notes.txt") "mine";
  get (Ck.clear ~dir);
  check
    "clear removes the run's files and nothing else"
    (List.sort compare (Array.to_list (Sys.readdir dir)) = [ "lock"; "notes.txt" ]);
  check
    "and a directory with foreign files is not used"
    (match Ck.start ~dir binding with
     | Error (Ck.Occupied _) -> true
     | _ -> false)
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
