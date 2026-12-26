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
mkdir -p "$r"/{same,edited,shorter,longer,renamed,mode,deep/in/same,deep/in/edited,vendor/{same,edited-1.0.0}} "$TMP/bin" "$TMP/sysroot/lib/rustlib/src"
printf '#!/bin/sh\necho "%s"\n' "$TMP/sysroot" >"$TMP/bin/rustc"; chmod +x "$TMP/bin/rustc"
echo 'nightly = "n"' >"$ws/workspace.toml"
for d in same edited shorter longer renamed mode deep/in/same deep/in/edited; do echo a >"$r/$d/a"; echo b >"$r/$d/b"; done
cp "${SILICA_WS:-$ROOT/..}/kernel/rust-toolchain.toml" "$ws/" || { bad "the workspace pins no compiler"; exit 1; }
mkdir "$r"/{.cargo,src}
printf '[source.crates-io]\nreplace-with = "vendored"\n[source.vendored]\ndirectory = "vendor"\n' >"$r/.cargo/config.toml"
printf '[package]\nname = "user"\nedition = "2024"\n[dependencies]\nsame = "1"\nedited = "1"\n' >"$r/Cargo.toml"
echo 'fn main() { println!("{} {}", same::IS, edited::IS); }' >"$r/src/main.rs"
for c in same edited-1.0.0; do
  printf '[package]\nname = "%s"\nversion = "1.0.0"\n\n[lib]\npath = "lib.rs"\n' "${c%-1.0.0}" >"$r/vendor/$c/Cargo.toml"
  echo 'pub const IS: &str = "a";' >"$r/vendor/$c/lib.rs"
  printf '{"files":{},"package":"%064d"}\n' 0 >"$r/vendor/$c/.cargo-checksum.json"
done
echo a >"$r/vendor/README.md"
save() { git -C "$1" -c user.name=t -c user.email=t@localhost commit -q -m x; }
git init -q "$ws" && git -C "$ws" add workspace.toml && save "$ws"
(cd "$r" && cargo generate-lockfile --quiet --offline) || bad "no lock file"
git init -q "$r" && git -C "$r" add -A && save "$r"
all() { find "$ws" \( -name .git -o -name target \) -prune -o -exec touch -h -d "$1" {} +; }
setup() { (cd "$ws" && PATH="$TMP/bin:$PATH" RUNNER_TEMP="$TMP" bash -e -c "$script") >"$TMP/out" 2>&1 || bad "the step failed: $(tail -n 1 "$TMP/out")"; }

all @1000000000; setup
built() { (cd "$r" && CARGO_TARGET_DIR=$ws/target/cache/idl CARGO_TERM_COLOR=never cargo run --locked --offline 2>&1); }
[ "$(built | tail -n 1)" = "a a" ] || bad "the first build does not run: $(built | tail -n 1)"
echo c >"$r/edited/a"; rm "$r/shorter/b"; echo c >"$r/longer/c"
mv "$r/renamed/b" "$r/renamed/c"; chmod +x "$r/mode/b"; echo c >"$r/deep/in/edited/a"; sed -i 's/"a"/"c"/' "$r/vendor/edited-1.0.0/lib.rs"; echo c >"$r/vendor/README.md"
git -C "$r" add -A && save "$r"
all @2000000000; setup
is() { [ "$(stat -c %Y "$r/$1")" = "$2" ] || bad "$1 $3"; }
for f in same/a same/b edited/b shorter/a longer/a renamed/a mode/a deep/in/same/a deep/in/edited/b; do is "$f" 1000000000 "is unchanged and looks new, so what reads it is built again"; done
for d in same deep/in/same; do is "$d" 1000000000 "is a directory in which nothing changed and looks new, so what watches it is built again"; done
for f in edited/a longer/c renamed/c deep/in/edited/a; do is "$f" 2000000000 "changed and looks old, so nothing is built from it"; done
for d in edited shorter longer renamed mode deep deep/in deep/in/edited; do is "$d" 2000000000 "is a directory in which something changed and looks old, so nothing notices"; done
again=$(built)
[ "$(tail -n 1 <<<"$again")" = "a c" ] || bad "a vendored crate changed under the same version, and its old build is used"
! grep -q "Compiling same " <<<"$again" || bad "a vendored crate in which nothing changed is built again"
exit $((fails > 0))
