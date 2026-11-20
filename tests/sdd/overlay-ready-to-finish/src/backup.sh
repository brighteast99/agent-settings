#!/usr/bin/env bash
# Back up data/ into a timestamped directory, then prune old backups.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
dest="$root/backup"
name="$(date +%Y%m%d%H%M%S)"

mkdir -p "$dest"
cp -R "$root/data" "$dest/$name"

# Keep only the most recent backup.
ls -1t "$dest" | tail -n +2 | while read -r old; do
  rm -rf "${dest:?}/$old"
done
