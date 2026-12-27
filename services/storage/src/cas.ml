module Posix = Unix
open Core

exception Zstd_error of string

let () = Stdlib.Callback.register_exception "mmfabric.zstd.error" (Zstd_error "")

external zstd_compress : string -> int -> string = "mmfabric_zstd_compress"
external zstd_decompress : string -> string = "mmfabric_zstd_decompress"

type record =
  { sha256 : string
  ; uri : string
  ; byte_size : int
  ; compressed_size : int
  ; existed : bool
  }
[@@deriving sexp_of, equal]

let sha256_hex s = Digestif.SHA256.(digest_string s |> to_hex)
let is_lower_hex c = Char.is_digit c || (Char.( >= ) c 'a' && Char.( <= ) c 'f')

let validate_digest digest =
  let norm = String.lowercase digest in
  if String.length norm = 64 && String.for_all norm ~f:is_lower_hex
  then Ok norm
  else Error (sprintf "invalid SHA-256 digest: %S" digest)
;;

let join_parts parts ~init = List.fold parts ~init ~f:Filename.concat

let path_for ~root ~digest =
  match validate_digest digest with
  | Error _ as err -> err
  | Ok norm ->
    let p1 = String.sub norm ~pos:0 ~len:2 in
    let p2 = String.sub norm ~pos:2 ~len:2 in
    Ok (join_parts [ "cas"; "sha256"; p1; p2; norm ^ ".zst" ] ~init:root)
;;

