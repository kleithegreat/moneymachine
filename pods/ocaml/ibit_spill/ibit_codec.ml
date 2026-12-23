(* Streaming codecs; contract in ibit_codec.mli. *)

type zd
type zc
type ld

external zd_new : int -> zd = "mm_ibit_zd_new"

external zd_step
  :  zd
  -> bytes
  -> int
  -> int
  -> bytes
  -> int * int * int
  = "mm_ibit_zd_step"

external zc_new : int -> int -> zc = "mm_ibit_zc_new"

external zc_step
  :  zc
  -> bytes
  -> int
  -> int
  -> bytes
  -> bool
  -> int * int * int
  = "mm_ibit_zc_step_byte" "mm_ibit_zc_step"

external ld_new : unit -> ld = "mm_ibit_ld_new"

external ld_step
  :  ld
  -> bytes
  -> int
  -> int
  -> bytes
  -> int * int * int
  = "mm_ibit_ld_step"

external lz4_bound : int -> int = "mm_ibit_lz4_bound"
external lz4_frame : string -> bytes -> int = "mm_ibit_lz4_frame"

exception Corrupt of string
exception Truncated of string

let chunk = 65_536

type decoder =
  { step : bytes -> int -> int -> bytes -> int * int * int
  ; inb : bytes
  ; out : bytes
  ; mutable ipos : int
  ; mutable ilen : int
  ; mutable full : bool (* the last step filled [out], so the codec may hold more *)
  ; mutable ended : bool
  ; mutable count : int
  ; mutable open_frame : bool
  }

let decoder ?(buffer = chunk) step =
  { step
  ; inb = Bytes.create buffer
  ; out = Bytes.create buffer
  ; ipos = 0
  ; ilen = 0
  ; full = false
  ; ended = false
  ; count = 0
  ; open_frame = false
  }
;;

let zstd_decoder ?buffer ?(max_window_log = 27) () =
  let c = zd_new max_window_log in
  decoder ?buffer (fun b off len dst -> zd_step c b off len dst)
;;

let lz4_decoder ?buffer () =
  let c = ld_new () in
  decoder ?buffer (fun b off len dst -> ld_step c b off len dst)
;;

let output d = d.out
let frames d = d.count

let rec pull d ~fill =
  if d.ilen = 0 && not d.full
  then
    if d.ended
    then (
      if d.open_frame then raise (Truncated "ends inside a compressed frame");
      if d.count = 0 then raise (Truncated "no compressed frame");
      0)
    else (
      let n = fill d.inb in
      if n < 0 || n > Bytes.length d.inb then invalid_arg "Ibit_codec.pull: fill";
      d.ipos <- 0;
      d.ilen <- n;
      if n = 0 then d.ended <- true;
      pull d ~fill)
  else (
    let used, made, hint =
      try d.step d.inb d.ipos d.ilen d.out with
      | Failure m -> raise (Corrupt m)
    in
    if used = 0 && made = 0 && d.ilen > 0 && hint <> 0
    then raise (Corrupt "decoder made no progress");
    d.ipos <- d.ipos + used;
    d.ilen <- d.ilen - used;
    if hint = 0
    then (
      d.count <- d.count + 1;
      d.open_frame <- false;
      d.full <- false)
    else (
      d.open_frame <- true;
      d.full <- made = Bytes.length d.out);
    if made > 0 then made else pull d ~fill)
;;

type encoder =
  { zc : zc
  ; eout : bytes
  }

let zstd_encoder ?(level = 3) ?(window_log = 0) () =
  { zc = zc_new level window_log; eout = Bytes.create chunk }
;;

let encode e b off len f =
  if off < 0 || len < 0 || off > Bytes.length b - len
  then invalid_arg "Ibit_codec.encode: range";
  let rec go off len =
    if len > 0
    then (
      let used, made, _ = zc_step e.zc b off len e.eout false in
      if made > 0 then f e.eout made;
      go (off + used) (len - used))
  in
  go off len
;;

let close e f =
  let rec go () =
    let _, made, left = zc_step e.zc Bytes.empty 0 0 e.eout true in
    if made > 0 then f e.eout made;
    if left > 0 then go ()
  in
  go ()
;;

let zstd_compress ?level s =
  let b = Buffer.create (64 + (String.length s / 4)) in
  let e = zstd_encoder ?level () in
  let add buf n = Buffer.add_subbytes b buf 0 n in
  encode e (Bytes.unsafe_of_string s) 0 (String.length s) add;
  close e add;
  Buffer.contents b
;;

let lz4_compress s =
  let b = Bytes.create (lz4_bound (String.length s)) in
  let n = lz4_frame s b in
  Bytes.sub_string b 0 n
;;
