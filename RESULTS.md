# zuffi spike: results (zuffi Stage 0, pedrobtz/zuffi#2)

Run 2026-12-02 against libffi 3.8.2 (2026-11-25), vendored by
`tools/vendor.sh` for x86-64 and aarch64 with two local patches. CI on
pull request #1, commit `7965175`: R-CMD-check (r-actions
`r-cmd-check.yml@v1`, full profile; run 46865390728), platforms
(r-actions `platforms.yml@v1` running `tools/ci/platform.sh`; run
46865390754) and containers (the r-devel images, same script; run
46865390315). Each leg's raw report is in its job summary.

All seven questions are answered. Question 5 ran on pull request #3,
commit `6799d5d` (R-CMD-check run 46890714971, platforms run
46890714978, containers run 46890714849). Question 4 ran on pull
request #4, commit `85f8f9d` (platforms run 46921256547, containers run
46921255313, R-CMD-check run 46921256146).

## Legs

| leg | runner / image | compiler |
| --- | --- | --- |
| macOS arm64 | macos-latest (M1, virtual) | Apple clang 21.0.0 |
| macOS x86-64 | macos-15-intel (i7-8700B) | Apple clang 17.0.0 |
| macOS x86-64, local | i5-8500B | Apple clang 17.0.0 |
| macOS arm64, local | M1, macOS 27.2.1; Rscript, R.app 1.84, RStudio 2026.10.1 | Apple clang 21.0.0 |
| Windows x86-64 | windows-latest (EPYC) | Rtools gcc 14.3.0 |
| Linux x86-64 | ubuntu-latest (Xeon 6975P-C) | gcc 15.2.0 |
| Linux aarch64 | ubuntu-24.04-arm (Neoverse-N2) | gcc 13.3.0 |
| Linux x86-64 r-devel | `clang23` | clang 23.1.7, CRAN flags |
| Linux x86-64 r-devel | `ubuntu-clang` | clang 23.1.7 |
| Linux x86-64 r-devel | `ubuntu-gcc16` | gcc 16.0.1 |
| Linux x86-64 r-devel | `ubuntu-gcc16`, `/tmp` mounted noexec | gcc 16.0.1 |

## Q1. Does libffi 3.8.2 build from `Makevars`?

**Yes, on every leg**, from checked-in configuration headers and explicit
rules, with no `configure` script. Windows on ARM was not tried: the
design leaves it out, as `zumir` does.

How:

- `src/libffi-config/fficonfig.h` merges libffi's `configure` output for
  the five targets. It was generated from real `configure` runs (macOS
  x86-64 natively; macOS arm64, Linux x86-64, Linux aarch64 and Windows
  mingw cross-configured) and matches each of them macro for macro.
  `ffi.h` is `ffi.h.in` with its substitutions, the target-dependent ones
  through `zuffi_target.h`.
- libffi's sources are copied unmodified apart from two patches (Q2);
  `src/target_*.c` and `src/asm/*.S` compile each target file on its own
  target only, so one `OBJECTS` list serves every platform without make
  conditionals.
- Not vendored: `java_raw_api.c` (deprecated, warns, unused) and every
  other port.

Build findings for zuffi's Stage 2:

- A `Makevars` with explicit rules needs `all: $(SHLIB)` first, or make
  builds only the first rule's object.
- R has no suffix rule for `.S`; each gets an explicit rule.
- Assembly takes the preprocessor flags and PIC only. With `CFLAGS`,
  gcc's `-pedantic` rejects libffi's assembly macros (86 warnings on gcc
  16: empty macro arguments).

## Q2. Does it pass `R CMD check --as-cran` with no note?

**Yes, once the findings below are applied.** Every leg ends with one
NOTE, `RESULTS.md` at the top level (now in `.Rbuildignore`); the local
`--as-cran` check gives only "New submission".

