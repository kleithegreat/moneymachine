(* A bounded second opinion from a sanitized stdin packet. No repo or prior chat required. *)
let timeout = "@timeout@"
let model = "claude-opus-5-5"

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

let rec wait pid =
  match Unix.waitpid [] pid with
  | _, Unix.WEXITED n -> n
  | _, (Unix.WSIGNALED _ | Unix.WSTOPPED _) ->
    prerr_endline "agent killed by signal";
    1
  | exception Unix.Unix_error (Unix.EINTR, _, _) -> wait pid
;;

(* No shell: argv goes straight to coreutils timeout, which execvp's the agent. *)
let run args i o =
  wait
    (Unix.create_process
       timeout
       (Array.of_list (timeout :: "10m" :: args))
       i
       o
       Unix.stderr)
;;

(* Like bash $(cat): drop trailing newlines. *)
let chomp s =
  let rec stop n = if n > 0 && s.[n - 1] = '\n' then stop (n - 1) else n in
  String.sub s 0 (stop (String.length s))
;;

let opus prompt =
  Out_channel.with_open_bin "prompt" (fun oc -> output_string oc (prompt ^ "\n"));
  let i = Unix.openfile "prompt" [ Unix.O_RDONLY ] 0
  and o = Unix.openfile "out" [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_TRUNC ] 0o600 in
  let code =
    run
      [ "claude"
      ; "-p"
      ; "--model"
      ; model
      ; "--effort"
      ; "high"
      ; "--safe-mode"
      ; "--tools"
      ; ""
      ; "--no-session-persistence"
      ; "--output-format"
      ; "json"
      ]
      i
      o
  in
  Unix.close i;
  Unix.close o;
  if code <> 0
  then code
  else (
    match
      Yojson.Safe.from_string (In_channel.with_open_bin "out" In_channel.input_all)
    with
    | exception Yojson.Json_error e ->
      prerr_endline ("invalid session output: " ^ e);
      2
    | json ->
      let field k =
        match json with
        | `Assoc f -> List.assoc_opt k f
        | _ -> None
      in
      (match field "is_error", field "modelUsage", field "result" with
       | Some (`Bool false), Some (`Assoc [ (served, _) ]), Some (`String s)
         when served = model && s <> "" ->
         print_endline s;
         0
       | _ ->
         prerr_endline "failed session or unexpected model";
         5))
;;

let neon prompt =
  let null = Unix.openfile "/dev/null" [ Unix.O_RDONLY ] 0 in
  let code =
    run
      [ "agy"
      ; "--model"
      ; "gemini-4-neon-high"
      ; "--effort"
      ; "high"
      ; "--disable-slash-commands"
      ; "--settings"
      ; deny
      ; "-p"
      ; prompt
      ]
      null
      Unix.stdout
  in
  Unix.close null;
  code
;;

let () =
  match Sys.argv with
  | [| _; ("opus" | "neon") as agent |] ->
    let work = Unix.realpath (Filename.temp_dir "session" "") in
    let code =
      Fun.protect
        ~finally:(fun () -> rm_rf work)
        (fun () ->
           Sys.chdir work;
           match chomp (In_channel.input_all stdin) with
           | "" ->
             prerr_endline "empty packet";
             2
           | packet ->
             let prompt =
               "Use only this packet. Do not use tools. Report concrete findings and \
                uncertainty.\n\n"
               ^ packet
             in
             if agent = "opus" then opus prompt else neon prompt)
    in
    exit code
  | _ ->
    prerr_endline "usage: session opus|neon < packet";
    exit 2
;;
