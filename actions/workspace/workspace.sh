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
  if [ "$(git -C "$WS/$REPO" rev-parse --is-shallow-repository)" = true ]; then
    git -C "$WS/$REPO" fetch --quiet --unshallow --no-tags origin "+refs/heads/*:refs/remotes/origin/*"
  fi
fi
cd "$WS"
only=()
[ "${ALONE:-false}" != true ] || only=(--run sync --branch "$branch" "$REPO")
./bootstrap.sh --branch "$branch" "${only[@]}"
