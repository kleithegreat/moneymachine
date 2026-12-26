(* gennport OUT --quarters Q --funds F --holdings H [--zip]: synthetic archives q00, q01, ... for memory runs. *)

let () =
  let out = ref ""
  and quarters = ref 4
  and funds = ref 200
  and holdings = ref 100
  and zip = ref false in
  Arg.parse
    [ ( "--quarters"
      , Arg.Set_int quarters
      , "archives to write (at most 27: later ones reach the protected window)" )
    ; "--funds", Arg.Set_int funds, "funds per archive"
    ; "--holdings", Arg.Set_int holdings, "positions per fund"
    ; "--zip", Arg.Set zip, "pack each archive"
    ]
    (fun a -> out := a)
    "gennport OUT [options]";
  if !out = "" || !quarters > 27 then exit 2;
  Sys.mkdir !out 0o755;
  for n = 0 to !quarters - 1 do
    let dir = Filename.concat !out (Printf.sprintf "q%02d" n) in
    Nport_world.write
      ~dir
      (Nport_world.random_quarter ~n ~funds:!funds ~holdings:!holdings);
    if !zip
    then (
      Nport_world.pack ~dir ~zip:(dir ^ ".zip");
      Array.iter (fun f -> Sys.remove (Filename.concat dir f)) (Sys.readdir dir);
      Sys.rmdir dir)
  done
;;
