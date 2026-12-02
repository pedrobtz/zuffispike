/* Question 5: call a UniFFI 0.33 crate's scaffolding by hand through
   libffi, with no generated bindings. The layouts and signatures below are
   those of the C header UniFFI generates for Swift. Throwaway: a long jump
   out of an R allocation between a Rust call and the matching free leaks
   that buffer, which zuffi's runtime must not. */
#define R_NO_REMAP
#include <R.h>
#include <Rinternals.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "fficonfig.h"
#include <ffi.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <dlfcn.h>
#endif

typedef struct {
  uint64_t capacity;
  uint64_t len;
  uint8_t *data;
} RustBuffer;

typedef struct {
  int32_t len;
  const uint8_t *data;
} ForeignBytes;

typedef struct {
  int8_t code;
  RustBuffer error_buf;
} RustCallStatus;

static ffi_type *rb_elements[] = {&ffi_type_uint64, &ffi_type_uint64,
                                  &ffi_type_pointer, NULL};
static ffi_type rb_type = {0, 0, FFI_TYPE_STRUCT, rb_elements};
static ffi_type *fb_elements[] = {&ffi_type_sint32, &ffi_type_pointer, NULL};
static ffi_type fb_type = {0, 0, FFI_TYPE_STRUCT, fb_elements};

typedef void (*fn_ptr)(void);

/* The library is never unloaded (zuffi design D11). */
SEXP spike_uniffi_open(SEXP path) {
  const char *p = Rf_translateChar(STRING_ELT(path, 0));
#ifdef _WIN32
  HMODULE lib = LoadLibraryA(p);
  if (lib == NULL)
    Rf_error("cannot load '%s': error %lu", p, (unsigned long)GetLastError());
  return R_MakeExternalPtr((void *)lib, R_NilValue, R_NilValue);
#else
  void *lib = dlopen(p, RTLD_NOW | RTLD_LOCAL);
  if (lib == NULL) Rf_error("cannot load '%s': %s", p, dlerror());
  return R_MakeExternalPtr(lib, R_NilValue, R_NilValue);
#endif
}

/* Object and function pointers converted through memcpy, which ISO C
   allows and -pedantic does not flag. */
static fn_ptr symbol(SEXP lib, const char *fmt, const char *ns,
                     const char *fn) {
  char name[256];
  void *handle = R_ExternalPtrAddr(lib);
  fn_ptr f;
  if (handle == NULL) Rf_error("library handle is NULL");
  if (snprintf(name, sizeof name, fmt, ns, fn) >= (int)sizeof name)
    Rf_error("symbol name too long");
#ifdef _WIN32
  FARPROC p = GetProcAddress((HMODULE)handle, name);
#else
  void *p = dlsym(handle, name);
#endif
  if (p == NULL) Rf_error("symbol not found: %s", name);
  memcpy(&f, &p, sizeof f);
  return f;
}

static void call(fn_ptr f, ffi_type *rtype, unsigned n, ffi_type **atypes,
                 void *ret, void **avalues) {
  ffi_cif cif;
  if (ffi_prep_cif(&cif, FFI_DEFAULT_ABI, n, rtype, atypes) != FFI_OK)
    Rf_error("ffi_prep_cif failed");
  ffi_call(&cif, f, ret, avalues);
}

static const char *str1(SEXP x) { return CHAR(STRING_ELT(x, 0)); }

/* The contract version and each function's checksum, as the generated
   bindings of every language check them at load. */
SEXP spike_uniffi_meta(SEXP lib, SEXP ns, SEXP fns) {
  ffi_arg r;
  R_xlen_t n = XLENGTH(fns);
  call(symbol(lib, "ffi_%s_uniffi_contract_version%s", str1(ns), ""),
       &ffi_type_uint32, 0, NULL, &r, NULL);
  int contract = (int)(uint32_t)r;
  SEXP sums = PROTECT(Rf_allocVector(INTSXP, n));
  for (R_xlen_t i = 0; i < n; i++) {
    call(symbol(lib, "uniffi_%s_checksum_func_%s", str1(ns),
                CHAR(STRING_ELT(fns, i))),
         &ffi_type_uint16, 0, NULL, &r, NULL);
    INTEGER(sums)[i] = (int)(uint16_t)r;
  }
  Rf_setAttrib(sums, R_NamesSymbol, fns);
  const char *names[] = {"contract_version", "checksums", ""};
  SEXP out = PROTECT(Rf_mkNamed(VECSXP, names));
  SET_VECTOR_ELT(out, 0, Rf_ScalarInteger(contract));
  SET_VECTOR_ELT(out, 1, sums);
  UNPROTECT(2);
  return out;
}

static RustBuffer rb_from_raw(SEXP lib, const char *ns, SEXP raw) {
  if (XLENGTH(raw) > INT32_MAX) Rf_error("buffer too long");
  ForeignBytes fb = {(int32_t)XLENGTH(raw), RAW(raw)};
  RustCallStatus st;
  memset(&st, 0, sizeof st);
  RustCallStatus *stp = &st;
  RustBuffer out;
  ffi_type *at[] = {&fb_type, &ffi_type_pointer};
  void *av[] = {&fb, &stp};
  call(symbol(lib, "ffi_%s_rustbuffer_from_bytes%s", ns, ""), &rb_type, 2,
       at, &out, av);
  if (st.code != 0) Rf_error("rustbuffer_from_bytes: status %d", st.code);
  return out;
}

