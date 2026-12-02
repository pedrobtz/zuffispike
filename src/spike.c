/* zuffi Stage 0 probes for questions 3, 6 and 7 (roadmap Stage 0).
   Error handling is the minimum: this is a throwaway spike. */
#define R_NO_REMAP
#include <R.h>
#include <Rinternals.h>
#include <string.h>
#include <stdio.h>
#include "fficonfig.h"
#include <ffi.h>
#include "fixture.h"

int ffi_tramp_is_supported(void); /* libffi's tramp.h, not installed API */

/* Question 2: libffi's unreachable paths raise an R error, not abort(). */
void zuffispike_libffi_abort(void) {
  Rf_error("libffi reached a path it treats as unreachable (abort)");
}

static const char *closure_mechanism(void) {
#if defined(FFI_EXEC_TRAMPOLINE_TABLE)
  return "trampoline table (vm_remap of prebuilt pages)";
#elif defined(FFI_EXEC_STATIC_TRAMP)
  return ffi_tramp_is_supported()
    ? "static trampolines"
    : "static trampolines unsupported at run time; mmap fallback";
#elif defined(FFI_MMAP_EXEC_WRIT)
  return "writable+executable mmap, then a double-mapped temporary file";
#elif defined(_WIN64)
  return "VirtualAlloc, executable and writable";
#else
  return "dlmalloc over mmap";
#endif
}

SEXP spike_info(void) {
  const char *names[] = {"libffi_version", "target", "closure_mechanism",
                         "closure_size", "sizeof_long_double",
                         "int128_in_libffi", "call_plan_fast_path", ""};
  SEXP out = PROTECT(Rf_mkNamed(VECSXP, names));
  SET_VECTOR_ELT(out, 0, Rf_mkString(ffi_get_version()));
  SET_VECTOR_ELT(out, 1, Rf_mkString(ZUFFI_LIBFFI_TARGET));
  SET_VECTOR_ELT(out, 2, Rf_mkString(closure_mechanism()));
  SET_VECTOR_ELT(out, 3, Rf_ScalarInteger((int)ffi_get_closure_size()));
  SET_VECTOR_ELT(out, 4, Rf_ScalarInteger((int)sizeof(long double)));
#ifdef FFI_TARGET_HAS_INT128
  SET_VECTOR_ELT(out, 5, Rf_ScalarLogical(1));
#else
  SET_VECTOR_ELT(out, 5, Rf_ScalarLogical(0));
#endif
#if defined(__x86_64__) && !defined(_WIN64)
  SET_VECTOR_ELT(out, 6, Rf_ScalarLogical(1));
#else
  SET_VECTOR_ELT(out, 6, Rf_ScalarLogical(0));
#endif
  UNPROTECT(1);
  return out;
}

/* Question 6: double f(double), direct, through ffi_call, and through a
   call plan. */
static ffi_cif cif_dd;
static ffi_type *args_dd[1];
static ffi_call_plan *plan_dd;

static void prep_dd(void) {
  if (plan_dd) return;
  args_dd[0] = &ffi_type_double;
  if (ffi_prep_cif(&cif_dd, FFI_DEFAULT_ABI, 1, &ffi_type_double, args_dd) !=
      FFI_OK)
    Rf_error("ffi_prep_cif failed for double(double)");
  plan_dd = ffi_call_plan_alloc(&cif_dd);
  if (!plan_dd) Rf_error("ffi_call_plan_alloc failed");
}

SEXP spike_direct(SEXP x) { return Rf_ScalarReal(fx_twice(Rf_asReal(x))); }

SEXP spike_ffi(SEXP x) {
  prep_dd();
  double a = Rf_asReal(x), r;
  void *av[1] = {&a};
  ffi_call(&cif_dd, FFI_FN(fx_twice), &r, av);
  return Rf_ScalarReal(r);
}

SEXP spike_plan(SEXP x) {
  prep_dd();
  double a = Rf_asReal(x), r;
  void *av[1] = {&a};
  ffi_call_plan_invoke(plan_dd, FFI_FN(fx_twice), &r, av);
  return Rf_ScalarReal(r);
}

/* n calls in a C loop, so the R-side cost is paid once. mode: 0 direct,
   1 ffi_call, 2 call plan. Returns the sum, so no call is optimised out. */
SEXP spike_loop(SEXP mode_, SEXP n_) {
  int mode = Rf_asInteger(mode_);
  double n = Rf_asReal(n_), s = 0, a, r;
  void *av[1] = {&a};
  prep_dd();
  for (double i = 0; i < n; i++) {
    a = i;
    if (mode == 0)
      r = fx_twice(a);
    else if (mode == 1)
      ffi_call(&cif_dd, FFI_FN(fx_twice), &r, av);
    else
      ffi_call_plan_invoke(plan_dd, FFI_FN(fx_twice), &r, av);
    s += r;
  }
  return Rf_ScalarReal(s);
}

/* Question 3: a closure with a C handler, called as int (*)(int, int). */
static void add_handler(ffi_cif *cif, void *ret, void **args, void *ud) {
  (void)cif;
  (void)ud;
  *(ffi_arg *)ret = (ffi_arg)(*(int *)args[0] + *(int *)args[1]);
}

