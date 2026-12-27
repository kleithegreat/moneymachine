open Core

(* uuid.NAMESPACE_URL, 6ba7b811-9dad-11d1-80b4-00c04fd430c8, as bytes. *)
let namespace_url = "\x6b\xa7\xb8\x11\x9d\xad\x11\xd1\x80\xb4\x00\xc0\x4f\xd4\x30\xc8"

let canonical_uuid parts =
  if List.is_empty parts then invalid_arg "canonical_uuid requires at least one part";
  let name = String.concat ~sep:"::" parts in
  let digest = Digestif.SHA1.(to_raw_string (digest_string (namespace_url ^ name))) in
  let b = Bytes.of_string (String.prefix digest 16) in
  let set i f = Bytes.set b i (Char.of_int_exn (f (Char.to_int (Bytes.get b i)))) in
  set 6 (fun x -> x land 0x0f lor 0x50);
  set 8 (fun x -> x land 0x3f lor 0x80);
  let hex =
    Bytes.to_string b |> String.concat_map ~f:(fun c -> sprintf "%02x" (Char.to_int c))
  in
  sprintf
    "%s-%s-%s-%s-%s"
    (String.sub hex ~pos:0 ~len:8)
    (String.sub hex ~pos:8 ~len:4)
    (String.sub hex ~pos:12 ~len:4)
    (String.sub hex ~pos:16 ~len:4)
    (String.sub hex ~pos:20 ~len:12)
;;
