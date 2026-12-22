(* Test-only `mirror` with one injected fault (mirror_test.ml):
   mirror_faults POINT PATH ACTION TARGET -- <mirror arguments>
   The first time Mirror.fault is called at POINT for PATH, ACTION runs on TARGET:
   - unlink: unlink TARGET;
   - unlink-dirs: unlink TARGET, then remove its parent and grandparent directories;
   - grow-day:BODY: append a row to TARGET and write BODY into raw/new.gz beside it, as a datalayer poll would;
    - stop: pause with SIGSTOP for the parent to probe publication locks;
    - enoent, eacces, eio: raise that Unix error for TARGET.
   On exit it prints "fault: fired" or "fault: not fired" to stderr, so tests can tell a fault that never ran. *)

let () =
  match Array.to_list Sys.argv with
  | _ :: point :: path :: action :: target :: "--" :: rest ->
    let fired = ref false in
    at_exit (fun () ->
      prerr_endline (if !fired then "fault: fired" else "fault: not fired"));
    let append file text =
      Out_channel.with_open_gen
        [ Open_wronly; Open_creat; Open_append; Open_binary ]
        0o644
        file
        (fun oc -> Out_channel.output_string oc text)
    in
    let raise_ e = raise (Unix.Unix_error (e, "injected", target)) in
    (Mirror.fault
     := fun p q ->
          if (not !fired) && p = point && q = path
          then (
            fired := true;
            match String.split_on_char ':' action with
            | [ "stop" ] -> Unix.kill (Unix.getpid ()) Sys.sigstop
            | [ "unlink" ] -> Unix.unlink target
            | [ "unlink-dirs" ] ->
              Unix.unlink target;
              Unix.rmdir (Filename.dirname target);
              Unix.rmdir (Filename.dirname (Filename.dirname target))
            | "grow-day" :: body ->
              let raw = Filename.concat (Filename.dirname target) "raw" in
              (try Unix.mkdir raw 0o755 with
               | Unix.Unix_error (Unix.EEXIST, _, _) -> ());
              append (Filename.concat raw "new.gz") (String.concat ":" body);
              append target "{\"n\":2}\n"
            | [ "enoent" ] -> raise_ Unix.ENOENT
            | [ "eacces" ] -> raise_ Unix.EACCES
            | [ "eio" ] -> raise_ Unix.EIO
            | _ -> failwith ("mirror_faults: unknown action " ^ action)));
    Mirror.main rest
  | _ ->
    prerr_endline "usage: mirror_faults POINT PATH ACTION TARGET -- <mirror arguments>";
    exit 2
;;
