#!/usr/bin/env bash
# Usage: tools/ci/platform.sh <macos|windows|ubuntu|container>
# Installs the spike and writes one leg's report (Q2 to Q7) as
# Markdown to $GITHUB_STEP_SUMMARY and to spike-results.md.
set -uo pipefail
os=${1:?os}
here=$(pwd)
tmp=${RUNNER_TEMP:-${TMPDIR:-/tmp}}
out="$here/spike-results.md"
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
arch=$(uname -m)
leg=${SPIKE_LEG:-"$os $arch ${ImageOS:-}"}
cpu=$( (lscpu 2>/dev/null | sed -n 's/^Model name: *//p' | head -1) || true)
[ -z "$cpu" ] && cpu=$(sysctl -n machdep.cpu.brand_string 2>/dev/null || true)
[ -z "$cpu" ] && cpu=${PROCESSOR_IDENTIFIER:-?}
R=${R_HOME:+$R_HOME/bin/}R
Rscript=${R_HOME:+$R_HOME/bin/}Rscript
command -v Rscript >/dev/null && Rscript=Rscript && R=R

echo "::group::Toolchain"
"$Rscript" -e 'cat(R.version.string, "\n")'
cc_cmd=$("$R" CMD config CC)
echo "CC = $cc_cmd"; $cc_cmd --version | head -2
"$R" CMD config CFLAGS
echo "::endgroup::"

if [ "$os" = container ]; then
  echo "::group::Install testthat"
  "$Rscript" -e 'if (!requireNamespace("testthat", quietly = TRUE)) install.packages("testthat", repos = "https://cloud.r-project.org")'
  echo "::endgroup::"
fi

echo "::group::Install zuffispike"
"$R" CMD INSTALL --preclean . 2>&1 | tee "$tmp/install.log"
inst=${PIPESTATUS[0]}
echo "::endgroup::"

{
  echo "## $leg"
  echo
  echo "- CPU: $cpu"
  echo "- CC: $($cc_cmd --version | head -1)"
  echo "- install (Q1): $([ "$inst" = 0 ] && echo ok || echo '**FAILED**')"
  echo "- compiler warnings in install: $(grep -c 'warning:' "$tmp/install.log" || true)"
  grep 'warning:' "$tmp/install.log" | sed 's/^/  - `/; s/$/`/' | head -20
  echo
} > "$out"

