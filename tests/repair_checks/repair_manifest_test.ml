(* A manifest.txt with neither JSON file beside it. It parses, but names nobody, so it is
   not proof that ibit_handoff may replace it (reported on December 24): the run is
   refused with exit 2 and deletes nothing, whatever an unrelated earlier run left in
   --out or --work. Kills between the two renames that publish a manifest are tried from
   outside with a tracer and in the owner's tests; here, what must not change. *)

open Repair_kit

let exe = Sys.argv.(1)
let day = date 2026 4 6
let days = [ day; day + 1 ]
let sessions = sessions [ day ]
let names = [ "report.json"; "manifest.txt"; "source.json" ]

let input =
  store Plain days (fun h ->
    if h.kind = Ibit_replay.Fills
    then (
      let start = (h.date * day_ms) + (h.hour * 3_600_000) in
      List.init 200 (fun i ->
        let e = start + (i * 15_000) in
        block ~number:(e / 1000) ~k:(e + 100) ~e [ trade ~sz:"0.1" e ((e / 1000) + i) ]))
    else [])
;;

let quiet = store Plain days (fun _ -> [])
let args ?(input = input) out = input @ identity ~sessions ~out

let finished input =
  let out = temp () in
  let r = run exe (args ~input out) in
  if r.code <> 3 then failwith r.err;
  List.map (fun n -> n, read (out // n)) names
;;

let whole = finished input
let other = finished quiet
let manifest = List.assoc "manifest.txt" whole

(* One hash digit changed: another valid manifest. *)
let edited =
  let i = ref (String.length manifest / 3) in
  let ok s =
    match Ibit_manifest.parse s with
    | Ok m -> Ibit_manifest.render m = s
    | Error _ -> false
  in
  let change i =
    String.mapi (fun j c -> if j <> i then c else if c = '1' then '2' else '1') manifest
  in
  while
    not
      (match manifest.[!i] with
       | '0' .. '9' -> ok (change !i)
       | _ -> false)
  do
    incr i
  done;
  change !i
;;

let holding files =
  let d = temp () in
  List.iter (fun (n, s) -> write (d // n) s) files;
  d
;;

let killed_run ?(work = []) out ready =
  let d = temp () in
  let pid = start exe (args out @ work) ~out:(d // "o") ~err:(d // "e") in
  while not (ready ()) do
    Unix.sleepf 0.0005
  done;
  Unix.kill pid Sys.sigkill;
  if snd (Unix.waitpid [] pid) <> WSIGNALED Sys.sigkill then failwith "ended too soon"
;;

let interrupted ?(out = temp ()) () =
  let work = temp () in
  let flags = [ "--work"; work; "--checkpoint-hours"; "1" ] in
  killed_run ~work:flags out (fun () -> Sys.file_exists (work // "checkpoint"));
  work, flags
;;

let private_dir out =
  List.exists
    (fun n -> String.starts_with ~prefix:".ibit-handoff-" n)
    (Array.to_list (Sys.readdir out))
;;

let kept what ?(also = []) out extra =
  let shot () = List.map snapshot (out :: also) in
  let before = shot () in
  let r = run exe (args out @ extra) in
  let same = shot () = before in
  if not (r.code = 2 && same)
  then
    Printf.printf
      "     exit %d, %s\n"
      r.code
      (if same then "nothing changed" else "files changed");
  check (what ^ ": exit 2, nothing changed") (r.code = 2 && same)
;;

let every_mode what files =
  kept (what ^ ", plain") (holding files) [];
  let w = temp () in
  kept (what ^ ", a new --work") ~also:[ w ] (holding files) [ "--work"; w ];
  List.iter
    (fun mode ->
       let work, flags = interrupted () in
       kept (what ^ ", " ^ mode) ~also:[ work ] (holding files) (flags @ [ mode ]))
    [ "--resume"; "--restart" ]
;;

let () =
  let lone s = [ "manifest.txt", s ] in
  check "the edited manifest is valid and another one" (edited <> manifest);
  every_mode "an edited manifest alone" (lone edited);
  every_mode "another run's manifest alone" (lone (List.assoc "manifest.txt" other));
  every_mode "a copy of this run's own manifest alone" (lone manifest);
  every_mode
    "an edited manifest and a stranger beside it"
    (("notes.txt", "keep\n") :: lone edited);
  (* Something of the tool's lies near it, but no run was publishing. *)
  List.iter
    (fun (what, s) ->
       let out = temp () in
       killed_run out (fun () -> private_dir out);
       write (out // "manifest.txt") s;
       kept (what ^ " put beside what a killed run left") out [];
       let out = temp () in
       let work, flags = interrupted ~out () in
       write (out // "manifest.txt") s;
       List.iter
         (fun mode ->
            kept
              (what ^ " put into the --out of an interrupted run, " ^ mode)
              ~also:[ work ]
              out
              (flags @ [ mode ]))
         [ "--resume"; "--restart" ];
       Sys.remove (out // "manifest.txt");
       let r = run exe (args out @ flags @ [ "--resume" ]) in
       check
         (what ^ " moved away: --resume finishes with the same bytes")
         (r.code = 3 && List.for_all (fun (n, s) -> read_opt (out // n) = Some s) whole))
    [ "an edited manifest", edited
    ; "another run's manifest", List.assoc "manifest.txt" other
    ];
  (* The manifest's own validation, unchanged. *)
  List.iter
    (fun (what, s) ->
       kept
         ("a manifest " ^ what ^ " in a whole set")
         (holding (("manifest.txt", s) :: List.remove_assoc "manifest.txt" whole))
         [])
    [ "edited", edited
    ; "of another run", List.assoc "manifest.txt" other
    ; "cut in half", String.sub manifest 0 (String.length manifest / 2)
    ; "with a note after it", manifest ^ "notes: keep\n"
    ; "empty", ""
    ];
  (* Beside either JSON file it is the run's. *)
  List.iter
    (fun gone ->
       let out = holding (List.filter (fun (n, _) -> not (List.mem n gone)) whole) in
       let r = run exe (args out) in
       check
         ("own outputs without "
          ^ String.concat " and " gone
          ^ ": replaced by the same bytes")
         (r.code = 3 && List.for_all (fun (n, s) -> read_opt (out // n) = Some s) whole))
    [ [ "report.json" ]; [ "source.json" ]; [ "manifest.txt" ] ];
  finish ()
;;
