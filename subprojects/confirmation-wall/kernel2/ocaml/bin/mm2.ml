module M = Mm2_lean.Machine
module I = Mm2_identity

let read_file path = In_channel.with_open_bin path In_channel.input_all

let write_file path text =
  Out_channel.with_open_bin path (fun c -> Out_channel.output_string c text)
;;

let usage () =
  prerr_endline
    "usage: mm2 check FILE | start PROGRAM HEADER STATE | feed STATE CHUNK | finish \
     STATE OUTDIR | inspect HEADER CHUNK";
  2
;;

let check path =
  match read_file path with
  | exception Sys_error message ->
    prerr_endline message;
    2
  | text ->
    let verdict = Mm2_lean.Check.program text in
    print_endline verdict;
    if String.starts_with ~prefix:"{\"ok\":true" verdict then 0 else 1
;;

let error_line code detail =
  print_endline
    (Yojson.Basic.to_string (`Assoc [ "error", `String code; "detail", `String detail ]));
  1
;;

let state_file program header =
  Printf.sprintf
    "%d\n%s\n%d\n%s\n"
    (String.length program)
    program
    (String.length header)
    header
;;

let start program_path header_path state_path =
  let program = read_file program_path
  and header = read_file header_path in
  match M.start program header with
  | Error code -> error_line code "start"
  | Ok _ ->
    write_file state_path (state_file program header);
    let build = I.embedded_build () in
    let identity =
      I.identity
        ~build
        ~windows:(I.embedded_windows ())
        ~inputs:[ "program", program; "header", header ]
    in
    print_endline
      (Yojson.Basic.to_string
         (`Assoc
             [ "ok", `Bool true; "build", `String build; "identity", `String identity ]));
    0
;;

let feed state_path chunk_path =
  let text = read_file chunk_path in
  match Yojson.Basic.from_string text with
  | exception Yojson.Json_error message -> error_line "R_MARKET" message
  | _ ->
    Out_channel.with_open_gen [ Open_append; Open_binary ] 0o600 state_path (fun c ->
      Out_channel.output_string c (Printf.sprintf "%d\n%s\n" (String.length text) text));
    print_endline "{\"ok\":true}";
    0
;;

let hex_digits =
  let table = Array.make 256 (-1) in
  String.iteri (fun i c -> table.(Char.code c) <- i) "0123456789abcdef";
  String.iteri (fun i c -> table.(Char.code c) <- i) "0123456789ABCDEF";
  table
;;

let unhex text =
  let length = String.length text in
  if length land 1 = 1 then failwith "mm2: odd-length records hex";
  Bytes.init (length / 2) (fun i ->
    let high = hex_digits.(Char.code text.[2 * i])
    and low = hex_digits.(Char.code text.[(2 * i) + 1]) in
    if high < 0 || low < 0 then failwith "mm2: invalid records hex";
    Char.chr ((high lsl 4) lor low))
;;

let chunk_of_json text : M.chunk =
  let open Yojson.Basic.Util in
  let j = Yojson.Basic.from_string text in
  { records = unhex (j |> member "records" |> to_string)
  ; integers =
      j
      |> member "integers"
      |> to_list
      |> List.map (fun v -> Int64.of_string (to_string v))
      |> Array.of_list
  ; doubles =
      j
      |> member "doubles"
      |> to_list
      |> List.map (fun v -> Int64.float_of_bits (Int64.of_string ("0x" ^ to_string v)))
      |> Array.of_list
  }
;;

(* The state file is the sections "%d\n%s\n" written by [start] (program, header)
   and appended by [feed] (one per chunk). [finish] reads them one at a time:
   the length line is bounded to 18 digits and every body must be complete and
   newline-terminated, so a truncated or corrupt state is an error, never a
   silently shorter run. *)
let section_length input =
  let rec digits value count =
    match In_channel.input_char input with
    | None when count = 0 -> None
    | Some '\n' when count > 0 -> Some value
    | Some ('0' .. '9' as c) when count < 18 ->
      digits ((value * 10) + Char.code c - Char.code '0') (count + 1)
    | None | Some _ -> failwith "mm2: corrupt state section length"
  in
  digits 0 0
;;

let next_section input =
  Option.map
    (fun length ->
       let remaining = Int64.sub (In_channel.length input) (In_channel.pos input) in
       if Int64.of_int length > remaining then failwith "mm2: truncated state section";
       match In_channel.really_input_string input length with
       | None -> failwith "mm2: truncated state section"
       | Some body ->
         if In_channel.input_char input <> Some '\n'
         then failwith "mm2: unterminated state section";
         body)
    (section_length input)
;;

let required_section input name =
  match next_section input with
  | Some body -> body
  | None -> failwith ("mm2: state has no " ^ name)
;;

exception Interrupted of int

(* Rows stream into private spools beside the targets (created O_EXCL, 0600, so
   a spool this run did not create is never written, renamed or removed). Only
   [publish], called once M.finish's summary says ok, renames them over
   report.tsv and trace.tsv; any other exit from [body] (rejection, exception,
   SIGINT/SIGTERM/SIGHUP) closes and unlinks both spools first (C2, W1). *)
let with_spools out_dir body =
  let interrupts = [ Sys.sigint; Sys.sigterm; Sys.sighup ] in
  let ignore_interrupts () =
    List.iter (fun s -> Sys.set_signal s Sys.Signal_ignore) interrupts
  in
  let previous =
    List.map
      (fun s ->
         ( s
         , Sys.signal
             s
             (Sys.Signal_handle
                (fun n ->
                  ignore_interrupts ();
                  raise (Interrupted n))) ))
      interrupts
  in
  let owned = ref [] in
  let discard () =
    ignore_interrupts ();
    List.iter
      (fun (path, channel) ->
         close_out_noerr channel;
         try Sys.remove path with
         | Sys_error _ -> ())
      !owned;
    owned := [];
    List.iter (fun (s, behavior) -> Sys.set_signal s behavior) previous
  in
  let create name =
    let path = Filename.concat out_dir ("." ^ name ^ ".spool") in
    let channel =
      open_out_gen [ Open_wronly; Open_creat; Open_excl; Open_binary ] 0o600 path
    in
    owned := (path, channel) :: !owned;
    path, channel
  in
  Fun.protect ~finally:discard (fun () ->
    let report_spool, report = create "report.tsv" in
    let trace_spool, trace = create "trace.tsv" in
    let publish () =
      ignore_interrupts ();
      close_out report;
      close_out trace;
      let report_target = Filename.concat out_dir "report.tsv" in
      Sys.rename report_spool report_target;
      (try Sys.rename trace_spool (Filename.concat out_dir "trace.tsv") with
       | error ->
         (try Sys.remove report_target with
          | Sys_error _ -> ());
         raise error);
      owned := []
    in
    body ~report ~trace ~publish)
;;

let finish state_path out_dir =
  In_channel.with_open_bin state_path (fun input ->
    let program = required_section input "program" in
    let header = required_section input "header" in
    match M.start program header with
    | Error code -> error_line code "start"
    | Ok state ->
      (match
         with_spools out_dir (fun ~report ~trace ~publish ->
           let emit (rows : M.rows) =
             output_string report rows.report;
             output_string trace rows.trace
           in
           let rec stream state =
             match next_section input with
             | None -> state
             | Some text ->
               let next, rows = M.feed state (chunk_of_json text) in
               emit rows;
               stream next
           in
           let last, summary = M.finish_last (stream state) in
           emit last;
           print_endline summary;
           if
             Yojson.Basic.Util.member "ok" (Yojson.Basic.from_string summary) = `Bool true
           then (
             publish ();
             0)
           else 1)
       with
       | code -> code
       | exception Interrupted signal ->
         Printf.eprintf "mm2: finish interrupted by signal %d\n%!" signal;
         1))
;;

let inspect header_path chunk_path =
  let text = read_file chunk_path in
  match M.inspect (read_file header_path) (chunk_of_json text) with
  | Error code -> error_line code "inspect"
  | Ok found ->
    let fields =
      match Yojson.Basic.from_string found with
      | `Assoc f -> f
      | _ -> []
    in
    let sha = Digestif.SHA256.to_hex (Digestif.SHA256.digest_string text) in
    print_endline
      (Yojson.Basic.to_string
         (`Assoc ([ "size", `Int (String.length text); "sha256", `String sha ] @ fields)));
    0
;;

let () =
  let code =
    match Array.to_list Sys.argv with
    | [ _; "check"; path ] -> check path
    | [ _; "start"; program; header; state ] -> start program header state
    | [ _; "feed"; state; chunk ] -> feed state chunk
    | [ _; "finish"; state; out ] -> finish state out
    | [ _; "inspect"; header; chunk ] -> inspect header chunk
    | _ -> usage ()
  in
  exit code
;;
