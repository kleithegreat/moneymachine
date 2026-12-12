/* OCaml Unix has no statvfs. Return counters available to the recorder,
   not the privileged user's free blocks or the filesystem's block size. */
#include <errno.h>
#include <stdint.h>
#include <string.h>
#include <sys/statvfs.h>
#include <caml/alloc.h>
#include <caml/fail.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>

CAMLprim value mm_statvfs(value path)
{
  CAMLparam1(path);
  CAMLlocal2(result, field);
  struct statvfs s;
  if (statvfs(String_val(path), &s) < 0)
    caml_raise_sys_error(caml_copy_string(strerror(errno)));
  if (!s.f_frsize || s.f_bavail > INT64_MAX / s.f_frsize ||
      s.f_blocks > INT64_MAX / s.f_frsize ||
      s.f_favail > INT64_MAX || s.f_files > INT64_MAX)
    caml_raise_sys_error(caml_copy_string("invalid statvfs counters"));
  int64_t counters[] = {
    (int64_t)s.f_bavail * s.f_frsize, (int64_t)s.f_blocks * s.f_frsize,
    s.f_favail, s.f_files
  };
  result = caml_alloc_tuple(4);
  for (int i = 0; i < 4; i++) {
    field = caml_copy_int64(counters[i]);
    Store_field(result, i, field);
  }
  CAMLreturn(result);
}
