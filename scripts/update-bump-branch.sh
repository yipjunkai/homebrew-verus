#!/usr/bin/env bash
set -euo pipefail

version="${1:?missing version}"
base="${2:?missing base commit}"
formula="${3:?missing generated formula}"
branch="bump-${version}"
ref="refs/heads/${branch}"
remote_ref="refs/remotes/origin/${branch}"

remote_head="$(git ls-remote --heads origin "$ref")"
if [ -n "$remote_head" ]; then
  git fetch --no-tags origin "+${ref}:${remote_ref}"
  remote_head="$(git rev-parse "$remote_ref")"
  git switch --create "$branch" "$remote_ref"
  git merge --no-edit "$base"
else
  remote_head=""
  git switch --create "$branch"
fi

cp "$formula" Formula/verus.rb
git add Formula/verus.rb
if ! git diff --cached --quiet; then
  git commit -m "verus ${version}"
fi

if [ "$(git rev-parse HEAD)" != "$remote_head" ]; then
  git push --set-upstream origin "HEAD:${ref}"
else
  echo "Branch ${branch} is already up to date."
fi
