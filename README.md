# zuffispike

Throwaway. Stage 0 of [zuffi](https://github.com/pedrobtz/zuffi): the
go/no-go spike in its
[roadmap](https://github.com/pedrobtz/zuffi/blob/main/.agents/roadmap.md#stage-0--spike),
tracked in pedrobtz/zuffi#2. Results go to [RESULTS.md](RESULTS.md).

This pull request series answers the libffi questions (1, 2, 3, 6, 7):

- `tools/vendor.sh` vendors libffi 3.8.2 (x86-64 and aarch64 only) into
  `src/libffi/`, unmodified, and generates `src/libffi-config/` in place
  of libffi's `configure`;
- `src/Makevars` builds it with explicit rules and no `configure` script;
  `src/target_*.c` and `src/asm_*.S` compile each target file on its own
  target only;
- `src/spike.c` holds the probes, `inst/bench/run.R` writes one leg's
  report, and `tools/ci/platform.sh` runs it in CI.

Questions 4 (`c2mir` preprocessing) and 5 (UniFFI by hand) come in later
pull requests.
