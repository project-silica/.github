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
printf '[repos.os]\ngroup = "core"\n\n[repos.".github"]\npath = "ci"\n' >"$TMP/org/workshop/workspace.toml"; save workshop first
new .github; save .github one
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
assemble workshop both --depth=1 both || bad "workshop: $(tail -n 2 "$TMP/run/out")"
[ -f "$TMP/run/ws/which" ] || bad "a change to the workshop is not what is tested"
ALONE=true assemble os main --depth=1 both || bad "alone: $(tail -n 2 "$TMP/run/out")"
[ "$(cat "$TMP/run/ws/args" 2>/dev/null)" = "--branch both --run sync --branch both os" ] || bad "alone: more than the repository and what it needs is fetched"

[ $fails = 0 ] && echo "WORKSPACE: OK"
[ $fails = 0 ]