SEXP spike_closure_add(SEXP a, SEXP b) {
  static ffi_cif cif;
  static ffi_type *args[2];
  void *code = NULL;
  ffi_closure *cl = ffi_closure_alloc(sizeof(ffi_closure), &code);
  if (!cl) Rf_error("ffi_closure_alloc returned NULL");
  args[0] = args[1] = &ffi_type_sint;
  if (ffi_prep_cif(&cif, FFI_DEFAULT_ABI, 2, &ffi_type_sint, args) != FFI_OK ||
      ffi_prep_closure_loc(cl, &cif, add_handler, NULL, code) != FFI_OK) {
    ffi_closure_free(cl);
    Rf_error("ffi_prep_closure_loc failed");
  }
  int r = ((int (*)(int, int))code)(Rf_asInteger(a), Rf_asInteger(b));
  ffi_closure_free(cl);
  return Rf_ScalarInteger(r);
}

/* Question 3, end to end: qsort with an R comparator. An R error in the
   comparator would longjmp over qsort's frames; zuffi's D13 protocol is
   out of the spike's scope, so the tests never let it fail. */
typedef struct {
  SEXP fun, env;
} cmp_data;

static void cmp_handler(ffi_cif *cif, void *ret, void **args, void *ud) {
  (void)cif;
  cmp_data *d = ud;
  double a = **(const double **)args[0], b = **(const double **)args[1];
  SEXP ra = PROTECT(Rf_ScalarReal(a)), rb = PROTECT(Rf_ScalarReal(b));
  SEXP call = PROTECT(Rf_lang3(d->fun, ra, rb));
  int r = Rf_asInteger(Rf_eval(call, d->env));
  UNPROTECT(3);
  *(ffi_arg *)ret = (ffi_arg)r;
}

SEXP spike_qsort(SEXP x, SEXP fun, SEXP env) {
  static ffi_cif cif;
  static ffi_type *args[2];
  cmp_data d = {fun, env};
  void *code = NULL;
  ffi_closure *cl = ffi_closure_alloc(sizeof(ffi_closure), &code);
  if (!cl) Rf_error("ffi_closure_alloc returned NULL");
  args[0] = args[1] = &ffi_type_pointer;
  if (ffi_prep_cif(&cif, FFI_DEFAULT_ABI, 2, &ffi_type_sint, args) != FFI_OK ||
      ffi_prep_closure_loc(cl, &cif, cmp_handler, &d, code) != FFI_OK) {
    ffi_closure_free(cl);
    Rf_error("ffi_prep_closure_loc failed");
  }
  SEXP out = PROTECT(Rf_duplicate(Rf_coerceVector(x, REALSXP)));
  qsort(REAL(out), (size_t)XLENGTH(out), sizeof(double),
        (int (*)(const void *, const void *))code);
  ffi_closure_free(cl);
  UNPROTECT(1);
  return out;
}

/* Question 7: __int128 by value, as arguments and result. */
#if defined(__SIZEOF_INT128__) && defined(FFI_TARGET_HAS_INT128)
static void hex128(char *buf, size_t n, fx_int128 v) {
  fx_uint128 u = (fx_uint128)v;
  snprintf(buf, n, "%016llx%016llx", (unsigned long long)(u >> 64),
           (unsigned long long)(u & 0xffffffffffffffffULL));
}
#endif

SEXP spike_i128(void) {
#if defined(__SIZEOF_INT128__) && defined(FFI_TARGET_HAS_INT128)
  static ffi_cif cif;
  static ffi_type *args[4];
  args[0] = &ffi_type_sint;
  args[1] = &ffi_type_sint128;
  args[2] = &ffi_type_double;
  args[3] = &ffi_type_sint128;
  ffi_status st =
      ffi_prep_cif(&cif, FFI_DEFAULT_ABI, 4, &ffi_type_sint128, args);
  if (st != FFI_OK) return Rf_mkString("ffi_prep_cif refused the signature");
  int a = -3;
  fx_int128 b = ((fx_int128)1 << 100) + 12345, d = -((fx_int128)1 << 70) + 7;
  double c = 2.5;
  fx_int128 want = fx_i128(a, b, c, d), got = 0;
  void *av[4] = {&a, &b, &c, &d};
  ffi_call(&cif, FFI_FN(fx_i128), &got, av);
  char w[40], g[40];
  hex128(w, sizeof w, want);
  hex128(g, sizeof g, got);
  const char *names[] = {"direct", "ffi", "equal", ""};
  SEXP out = PROTECT(Rf_mkNamed(VECSXP, names));
  SET_VECTOR_ELT(out, 0, Rf_mkString(w));
  SET_VECTOR_ELT(out, 1, Rf_mkString(g));
  SET_VECTOR_ELT(out, 2, Rf_ScalarLogical(want == got));
  UNPROTECT(1);
  return out;
#else
  return Rf_mkString("no __int128 in this compiler or libffi target");
#endif
}
