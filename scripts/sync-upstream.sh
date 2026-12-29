#!/usr/bin/env bash
# Update the luka branch with upstream master, keeping the fork patches on top.
set -euo pipefail

BRANCH="${1:-luka}"
UPSTREAM_URL="${UPSTREAM_URL:-https://github.com/rustdesk/rustdesk.git}"
cd "$(git rev-parse --show-toplevel)"

if ! git remote get-url upstream >/dev/null 2>&1; then
  git remote add upstream "$UPSTREAM_URL"
fi

git fetch upstream master
git checkout "$BRANCH"
git rebase upstream/master
git push --force-with-lease origin "$BRANCH"
