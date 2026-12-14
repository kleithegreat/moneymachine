/* C stubs for the ingest port: flock(2) for the writer lock, and liblz4's frame decoder for the archive. */
#include <errno.h>
#include <string.h>
#include <sys/file.h>
#include <lz4frame.h>
#include <caml/alloc.h>
#include <caml/fail.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>
#include <caml/threads.h>
#include <caml/unixsupport.h>

/* true if the lock was taken; false if another open file description holds it. */
value mm_flock_exclusive(value fd)
{
  CAMLparam1(fd);
  if (flock(Int_val(fd), LOCK_EX | LOCK_NB) == 0) CAMLreturn(Val_true);
  if (errno == EWOULDBLOCK) CAMLreturn(Val_false);
  uerror("flock", Nothing);
}

/* The first LZ4 frame of src, decoded; bytes after it are ignored, as Python's lz4.frame.decompress ignores
   them. Raises Failure on a malformed or truncated frame. */
value mm_lz4_frame_decompress(value src)
{
  CAMLparam1(src);
  CAMLlocal1(out);
  size_t len = caml_string_length(src);
  char *in = malloc(len ? len : 1);
  if (in == NULL) caml_raise_out_of_memory();
  memcpy(in, String_val(src), len);
  LZ4F_dctx *ctx;
  if (LZ4F_isError(LZ4F_createDecompressionContext(&ctx, LZ4F_VERSION))) {
    free(in);
    caml_failwith("lz4: cannot create a decompression context");
  }
  size_t cap = len * 4 + 65536, used = 0;
  char *buf = malloc(cap);
  const char *err = NULL;
  size_t pos = 0, hint = 1;
  caml_release_runtime_system();
  if (buf == NULL) err = "lz4: out of memory";
  while (err == NULL && pos < len && hint != 0) {
    if (cap - used < 65536) {
      char *grown = realloc(buf, cap * 2);
      if (grown == NULL) { err = "lz4: out of memory"; break; }
      buf = grown;
      cap *= 2;
    }
    size_t dst = cap - used, srcn = len - pos;
    hint = LZ4F_decompress(ctx, buf + used, &dst, in + pos, &srcn, NULL);
    if (LZ4F_isError(hint)) { err = LZ4F_getErrorName(hint); break; }
    used += dst;
    pos += srcn;
    if (srcn == 0 && dst == 0) { err = "lz4: no progress"; break; }
  }
  /* hint is 0 only at the end of a frame; anything else means the input stopped inside one. */
  if (err == NULL && (len == 0 || hint != 0)) err = "lz4: truncated frame";
  caml_acquire_runtime_system();
  LZ4F_freeDecompressionContext(ctx);
  free(in);
  if (err != NULL) {
    free(buf);
    caml_failwith(err);
  }
  out = caml_alloc_initialized_string(used, buf);
  free(buf);
  CAMLreturn(out);
}

/* One LZ4 frame holding src, with liblz4's default preferences: the tests' fixtures. */
value mm_lz4_frame_compress(value src)
{
  CAMLparam1(src);
  CAMLlocal1(out);
  size_t len = caml_string_length(src);
  size_t cap = LZ4F_compressFrameBound(len, NULL);
  char *buf = malloc(cap);
  if (buf == NULL) caml_raise_out_of_memory();
  size_t n = LZ4F_compressFrame(buf, cap, String_val(src), len, NULL);
  if (LZ4F_isError(n)) {
    free(buf);
    caml_failwith(LZ4F_getErrorName(n));
  }
  out = caml_alloc_initialized_string(n, buf);
  free(buf);
  CAMLreturn(out);
}
