/* B4's reference with MPFR's correctly rounded exp and log (refmm-mpfr).
 *
 * Linked into refmm with -Wl,--wrap=exp -Wl,--wrap=log, so every call to the C library's exp and
 * log (Lean's Float.exp and Float.log compile to them) comes here instead; nothing else in the
 * reference changes. This is the reference's own binding, written from MPFR's manual and the
 * binding contract of audit/program/briefs/3-kernel-v2.md step 5 test 12 (binary64 exponent range,
 * one rounding of a subnormal, canonical quiet NaN); it shares no code with the kernel.
 *
 * Invariant: the result is the binary64 nearest (ties to even) to the exact exp(x) or log(x),
 * with IEEE 754's overflow, underflow and subnormals. MPFR with precision 53 and exponent range
 * [-1073, 1024] is binary64 except that its subnormal range still carries 53 bits;
 * mpfr_subnormalize rounds those to the subnormal grid, given the ternary value of the first
 * rounding, so a subnormal result is rounded once.
 */
#include <gmp.h>
#include <mpfr.h>
#include <stdint.h>
#include <string.h>

static double of_bits(uint64_t b)
{
  double d;
  memcpy(&d, &b, sizeof d);
  return d;
}

static uint64_t to_bits(double d)
{
  uint64_t b;
  memcpy(&b, &d, sizeof b);
  return b;
}

#define QNAN UINT64_C(0x7FF8000000000000)
#define PINF UINT64_C(0x7FF0000000000000)
#define NINF UINT64_C(0xFFF0000000000000)

/* op 0: exp, op 1: log. */
double ref_mpfr_eval(int op, double x)
{
  uint64_t b = to_bits(x);
  int negative = (b >> 63) != 0;
  uint64_t magnitude = b & ~(UINT64_C(1) << 63);
  if (magnitude > PINF) return of_bits(QNAN); /* NaN */
  if (op == 0) {
    if (magnitude == PINF) return negative ? 0.0 : of_bits(PINF);
    if (magnitude == 0) return 1.0;
  } else {
    if (magnitude == 0) return of_bits(NINF); /* log(+-0) = -inf */
    if (negative) return of_bits(QNAN);
    if (magnitude == PINF) return of_bits(PINF);
    if (b == UINT64_C(0x3FF0000000000000)) return 0.0; /* log(1) = +0 */
  }
  mpfr_exp_t emin = mpfr_get_emin();
  mpfr_exp_t emax = mpfr_get_emax();
  mpfr_set_emin(-1073);
  mpfr_set_emax(1024);
  mpfr_t a, r;
  mpfr_init2(a, 53);
  mpfr_init2(r, 53);
  mpfr_set_d(a, x, MPFR_RNDN); /* exact: a binary64 fits */
  int t = op == 0 ? mpfr_exp(r, a, MPFR_RNDN) : mpfr_log(r, a, MPFR_RNDN);
  t = mpfr_subnormalize(r, t, MPFR_RNDN);
  (void)t;
  double y = mpfr_get_d(r, MPFR_RNDN); /* exact: r is on binary64's grid */
  mpfr_clear(a);
  mpfr_clear(r);
  mpfr_set_emin(emin);
  mpfr_set_emax(emax);
  return y;
}

double __wrap_exp(double x) { return ref_mpfr_eval(0, x); }
double __wrap_log(double x) { return ref_mpfr_eval(1, x); }
