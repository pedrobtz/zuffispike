# zuffi spike: results (zuffi Stage 0, pedrobtz/zuffi#2)

Filled in from CI runs on this repository. Each leg's raw report is in
its job summary (workflows `platforms` and `containers`); R CMD check
results are from `R-CMD-check` (r-actions `r-cmd-check.yml@v1`, full
profile).

Pending: question 4 (`c2mir` preprocessing) and question 5 (UniFFI by
hand) come in later pull requests.

## Q1. Does libffi 3.8.2 build from `Makevars`?

## Q2. Does it pass `R CMD check --as-cran` with no note?

Found before CI, on macOS x86-64 locally:

- `.S` files at the top of `src/` draw a WARNING ("unlikely file names
  for src files"); R CMD check looks only at the top level, so the
  assembly lives in `src/asm/`.
- libffi's `abort()` calls are in C and in the assembly jump tables of
  `unix64.S` and `win64.S`; `fficonfig.h` routes both to an R error.
- `java_raw_api.c` raises `-Wdeprecated-declarations`; it is not built.
- A `Makevars` with explicit rules needs `all: $(SHLIB)` before them, or
  make builds only the first rule's object.

## Q3. Closures

## Q6. Call overhead

## Q7. `__int128` by value

## Decision
