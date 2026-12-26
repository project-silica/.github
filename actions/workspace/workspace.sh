#!/usr/bin/env bash
set -euo pipefail
: "${WS:?}" "${REPO:?}" "${GITHUB_WORKSPACE:?}"
org=${SILICA_ORG:-https://github.com/project-silica}
branch=${BRANCH:-main}
if [ "$REPO" = workshop ]; then
  cp -a "$GITHUB_WORKSPACE" "$WS"
else
  found=$(git ls-remote "$org/workshop" "refs/heads/$branch")
  from=main
  [ -z "$found" ] || from=$branch
  git clone --quiet --branch "$from" "$org/workshop" "$WS"
  echo "workspace: workshop from its branch $from"
  at=$(awk -v repo="$REPO" '/^\[/ { gsub(/^\[repos\.|"|\]$/, ""); here = $0 == repo } here && $1 == "path" { gsub(/"/, "", $3); print $3 }' "$WS/workspace.toml")
  at=$WS/${at:-$REPO}
  cp -a "$GITHUB_WORKSPACE" "$at"
  if [ "$(git -C "$at" rev-parse --is-shallow-repository)" = true ]; then
    git -C "$at" fetch --quiet --unshallow --no-tags origin "+refs/heads/*:refs/remotes/origin/*"
  fi
fi
cd "$WS"
only=()
[ "${ALONE:-false}" != true ] || only=(--run sync --branch "$branch" "$REPO")
./bootstrap.sh --branch "$branch" "${only[@]}"
