open Core
open Async
module A = Mmrec.Alpaca_rec

let feed =
  Command.Arg_type.create (fun s ->
    match A.feed_of_string s with
    | Some feed -> feed
    | None -> failwithf "unknown feed %s: sip, test or opra" s ())
;;

let symbols =
  Command.Arg_type.create (fun s ->
    List.filter (String.split s ~on:',') ~f:(Fn.non String.is_empty))
;;

let fail code message =
  eprintf "mmalpaca: %s\n" message;
  exit code
;;

let run =
  Command.async
    ~summary:"record one Alpaca market-data stream under ROOT"
    ~readme:(fun () ->
      "Credentials come from APCA_API_KEY_ID and APCA_API_SECRET_KEY and are never \
       recorded.\n\
       Exit status: 0 after SIGTERM or SIGINT; 1 when another writer holds ROOT or a fatal\n\
       server error ends the run; 2 when the subscription breaks a guard (more than 1000\n\
       OPRA quote symbols, a * wildcard on OPRA quotes, OPRA bars) or credentials are \
       missing.")
    (let%map_open.Command root = anon ("ROOT" %: string)
     and feed = flag "--feed" (required feed) ~doc:"FEED sip, test or opra"
     and url =
       flag "--url" (optional string) ~doc:"URL websocket endpoint (default: the feed's)"
     and trades =
       flag "--trades" (optional_with_default [] symbols) ~doc:"SYMBOLS comma-separated"
     and quotes =
       flag "--quotes" (optional_with_default [] symbols) ~doc:"SYMBOLS comma-separated"
     and bars =
       flag "--bars" (optional_with_default [] symbols) ~doc:"SYMBOLS comma-separated"
     in
     fun () ->
       let subscription = { A.trades; quotes; bars } in
       match A.check_subscription feed subscription with
       | Error reason -> fail 2 reason
       | Ok () ->
         (match Sys.getenv "APCA_API_KEY_ID", Sys.getenv "APCA_API_SECRET_KEY" with
          | Some key, Some secret
            when (not (String.is_empty key)) && not (String.is_empty secret) ->
            let url = Option.value url ~default:(A.default_url feed) in
            (match%bind A.run { root; feed; url; key; secret; subscription } with
             | Ok () -> return ()
             | Error reason -> fail 1 reason)
          | _ -> fail 2 "set APCA_API_KEY_ID and APCA_API_SECRET_KEY"))
;;

let () =
  Command_unix.run
    (Command.group ~summary:"the Alpaca market-data collector" [ "run", run ])
;;