| finding | where | fix |
| --- | --- | --- |
| `.S` at the top of `src/` is a WARNING ("unlikely file names") | every leg | assembly in `src/asm/`; R CMD check looks only at the top level |
| `abort` linked | C, and the jump tables of `unix64.S` and `win64.S` | `fficonfig.h` defines `abort` as a function that raises an R error, for C and assembly |
| `-Wgnu-null-pointer-arithmetic`, 12 sites | `dlmalloc.c`, clang `-pedantic` | patch 0001: `TOP_FOOT_SIZE` without `chunk2mem(0)` |
| `-Wpointer-arith` | `tramp.c:452`, gcc and clang | patch 0002: cast to `char *` |
| `-Wpedantic` on `__int128` | the spike's own code | `__extension__ typedef` |
| `-Wdeprecated-declarations` | `java_raw_api.c` | not built |

Symbols, from `nm` on the installed object: no CRAN-flagged undefined
symbol on any leg. Exported: only `R_init_zuffispike` on macOS and Linux;
on Windows 67 entries, because R exports every symbol of a DLL unless the
package ships a `.def` file. zuffi needs one to meet design §4.8's hidden
symbols on Windows; a Windows DLL's exports cannot be interposed the way
ELF symbols can, so the risk there is lower.

Not seen by CI, seen locally: Apple clang 17 with `-std=gnu2x -pedantic`
reports four object-to-function pointer conversions (`closures.c` 1036,
1046; `ffi64.c` 1471; `ffiw64.c` 339). None of the r-devel containers or
R CMD check legs flags them. Watch for them on CRAN's macOS machines.

## Q3. Closures

**`ffi_closure_alloc()` succeeds on every leg.** A C handler called as
`int (*)(int, int)` and `qsort()` with an R comparator both pass,
against `sort()`.

| leg | mechanism libffi's build selects |
| --- | --- |
| macOS arm64 | trampoline table: `vm_remap` of prebuilt pages, no writable-executable memory |
| macOS x86-64 | writable+executable `mmap`, then a double-mapped temporary file |
| Linux x86-64 and aarch64 | static trampolines, mapped from libffi's own text |
| Windows x86-64 | `VirtualAlloc`, writable and executable |

- `/tmp` mounted noexec: passes; static trampolines never touch it.
- macOS R (CRAN build) is signed with the hardened runtime and
  `com.apple.security.cs.allow-jit` on both architectures.
- **R.app and RStudio on an M1** (macOS 27.2.1, R 4.6.2, commit
  `546ca79`): the closure, `qsort()` and `__int128` probes pass inside
  each app's own R process (`.Platform$GUI` `"AQUA"` and `"RStudio"`),
  as in `Rscript`. R, R.app and RStudio's `rsession` all run under the
  hardened runtime with `allow-jit` and `disable-library-validation`.
- **Without `allow-jit`**, on the same M1: a copy of R's executable,
  re-signed ad hoc with the hardened runtime and only
  `disable-library-validation`, passes the closure, `qsort()` and
  `__int128` probes. libffi's trampoline table needs no JIT entitlement.
  Signed with no entitlements at all, the copy never starts: dyld refuses
  `libR.dylib` (different Team IDs) before any libffi code runs. That is
  a condition on any host of R, not on zuffi.
- Not verified: SELinux in enforcing mode.

## Q4. `c2mir` as `ffi_include()`'s preprocessor

**Yes on Linux and macOS; no on Windows for any header that reaches
`<windows.h>`.** `tools/c2mir/` builds upstream MIR at `dc2c763f` (the
commit `zumir` 0.1.0 forks from), unpatched, with file includes on, as
a standalone preprocess-only tool outside the package. `R/q4.R` holds a
prototype declaration parser and compares the type table from c2mir's
output with the one from `cc -E` (the oracle). "c2mir+G" also defines
`__GNUC__` (design §14 Q7).