if [ "$inst" = 0 ]; then
  echo "::group::Symbols (Q2)"
  # No "|" in the R code: on Windows, Rscript -e goes through cmd, which
  # takes it for a pipe.
  ext=so; [ "$os" = windows ] && ext=dll
  so=$("$Rscript" -e "cat(list.files(system.file('libs', package = 'zuffispike'), pattern = '[.]$ext\$', full.names = TRUE, recursive = TRUE)[1])")
  if [ -n "$so" ] && command -v nm >/dev/null; then
    flagged=$(nm -u "$so" 2>/dev/null | awk '{print $NF}' | grep -E '^_?_?(exit|_exit|abort|printf|puts|putchar|vprintf|stderr|stdout|__stderrp|__stdoutp|__acrt_iob_func|rand|srand|__assert_rtn|__assert_fail|_assert)$' | sort -u | tr '\n' ' ')
    if [ "$os" = windows ]; then
      exported=$(objdump -p "$so" 2>/dev/null | sed -n '/\[Ordinal\/Name Pointer\] Table/,/^$/p' | grep -c '\[' || true)
      exported="$exported entries in the export table"
    elif [ "$(uname -s)" = Darwin ]; then
      exported=$(nm -gU "$so" | awk '{print $NF}' | tr '\n' ' ')
    else
      exported=$(nm -D --defined-only "$so" | awk '{print $NF}' | tr '\n' ' ')
    fi
    {
      echo "### Q2 symbols"
      echo
      echo "- CRAN-flagged undefined symbols: \`${flagged:-none}\`"
      echo "- exported: \`$exported\`"
      echo
    } >> "$out"
  fi
  echo "::endgroup::"

  if [ "$os" = macos ]; then
    rbin=$("$Rscript" -e 'cat(file.path(R.home("bin"), "exec", "R"))')
    {
      echo "### Q3 macOS: R's code signature"
      echo
      echo '```'
      codesign -dv "$rbin" 2>&1 | grep -E 'flags|Runtime' || echo "(no signature info)"
      codesign -d --entitlements - "$rbin" 2>&1 | grep -iE 'jit|unsigned|disable|executable' || echo "(no JIT or executable-memory entitlements)"
      echo '```'
      echo
    } >> "$out"
  fi

  echo "::group::UniFFI fixture (Q5)"
  cargo_v=$(cargo --version 2>/dev/null || echo none)
  rustc_v=$(rustc -vV 2>/dev/null | sed -n 's/^host: //p')
  fixture="not built: no cargo"
  if [ "$cargo_v" != none ]; then
    if (cd tools/uniffi-fixture && cargo build --release --locked) 2>&1 | tee "$tmp/cargo.log" | tail -5; then
      for f in libzuffi_fixture.so libzuffi_fixture.dylib zuffi_fixture.dll; do
        p="tools/uniffi-fixture/target/release/$f"
        [ -f "$p" ] && lib="$here/$p"
      done
      if [ -n "${lib:-}" ]; then
        command -v cygpath >/dev/null && lib=$(cygpath -m "$lib")
        export ZUFFISPIKE_UNIFFI_LIB="$lib"
        fixture=built
      fi
    else
      fixture="**build FAILED**"
    fi
  fi
  {
    echo "### Q5 cargo"
    echo
    echo "- cargo: \`$cargo_v\`, host \`${rustc_v:-none}\`"
    echo "- fixture crate: $fixture"
    echo
  } >> "$out"
  echo "::endgroup::"

  echo "::group::c2mir and the three headers (Q4)"
  # Headers: the -dev packages, Homebrew, or MSYS2's pacman on Windows
  # when Rtools has none (q4.R records where each was found).
  case "$os" in
    ubuntu) sudo apt-get install -y -qq libsqlite3-dev libzstd-dev libuv1-dev >/dev/null ;;
    macos) brew install --quiet sqlite zstd libuv >/dev/null 2>&1 || true ;;
    windows)
      if [ -x /c/msys64/usr/bin/pacman ]; then
        /c/msys64/usr/bin/pacman -Sy --noconfirm --needed mingw-w64-ucrt-x86_64-sqlite3 \
          mingw-w64-ucrt-x86_64-zstd mingw-w64-ucrt-x86_64-libuv 2>&1 | tail -3
      fi ;;
  esac
  exe=""; [ "$os" = windows ] && exe=.exe
  c2m="$here/tools/c2mir/c2mir-pp$exe"
  if bash tools/c2mir/build.sh "$c2m" 2>&1 | tee "$tmp/c2mir-build.log" | tail -5 && [ -f "$c2m" ]; then
    command -v cygpath >/dev/null && c2m=$(cygpath -m "$c2m")
    export ZUFFISPIKE_C2MIR_PP="$c2m"
  fi
  echo "::endgroup::"

  echo "::group::Tests"
  "$Rscript" -e 'testthat::test_local(stop_on_failure = FALSE)' 2>&1 | tail -40 | tee "$tmp/tests.log"
  echo "::endgroup::"
  {
    echo "### testthat"
    echo
    echo '```'
    grep -E '^\[ FAIL|^══ (Failed|Skipped)|^── (Failure|Error|Skip)' "$tmp/tests.log" || tail -3 "$tmp/tests.log"
    echo '```'
    echo
  } >> "$out"

  echo "::group::Report"
  "$Rscript" inst/bench/run.R "$tmp/report.md"
  cat "$tmp/report.md" >> "$out"
  echo "::endgroup::"

  echo "::group::Q4 report"
  if [ -n "${ZUFFISPIKE_C2MIR_PP:-}" ]; then
    "$Rscript" inst/bench/q4.R "$tmp/q4.md" "$tmp/q4-details" 2>&1 | tail -20
    cat "$tmp/q4.md" >> "$out"
  else
    {
      echo "### Q4 c2mir as a preprocessor"
      echo
      echo "- c2mir-pp: **build FAILED**"
      echo
      echo '```'
      grep -E 'error|Error' "$tmp/c2mir-build.log" | head -15
      echo '```'
      echo
    } >> "$out"
  fi
  echo "::endgroup::"
fi

cat "$out" >> "$summary"
cat "$out"
