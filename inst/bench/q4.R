# Spike question 4 for one leg: upstream c2mir as ffi_include()'s
# preprocessor, against the system compiler (zuffi roadmap Stage 0).
#
# Usage: Rscript inst/bench/q4.R <out.md> [details-dir]
#
# Needs the c2mir-pp tool (tools/c2mir/build.sh) in ZUFFISPIKE_C2MIR_PP.
# sqlite3.h, zstd.h and uv.h are looked up in ZUFFISPIKE_Q4_INCLUDE (a
# path list), the compiler's search list and the usual package prefixes,
# then copied into one staging directory so that both preprocessors see
# the same files and the library's own declarations can be told apart
# from the system's.
#
# For each header the table compares three runs:
#   cc       `R CMD config CC` -E, the oracle (design §8);
#   c2mir    c2mir -E as is (no __GNUC__), given the compiler's system
#            include directories minus its private ones (lib/gcc,
#            lib/clang), since c2mir has no search list on Windows and the
#            macOS default is the command-line tools SDK, not the
#            compiler's;
#   c2mir+G  the same with __GNUC__=4, __GNUC_MINOR__=2 (design Q7: what
#            clang defines).
# and records whether c2mir gets through with only its built-in search
# list (no system directories given).
args <- commandArgs(trailingOnly = TRUE)
out <- if (length(args)) args[[1]] else stdout()
details <- if (length(args) >= 2) args[[2]] else tempfile("q4-")
dir.create(details, showWarnings = FALSE, recursive = TRUE)
library(zuffispike)

lines <- character()
add <- function(...) lines <<- c(lines, paste0(...))
# c2mir writes "file:line:col: warning -- ..." for a warning and
# "file:line:col: ..." for an error; cc writes "error:".
err_lines <- function(m) m[nzchar(m) & !grepl("warning", m) & !grepl("^In file included|^ +|^[0-9]+ (error|warning)", m)]
first_err <- function(r) {
  e <- err_lines(r$messages)
  if (length(e)) e[1] else paste0("exit status ", r$status, ", no error line")
}
md_escape <- function(x) gsub("|", "\\|", x, fixed = TRUE)
clip <- function(x, n = 140) ifelse(nchar(x) > n, paste0(substr(x, 1, n), "..."), x)

tool <- Sys.getenv("ZUFFISPIKE_C2MIR_PP")
add("### Q4 c2mir as a preprocessor")
add("")
if (!nzchar(tool) || !file.exists(tool)) {
  add("- c2mir-pp: **not built** (", if (nzchar(tool)) tool else "ZUFFISPIKE_C2MIR_PP unset", ")")
  writeLines(lines, out)
  quit(save = "no")
}

cc_dirs <- zuffispike:::spike_cc_include_dirs()
private <- grepl("/lib/(gcc|clang)/|/lib64/(gcc|clang)/|include-fixed|/clang/[0-9]+/include$", cc_dirs)
sys_dirs <- cc_dirs[!private & dir.exists(cc_dirs)]

pfx <- c("/opt/homebrew/opt", "/usr/local/opt")
extra <- strsplit(Sys.getenv("ZUFFISPIKE_Q4_INCLUDE"), .Platform$path.sep)[[1]]
cand <- unique(c(extra[nzchar(extra)],
                 file.path(rep(pfx, each = 3), c("sqlite", "zstd", "libuv"), "include"),
                 cc_dirs,
                 "/usr/include", "/usr/local/include",
                 "C:/msys64/ucrt64/include", "C:/msys64/mingw64/include"))
cand <- cand[dir.exists(cand)]
find_header <- function(h) {
  hit <- cand[file.exists(file.path(cand, h))]
  if (length(hit)) hit[[1]] else NA_character_
}

