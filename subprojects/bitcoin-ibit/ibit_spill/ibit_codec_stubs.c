/* Streaming zstd and LZ4-frame steps for ibit_codec.ml. The OCaml side owns every buffer
   and checks every offset; no stub allocates on the OCaml heap while it holds a pointer
   into one, and the runtime lock is held throughout, so the buffers cannot move. */
#include <stdlib.h>
#include <string.h>
#include <lz4frame.h>
#include <zstd.h>
#include <caml/alloc.h>
#include <caml/custom.h>
#include <caml/fail.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>

#define Zd(v) (*(ZSTD_DCtx **)Data_custom_val(v))
#define Zc(v) (*(ZSTD_CCtx **)Data_custom_val(v))
#define Ld(v) (*(LZ4F_dctx **)Data_custom_val(v))

static void zd_free(value v) { ZSTD_freeDCtx(Zd(v)); }
static void zc_free(value v) { ZSTD_freeCCtx(Zc(v)); }
static void ld_free(value v) { LZ4F_freeDecompressionContext(Ld(v)); }

#define OPS(name, id, fin)                                                              \
  static struct custom_operations name = {                                             \
    id, fin, custom_compare_default, custom_hash_default, custom_serialize_default,    \
    custom_deserialize_default, custom_compare_ext_default, custom_fixed_length_default }

OPS(zd_ops, "mm.ibit.zstd.dctx", zd_free);
OPS(zc_ops, "mm.ibit.zstd.cctx", zc_free);
OPS(ld_ops, "mm.ibit.lz4.dctx", ld_free);

static value step_result(size_t consumed, size_t produced, size_t hint)
{
  value r = caml_alloc_small(3, 0);
  Field(r, 0) = Val_long(consumed);
  Field(r, 1) = Val_long(produced);
  Field(r, 2) = Val_long(hint);
  return r;
}

value mm_ibit_zd_new(value max_window_log)
{
  CAMLparam1(max_window_log);
  CAMLlocal1(v);
  ZSTD_DCtx *c = ZSTD_createDCtx();
  if (c == NULL) caml_failwith("zstd: out of memory");
  size_t e = ZSTD_DCtx_setParameter(c, ZSTD_d_windowLogMax, Int_val(max_window_log));
  if (ZSTD_isError(e)) { ZSTD_freeDCtx(c); caml_failwith(ZSTD_getErrorName(e)); }
  v = caml_alloc_custom_mem(&zd_ops, sizeof c, 1 << 18);
  Zd(v) = c;
  CAMLreturn(v);
}

/* (consumed, produced, hint); hint 0 means that a frame just ended and was flushed. */
value mm_ibit_zd_step(value ctx, value src, value pos, value len, value dst)
{
  CAMLparam5(ctx, src, pos, len, dst);
  ZSTD_inBuffer in = { Bytes_val(src) + Long_val(pos), (size_t)Long_val(len), 0 };
  ZSTD_outBuffer out = { Bytes_val(dst), caml_string_length(dst), 0 };
  size_t hint = ZSTD_decompressStream(Zd(ctx), &out, &in);
  if (ZSTD_isError(hint)) caml_failwith(ZSTD_getErrorName(hint));
  CAMLreturn(step_result(in.pos, out.pos, hint));
}

value mm_ibit_zc_new(value level, value window_log)
{
  CAMLparam2(level, window_log);
  CAMLlocal1(v);
  ZSTD_CCtx *c = ZSTD_createCCtx();
  if (c == NULL) caml_failwith("zstd: out of memory");
  size_t e = ZSTD_CCtx_setParameter(c, ZSTD_c_compressionLevel, Int_val(level));
  if (!ZSTD_isError(e)) e = ZSTD_CCtx_setParameter(c, ZSTD_c_checksumFlag, 1);
  if (!ZSTD_isError(e) && Int_val(window_log) > 0)
    e = ZSTD_CCtx_setParameter(c, ZSTD_c_windowLog, Int_val(window_log));
  if (ZSTD_isError(e)) { ZSTD_freeCCtx(c); caml_failwith(ZSTD_getErrorName(e)); }
  v = caml_alloc_custom_mem(&zc_ops, sizeof c, 1 << 20);
  Zc(v) = c;
  CAMLreturn(v);
}

/* (consumed, produced, bytes still to flush). With [ending], the frame is closed. */
value mm_ibit_zc_step(value ctx, value src, value pos, value len, value dst, value ending)
{
  CAMLparam5(ctx, src, pos, len, dst);
  CAMLxparam1(ending);
  ZSTD_inBuffer in = { Bytes_val(src) + Long_val(pos), (size_t)Long_val(len), 0 };
  ZSTD_outBuffer out = { Bytes_val(dst), caml_string_length(dst), 0 };
  size_t left = ZSTD_compressStream2(Zc(ctx), &out, &in,
                                     Bool_val(ending) ? ZSTD_e_end : ZSTD_e_continue);
  if (ZSTD_isError(left)) caml_failwith(ZSTD_getErrorName(left));
  CAMLreturn(step_result(in.pos, out.pos, left));
}

value mm_ibit_zc_step_byte(value *a, int n)
{
  (void)n;
  return mm_ibit_zc_step(a[0], a[1], a[2], a[3], a[4], a[5]);
}

value mm_ibit_ld_new(value unit)
{
  CAMLparam1(unit);
  CAMLlocal1(v);
  LZ4F_dctx *c;
  if (LZ4F_isError(LZ4F_createDecompressionContext(&c, LZ4F_VERSION)))
    caml_failwith("lz4: out of memory");
  v = caml_alloc_custom_mem(&ld_ops, sizeof c, 1 << 18);
  Ld(v) = c;
  CAMLreturn(v);
}

value mm_ibit_ld_step(value ctx, value src, value pos, value len, value dst)
{
  CAMLparam5(ctx, src, pos, len, dst);
  size_t in = (size_t)Long_val(len), out = caml_string_length(dst);
  size_t hint =
    LZ4F_decompress(Ld(ctx), Bytes_val(dst), &out, Bytes_val(src) + Long_val(pos), &in, NULL);
  if (LZ4F_isError(hint)) caml_failwith(LZ4F_getErrorName(hint));
  CAMLreturn(step_result(in, out, hint));
}

/* One whole LZ4 frame with a content checksum, for synthetic fixtures. */
value mm_ibit_lz4_bound(value n)
{
  CAMLparam1(n);
  LZ4F_preferences_t p;
  memset(&p, 0, sizeof p);
  p.frameInfo.contentChecksumFlag = LZ4F_contentChecksumEnabled;
  CAMLreturn(Val_long(LZ4F_compressFrameBound((size_t)Long_val(n), &p)));
}

value mm_ibit_lz4_frame(value src, value dst)
{
  CAMLparam2(src, dst);
  LZ4F_preferences_t p;
  memset(&p, 0, sizeof p);
  p.frameInfo.contentChecksumFlag = LZ4F_contentChecksumEnabled;
  size_t n = LZ4F_compressFrame(Bytes_val(dst), caml_string_length(dst), String_val(src),
                                caml_string_length(src), &p);
  if (LZ4F_isError(n)) caml_failwith(LZ4F_getErrorName(n));
  CAMLreturn(Val_long(n));
}
