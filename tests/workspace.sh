#!/usr/bin/env bash
set -uo pipefail
ROOT=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)
BASE=${SILICA_RUN:-${TMPDIR:-/tmp}}; mkdir -p "$BASE"
TMP=$(mktemp -d "$BASE/workspace.XXXX") || exit 2
TMP=$(cd "$TMP" && pwd -P)
trap 'rm -rf "${TMP:?}"' EXIT
fails=0
bad() { echo "ERROR: workspace: $1"; fails=$((fails + 1)); }
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.invalid
org=file://$TMP/org
new() { git init -q -b main "$TMP/org/$1"; }
save() { git -C "$TMP/org/$1" add -A && git -C "$TMP/org/$1" commit -q --allow-empty -m "$2"; }
new os; save os pinned; pin=$(git -C "$TMP/org/os" rev-parse HEAD)
save os later
git -C "$TMP/org/os" checkout -q --orphan old; save os "a branch without the pin"
git -C "$TMP/org/os" checkout -q main
new workshop
cat >"$TMP/org/workshop/bootstrap.sh" <<EOF
#!/usr/bin/env bash
echo "\$*" >args
[ ! -d os ] || git -C os cat-file -e $pin
EOF
chmod +x "$TMP/org/workshop/bootstrap.sh"
new .github; save .github one
new fork; save fork old; save fork pinned; at=$(git -C "$TMP/org/fork" rev-parse HEAD); save fork later
git -C "$TMP/org/fork" config uploadpack.allowAnySHA1InWant true
cat >"$TMP/org/workshop/workspace.toml" <<EOF
[repos.os]
group = "core"

[repos.".github"]
path = "ci"

[repos.fork]
commit = "$at"
upstream = "https://upstream.invalid/fork"
EOF
save workshop first
git -C "$TMP/org/workshop" checkout -q -b both; echo both >"$TMP/org/workshop/which"; save workshop both
git -C "$TMP/org/workshop" checkout -q main

assemble() {
  rm -rf "${TMP:?}/run"; mkdir "$TMP/run"
  git clone -q --branch "$2" "$3" "$org/$1" "$TMP/run/checkout" || return 1
  env WS="$TMP/run/ws" REPO="$1" BRANCH="$4" GITHUB_WORKSPACE="$TMP/run/checkout" SILICA_ORG="$org" \
    bash "$ROOT/actions/workspace/workspace.sh" >"$TMP/run/out" 2>&1
}
for depth in --depth=1 --no-single-branch; do
  for branch in main old; do
    assemble os $branch "$depth" $branch || bad "$branch with $depth: $(tail -n 2 "$TMP/run/out")"
    [ "$(git -C "$TMP/run/ws/os" rev-parse HEAD)" = "$(git -C "$TMP/org/os" rev-parse $branch)" ] || bad "$branch with $depth: another commit is tested"
    [ "$(cat "$TMP/run/ws/args" 2>/dev/null)" = "--branch $branch" ] || bad "$branch with $depth: bootstrap.sh was not told the branch"
  done
done
assemble os main --depth=1 both || bad "both: $(tail -n 2 "$TMP/run/out")"
[ -f "$TMP/run/ws/which" ] || bad "the workshop's branch of the same name is not taken"
assemble .github main --depth=1 main || bad ".github: $(tail -n 2 "$TMP/run/out")"
[ -d "$TMP/run/ws/ci/.git" ] && [ ! -e "$TMP/run/ws/.github" ] || bad "a repository is not where the workspace says it is cloned"
ALONE=true assemble fork main --depth=1 main || bad "fork: $(tail -n 2 "$TMP/run/out")"
[ "$(git -C "$TMP/run/ws/fork" rev-parse HEAD)" = "$(git -C "$TMP/org/fork" rev-parse main)" ] || bad "fork: another commit is tested"
git -C "$TMP/run/ws/fork" cat-file -e "$at" 2>/dev/null || bad "fork: its pin is not fetched"
! git -C "$TMP/run/ws/fork" cat-file -e "$at^" 2>/dev/null || bad "fork: the history of its upstream is fetched"
assemble workshop both --depth=1 both || bad "workshop: $(tail -n 2 "$TMP/run/out")"
[ -f "$TMP/run/ws/which" ] || bad "a change to the workshop is not what is tested"
ALONE=true assemble os main --depth=1 both || bad "alone: $(tail -n 2 "$TMP/run/out")"
[ "$(cat "$TMP/run/ws/args" 2>/dev/null)" = "--branch both --run sync --branch both os" ] || bad "alone: more than the repository and what it needs is fetched"