stage <- file.path(tempdir(), "q4stage")
dir.create(stage, showWarnings = FALSE)
headers <- c("sqlite3.h", "zstd.h", "uv.h")
found <- vapply(headers, find_header, "")
for (h in headers[!is.na(found)]) {
  d <- found[[h]]
  file.copy(file.path(d, h), stage, overwrite = TRUE)
  if (h == "zstd.h" && file.exists(file.path(d, "zstd_errors.h"))) {
    file.copy(file.path(d, "zstd_errors.h"), stage, overwrite = TRUE)
  }
  if (h == "uv.h") file.copy(file.path(d, "uv"), stage, recursive = TRUE, overwrite = TRUE)
}
version_of <- function(h) {
  f <- file.path(stage, h)
  if (!file.exists(f)) return("")
  x <- readLines(f, warn = FALSE)
  v <- switch(h,
    sqlite3.h = sub('.*"(.*)".*', "\\1", grep("#define SQLITE_VERSION ", x, value = TRUE)),
    zstd.h = paste(sub(".*[[:space:]]([0-9]+)[[:space:]]*.*$", "\\1",
                       grep("#define ZSTD_VERSION_(MAJOR|MINOR|RELEASE) ", x, value = TRUE)),
                   collapse = "."),
    uv.h = {
      y <- readLines(file.path(stage, "uv", "version.h"), warn = FALSE)
      paste(sub(".*[[:space:]]([0-9]+)[[:space:]]*$", "\\1",
                grep("#define UV_VERSION_(MAJOR|MINOR|PATCH) ", y, value = TRUE)),
            collapse = ".")
    })
  paste(v, collapse = "")
}

add("- c2mir: upstream vnmakarov/mir `", readLines(file.path(dirname(tool), "mir", "COMMIT"), warn = FALSE)[1],
    "` with file includes on (tools/c2mir), preprocess-only, as a standalone tool")
add("- c2mir is given the compiler's system include directories: ",
    if (length(sys_dirs)) paste0("`", sys_dirs, "`", collapse = ", ") else "none")
add("- compiler-private directories not given to c2mir: ",
    if (any(private)) paste0("`", cc_dirs[private], "`", collapse = ", ") else "none")
add("- Q7 mode `c2mir+G` defines `__GNUC__=4 __GNUC_MINOR__=2 __GNUC_PATCHLEVEL__=1`")
add("")
add("| header | found in | version |")
add("| --- | --- | --- |")
for (h in headers) add("| ", h, " | ", if (is.na(found[[h]])) "**not found**" else paste0("`", found[[h]], "`"),
                       " | ", version_of(h), " |")
add("")

gnuc <- c(`__GNUC__` = "4", `__GNUC_MINOR__` = "2", `__GNUC_PATCHLEVEL__` = "1")
is_target <- function(f) !is.na(f) & grepl("q4stage", f, fixed = TRUE)
summ <- list()
diff_lines <- character()
dadd <- function(...) diff_lines <<- c(diff_lines, paste0(...))