static void rb_free(SEXP lib, const char *ns, RustBuffer rb) {
  RustCallStatus st;
  memset(&st, 0, sizeof st);
  RustCallStatus *stp = &st;
  ffi_type *at[] = {&rb_type, &ffi_type_pointer};
  void *av[] = {&rb, &stp};
  call(symbol(lib, "ffi_%s_rustbuffer_free%s", ns, ""), &ffi_type_void, 2,
       at, NULL, av);
  if (st.code != 0) Rf_error("rustbuffer_free: status %d", st.code);
}

/* Copies a buffer Rust returned into a raw vector, then frees it. */
static SEXP rb_take(SEXP lib, const char *ns, RustBuffer rb) {
  if (rb.len > (uint64_t)R_XLEN_T_MAX) Rf_error("buffer too long");
  SEXP out = PROTECT(Rf_allocVector(RAWSXP, (R_xlen_t)rb.len));
  if (rb.len > 0) memcpy(RAW(out), rb.data, (size_t)rb.len);
  rb_free(lib, ns, rb);
  UNPROTECT(1);
  return out;
}

#define MAX_ARGS 8

/* Calls uniffi_<ns>_fn_func_<fn>. Each argument is a raw vector, passed
   as a RustBuffer that Rust takes ownership of, or an integer, passed as
   int32_t. ret is one of "void", "rb", "i8", "i32", "i64". Returns
   list(code, value, error): the RustCallStatus code, the return value (a
   raw vector for "rb"), and the error buffer's bytes. */
SEXP spike_uniffi_call(SEXP lib, SEXP ns_, SEXP fn_, SEXP args, SEXP ret_) {
  const char *ns = str1(ns_), *ret = str1(ret_);
  R_xlen_t n = XLENGTH(args);
  if (n > MAX_ARGS) Rf_error("too many arguments");
  ffi_type *at[MAX_ARGS + 1];
  void *av[MAX_ARGS + 1];
  RustBuffer rbs[MAX_ARGS];
  int32_t ints[MAX_ARGS];
  for (R_xlen_t i = 0; i < n; i++) {
    SEXP a = VECTOR_ELT(args, i);
    if (TYPEOF(a) == RAWSXP) {
      rbs[i] = rb_from_raw(lib, ns, a);
      at[i] = &rb_type;
      av[i] = &rbs[i];
    } else if (TYPEOF(a) == INTSXP && XLENGTH(a) == 1) {
      ints[i] = INTEGER(a)[0];
      at[i] = &ffi_type_sint32;
      av[i] = &ints[i];
    } else {
      Rf_error("argument %d: raw vector or one integer", (int)i + 1);
    }
  }
  RustCallStatus st;
  memset(&st, 0, sizeof st);
  RustCallStatus *stp = &st;
  at[n] = &ffi_type_pointer;
  av[n] = &stp;

  ffi_type *rtype;
  if (!strcmp(ret, "void")) rtype = &ffi_type_void;
  else if (!strcmp(ret, "rb")) rtype = &rb_type;
  else if (!strcmp(ret, "i8")) rtype = &ffi_type_sint8;
  else if (!strcmp(ret, "i32")) rtype = &ffi_type_sint32;
  else if (!strcmp(ret, "i64")) rtype = &ffi_type_sint64;
  else Rf_error("unknown return type '%s'", ret);

  /* libffi widens integer returns narrower than a register to ffi_arg. */
  union {
    RustBuffer rb;
    ffi_sarg sarg;
    int64_t i64;
  } rv;
  memset(&rv, 0, sizeof rv);
  call(symbol(lib, "uniffi_%s_fn_func_%s", ns, str1(fn_)), rtype,
       (unsigned)n + 1, at, &rv, av);

  const char *names[] = {"code", "value", "error", ""};
  SEXP out = PROTECT(Rf_mkNamed(VECSXP, names));
  SET_VECTOR_ELT(out, 0, Rf_ScalarInteger(st.code));
  if (st.code == 0) {
    if (rtype == &rb_type)
      SET_VECTOR_ELT(out, 1, rb_take(lib, ns, rv.rb));
    else if (rtype == &ffi_type_sint8 || rtype == &ffi_type_sint32)
      SET_VECTOR_ELT(out, 1, Rf_ScalarInteger((int)rv.sarg));
    else if (rtype == &ffi_type_sint64) {
      if (rv.i64 > ((int64_t)1 << 53) || rv.i64 < -((int64_t)1 << 53))
        Rf_error("i64 result not exact as a double");
      SET_VECTOR_ELT(out, 1, Rf_ScalarReal((double)rv.i64));
    }
  }
  if (st.error_buf.data != NULL)
    SET_VECTOR_ELT(out, 2, rb_take(lib, ns, st.error_buf));
  UNPROTECT(1);
  return out;
}
