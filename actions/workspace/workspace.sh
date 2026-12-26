#!/usr/bin/env bash
set -euo pipefail
: "${WS:?}" "${REPO:?}" "${GITHUB_WORKSPACE:?}"
org=${SILICA_ORG:-https://github.com/project-silica}
branch=${BRANCH:-main}
if [ -n "${REVISION:-}" ]; then
  refuse() { echo "ERROR: workspace: $*" >&2; exit 1; }
  [[ $REVISION =~ ^[0-9a-f]{40}$ ]] || refuse "$REVISION is not a full commit"
  git clone --quiet --branch main "$org/workshop" "$WS"
  cd "$WS"
  git merge-base --is-ancestor "$REVISION" refs/remotes/origin/main || refuse "$REVISION is not on main"
  git checkout --quiet --detach "$REVISION"
  ./bootstrap.sh --toolchain
  ./tools/pin.sh --group core --group toolchain --check
  exit
fi
if [ "$REPO" = workshop ]; then
  cp -a "$GITHUB_WORKSPACE" "$WS"
else
  found=$(git ls-remote "$org/workshop" "refs/heads/$branch")
  from=main
  [ -z "$found" ] || from=$branch
  git clone --quiet --branch "$from" "$org/workshop" "$WS"
  echo "workspace: workshop from its branch $from"
  listed() { awk -v repo="$REPO" -v key="$1" '/^\[/ { gsub(/^\[repos\.|"|\]$/, ""); here = $0 == repo } here && $1 == key { gsub(/"/, "", $3); print $3 }' "$WS/workspace.toml"; }
  at=$(listed path)
  at=$WS/${at:-$REPO}
  cp -a "$GITHUB_WORKSPACE" "$at"
  if [ -n "$(listed upstream)" ]; then
    git -C "$at" fetch --quiet --no-tags --depth=1 origin "$(listed commit)"
  elif [ "$(git -C "$at" rev-parse --is-shallow-repository)" = true ]; then
    git -C "$at" fetch --quiet --unshallow --no-tags origin "+refs/heads/*:refs/remotes/origin/*"
  fi
fi
cd "$WS"
only=()
[ "${ALONE:-false}" != true ] || only=(--run sync --branch "$branch" "$REPO")
./bootstrap.sh --branch "$branch" "${only[@]}"