let file_uri path =
  let rec absolute p =
    match Posix.realpath p with
    | resolved -> resolved
    | exception Posix.Unix_error (Posix.ENOENT, _, _) ->
      Filename.concat (absolute (Filename.dirname p)) (Filename.basename p)
  in
  let escaped =
    String.concat_map (absolute path) ~f:(function
      | ('a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '/' | '.' | '-' | '_' | '~') as c ->
        String.of_char c
      | c -> sprintf "%%%02X" (Char.to_int c))
  in
  "file://" ^ escaped
;;

let uri_for ?uri_prefix ~root digest =
  match validate_digest digest with
  | Error _ as err -> err
  | Ok norm ->
    let p1 = String.sub norm ~pos:0 ~len:2 in
    let p2 = String.sub norm ~pos:2 ~len:2 in
    (match uri_prefix with
     | Some prefix ->
       let clean = String.rstrip prefix ~drop:(Char.equal '/') in
       Ok (sprintf "%s/%s/%s/%s.zst" clean p1 p2 norm)
     | None ->
       let path = join_parts [ "cas"; "sha256"; p1; p2; norm ^ ".zst" ] ~init:root in
       (try Ok (file_uri path) with
        | Posix.Unix_error (err, fn, arg) ->
          Error (sprintf "%s(%s): %s" fn arg (Posix.error_message err))))
;;

let exists ~root ~digest =
  match path_for ~root ~digest with
  | Error _ -> false
  | Ok path ->
    (match Sys_unix.file_exists ~follow_symlinks:true path with
     | `Yes -> true
     | `No | `Unknown -> false)
;;

let decompress_checked ~digest blob =
  try
    let raw = zstd_decompress blob in
    let actual = sha256_hex raw in
    if String.equal actual digest
    then Ok raw
    else Error (sprintf "CAS integrity mismatch for %s: got %s" digest actual)
  with
  | Zstd_error msg -> Error (sprintf "zstd error for %s: %s" digest msg)
;;

let quarantine_corrupt path bad =
  let bad_prefix = String.prefix (sha256_hex bad) 16 in
  let damaged = sprintf "%s.damaged-%s" path bad_prefix in
  (* Preserve the original until replacement is durable; an earlier attempt
     may already have made the quarantine link. *)
  try Posix.link path damaged with
  | Posix.Unix_error (Posix.EEXIST, _, _) ->
    if not (String.equal (In_channel.read_all damaged) bad)
    then raise (Sys_error ("CAS quarantine collision: " ^ damaged))
;;

let publish parent dest compressed =
  let tmp, out =
    Stdlib.Filename.open_temp_file
      ~temp_dir:parent
      ~mode:[ Stdlib.Open_binary ]
      ".cas-"
      ".tmp"
  in
  Exn.protect
    ~finally:(fun () ->
      Stdlib.close_out_noerr out;
      try Posix.unlink tmp with
      | Posix.Unix_error (Posix.ENOENT, _, _) -> ())
    ~f:(fun () ->
      Out_channel.output_string out compressed;
      Out_channel.flush out;
      Posix.fsync (Posix.descr_of_out_channel out);
      Out_channel.close out;
      Posix.rename tmp dest)
;;

let with_dir parent f =
  let dir = Posix.openfile parent [ Posix.O_RDONLY; Posix.O_CLOEXEC ] 0 in
  Exn.protect ~finally:(fun () -> Posix.close dir) ~f:(fun () -> f dir)
;;

let with_parent ~root parent f =
  Core_unix.mkdir_p parent;
  with_dir parent (fun dir ->
    Core_unix.flock_blocking dir Core_unix.Flock_command.lock_exclusive;
    let result = f dir in
    (* A prior writer may have died after rename. Also sync on deduplication,
       including the directory entries leading from the store root to the shard. *)
    Posix.fsync dir;
    let rec sync_parents p =
      let above = Filename.dirname p in
      with_dir above Posix.fsync;
      if not (String.equal above root || String.equal above p) then sync_parents above
    in
    sync_parents parent;
    result)
;;

let put ?uri_prefix ?(level = 9) ~root raw =
  let digest = sha256_hex raw in
  match path_for ~root ~digest, uri_for ?uri_prefix ~root digest with
  | Error msg, _ | _, Error msg -> Error msg
  | Ok dest, Ok uri ->
    (try
       let parent = Filename.dirname dest in
       with_parent
         ~root:(Filename.dirname (Filename.concat root "cas"))
         parent
         (fun dir ->
            let already_valid =
              match Posix.lstat dest with
              | exception Posix.Unix_error (Posix.ENOENT, _, _) -> None
              | { st_kind = Posix.S_REG; _ } ->
                let blob = In_channel.read_all dest in
                (match decompress_checked ~digest blob with
                 | Ok _ -> Some (String.length blob)
                 | Error _ ->
                   quarantine_corrupt dest blob;
                   Posix.fsync dir;
                   None)
              | _ -> raise (Sys_error ("not a regular CAS object: " ^ dest))
            in
            match already_valid with
            | Some compressed_size ->
              Ok
                { sha256 = digest
                ; uri
                ; byte_size = String.length raw
                ; compressed_size
                ; existed = true
                }
            | None ->
              let compressed = zstd_compress raw level in
              publish parent dest compressed;
              Ok
                { sha256 = digest
                ; uri
                ; byte_size = String.length raw
                ; compressed_size = String.length compressed
                ; existed = false
                })
     with
     | Zstd_error msg -> Error (sprintf "zstd compression failed: %s" msg)
     | Sys_error msg -> Error msg
     | Core_unix.Unix_error (err, fn, arg) ->
       Error (sprintf "%s(%s): %s" fn arg (Core_unix.Error.message err)))
;;

let get ~root digest =
  match path_for ~root ~digest, validate_digest digest with
  | Error msg, _ | _, Error msg -> Error msg
  | Ok path, Ok norm ->
    (match Sys_unix.file_exists ~follow_symlinks:true path with
     | `No | `Unknown -> Error (sprintf "CAS object not found: %s" norm)
     | `Yes ->
       (try
          let blob = In_channel.read_all path in
          decompress_checked ~digest:norm blob
        with
        | Sys_error msg -> Error msg
        | Core_unix.Unix_error (err, fn, arg) ->
          Error (sprintf "%s(%s): %s" fn arg (Core_unix.Error.message err))))
;;

let verify ~root digest =
  match get ~root digest with
  | Ok _ -> true
  | Error _ -> false
;;

let to_yojson rec_ =
  `Assoc
    [ "sha256", `String rec_.sha256
    ; "uri", `String rec_.uri
    ; "byte_size", `Int rec_.byte_size
    ; "compressed_size", `Int rec_.compressed_size
    ; "existed", `Bool rec_.existed
    ]
;;
