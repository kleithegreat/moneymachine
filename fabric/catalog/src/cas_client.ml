open Core

type t =
  { root : string
  ; uri_prefix : string option
  ; level : int
  }

let create ?uri_prefix ?(level = 9) root =
  { root
  ; uri_prefix = Option.map uri_prefix ~f:(String.rstrip ~drop:(Char.equal '/'))
  ; level
  }
;;

let sha256_hex raw = Digestif.SHA256.(to_hex (digest_string raw))

let args t =
  [ "cas-put"; "--root"; Pyval.path_absolute t.root; "--level"; Int.to_string t.level ]
  @ Option.value_map t.uri_prefix ~default:[] ~f:(fun p -> [ "--uri-prefix"; p ])
;;

let mmfabric t extra raw =
  let r = Proc.run "mmfabric" (args t @ extra) ~stdin:raw in
  if r.status <> 0 then raise (Catalog.Rejected (String.strip r.stderr));
  r.stdout
;;

let artifact_of_json raw json : Catalog.artifact =
  let open Yojson.Safe.Util in
  let record : Catalog.artifact =
    { sha256 = member "sha256" json |> to_string
    ; uri = member "uri" json |> to_string
    ; byte_size = member "byte_size" json |> to_int
    ; compressed_size = member "compressed_size" json |> to_int
    }
  in
  if
    record.byte_size <> String.length raw
    || not (String.equal record.sha256 (sha256_hex raw))
  then raise (Catalog.Rejected "CAS batch returned mismatched evidence");
  record
;;

let put t raw = artifact_of_json raw (Yojson.Safe.from_string (mmfabric t [] raw))

let frame raw =
  let header = Bytes.create 4 in
  Stdlib.Bytes.set_int32_be header 0 (Int32.of_int_exn (String.length raw));
  Bytes.to_string header ^ raw
;;

let put_batch t batch =
  if List.sum (module Int) batch ~f:String.length > 8 * 1024 * 1024
  then List.map batch ~f:(put t)
  else (
    let out = mmfabric t [ "--framed" ] (String.concat (List.map batch ~f:frame)) in
    let lines = String.split_lines out in
    match List.zip batch lines with
    | Ok pairs ->
      List.map pairs ~f:(fun (raw, line) ->
        artifact_of_json raw (Yojson.Safe.from_string line))
    | Unequal_lengths -> raise (Catalog.Rejected "CAS batch returned mismatched evidence"))
;;

let put_many t payloads =
  List.chunks_of payloads ~length:128 |> List.concat_map ~f:(put_batch t)
;;