<!-- markdownlint-disable MD013 -->
| leg | `sqlite3.h` | `zstd.h` | `uv.h` (c2mir / +G) | library type table vs cc | packed check fires (true) | layout attributes lost |
| --- | --- | --- | --- | --- | --- | --- |
| Linux x86-64 (runner and all containers) | equal | equal | yes / yes | equal | 0 | plain: 5 (`tcp_ao_*` lose `aligned(8)`, unseen by the check); +G: 0 |
| Linux aarch64 | equal | equal | yes / yes | equal | 0 | 0 |
| macOS arm64 and x86-64 | equal | equal | yes / yes | `uv_sem_t` is `sem_t`, not `semaphore_t` | 3 (2): `fcntl.h`, `in.h`; `dirent.h` false | 5 `#pragma pack(4)` structs, all caught |
| Windows x86-64 (Rtools gcc 14 headers) | equal | equal | **no / no** | n/a | n/a | n/a |
<!-- markdownlint-enable MD013 -->

- **Windows**: mingw's `<windows.h>` is written for gcc. Without
  `__GNUC__`, `vadefs.h` stops at `#error VARARGS not implemented for
  this compiler`; with it, `intrin-impl.h`'s `#if __INTRINSIC_PROLOG()`
  expands to `defined`, which gcc accepts and c2mir rejects; then
  `winnt.h` includes gcc's private `x86intrin.h`. Empty stub headers do
  not get through. With its built-in search only, c2mir has no include
  directories on Windows.
- **macOS**: c2mir does not define `__MACH__`, so `uv/darwin.h` skips
  `<mach/mach.h>` and `uv_sem_t` changes type. c2mir drops `#pragma
  pack`; design §4.3's check catches every struct it affects, with one
  false alarm.
- **`__GNUC__` (Q7 of the design)**: defining it fixes the Linux
  `aligned(8)` loss and narrows system-header differences, breaks
  nothing, and neither restores `#pragma pack` nor rescues Windows.
- **Parser**: 0 parse errors on every leg for both preprocessors; it is
  a loose prototype (enumerator values compared as text).

## Q5. UniFFI from R, by hand

**Yes, on every leg with cargo.** `tools/uniffi-fixture` is a UniFFI
0.33.0 crate. `src/uniffi.c` loads it with `dlopen` or `LoadLibrary`
and calls every function through `ffi_call`, `rustbuffer_from_bytes` and
`rustbuffer_free` included. The wire bytes are written by hand in R
(`tests/testthat/helper-uniffi.R`), with no generated bindings.

| check | oracle | result |
| --- | --- | --- |
| contract version 33, five checksums | the values UniFFI's generated Swift bindings check at load | pass |
| `String` in, `String` out: `RustBuffer` by value both ways, returned buffer freed | expected text | pass |
| non-ASCII text, including a 4-byte character | the Rust side compares what it received | pass |
| `Vec<i32>` in the serialised format, empty included | `sum()` in R | pass |
| typed error: code 1, variant numbered from 1 | the enum's declaration order | pass |
| panic: code 2, message in the error buffer; library usable afterwards | the message sent | pass |

| leg | cargo | Q5 |
| --- | --- | --- |
| macOS arm64 | 1.100.0 | pass |
| macOS x86-64 | 1.98.0 | pass |
| macOS arm64, M1 local | 1.97.1 | pass, in `Rscript` and R.app |
| macOS x86-64, local | 1.88.0 | pass |
| Windows x86-64 | 1.100.0, `x86_64-pc-windows-msvc` | pass |
| Linux x86-64 and aarch64 | 1.100.0 | pass |
| r-devel containers | none | not run |

- **Every GitHub-hosted runner has cargo; the r-devel images do not.**
  zuffi's UniFFI fixture tests skip without cargo, and CRAN's machines
  must be assumed to have none (design §8 already says so).
- **Windows**: an MSVC-built Rust DLL loads into Rtools-built R and
  passes; nothing crosses the C runtime boundary, because Rust frees its
  own buffers.
- **R.app** (hardened runtime) loads the locally built dylib, which
  carries only the linker's ad hoc signature, because R is signed with
  `disable-library-validation`.
- **Toolchain**: UniFFI 0.33.0's latest dependencies need rustc 1.91
  (`cargo-platform` 0.3.3). The fixture's `Cargo.lock` was resolved with
  `CARGO_RESOLVER_INCOMPATIBLE_RUST_VERSIONS=fallback` and builds on
  1.88.

Findings for zuffi's Stages 5 and 6:

