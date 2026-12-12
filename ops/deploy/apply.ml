(* Only Nix-validated manifests from this build; resolve kubectl on the caller's PATH. *)
let manifests = "@manifests@"
let registry = "@registry@"

let die code message =
  prerr_endline message;
  exit code
;;

let usage () = die 2 "usage: apply <sha256:digest> <workload>..."

let valid_digest digest =
  match String.split_on_char ':' digest with
  | [ "sha256"; hex ] when hex <> "" ->
    String.for_all
      (function
        | '0' .. '9' | 'a' .. 'f' -> true
        | _ -> false)
      hex
  | _ -> false
;;

let load image name =
  let path = Filename.concat manifests (name ^ ".json") in
  let letter = function
    | 'a' .. 'z' -> true
    | _ -> false
  in
  if
    name = ""
    || (not (letter name.[0]))
    || (not (String.for_all (fun c -> letter c || c = '-') name))
    || not (Sys.file_exists path)
  then die 1 ("apply: no workload named " ^ name);
  let doc = Yojson.Safe.from_file path in
  let rec replace keys (node : Yojson.Safe.t) =
    match keys, node with
    | [], `String _ -> `String image
    | "0" :: rest, `List (first :: others) -> `List (replace rest first :: others)
    | k :: rest, `Assoc fields when List.mem_assoc k fields ->
      `Assoc
        (List.map (fun (key, v) -> key, if key = k then replace rest v else v) fields)
    | _ -> die 5 ("apply: invalid manifest " ^ name)
  in
  let prefix =
    match Yojson.Safe.Util.member "kind" doc with
    | `String "CronJob" -> [ "spec"; "jobTemplate" ]
    | _ -> []
  in
  replace (prefix @ [ "spec"; "template"; "spec"; "containers"; "0"; "image" ]) doc
;;

let run () =
  let digest, names =
    match Array.to_list Sys.argv with
    | _ :: digest :: (_ :: _ as names) when valid_digest digest -> digest, names
    | _ -> usage ()
  in
  let items = List.map (load (registry ^ "@" ^ digest)) names in
  let list : Yojson.Safe.t =
    `Assoc [ "apiVersion", `String "v1"; "kind", `String "List"; "items", `List items ]
  in
  let home =
    match Sys.getenv_opt "HOME" with
    | Some h -> h
    | None -> die 1 "apply: HOME unset"
  in
  Unix.putenv "KUBECONFIG" (home ^ "/.kube/moneymachine-live.yaml");
  (* Replacing the process preserves kubectl's termination status. An unlinked
     descriptor avoids pipe capacity limits and leaves no manifest behind. *)
  let path, oc = Filename.open_temp_file "mm-list-" ".json" in
  let fd = Unix.openfile path [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0 in
  Unix.unlink path;
  Out_channel.output_string oc (Yojson.Safe.to_string list);
  close_out oc;
  Unix.dup2 ~cloexec:false fd Unix.stdin;
  Unix.close fd;
  Unix.execvp "kubectl" [| "kubectl"; "-n"; "moneymachine-live"; "apply"; "-f"; "-" |]
;;

let () =
  try run () with
  | Sys_error msg | Yojson.Json_error msg -> die 2 ("apply: " ^ msg)
  | Unix.Unix_error (e, _, _) ->
    die (if e = Unix.ENOENT then 127 else 126) ("apply: " ^ Unix.error_message e)
;;
