#!/usr/bin/env bash
set -uo pipefail
ROOT=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)
fails=0
bad() { echo "ERROR: workflows-parse: $1"; fails=$((fails + 1)); }
command -v actionlint >/dev/null || { bad "actionlint is not installed (https://github.com/rhysd/actionlint)"; exit 1; }
BASE=${SILICA_RUN:-${TMPDIR:-/tmp}}; mkdir -p "$BASE"
TMP=$(mktemp -d "$BASE/wfparse.XXXX") || { bad "no scratch directory"; exit 1; }
trap 'rm -rf "$TMP"' EXIT

lint() {
  sed -i -E 's#project-silica/\.github/(actions/[A-Za-z0-9_-]+)@[A-Za-z0-9._/-]+#./\1#' "$1"/.github/workflows/*.yml
  (cd "$1" && actionlint -no-color)
}
copy() {
  mkdir -p "$1" && cp -r "$ROOT/.github" "$1/" && cp -r "$ROOT/actions" "$1/" && git -C "$1" init -q
}

ls "$ROOT"/.github/workflows/*.yml >/dev/null 2>&1 || bad "no workflows under .github/workflows"
copy "$TMP/real"
out=$(lint "$TMP/real") || bad "actionlint: $(head -n 1 <<<"$out")"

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
    export RUNNER_TEMP="$TMP" SILICA_SHARD=2/4 SILICA_CHANGED_BASE="$1" REPO="${3:-system}" PROBE_STATUS="$2"
    bash -e -c "$fast"
  )
  for base in '' 0123456789abcdef0123456789abcdef01234567; do
    out=$(probe "$base" 0) && [ "$out" = "2/4|$base|--fast --repo system" ] || bad "fast tier lost its inputs (base=$base)"
  done
  out=$(probe '' 0 workshop) && [ "$out" = "2/4||--fast" ] || bad "a change to the workshop does not run everything: $out"
  out=$(SMOKE=true probe '' 0 kernel) && [ "$out" = "2/4||--fast --repo kernel --smoke" ] || bad "a change that concerns only its repository does not run the small set: $out"
  probe '' 7 >/dev/null
  [ "$?" = 7 ] || bad "fast tier lost the failing test status on push"
fi

step=$(awk '
  /^      - id: branch$/ { step=1; next }
  step && /^( {6}- | {2}[a-z])/ { exit }
  step { print }
' "$ROOT/.github/workflows/pre-merge.yml")
script=${step#*'run: |'}
grep -Fq "\${{" <<<"$script" && bad "the branch step must use a static shell script with step env inputs"
git init -q "$TMP/merged"
branch_of() (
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

step=$(awk '
  /^      - id: paths$/ { step=1; next }
  step && /^( {6}- | {2}[a-z])/ { exit }
  step { print }
' "$ROOT/.github/workflows/pre-merge.yml")
paths=${step#*'run: |'}
grep -Fq "\${{" <<<"$paths" && bad "the paths step must use a static shell script with step env inputs"
R=$TMP/changed
git init -q "$R" && mkdir -p "$R/kernel" "$R/libsys"
echo a >"$R/kernel/a.rs"; seq 50 >"$R/libsys/b.rs"; echo c >"$R/README.md"
save() { git -C "$R" add -A && git -C "$R" -c user.name=t -c user.email=t@localhost commit -q -m "$1"; }
save first; first=$(git -C "$R" rev-parse HEAD)
runs() (
  cd "$R" || exit 1
  : >"$TMP/paths.out"
  env BASE="$first" PULLED="${1-$first}" OWN="${2-^kernel/}" SHARDS='[1, 2, 3]' GITHUB_OUTPUT="$TMP/paths.out" bash -e -c "$paths" && paste -sd' ' "$TMP/paths.out"
)
is() { [ "$2" = "$3" ] || bad "$1: '$2', not '$3'"; }
whole='docs=false smoke=false shards=[1, 2, 3]'
is "nothing changed" "$(runs)" "$whole"
echo b >"$R/kernel/a.rs"; echo d >"$R/README.md"; save own
is "its own code and a document" "$(runs)" 'docs=false smoke=true shards=[1, 2]'
is "its own code, pushed" "$(runs '')" "$whole"
is "its own code, where nothing is named so" "$(runs "$first" '')" "$whole"
echo x >"$R/Cargo.lock"; save unknown
is "a file nobody named" "$(runs)" "$whole"
git -C "$R" reset -q --hard "$first"; git -C "$R" mv libsys/b.rs kernel/b.rs; save moved
is "code moved out of a published crate" "$(runs)" "$whole"
git -C "$R" reset -q --hard "$first"; git -C "$R" mv libsys/b.rs libsys/b.md; save renamed
is "code renamed to a document" "$(runs)" "$whole"
git -C "$R" reset -q --hard "$first"; echo d >"$R/README.md"; save document
is "a document" "$(runs)" 'docs=true smoke=true shards=[1, 2]'

for a in "$ROOT"/actions/*/; do
  a=$(basename "$a")
  grep -qE "uses: \\./actions/$a\$" "$TMP"/real/.github/workflows/*.yml || bad "actions/$a is used by no workflow, so nothing checks it"
done

copy "$TMP/workflow"
printf 'name: x\njobs:\n  a:\n    steps:\n      - run: echo a: b\n' >"$TMP/workflow/.github/workflows/planted-bad.yml"
out=$(lint "$TMP/workflow") && bad "a planted unparsable workflow was accepted"
grep -q 'planted-bad\.yml' <<<"$out" || bad "a planted unparsable workflow was not rejected by name: $(head -n 1 <<<"$out")"
copy "$TMP/action"
printf 'name: x\nruns:\n  using: composite\n  steps:\n    - run: echo a: b\n' >"$TMP/action/actions/setup/action.yml"
out=$(lint "$TMP/action") && bad "a planted broken action was accepted"
grep -q 'actions/setup' <<<"$out" || bad "a planted broken action was not rejected by name: $(head -n 1 <<<"$out")"

unheard() {
  awk '
    function judge() { if (piped && !strict) print FILENAME ":" at ": " name }
    FNR == 1 { judge(); piped = strict = 0 }
    /^ *- (name|uses|run|id|env|if|shell|working-directory|with):/ || /^  [a-z-]+:$/ { judge(); piped = strict = 0; at = FNR; name = $0 }
    /shell: bash$/ || /pipefail/ { strict = 1 }
    /[^|]\|[^|]/ && !/^ *(- )?(run|if|key|restore-keys|path): *\|?$/ && !/\$\{\{[^}]*\|\|/ { piped = 1 }
    END { judge() }
  ' "$@"
}
lost=$(unheard "$ROOT"/.github/workflows/*.yml "$ROOT"/actions/*/action.yml)
[ -z "$lost" ] || bad "a failure left of a pipe is lost, for want of shell: bash or pipefail: $lost"
printf 'jobs:\n  a:\n    steps:\n      - name: deaf\n        run: false | sed s/a/b/\n      - name: hears\n        shell: bash\n        run: false | sed s/a/b/\n' >"$TMP/pipes.yml"
lost=$(unheard "$TMP/pipes.yml")
[ "$(wc -l <<<"$lost")" = 1 ] && grep -q deaf <<<"$lost" || bad "a planted deaf pipe was not the one found: $lost"

shares() {
  awk -v q="'" '
    /^  [a-z0-9-]+:$/ { job = $1 }
    $1 == "-" && NF == 3 { of = job " " $3 }
    $1 == "shard:" {
      gsub(q, "", $2)
      if (split($2, s, "/") == 2) { n[of] = s[2]; has[of, s[1]]++ }
    }
    END { for (of in n) for (k = 1; k <= n[of]; k++) if (has[of, k] != 1) print of, k "/" n[of], has[of, k] + 0, "times" }
  ' "$1"
}
lost=$(shares "$ROOT/.github/workflows/nightly.yml")
[ -z "$lost" ] || bad "nightly.yml: a share of the work does not run once: $lost"
printf "jobs:\\n  formal:\\n    - axis: miri\\n      shard: 1/3\\n    - axis: miri\\n      shard: 3/3\\n    - axis: loom\\n      shard: ''\\n" >"$TMP/shares.yml"
[ "$(shares "$TMP/shares.yml")" = "formal: miri 2/3 0 times" ] || bad "a planted missing share was not found: $(shares "$TMP/shares.yml")"

[ $fails = 0 ] && echo "WORKFLOWS-PARSE: OK"
[ $fails = 0 ]
