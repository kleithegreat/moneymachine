(* Run only in an empty Nix build directory. Compare duplicate elimination
   with identical packing options and verify each extracted tree separately. *)
let run program args =
  let pid = Unix.create_process program (Array.of_list (program :: args))
      Unix.stdin Unix.stdout Unix.stderr in
  match Unix.waitpid [] pid with
  | _, Unix.WEXITED 0 -> ()
  | _ -> failwith program
;;

let write path mode bytes =
  Out_channel.with_open_bin path (fun ch -> Out_channel.output_string ch bytes);
  Unix.chmod path mode
;;

let stat = Unix.stat
let size name = (stat name).st_size
let read path = In_channel.with_open_bin path In_channel.input_all

let () =
  Unix.mkdir "fixture" 0o700;
  let rng = Random.State.make [| 70403 |] in
  let shared = String.init 262144 (fun _ -> Char.chr (Random.State.int rng 256)) in
  let files tree =
    [ "identical.zst", (if tree = "left" then 0o640 else 0o444), shared
    ; "near.zst", 0o600, shared ^ String.sub tree 0 1
    ; "manifest", 0o444, tree ^ "\n"
    ]
  in
  let each f = List.iter f [ "left"; "right" ] in
  each (fun tree ->
    let dir = "fixture/" ^ tree in
    Unix.mkdir dir 0o750;
    List.iter (fun (name, mode, bytes) -> write (Filename.concat dir name) mode bytes)
      (files tree));
  let pack name options =
    run "mksquashfs"
      ([ "fixture"; name; "-noappend"; "-no-progress"; "-processors"; "1";
         "-noD"; "-noF"; "-no-fragments" ] @ options)
  in
  pack "control" [ "-no-duplicates" ];
  pack "packed" [];
  let saved = size "control" - size "packed" in
  if saved < String.length shared then failwith "duplicate not eliminated";
  let restored tree = "restore-" ^ tree ^ "/" ^ tree in
  each (fun tree ->
    run "unsquashfs" [ "-processors"; "1"; "-no-progress"; "-d"; "restore-" ^ tree;
                        "packed"; tree ];
    let dir = restored tree in
    if Array.length (Sys.readdir dir) <> List.length (files tree)
       || (stat dir).st_perm <> 0o750 then failwith dir;
    List.iter (fun (name, mode, bytes) ->
      let path = Filename.concat dir name in
      if (stat path).st_perm <> mode || read path <> bytes then failwith path)
      (files tree));
  let twin tree = restored tree ^ "/identical.zst" in
  write (twin "left") 0o600 "changed";
  if read (twin "right") <> shared || (stat (twin "right")).st_perm <> 0o444
  then failwith "shared mutable file";
  Printf.printf "control=%d packed=%d saved=%d; independent restores passed\n"
    (size "control") (size "packed") saved
;;
