#!/usr/bin/env bash
# Build a throwaway git repo from the SDD skill test fixture.
#
# Usage: make-fixture.sh <dest> [overlay]
#
# For the available overlay names, see the overlay-* directories beside this file. With an overlay name, the overlay is committed on the
# branch feat/002-backup-retention, which is left checked out.
# <dest> must not exist.
# This script only writes under <dest>; it never touches ~/.claude.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
dest="${1:?usage: make-fixture.sh <dest> [overlay]}"
overlay="${2:-}"
branch="feat/002-backup-retention"

if [ -e "$dest" ]; then
  echo "make-fixture: destination already exists: $dest" >&2
  exit 1
fi
if [ -n "$overlay" ] && [ ! -d "$here/overlay-$overlay" ]; then
  echo "make-fixture: unknown overlay: $overlay" >&2
  exit 1
fi

mkdir -p "$dest"
cp -R "$here/fixture/." "$dest/"
cd "$dest"

git init -q
git symbolic-ref HEAD refs/heads/main
git config user.name "Fixture User"
git config user.email "fixture@example.invalid"
git config core.autocrlf false
git add -A
git commit -q -m "chore: initial fixture"

if [ -n "$overlay" ]; then
  git switch -q -c "$branch"
  cp -R "$here/overlay-$overlay/." .
  git add -A
  git commit -q -m "docs(changes): 002 backup retention ($overlay)"
fi

echo "make-fixture: created $dest${overlay:+ (overlay: $overlay, branch: $branch)}"
