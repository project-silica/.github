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
  cp -a "$GITHUB_WORKSPACE" "$WS/$REPO"
fi
cd "$WS"
./bootstrap.sh --branch "$branch"
