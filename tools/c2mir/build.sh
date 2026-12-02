#!/usr/bin/env bash
# Build tools/c2mir/c2mir-pp with R's C compiler (spike question 4).
#
# Usage: tools/c2mir/build.sh [output]   (default: tools/c2mir/c2mir-pp)
#
# A standalone program rather than code in the R package: c2mir.c and
# mir.c call abort, exit and fprintf(stderr), which R CMD check reports
# in a package's shared object. zumir routes those by macros in wrapper
# files (its src/zumir_mir_stdio.h); repeating that here would not change
# what the preprocessor does with a header, which is the question.
# Flags as upstream's GNUmakefile: -std=gnu11 -fsigned-char.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=${1:-$here/c2mir-pp}
R=${R_HOME:+$R_HOME/bin/}R
command -v R >/dev/null && R=R
CC=${CC:-$("$R" CMD config CC)}
libs="-lm"
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) libs="" ;;
  Linux) libs="-lm -ldl -lpthread" ;;
esac
# shellcheck disable=SC2086
$CC -O1 -std=gnu11 -fsigned-char -w -I"$here/mir" \
  "$here/c2mir-pp.c" "$here/mir/mir.c" "$here/mir/c2mir/c2mir.c" \
  -o "$out" $libs
echo "built $out with $CC"
