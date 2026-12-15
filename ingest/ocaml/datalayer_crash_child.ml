(* Test-only (never installed): the recorder of [mmingest datalayer-record] with a synthetic transport, so
   that crash_test can SIGKILL it inside a body write. It takes [OUT_DIR]'s writer lock with
   [Live.recording] and runs [Datalayer.run], the code path of the real command, over four synthetic feeds
   due at every tick, without the 1 s spacing or the 60 s tick: each response is a fresh body of half a
   MB, so most of a poll is spent compressing and writing it. SIGTERM stops it as it stops the real one. *)

module D = Ingest.Datalayer

let feed i =
  { D.name = Printf.sprintf "synthetic-%d" i
  ; every_h = Some 0.
  ; url = Some (Printf.sprintf "https://synthetic.invalid/feed-%d" i)
  ; discover = None
  ; accept = None
  ; auth = None
  }
;;

(* A body no earlier call returned (pid and counter in its first line), compressible but not trivially. *)
let body =
  let n = ref 0 in
  fun () ->
    incr n;
    let b = Buffer.create 524_352 in
    Printf.bprintf b "synthetic pid=%d call=%d\n" (Unix.getpid ()) !n;
    let x = ref (!n * 2654435761) in
    for _ = 1 to 524_288 do
      x := (!x * 1103515245) + 12345;
      Buffer.add_char b (Char.chr (97 + ((!x lsr 16) land 15)))
    done;
    Buffer.contents b
;;

let () =
  match Sys.argv with
  | [| _; out_dir |] ->
    let r = Ingest.Live.recording out_dir in
    let http : D.http = fun _ _ -> { D.status = Some 200; body = body () } in
    let ctx = { D.http; out_dir; now = Ingest.Live.now_ms } in
    D.run
      ctx
      { is_set = (fun () -> Ingest.Live.stopped r)
      ; wait = (fun _ -> Ingest.Live.stopped r)
      }
      { D.user_agent = "synthetic"; feeds = List.init 4 feed }
      []
  | _ ->
    prerr_endline "usage: datalayer_crash_child OUT_DIR";
    exit 2
;;
