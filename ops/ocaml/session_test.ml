(* session_test path/to/session.exe; symlinked as claude/agy it acts as the fake agent. *)
let prompt =
  "Use only this packet. Do not use tools. Report concrete findings and uncertainty.\n\n\
   example packet"
;;

let deny =
  {|{"permissions":{"deny":["command(*)","read_file(*)","write_file(*)","read_url(*)","execute_url(*)","mcp(*)"]}}|}
;;

let rec rm_rf p =
  match (Unix.lstat p).Unix.st_kind with
  | Unix.S_DIR ->
    Array.iter (fun e -> rm_rf (Filename.concat p e)) (Sys.readdir p);
    Unix.rmdir p
  | _ -> Unix.unlink p
;;

let fake name args =
  let input = In_channel.input_all stdin in
  let ok =
    Sys.getcwd () <> Sys.getenv "START"
    &&
    match name with
    | "claude" ->
      args
      = [ "-p"
        ; "--model"
        ; "claude-opus-5-5"
        ; "--effort"
        ; "high"
        ; "--safe-mode"
        ; "--tools"
        ; ""
        ; "--no-session-persistence"
        ; "--output-format"
        ; "json"
        ]
      && input = prompt ^ "\n"
    | _ ->
      args
      = [ "--model"
        ; "gemini-4-neon-high"
        ; "--effort"
        ; "high"
        ; "--disable-slash-commands"
        ; "--settings"
        ; deny
        ; "-p"
        ; prompt
        ]
      && input = ""
  in
  if not ok then exit 1;
  if name = "claude"
  then
    print_endline
      (Printf.sprintf
         {|{"is_error":false,"modelUsage":{"%s":{}},"result":"response"}|}
         (Option.value (Sys.getenv_opt "SERVED") ~default:"claude-opus-5-5"))
  else print_endline "response"
;;

let test exe =
  let dir = Filename.temp_dir "session-test" "" in
  Fun.protect ~finally:(fun () -> rm_rf dir)
  @@ fun () ->
  let tmp = Filename.concat dir "tmp" in
  Unix.mkdir tmp 0o700;
  List.iter
    (fun n -> Unix.symlink (Unix.realpath Sys.executable_name) (Filename.concat dir n))
    [ "claude"; "agy" ];
  let base =
    Array.to_list (Unix.environment ())
    |> List.filter (fun e ->
      not
        (List.exists
           (fun k -> String.starts_with ~prefix:(k ^ "=") e)
           [ "PATH"; "START"; "TMPDIR"; "SERVED" ]))
  in
  let session ?(extra = []) args input =
    let env =
      Array.of_list
        ((("PATH=" ^ dir ^ ":" ^ Sys.getenv "PATH")
          :: ("START=" ^ Sys.getcwd ())
          :: ("TMPDIR=" ^ tmp)
          :: extra)
         @ base)
    in
    let inf = Filename.concat dir "in"
    and outf = Filename.concat dir "out" in
    Out_channel.with_open_bin inf (fun oc -> output_string oc input);
    let i = Unix.openfile inf [ Unix.O_RDONLY ] 0
    and o = Unix.openfile outf [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_TRUNC ] 0o600 in
    let pid =
      Unix.create_process_env exe (Array.of_list (exe :: args)) env i o Unix.stderr
    in
    Unix.close i;
    Unix.close o;
    let code =
      match Unix.waitpid [] pid with
      | _, Unix.WEXITED n -> n
      | _ -> failwith "session killed"
    in
    if Sys.readdir tmp <> [||] then failwith "temp dir left behind";
    code, In_channel.with_open_bin outf In_channel.input_all
  in
  let check name ok = if not ok then failwith ("failed: " ^ name) in
  List.iter
    (fun a -> check a (session [ a ] "example packet\n" = (0, "response\n")))
    [ "neon"; "opus" ];
  check
    "wrong served model"
    (session ~extra:[ "SERVED=other" ] [ "opus" ] "example packet\n" = (5, ""));
  check "extra args" (session [ "opus"; "--resume"; "id" ] "example packet\n" = (2, ""));
  check "unknown agent" (session [ "gpt" ] "example packet\n" = (2, ""));
  check "empty packet" (session [ "neon" ] "" = (2, ""));
  check "newline-only packet" (session [ "opus" ] "\n\n" = (2, ""))
;;

let () =
  match Filename.basename Sys.argv.(0), Array.to_list Sys.argv with
  | (("claude" | "agy") as n), _ :: args -> fake n args
  | _, [ _; exe ] ->
    test (if Filename.is_relative exe then Filename.concat (Sys.getcwd ()) exe else exe)
  | _ ->
    prerr_endline "usage: session_test path/to/session.exe";
    exit 2
;;
