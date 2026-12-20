#!/usr/bin/env bash
# Exercise the nightly selections against the workshop's actual target list.
# An identical sorted list (including multiplicity) proves no target is lost
# or repeated. Leave time to compile on a cold hosted runner.
set -euo pipefail
export LC_ALL=C
root=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)
cd "${SILICA_WS:-$root/..}"
job=$(sed -n '/^  fuzz:$/,/^  [^ ]/p' "$root/.github/workflows/nightly.yml")
matrix=$(awk '
  $1 == "-" && $2 == "repo:" { repo = $3 }
  $1 == "shard:" { print repo, $2 }
' <<<"$job")
seconds=$(sed -n 's/.*\.\/tools\/fuzz\.sh .*--time \([0-9]*\).*/\1/p' <<<"$job")
minutes=$(awk '$1 == "timeout-minutes:" { print $2 }' <<<"$job")
workers=$(awk '$1 == "SILICA_FUZZ_JOBS:" { print $2 }' <<<"$job")
[[ $seconds = 600 && $workers = 2 && $minutes =~ ^[1-9][0-9]*$ && -n $matrix ]] || {
  echo "ERROR: nightly-fuzz: cannot verify the ten-minute job and its shards"; exit 1;
}
all=$(./tools/fuzz.sh --list | sort)
[[ -n $all ]] || { echo "ERROR: nightly-fuzz: empty workshop inventory"; exit 1; }
selected=
fail=0
while read -r repo quoted; do
  shard=${quoted//\'/}
  args=(--repo "$repo")
  [ -z "$shard" ] || args+=(--shard "$shard")
  ids=$(./tools/fuzz.sh --list "${args[@]}")
  [ -n "$ids" ] || continue
  selected+="$ids"$'\n'
  count=$(wc -l <<<"$ids")
  # Four hosted processors, two libFuzzer workers. Keep a third of
  # the job for setup, cold compilation, corpus replay and artifacts.
  rounds=$(((count + workers - 1) / workers))
  echo "nightly-fuzz: ${args[*]}: $count targets in $rounds rounds"
  if ((rounds * seconds > minutes * 60 * 2 / 3)); then
    echo "ERROR: nightly-fuzz: $repo $shard has too many targets for $minutes minutes"
    fail=1
  fi
done <<<"$matrix"
diff -u <(printf '%s\n' "$all") <(printf '%s' "$selected" | sort) || {
  echo "ERROR: nightly-fuzz: the shards must cover every target exactly once"; exit 1;
}
exit "$fail"
