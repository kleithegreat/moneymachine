(* LZ4 frames (liblz4): decoding as Python's [lz4.frame.decompress], and one-frame encoding for fixtures.
   Buffers are OCaml's, sized first, so the C stubs allocate nothing that could leak. *)

external decoded_size : string -> int -> int = "mm_lz4_frame_decoded_size"
external decode_into : string -> bytes -> unit = "mm_lz4_frame_decode_into"
external bound : int -> int = "mm_lz4_frame_bound"
external encode_into : string -> bytes -> int = "mm_lz4_frame_encode_into"

(* 1 GiB: an hour of one coin's books decodes to tens of MB. *)
let max_decoded = 1 lsl 30

(* The first frame of [s], decoded; bytes after it are ignored. [Failure] on a malformed or truncated frame
   or one decoding to more than [max] bytes (at most [Sys.max_string_length]). *)
let decompress ?(max = max_decoded) s =
  let n = decoded_size s (min max Sys.max_string_length) in
  let b = Bytes.create n in
  decode_into s b;
  Bytes.unsafe_to_string b
;;

let compress s =
  let b = Bytes.create (bound (String.length s)) in
  let n = encode_into s b in
  Bytes.sub_string b 0 n
;;