mkdir "$TMP/org/workshop/tools"
printf '#!/bin/sh\necho "$*" >pin-args\n' >"$TMP/org/workshop/tools/pin.sh"
chmod +x "$TMP/org/workshop/tools/pin.sh"
save workshop "with pins"; landed=$(git -C "$TMP/org/workshop" rev-parse HEAD); save workshop later
aside=$(git -C "$TMP/org/workshop" rev-parse both)
REVISION=$landed assemble os main --depth=1 main || bad "revision: $(tail -n 2 "$TMP/run/out")"
[ "$(git -C "$TMP/run/ws" rev-parse HEAD)" = "$landed" ] || bad "revision: another commit of the workshop is used"
[ "$(cat "$TMP/run/ws/args" 2>/dev/null)" = --toolchain ] || bad "revision: not every repository is at its pin"
[ "$(cat "$TMP/run/ws/pin-args" 2>/dev/null)" = "--group core --group toolchain --check" ] || bad "revision: the pins are not checked"
refused() {
  if REVISION=$1 assemble os main --depth=1 main; then bad "revision: $1 is accepted: it $2"
  elif ! grep -q "$2" "$TMP/run/out"; then bad "revision: $1 is not refused because it $2: $(tail -n 2 "$TMP/run/out")"; fi
}
refused "$aside" 'is not on main'
refused "$(printf %040d 0)" 'is not on main'
refused main 'is not a full commit'
refused "${landed:0:39}" 'is not a full commit'

rm -rf "$TMP/run"; git clone -q "$org/workshop" "$TMP/run/ws"
for repo in mlibc llvm-project; do
  new $repo; mkdir -p "$TMP/org/$repo/tests/silica" "$TMP/org/$repo/silica/cmake"
  touch "$TMP/org/$repo/tests/silica/a" "$TMP/org/$repo/silica/cmake/a"; save $repo released
  echo "$repo $(git -C "$TMP/org/$repo" rev-parse HEAD)" >>"$TMP/org/workshop/bootstrap.pins"
  git -C "$TMP/org/$repo" config uploadpack.allowAnySHA1InWant true
  save $repo later
done
git -C "$TMP/org/workshop" rm -q workspace.toml; save workshop "the release"
echo "toolchain = \"bootstrap-$(git -C "$TMP/org/workshop" rev-parse HEAD)\"" >"$TMP/run/ws/workspace.toml"
mkdir -p "$TMP/run/ws/os/tools" "$TMP/run/ws/mlibc"; printf '#!/bin/sh\necho "$*" >asked\n' >"$TMP/run/ws/os/tools/toolchain.sh"
chmod +x "$TMP/run/ws/os/tools/toolchain.sh"
WS="$TMP/run/ws" SILICA_ORG="$org" bash "$ROOT/actions/workspace/compiler.sh" >"$TMP/run/out" 2>&1 || bad "compiler: $(tail -n 2 "$TMP/run/out")"
[ "$(cat "$TMP/run/ws/asked" 2>/dev/null)" = --prebuilt ] || bad "compiler: the published one is not installed"
[ -f "$TMP/run/ws/llvm-project/silica/cmake/a" ] && [ ! -e "$TMP/run/ws/llvm-project/tests" ] || bad "compiler: more or less than its part of llvm-project is there"
[ "$(git -C "$TMP/run/ws/llvm-project" rev-parse HEAD 2>/dev/null)" = "$(git -C "$TMP/org/llvm-project" rev-parse HEAD~)" ] || bad "compiler: another commit than the release was built from"
[ -z "$(ls -A "$TMP/run/ws/mlibc")" ] || bad "compiler: a repository that is there is touched"

[ $fails = 0 ] && echo "WORKSPACE: OK"
[ $fails = 0 ]
