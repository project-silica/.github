#!/usr/bin/env bash
set -uo pipefail
ROOT=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)
fails=0
bad() { echo "ERROR: kept-times: $1"; fails=$((fails + 1)); }
BASE=${SILICA_RUN:-${TMPDIR:-/tmp}}; mkdir -p "$BASE"
TMP=$(mktemp -d "$BASE/times.XXXX") || { bad "no scratch directory"; exit 1; }
trap 'rm -rf "$TMP"' EXIT

step=$(awk '
  /^    - / { if (step ~ /source-times\.tsv/) print step; step = "" }
  { step = step $0 "\n" }
  END { if (step ~ /source-times\.tsv/) print step }
' "$ROOT/actions/setup/action.yml")
script=${step#*'run: |'}
[ -n "$script" ] && ! grep -Fq "\${{" <<<"$script" || { bad "the step that keeps the sources' times is not a static shell script"; exit 1; }

ws=$TMP/ws r=$TMP/ws/idl
mkdir -p "$r"/{same,edited,shorter,longer} "$TMP/bin" "$TMP/sysroot/lib/rustlib/src"
printf '#!/bin/sh\necho "%s"\n' "$TMP/sysroot" >"$TMP/bin/rustc"; chmod +x "$TMP/bin/rustc"
echo 'nightly = "n"' >"$ws/workspace.toml"
for d in same edited shorter longer; do echo a >"$r/$d/a"; echo b >"$r/$d/b"; done
save() { git -C "$1" -c user.name=t -c user.email=t@localhost commit -q -m x; }
git init -q "$ws" && git -C "$ws" add workspace.toml && save "$ws"
git init -q "$r" && git -C "$r" add -A && save "$r"
all() { find "$ws" -name .git -prune -o -exec touch -h -d "$1" {} +; }
setup() { (cd "$ws" && PATH="$TMP/bin:$PATH" RUNNER_TEMP="$TMP" bash -e -c "$script") >"$TMP/out" 2>&1 || bad "the step failed: $(tail -n 1 "$TMP/out")"; }

all @1000000000; setup
echo c >"$r/edited/a"; rm "$r/shorter/b"; echo c >"$r/longer/c"
git -C "$r" add -A && save "$r"
all @2000000000; setup
is() { [ "$(stat -c %Y "$r/$1")" = "$2" ] || bad "$1 $3"; }
for f in same/a same/b edited/b shorter/a longer/a; do is "$f" 1000000000 "is unchanged and looks new, so what reads it is built again"; done
is same 1000000000 "is a directory in which nothing changed and looks new, so what watches it is built again"
for f in edited/a longer/c; do is "$f" 2000000000 "changed and looks old, so nothing is built from it"; done
for d in edited shorter longer; do is "$d" 2000000000 "is a directory in which something changed and looks old, so nothing notices"; done
exit $((fails > 0))
