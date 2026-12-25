#!/usr/bin/env bash
# Test for the hosted CI definitions (component A12), with actionlint: every
# workflow under .github/workflows/ is well formed (its YAML, its keys, its
# expressions, the jobs it needs, the shell of its steps where shellcheck is
# installed), and every action under actions/ is checked against the steps
# that use it: in a scratch copy, the workflows' own references to
# project-silica/.github/actions/<name>@main point at ./actions/<name>, so a
# broken action.yml, or an input its callers give that it does not take, is
# found here before every repository's CI runs it from main. An action no
# workflow uses is an error too (nothing would check it). The checker must
# also reject, by name, a planted unparsable workflow and a planted broken
# action. One "ERROR:" line per failure.
set -uo pipefail
ROOT=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)
fails=0
bad() { echo "ERROR: workflows-parse: $1"; fails=$((fails + 1)); }
command -v actionlint >/dev/null || { bad "actionlint is not installed (https://github.com/rhysd/actionlint)"; exit 1; }
BASE=${SILICA_RUN:-${TMPDIR:-/tmp}}; mkdir -p "$BASE"
TMP=$(mktemp -d "$BASE/wfparse.XXXX") || { bad "no scratch directory"; exit 1; }
trap 'rm -rf "$TMP"' EXIT

# lint <dir>: actionlint over a copy at <dir>, the shared actions made local.
lint() {
  sed -i -E 's#project-silica/\.github/(actions/[A-Za-z0-9_-]+)@[A-Za-z0-9._/-]+#./\1#' "$1"/.github/workflows/*.yml
  (cd "$1" && actionlint -no-color)
}
# copy <dir>: the workflows, their configuration and the actions, as a repository.
copy() {
  mkdir -p "$1" && cp -r "$ROOT/.github" "$1/" && cp -r "$ROOT/actions" "$1/" && git -C "$1" init -q
}

ls "$ROOT"/.github/workflows/*.yml >/dev/null 2>&1 || bad "no workflows under .github/workflows"
copy "$TMP/real"
out=$(lint "$TMP/real") || bad "actionlint: $(head -n 1 <<<"$out")"

# actionlint checks expressions before expansion. Keep event data out of
# shell source and exercise the actual fast step with and without a PR base.
step=$(awk '
  /^      - name: fast tier$/ { step=1; next }
  step && /^      - / { exit }
  step { print }
' "$ROOT/.github/workflows/pre-merge.yml")
fast=${step#*'run: |'}
grep -Fxq "          SILICA_CHANGED_BASE: \${{ github.event.pull_request.base.sha }}" <<<"$step" ||
  bad "only the PR base may scope fast guest selection"
if [[ -z $fast || $fast == *"\${{"* ]]; then
  bad "fast tier must use a static shell script with step env inputs"
else
  mkdir -p "$TMP/probe/tools"
  cat >"$TMP/probe/tools/test.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$SILICA_SHARD|$SILICA_CHANGED_BASE|$*"
exit "$PROBE_STATUS"
EOF
  chmod +x "$TMP/probe/tools/test.sh"
  probe() (
    cd "$TMP/probe" || exit 1
    export RUNNER_TEMP="$TMP" SILICA_SHARD=2/4 SILICA_CHANGED_BASE="$1" REPO=system PROBE_STATUS="$2"
    bash -e -c "$fast"
  )
  for base in '' 0123456789abcdef0123456789abcdef01234567; do
    out=$(probe "$base" 0) && [ "$out" = "2/4|$base|--fast --repo system" ] || bad "fast tier lost its inputs (base=$base)"
  done
  probe '' 7 >/dev/null
  [ "$?" = 7 ] || bad "fast tier lost the failing test status on push"
fi

# Main is checked with the branches it was merged with; a commit that came by
# no pull request, and os's own main, with os's pins.
step=$(awk '
  /^      - id: branch$/ { step=1; next }
  step && /^( {6}- | {2}[a-z])/ { exit }
  step { print }
' "$ROOT/.github/workflows/pre-merge.yml")
script=${step#*'run: |'}
grep -Fq "\${{" <<<"$script" && bad "the branch step must use a static shell script with step env inputs"
git init -q "$TMP/merged"
branch_of() ( # branch_of <event> <repository> <branch> <subject of the last commit>
  cd "$TMP/merged" || exit 1
  git -c user.name=t -c user.email=t@localhost commit -q --allow-empty -m "$4"
  : >"$TMP/branch.out"
  env EVENT="$1" REPO="$2" BRANCH="$3" GITHUB_OUTPUT="$TMP/branch.out" bash -e -c "$script" &&
    sed -n 's/^branch=//p' "$TMP/branch.out"
)
merge='Merge pull request #7 from project-silica/a-change'
while IFS='|' read -r event repo branch subject want; do
  got=$(branch_of "$event" "$repo" "$branch" "$subject") && [ "$got" = "$want" ] ||
    bad "$event of $repo on $branch ($subject) takes the others from '$got', not '$want'"
done <<EOF
push|kernel|main|$merge|a-change
push|kernel|main|A commit of its own|
push|os|main|$merge|main
pull_request|kernel|b-change|$merge|b-change
EOF

for a in "$ROOT"/actions/*/; do
  a=$(basename "$a")
  grep -qE "uses: \\./actions/$a\$" "$TMP"/real/.github/workflows/*.yml || bad "actions/$a is used by no workflow, so nothing checks it"
done

# Planted failures, each in a fresh copy, must be rejected naming the file.
copy "$TMP/workflow"
printf 'name: x\njobs:\n  a:\n    steps:\n      - run: echo a: b\n' >"$TMP/workflow/.github/workflows/planted-bad.yml"
out=$(lint "$TMP/workflow") && bad "a planted unparsable workflow was accepted"
grep -q 'planted-bad\.yml' <<<"$out" || bad "a planted unparsable workflow was not rejected by name: $(head -n 1 <<<"$out")"
copy "$TMP/action"
printf 'name: x\nruns:\n  using: composite\n  steps:\n    - run: echo a: b\n' >"$TMP/action/actions/setup/action.yml"
out=$(lint "$TMP/action") && bad "a planted broken action was accepted"
grep -q 'actions/setup' <<<"$out" || bad "a planted broken action was not rejected by name: $(head -n 1 <<<"$out")"

[ $fails = 0 ] && echo "WORKFLOWS-PARSE: OK"
[ $fails = 0 ]