for (h in headers[!is.na(found)]) {
  runs <- list(
    cc = spike_cc_pp(h, stage),
    c2mir = spike_c2mir_pp(h, c(stage, sys_dirs), tool = tool),
    `c2mir+G` = spike_c2mir_pp(h, c(stage, sys_dirs), gnuc, tool = tool)
  )
  # A run that fails on a missing header is retried with an empty stub
  # for each header c2mir cannot open, to see what else stands in the way
  # (on Windows, gcc's own x86intrin.h, which zuffi could ship as a stub).
  for (m in c("c2mir", "c2mir+G")) {
    if (runs[[m]]$ok) next
    stubs <- file.path(tempdir(), paste0("q4stubs-", m))
    unlink(stubs, recursive = TRUE)
    dir.create(stubs)
    made <- character()
    r <- runs[[m]]
    for (k in 1:10) {
      miss <- unique(sub(".*error in opening file ([^ ]+).*", "\\1",
                         grep("error in opening file", r$messages, value = TRUE)))
      miss <- setdiff(miss, made)
      if (!length(miss)) break
      for (f in miss) {
        dir.create(dirname(file.path(stubs, f)), showWarnings = FALSE, recursive = TRUE)
        writeLines("/* empty stub (spike Q4) */", file.path(stubs, f))
      }
      made <- c(made, miss)
      r <- spike_c2mir_pp(h, c(stage, sys_dirs, stubs), if (m == "c2mir+G") gnuc else character(), tool = tool)
      if (r$ok) break
    }
    if (length(made)) {
      runs[[paste0(m, ", empty stubs for ", paste(made, collapse = " "))]] <- r
    }
  }
  bare <- spike_c2mir_pp(h, stage, tool = tool)
  base <- sub("[.]h$", "", h)
  for (m in names(runs)) {
    writeLines(runs[[m]]$text, file.path(details, paste0(base, ".", gsub("[^A-Za-z0-9+.-]", "_", m), ".i")))
    writeLines(runs[[m]]$messages, file.path(details, paste0(base, ".", gsub("[^A-Za-z0-9+.-]", "_", m), ".log")))
  }
  tabs <- lapply(runs, function(r) if (r$ok) spike_decl_table(r$text) else NULL)
  cc_tab <- tabs$cc
  layout_re <- "@packed|@aligned(\\([^)]*\\))?|pack\\([^)]*\\)"
  layout <- function(t) vapply(regmatches(t, gregexpr(layout_re, t)),
                               function(x) paste(sort(x), collapse = " "), "")
  su <- function(t) t[t$kind %in% c("struct", "union"), , drop = FALSE]
  cc_su <- if (is.null(cc_tab)) NULL else su(cc_tab)
  cc_packed <- if (is.null(cc_su)) character() else cc_su$name[nzchar(layout(cc_su$type))]
  for (m in names(runs)) {
    r <- runs[[m]]
    tab <- tabs[[m]]
    row <- list(header = h, mode = m, ok = r$ok, lines = length(r$text),
                warnings = sum(grepl("warning", r$messages)),
                errors_pp = if (r$ok) 0L else length(err_lines(r$messages)),
                first_error = if (r$ok) "" else first_err(r))
    if (!is.null(tab)) {
      tgt <- is_target(tab$file)
      row$rows_target <- sum(tgt)
      row$rows_system <- sum(!tgt)
      row$parse_errors <- length(attr(tab, "errors"))
      fired <- spike_packed_check(r$text)
      row$packed_fired <- length(fired)
      row$fired_files <- fired
      if (m != "cc" && !is.null(cc_tab)) {
        d <- spike_compare_tables(cc_tab, tab)
        dt <- is_target(d$file)
        row$diff_target <- sum(dt)
        row$diff_target_real <- sum(dt & !d$same_resolved)
        row$diff_system <- sum(!dt)
        row$diff_system_real <- sum(!dt & !d$same_resolved)
        row$only_cc <- sum(!dt & is.na(d$b))
        row$only_c2mir <- sum(!dt & is.na(d$a))
        # Structs whose packed, aligned or #pragma pack cc keeps and this
        # run loses (the check of §4.3 looks for packed only).
        my_su <- su(tab)
        both <- intersect(cc_packed, my_su$name)
        lost <- both[layout(cc_su$type[match(both, cc_su$name)]) != layout(my_su$type[match(both, my_su$name)])]
        row$unpacked <- length(lost)
        row$lost <- lost
        # Is each firing a true positive: does cc pack a struct of that file?
        cc_packed_files <- unique(cc_tab$file[cc_tab$kind %in% c("struct", "union") &
                                               grepl("@packed|pack\\(", cc_tab$type)])
        row$fired_true <- sum(fired %in% cc_packed_files |
                              normalizePath(fired, "/", FALSE) %in% normalizePath(cc_packed_files, "/", FALSE))
        lost_files <- unique(cc_tab$file[cc_tab$name %in% lost])
        row$missed <- sum(!normalizePath(lost_files, "/", FALSE) %in% normalizePath(fired, "/", FALSE))
        if (nrow(d)) {
          dadd("#### ", h, ": cc against ", m)
          dadd("")
          real <- d[!d$same_resolved & !(is.na(d$a) | is.na(d$b)), , drop = FALSE]
          tg <- d[dt, , drop = FALSE]
          dadd("- in the library's own headers: ", nrow(tg), " (", sum(!tg$same_resolved), " after resolving typedefs)")
          if (nrow(tg)) {
            dadd("")
            dadd("| kind | name | cc | ", m, " |")
            dadd("| --- | --- | --- | --- |")
            for (k in seq_len(min(40, nrow(tg)))) {
              dadd("| ", tg$kind[k], " | `", tg$name[k], "` | `", md_escape(clip(tg$a[k])), "` | `", md_escape(clip(tg$b[k])), "` |")
            }
          }
          sd <- d[!dt, , drop = FALSE]
          dadd("- in system headers: ", nrow(sd), ", of which only in cc ", sum(is.na(sd$b)),
               ", only in ", m, " ", sum(is.na(sd$a)), ", in both but different ",
               sum(!is.na(sd$a) & !is.na(sd$b)), " (", sum(!is.na(sd$a) & !is.na(sd$b) & !sd$same_resolved),
               " after resolving typedefs)")
          if (any(is.na(sd$b))) {
            top <- sort(table(basename(sd$file[is.na(sd$b)])), decreasing = TRUE)
            dadd("  - files of the rows only in cc: ",
                 paste0(names(top)[seq_len(min(12, length(top)))], " (", top[seq_len(min(12, length(top)))], ")", collapse = ", "))
          }
          if (any(is.na(sd$a))) {
            x <- sd[is.na(sd$a), , drop = FALSE]
            dadd("  - only in ", m, ": ", paste0("`", x$name[seq_len(min(15, nrow(x)))], "`", collapse = ", "))
          }
          sreal <- sd[!is.na(sd$a) & !is.na(sd$b) & !sd$same_resolved, , drop = FALSE]
          if (nrow(sreal)) {
            dadd("")
            dadd("| kind | name | file | cc | ", m, " |")
            dadd("| --- | --- | --- | --- | --- |")
            for (k in seq_len(min(25, nrow(sreal)))) {
              dadd("| ", sreal$kind[k], " | `", sreal$name[k], "` | ", basename(sreal$file[k]), " | `",
                   md_escape(clip(sreal$a[k], 90)), "` | `", md_escape(clip(sreal$b[k], 90)), "` |")
            }
          }
          if (length(lost)) dadd("- structs whose packed/aligned/pack cc keeps and ", m, " loses: ", paste0("`", lost, "`", collapse = ", "))
          if (length(fired)) dadd("- packed check (§4.3) fires on: ", paste0("`", basename(fired), "`", collapse = ", "))
          if (length(attr(tab, "errors"))) {
            dadd("- parse errors: ", length(attr(tab, "errors")))
            for (e in head(attr(tab, "errors"), 5)) dadd("  - `", md_escape(clip(e, 200)), "`")
          }
          dadd("")
        }
      }
    }
    if (!r$ok) {
      dadd("#### ", h, ": ", m, " **failed**")
      dadd("")
      dadd("```")
      dadd("exit status ", r$status)
      e <- err_lines(r$messages)
      if (!length(e)) e <- c("(no error line; the last messages:)", tail(r$messages, 6))
      for (x in head(e, 8)) dadd(x)
      dadd("```")
      dadd("")
    }
    summ[[length(summ) + 1L]] <- row
  }
  summ[[length(summ) + 1L]] <- list(header = h, mode = "c2mir, built-in search only",
                                    ok = bare$ok, lines = length(bare$text),
                                    warnings = sum(grepl("warning", bare$messages)),
                                    errors_pp = if (bare$ok) 0L else sum(grepl("error", bare$messages)),
                                    first_error = if (bare$ok) "" else first_err(bare))
}

