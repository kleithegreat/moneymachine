/* Benchmark harness only: reap a child and return its exit status and peak
   resident set (ru_maxrss, KiB), which /proc cannot give after the child exits. */
#include <sys/resource.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <caml/alloc.h>
#include <caml/fail.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>

CAMLprim value mm2_bench_wait_rss(value pid)
{
    CAMLparam1(pid);
    CAMLlocal1(result);
    int status;
    struct rusage usage;
    if (wait4(Int_val(pid), &status, 0, &usage) < 0)
        caml_failwith("bench wait4 failed");
    result = caml_alloc_tuple(2);
    Store_field(result, 0, Val_int(WIFEXITED(status) ? WEXITSTATUS(status) : -1));
    Store_field(result, 1, Val_long(usage.ru_maxrss));
    CAMLreturn(result);
}
