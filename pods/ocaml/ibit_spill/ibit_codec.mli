(** Streaming zstd and LZ4-frame codecs with constant memory: a decoder holds its window
    (at most 128 MiB for zstd, one block for LZ4), never the object. *)

(** Malformed input. *)
exception Corrupt of string

(** Input that is empty or stops inside a frame. *)
exception Truncated of string

type decoder

(** [buffer] is the size of the input and output buffers, 64 KiB by default.
    [max_window_log] caps a zstd frame's window (default 27, 128 MiB). *)
val zstd_decoder : ?buffer:int -> ?max_window_log:int -> unit -> decoder

val lz4_decoder : ?buffer:int -> unit -> decoder

(** Decode the next chunk into {!output} and return its length, or 0 at a clean end of
    input. [fill b] reads up to [Bytes.length b] input bytes into [b] and returns the
    count, 0 at the end. Any number of frames may follow each other. *)
val pull : decoder -> fill:(bytes -> int) -> int

val output : decoder -> bytes

(** Frames decoded so far. *)
val frames : decoder -> int

type encoder

(** One zstd frame with a content checksum. *)
val zstd_encoder : ?level:int -> ?window_log:int -> unit -> encoder

(** Encode [b.[off .. off+len-1]], passing output chunks to the callback. *)
val encode : encoder -> bytes -> int -> int -> (bytes -> int -> unit) -> unit

(** Close the frame. *)
val close : encoder -> (bytes -> int -> unit) -> unit

(** Whole strings, for fixtures. *)

val zstd_compress : ?level:int -> string -> string
val lz4_compress : string -> string
