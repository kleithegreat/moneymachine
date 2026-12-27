/* C stubs for the ingest port: flock(2) for the writer lock, and liblz4's frame codec for the archive.
   No stub allocates memory that outlives it: the OCaml side allocates every result buffer, so an OCaml
   allocation failure cannot leak C memory. The runtime lock is held throughout, so the OCaml strings and
   bytes passed in cannot move. */
#include <errno.h>
#include <stdint.h>
#include <string.h>
#include <sys/file.h>
#include <lz4frame.h>
#include <caml/alloc.h>
#include <caml/fail.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>
#include <caml/unixsupport.h>

/* true if the lock was taken; false if another open file description holds it. */
value mm_flock_exclusive(value fd)
{
  CAMLparam1(fd);
  if (flock(Int_val(fd), LOCK_EX | LOCK_NB) == 0) CAMLreturn(Val_true);
  if (errno == EWOULDBLOCK) CAMLreturn(Val_false);
  uerror("flock", Nothing);
}

/* Decode the first LZ4 frame of src. With dst NULL, count the decoded bytes in a fixed scratch buffer and
   fail past max; otherwise write them into dst, which holds exactly that many. Bytes after the first frame
   are ignored, as Python's lz4.frame.decompress ignores them. Returns NULL or an error message (static). */
static const char *decode_first_frame(const char *src, size_t len, char *dst, size_t max, size_t *out)
{
  static __thread char scratch[65536];
  LZ4F_dctx *ctx;
  if (LZ4F_isError(LZ4F_createDecompressionContext(&ctx, LZ4F_VERSION)))
    return "lz4: cannot create a decompression context";
  const char *err = NULL;
  size_t pos = 0, used = 0, hint = 1;
  while (err == NULL && hint != 0) {
    if (pos == len) { err = "lz4: truncated frame"; break; }
    size_t room = dst == NULL ? sizeof scratch : max - used;
    size_t srcn = len - pos;
    hint = LZ4F_decompress(ctx, dst == NULL ? scratch : dst + used, &room, src + pos, &srcn, NULL);
    if (LZ4F_isError(hint)) { err = LZ4F_getErrorName(hint); break; }
    if (room > max - used) { err = "lz4: frame decodes past the size limit"; break; }
    used += room;
    pos += srcn;
    if (srcn == 0 && room == 0 && hint != 0) err = "lz4: no progress";
  }
  LZ4F_freeDecompressionContext(ctx);
  *out = used;
  return err;
}

/* The decoded size of src's first frame; Failure if it is malformed, truncated or larger than max. */
value mm_lz4_frame_decoded_size(value src, value max)
{
  CAMLparam2(src, max);
  size_t limit = (size_t)Long_val(max), used;
  const char *err = decode_first_frame(String_val(src), caml_string_length(src), NULL, limit, &used);
  if (err != NULL) caml_failwith(err);
  CAMLreturn(Val_long(used));
}

/* Decode src's first frame into dst, sized by mm_lz4_frame_decoded_size. */
value mm_lz4_frame_decode_into(value src, value dst)
{
  CAMLparam2(src, dst);
  size_t cap = caml_string_length(dst), used;
  const char *err = decode_first_frame(String_val(src), caml_string_length(src), (char *)Bytes_val(dst), cap, &used);
  if (err != NULL) caml_failwith(err);
  if (used != cap) caml_failwith("lz4: frame size changed between passes");
  CAMLreturn(Val_unit);
}

/* The most bytes one frame holding n bytes takes (liblz4's default preferences). */
value mm_lz4_frame_bound(value n)
{
  CAMLparam1(n);
  size_t bound = LZ4F_compressFrameBound((size_t)Long_val(n), NULL);
  if (LZ4F_isError(bound) || bound > (size_t)Max_long) caml_failwith("lz4: input too large");
  CAMLreturn(Val_long(bound));
}

/* Encode src as one frame into dst, sized by mm_lz4_frame_bound; the frame's length. */
value mm_lz4_frame_encode_into(value src, value dst)
{
  CAMLparam2(src, dst);
  size_t n = LZ4F_compressFrame(Bytes_val(dst), caml_string_length(dst), String_val(src), caml_string_length(src), NULL);
  if (LZ4F_isError(n)) caml_failwith(LZ4F_getErrorName(n));
  CAMLreturn(Val_long(n));
}
