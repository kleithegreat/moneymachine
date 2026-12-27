/* OCaml Unix has no statvfs. Return counters available to the recorder,
   not the privileged user's free blocks or the filesystem's block size. */
#include <errno.h>
#include <stdint.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <caml/alloc.h>
#include <caml/fail.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>
#include <caml/unixsupport.h>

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

/* stat(2)'s st_mtim as nanoseconds since the epoch, exactly as Python's
   st_mtime_ns (ops/maintenance/mirror.ml manifests); raises Unix.Unix_error. */
CAMLprim value mm_mtime_ns(value path)
{
  CAMLparam1(path);
  struct stat st;
  if (stat(String_val(path), &st) < 0)
    caml_uerror("stat", path);
  CAMLreturn(caml_copy_int64((int64_t)st.st_mtim.tv_sec * 1000000000 + st.st_mtim.tv_nsec));
}