g <- function(x, k) if (is.null(x[[k]])) "" else format(x[[k]])
add("| header | run | through | lines | warnings | rows (lib / sys) | parse errors | diffs vs cc, lib (real) | diffs vs cc, sys (real) | packed check fires (true) | layout attributes lost (missed by check) |")
add("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |")
for (s in summ) {
  add("| ", s$header, " | ", s$mode, " | ", if (isTRUE(s$ok)) "yes" else "**no**",
      " | ", s$lines, " | ", s$warnings, " | ",
      if (!is.null(s$rows_target)) paste0(s$rows_target, " / ", s$rows_system) else "", " | ",
      g(s, "parse_errors"), " | ",
      if (!is.null(s$diff_target)) paste0(s$diff_target, " (", s$diff_target_real, ")") else "", " | ",
      if (!is.null(s$diff_system)) paste0(s$diff_system, " (", s$diff_system_real, ")") else "", " | ",
      if (!is.null(s$packed_fired)) paste0(s$packed_fired, if (!is.null(s$fired_true)) paste0(" (", s$fired_true, ")")) else "", " | ",
      if (!is.null(s$unpacked)) paste0(s$unpacked, " (", s$missed, ")") else "", " |")
  if (!is.null(s$first_error) && !is.na(s$first_error) && nzchar(s$first_error)) {
    add("|  | first error | `", md_escape(clip(s$first_error, 160)), "` | | | | | | | | |")
  }
}
add("")
add("\"real\": still different after replacing typedef names by what they name. ",
    "\"true\": files where cc packs a struct. \"layout attributes lost\": structs whose ",
    "packed, aligned or #pragma pack cc keeps and c2mir loses; \"missed\": their files where ",
    "the check did not fire.")
add("")
lines <- c(lines, diff_lines)
writeLines(lines, out)
