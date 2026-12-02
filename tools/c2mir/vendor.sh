#!/usr/bin/env bash
# Vendor upstream MIR's c2mir into tools/c2mir/mir/ (spike question 4).
#
# Usage: tools/c2mir/vendor.sh [path-to-a-vnmakarov/mir-checkout]
#
# Upstream c2mir, unpatched and built with file includes on (upstream has
# no switch to turn them off; zumir's fork adds C2MIR_NO_FILE_INCLUDES).
# The pin is the upstream commit zumir 0.1.0 vendors from
# (zumir's src/vendor/PROVENANCE), so the answer is about the c2mir zumir
# would ship. Only what a preprocess-only build for x86-64 and aarch64
# needs is copied: mir.c (MIR_init, the context c2mir allocates through)
# and c2mir.c with their headers. No code generator, no other targets.
#
# The tool is built outside the R package (tools/c2mir/build.sh), so
# R CMD check never sees c2mir's abort, exit and stderr.
set -euo pipefail
COMMIT=dc2c763f1c8bc746102ce87933d866335f9e6c06
here=$(cd "$(dirname "$0")" && pwd)
src=${1:-}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [ -z "$src" ]; then
  src="$tmp/mir"
  git -c core.autocrlf=false clone -q --no-checkout https://github.com/vnmakarov/mir.git "$src"
fi
git -C "$src" -c advice.detachedHead=false checkout -q "$COMMIT"

FILES="LICENSE
mir.c mir.h mir-alloc.h mir-alloc-default.c mir-code-alloc.h
mir-code-alloc-default.c mir-bitmap.h mir-dlist.h mir-hash.h mir-htab.h
mir-reduce.h mir-varr.h mir-interp.c real-time.h
mir-x86_64.c mir-x86_64.h mir-aarch64.c mir-aarch64.h
c2mir/c2mir.c c2mir/c2mir.h c2mir/mirc.h c2mir/mirc_iso646.h
c2mir/mirc_stdalign.h c2mir/mirc_stdbool.h c2mir/mirc_stdnoreturn.h
c2mir/x86_64/cx86_64-ABI-code.c c2mir/x86_64/cx86_64-code.c
c2mir/x86_64/cx86_64.h c2mir/x86_64/mirc_x86_64_float.h
c2mir/x86_64/mirc_x86_64_limits.h c2mir/x86_64/mirc_x86_64_linux.h
c2mir/x86_64/mirc_x86_64_stdarg.h c2mir/x86_64/mirc_x86_64_stddef.h
c2mir/x86_64/mirc_x86_64_stdint.h c2mir/x86_64/mirc_x86_64_win.h
c2mir/aarch64/caarch64-ABI-code.c c2mir/aarch64/caarch64-code.c
c2mir/aarch64/caarch64.h c2mir/aarch64/mirc_aarch64_float.h
c2mir/aarch64/mirc_aarch64_limits.h c2mir/aarch64/mirc_aarch64_linux.h
c2mir/aarch64/mirc_aarch64_stdarg.h c2mir/aarch64/mirc_aarch64_stddef.h
c2mir/aarch64/mirc_aarch64_stdint.h"

dst="$here/mir"
rm -rf "$dst"
for f in $FILES; do
  mkdir -p "$dst/$(dirname "$f")"
  cp "$src/$f" "$dst/$f"
done
echo "$COMMIT" > "$dst/COMMIT"
(cd "$dst" && shasum -a 256 $FILES) > "$here/mir.sha256"
echo "vendored vnmakarov/mir $COMMIT into $dst"
