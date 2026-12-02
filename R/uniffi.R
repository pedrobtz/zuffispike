#' Question 5: a UniFFI crate called by hand
#'
#' `spike_uniffi_open()` loads a UniFFI 0.33 `cdylib`; it is never
#' unloaded. `spike_uniffi_meta()` returns the contract version and the
#' checksums of the named functions. `spike_uniffi_call()` calls
#' `uniffi_<ns>_fn_func_<fn>` through libffi: raw vectors go as
#' `RustBuffer`s, single integers as `int32_t`, and `ret` is one of
#' `"void"`, `"rb"`, `"i8"`, `"i32"`, `"i64"`.
#'
#' @param path Path to the shared library.
#' @param lib Handle from `spike_uniffi_open()`.
#' @param ns The crate's namespace.
#' @param fns,fn Function names.
#' @param args List of raw vectors and single integers.
#' @param ret Return type.
#' @return `list(code, value, error)` for `spike_uniffi_call()`.
#' @name spike_uniffi
#' @export
spike_uniffi_open <- function(path) {
  .Call(C_spike_uniffi_open, normalizePath(path, mustWork = TRUE))
}

#' @rdname spike_uniffi
#' @export
spike_uniffi_meta <- function(lib, ns, fns) {
  .Call(C_spike_uniffi_meta, lib, ns, fns)
}

#' @rdname spike_uniffi
#' @export
spike_uniffi_call <- function(lib, ns, fn, args, ret) {
  .Call(C_spike_uniffi_call, lib, ns, fn, args, ret)
}
