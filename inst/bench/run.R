# Spike report for one leg: questions 3, 6 and 7 (zuffi roadmap Stage 0).
# Usage: Rscript inst/bench/run.R <out.md>
args <- commandArgs(trailingOnly = TRUE)
out <- if (length(args)) args[[1]] else stdout()
library(zuffispike)

lines <- character()
add <- function(...) lines <<- c(lines, paste0(...))
try_msg <- function(expr) {
  tryCatch(expr, error = function(e) paste("ERROR:", conditionMessage(e)))
}

info <- spike_info()
add("### Build")
add("")
add("| field | value |")
add("| --- | --- |")
for (k in names(info)) add("| ", k, " | ", format(info[[k]]), " |")
add("")

add("### Q3 closures")
add("")
q3a <- try_msg(spike_closure_add(2L, 40L))
x <- c(3, 1, 2, -5, 10, 0.5, -1e300, 7)
q3b <- try_msg(spike_qsort(x, function(a, b) sign(a - b)))
add("- C handler, `int (*)(int, int)`: ",
    if (identical(q3a, 42L)) "pass" else paste("**fail**:", format(q3a)))
add("- `qsort()` with an R comparator, against `sort()`: ",
    if (identical(q3b, sort(x))) "pass" else paste("**fail**:", format(q3b)))
add("")

add("### Q6 call overhead, `double f(double)`")
add("")
ns <- function(expr, n, reps = 5) {
  e <- substitute(expr)
  env <- parent.frame()
  t <- vapply(seq_len(reps), function(i) {
    system.time(eval(e, env))[["elapsed"]]
  }, numeric(1))
  1e9 * stats::median(t) / n
}
nc <- 1e7
c_loop <- c(
  direct = ns(spike_loop(0, nc), nc),
  ffi_call = ns(spike_loop(1, nc), nc),
  call_plan = ns(spike_loop(2, nc), nc)
)
nr <- 1e6
r_loop <- c(
  direct = ns(for (i in seq_len(nr)) spike_direct(1), nr),
  ffi_call = ns(for (i in seq_len(nr)) spike_ffi(1), nr),
  call_plan = ns(for (i in seq_len(nr)) spike_plan(1), nr)
)
add("Median of 5 runs, ns per call. C loop: ", format(nc, big.mark = ",", scientific = FALSE),
    " calls inside one `.Call`. R loop: ", format(nr, big.mark = ",", scientific = FALSE),
    " R calls, each a `.Call`.")
add("")
add("| path | C loop | R loop | R loop / direct `.Call` |")
add("| --- | --- | --- | --- |")
for (k in names(c_loop)) {
  add("| ", k, " | ", sprintf("%.1f", c_loop[[k]]), " | ",
      sprintf("%.0f", r_loop[[k]]), " | ",
      sprintf("%.2f", r_loop[[k]] / r_loop[["direct"]]), " |")
}
add("")

add("### Q7 `__int128` by value")
add("")
q7 <- try_msg(spike_i128())
if (is.list(q7)) {
  add("- `int, __int128, double, __int128 -> __int128`: ",
      if (isTRUE(q7$equal)) "pass" else "**fail**",
      " (direct `", q7$direct, "`, libffi `", q7$ffi, "`)")
} else {
  add("- ", q7)
}
add("")

add("### Q5 UniFFI by hand")
add("")
lib_path <- Sys.getenv("ZUFFISPIKE_UNIFFI_LIB")
if (!nzchar(lib_path)) {
  add("- not run: no fixture library on this leg")
} else {
  ns_ <- "zuffi_fixture"
  call <- function(fn, args, ret) {
    try_msg(spike_uniffi_call(lib, ns_, fn, args, ret))
  }
  lib <- try_msg(spike_uniffi_open(lib_path))
  meta <- try_msg(spike_uniffi_meta(lib, ns_, "greet"))
  greet <- call("greet", list(charToRaw("R")), "rb")
  text <- call("check_text",
               list(charToRaw(enc2utf8("h\u00e9llo, w\u00f6rld \U0001F980"))),
               "i8")
  div <- call("checked_div", list(1L, 0L), "i32")
  pan <- call("panics", list(charToRaw("from R")), "i32")
  verdict <- function(ok) if (isTRUE(ok)) "pass" else "**fail**"
  add("- contract version ", format(meta$contract_version),
      ", checksum of `greet` ", format(meta$checksums[[1]]))
  add("- `RustBuffer` in and out by value: ",
      verdict(identical(rawToChar(greet$value), "Hello, R!")))
  add("- non-ASCII bytes as Rust received them: ",
      verdict(identical(text$value, 1L)))
  add("- typed error through `RustCallStatus`: ",
      verdict(identical(div$code, 1L) &&
                identical(readBin(div$error, "integer", size = 4,
                                  endian = "big"), 1L)))
  add("- panic caught, message returned: ",
      verdict(identical(pan$code, 2L) &&
                identical(rawToChar(pan$error), "from R")))
}
add("")

writeLines(lines, out)
