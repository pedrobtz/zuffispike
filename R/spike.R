#' zuffi Stage 0 probes
#'
#' Throwaway entry points for the spike's questions 3, 6 and 7. See
#' `RESULTS.md`.
#'
#' @param x A number.
#' @param a,b Integers.
#' @param mode 0 direct, 1 `ffi_call()`, 2 call plan.
#' @param n Number of calls.
#' @param cmp An R comparator, `function(a, b)` returning a negative, zero or
#'   positive integer.
#' @return See the source.
#' @name spike
NULL

#' @rdname spike
#' @export
spike_info <- function() .Call(C_spike_info)

#' @rdname spike
#' @export
spike_direct <- function(x) .Call(C_spike_direct, x)

#' @rdname spike
#' @export
spike_ffi <- function(x) .Call(C_spike_ffi, x)

#' @rdname spike
#' @export
spike_plan <- function(x) .Call(C_spike_plan, x)

#' @rdname spike
#' @export
spike_loop <- function(mode, n) .Call(C_spike_loop, mode, n)

#' @rdname spike
#' @export
spike_closure_add <- function(a, b) .Call(C_spike_closure_add, a, b)

#' @rdname spike
#' @export
spike_qsort <- function(x, cmp) .Call(C_spike_qsort, x, cmp, environment())

#' @rdname spike
#' @export
spike_i128 <- function() .Call(C_spike_i128)
