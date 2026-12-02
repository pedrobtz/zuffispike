#define R_NO_REMAP
#include <R.h>
#include <Rinternals.h>
#include <R_ext/Rdynload.h>
#include <R_ext/Visibility.h>

SEXP spike_info(void);
SEXP spike_direct(SEXP);
SEXP spike_ffi(SEXP);
SEXP spike_plan(SEXP);
SEXP spike_loop(SEXP, SEXP);
SEXP spike_closure_add(SEXP, SEXP);
SEXP spike_qsort(SEXP, SEXP, SEXP);
SEXP spike_i128(void);

static const R_CallMethodDef calls[] = {
    {"spike_info", (DL_FUNC)&spike_info, 0},
    {"spike_direct", (DL_FUNC)&spike_direct, 1},
    {"spike_ffi", (DL_FUNC)&spike_ffi, 1},
    {"spike_plan", (DL_FUNC)&spike_plan, 1},
    {"spike_loop", (DL_FUNC)&spike_loop, 2},
    {"spike_closure_add", (DL_FUNC)&spike_closure_add, 2},
    {"spike_qsort", (DL_FUNC)&spike_qsort, 3},
    {"spike_i128", (DL_FUNC)&spike_i128, 0},
    {NULL, NULL, 0}};

void attribute_visible R_init_zuffispike(DllInfo *dll) {
  R_registerRoutines(dll, NULL, calls, NULL, NULL);
  R_useDynamicSymbols(dll, FALSE);
  R_forceSymbols(dll, TRUE);
}
