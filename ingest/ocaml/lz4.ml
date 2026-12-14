(* LZ4 frames (liblz4): decoding as Python's [lz4.frame.decompress], and one-frame encoding for fixtures. *)

external decompress : string -> string = "mm_lz4_frame_decompress"
external compress : string -> string = "mm_lz4_frame_compress"
