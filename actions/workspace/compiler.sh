#!/usr/bin/env bash
set -euo pipefail
cd "${WS:?}"
org=${SILICA_ORG:-https://github.com/project-silica}
[ -d os ] || ./bootstrap.sh --run sync --branch "${BRANCH:-main}" os
./os/tools/toolchain.sh --prebuilt
release=$(sed -n 's/^toolchain *= *"bootstrap-\(.*\)"/\1/p' workspace.toml)
git fetch --quiet --depth 1 origin "$release"
pins() {
  git show "$release:workspace.toml" 2>/dev/null |
    awk -F'"' '/^\[/ { split($0, part, /[].["]+/); repo = part[3] } /^commit = / { print repo, $2 }' ||
    git show "$release:bootstrap.pins"
}
while read -r from dir; do
  [ ! -e "$from" ] || continue
  pin=$(pins | sed -n "s/^$from //p")
  [ -n "$pin" ] || { echo "ERROR: $release pins no $from" >&2; exit 1; }
  git init --quiet "$from"
  git -C "$from" sparse-checkout set "$dir"
  git -C "$from" fetch --quiet --depth 1 --filter=blob:none "$org/$from" "$pin"
  git -C "$from" checkout --quiet FETCH_HEAD
  test -d "$from/$dir"
done <<'END'
mlibc tests/silica
llvm-project silica/cmake
END
