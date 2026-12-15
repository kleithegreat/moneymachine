open Core

let root_flag =
  Command.Param.flag
    "--root"
    (Command.Param.optional_with_default "data/fabric" Command.Param.string)
    ~doc:"DIR fabric storage root"
;;

(* A batch amortizes startup only. Each object goes through the normal
   verified, durable put. After an error, retry the whole batch. *)
let put_framed input ~put =
  let rec loop offset =
    let remaining = String.length input - offset in
    if remaining = 0
    then ()
    else if remaining < 4
    then failwith "truncated CAS frame header"
    else (
      let len = Stdlib.Int32.to_int (Stdlib.String.get_int32_be input offset) in
      if len < 0 || len > remaining - 4 then failwith "invalid CAS frame length";
      let raw = String.sub input ~pos:(offset + 4) ~len in
      print_endline (Yojson.Safe.to_string (put raw));
      loop (offset + 4 + len))
  in
  loop 0
;;

let cas_put =
  Command.basic
    ~summary:"write stdin bytes into Zstd content-addressable storage"
    (let%map_open.Command root = root_flag
     and level =
       flag "--level" (optional_with_default 9 int) ~doc:"N zstd compression level"
     and uri_prefix = flag "--uri-prefix" (optional string) ~doc:"URI optional URI prefix"
     and framed =
       flag
         "--framed"
         no_arg
         ~doc:"read a batch of int32 big-endian length-prefixed objects; emit JSONL"
     in
     fun () ->
       let input = In_channel.input_all In_channel.stdin in
       let put raw =
         match Mmfabric.Cas.put ?uri_prefix ~level ~root raw with
         | Ok record -> Mmfabric.Cas.to_yojson record
         | Error msg -> failwith msg
       in
       try
         if framed
         then put_framed input ~put
         else print_endline (Yojson.Safe.pretty_to_string (put input))
       with
       | Failure msg ->
         eprintf "error: %s\n" msg;
         exit 1)
;;

let cas_get =
  Command.basic
    ~summary:"read and verify bytes for a SHA-256 CAS object to stdout"
    (let%map_open.Command root = root_flag
     and digest = anon ("SHA256" %: string) in
     fun () ->
       match Mmfabric.Cas.get ~root digest with
       | Ok raw -> Out_channel.output_string Out_channel.stdout raw
       | Error msg ->
         eprintf "error: %s\n" msg;
         exit 1)
;;

let cas_verify =
  Command.basic
    ~summary:"verify an existing SHA-256 CAS object on disk"
    (let%map_open.Command root = root_flag
     and digest = anon ("SHA256" %: string) in
     fun () ->
       if Mmfabric.Cas.verify ~root digest
       then printf "ok %s\n" (String.lowercase digest)
       else (
         eprintf "invalid or missing CAS object: %s\n" digest;
         exit 1))
;;

let book_coverage =
  Command.basic
    ~summary:"inventory one coin in a released historical mmrec l2Book stream from stdin"
    (let%map_open.Command coin = anon ("COIN" %: string)
     and multiplexed =
       flag "--multiplexed" no_arg ~doc:"count and skip other coins in this channel"
     and start_ms = anon ("START_MS" %: int)
     and stop_ms = anon ("STOP_MS" %: int)
     and gap_ms = anon ("GAP_MS" %: int) in
     fun () ->
       let lines =
         Stdlib.Seq.of_dispenser (fun () -> In_channel.input_line In_channel.stdin)
       in
       try
         Mmfabric.Coverage.report ~multiplexed ~coin ~start_ms ~stop_ms ~gap_ms lines
         |> Yojson.Safe.pretty_to_string
         |> print_endline
       with
       | Invalid_argument msg ->
         eprintf "%s\n" msg;
         exit 2
       | Yojson.Json_error _ ->
         eprintf "malformed book JSON\n";
         exit 2)
;;

let daily =
  Command.basic
    ~summary:"normalize a daily central bank snapshot from stdin"
    (let%map_open.Command feed = anon ("FEED" %: string)
     and received_date = anon ("UTC-RECEIPT-DATE" %: string) in
     fun () ->
       let raw = In_channel.input_all In_channel.stdin in
       match Mmfabric.Daily.decode ~feed ~received_date raw with
       | Ok points -> print_endline (Yojson.Safe.to_string points)
       | Error msg ->
         eprintf "%s\n" msg;
         exit 2)
;;

let validate_manifests =
  Command.basic
    ~summary:"validate YAML source manifests and print a JSON summary"
    (let%map_open.Command dir =
       flag
         "--manifests"
         (optional_with_default "fabric/manifests" string)
         ~doc:"DIR directory of *.yaml and *.yml source manifests"
     in
     fun () ->
       match Mmfabric.Manifest.load_all dir with
       | Ok manifests ->
         print_endline
           (Yojson.Safe.pretty_to_string (Mmfabric.Manifest.summary manifests))
       | Error errors ->
         List.iter errors ~f:(eprintf "error: %s\n");
         exit 1)
;;

let () =
  Command_unix.run
    ~version:"0.1.0"
    (Command.group
       ~summary:"moneymachine data fabric CLI"
       [ "cas-put", cas_put
       ; "cas-get", cas_get
       ; "cas-verify", cas_verify
       ; "book-coverage", book_coverage
       ; "daily", daily
       ; "validate-manifests", validate_manifests
       ])
;;
