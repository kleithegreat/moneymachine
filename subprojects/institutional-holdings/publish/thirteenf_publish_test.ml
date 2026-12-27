(* Nothing already on disk is replaced, consumed or removed. *)

open Support
module P = Thirteenf_publish

let refused f =
  match f () with
  | () -> false
  | exception P.Refused _ -> true
;;

let () =
  let dir = tmp_dir () in
  let at = Filename.concat dir in
  let entries () = List.sort compare (Array.to_list (Sys.readdir dir)) in
  P.publish [ at "a", "one"; at "b", "two" ];
  expect
    "both files are written and no partial is left"
    (entries () = [ "a"; "b" ] && read_file (at "a") = "one" && read_file (at "b") = "two");
  expect
    "an existing output is refused and kept"
    (refused (fun () -> P.publish [ at "c", "x"; at "b", "y" ])
     && read_file (at "b") = "two"
     && entries () = [ "a"; "b" ]);
  write_file (at "c.partial") "mine";
  expect
    "an existing partial is refused and kept"
    (refused (fun () -> P.publish [ at "d", "x"; at "c", "y" ])
     && read_file (at "c.partial") = "mine"
     && entries () = [ "a"; "b"; "c.partial" ]);
  Unix.symlink (at "nowhere") (at "link");
  expect
    "a dangling link is refused and not followed"
    (refused (fun () -> P.publish [ at "link", "x" ])
     && not (Sys.file_exists (at "nowhere")));
  Unix.mkdir (at "real") 0o755;
  Unix.symlink (at "real") (at "alias");
  List.iter
    (fun (name, a, b) ->
       expect name (refused (fun () -> P.check [ a; b ]) && Sys.readdir (at "real") = [||]))
    [ "equal paths are refused", at "e", at "e"
    ; "one file through a linked directory is refused", at "real/e", at "alias/e"
    ; "one file through a dotted path is refused", at "real/e", at "real/../real/./e"
    ; "an output named as another's partial is refused", at "real/e", at "real/e.partial"
    ; "a missing directory is refused", at "real/e", at "none/e"
    ];
  finish ()
;;