- Rust's default panic hook prints the panic to stderr before UniFFI
  catches it, outside R's console. The runtime cannot silence a crate's
  hook; the condition zuffi raises carries the message anyway.
- `NA_integer_` is `INT32_MIN`'s bit pattern, so an unchecked `i32`
  argument hands NA to Rust as a valid integer. The runtime must refuse
  NA (D5). The spike passes it through on purpose to reach `Overflow`.
- A long jump out of an R allocation between a Rust call and the
  matching `rustbuffer_free` leaks the buffer. The spike accepts the
  leak; the runtime must copy and free before anything can jump.

## Q6. Call overhead, `double f(double)`

Median of five runs, ns per call. C loop: 10⁷ calls inside one `.Call`.
R loop: 10⁶ R calls, each one `.Call`; in brackets, the ratio to the
direct `.Call` (design §9: under 1 µs, within 3×).

| leg | direct, C | `ffi_call`, C | plan, C | direct, R | `ffi_call`, R | plan, R |
| --- | --- | --- | --- | --- | --- | --- |
| macOS arm64 | 1.5 | 13.3 | 17.6 | 329 | 310 (0.94×) | 305 (0.93×) |
| macOS arm64, M1 local | 1.7 | 14.3 | 16.9 | 284 | 297 (1.05×) | 299 (1.05×) |
| macOS x86-64 | 2.9 | 34.7 | 12.3 | 375 | 469 (1.25×) | 545 (1.45×) |
| Windows x86-64 | 2.0 | 11.0 | 11.0 | 300 | 330 (1.10×) | 330 (1.10×) |
| Linux x86-64 | 2.4 | 17.9 | 6.8 | 204 | 233 (1.14×) | 213 (1.04×) |
| Linux aarch64 | 1.3 | 15.8 | 17.4 | 313 | 337 (1.08×) | 338 (1.08×) |
| r-devel clang23 | 4.2 | 15.9 | 8.2 | 206 | 232 (1.13×) | 216 (1.05×) |
| r-devel ubuntu-clang | 3.7 | 18.3 | 11.3 | 234 | 252 (1.08×) | 235 (1.00×) |
| r-devel ubuntu-gcc16 | 3.6 | 23.0 | 13.1 | 247 | 290 (1.17×) | 302 (1.22×) |

- **Both targets are met on every leg**: at most 545 ns, at most 1.45×.
  R's own call costs 200 to 400 ns; libffi adds 10 to 35.
- **Call plans** help only where libffi has a fast path, SysV x86-64
  (2 to 3× faster than `ffi_call` in the C loop). On aarch64 and Windows
  they fall back to `ffi_call` and cost the same or slightly more.
  zuffi can use them unconditionally.

## Q7. `__int128` by value

`int, __int128, double, __int128 -> __int128`, direct against libffi:

- **passes** on macOS arm64 and x86-64, Linux x86-64 and aarch64, and
  every r-devel container;
- **not available on Windows**: libffi defines `FFI_TARGET_HAS_INT128`
  for its SysV x86-64 target only, not `X86_WIN64`.

Per the decision table, `__int128` by value is refused on Windows.

## Decision

Recorded in zuffi's design §12 (2026-12-02):

- **Q1, Q2**: first row, with the findings above as zuffi Stage 2 work:
  the two patches, the `abort` remap for C and assembly, `src/asm/`, and
  a Windows `.def` file.
- **Q3**: callbacks ship on every platform.
- **Q4**: row 4 applies in part. `ffi_include()` uses `c2mir` on
  Linux and macOS, with `__GNUC__` defined; Windows uses the system
  preprocessor, so a header that reaches `<windows.h>` needs Rtools
  there, and says so in a classed error. `zumir` is asked to keep
  `#pragma pack` lines and to define `__MACH__` on Apple. The packed
  check also looks for `aligned`.
- **Q5**: the Rust path stays: Stages 5 and 6 go ahead as designed,
  with tests that need cargo skipped where it is missing.
- **Q6**: design §9's first two rows are met with plain `ffi_call()`.
- **Q7**: `__int128` by value refused on Windows.
