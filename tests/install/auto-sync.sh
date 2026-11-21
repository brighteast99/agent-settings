#!/usr/bin/env bash
# Integration checks on disposable Git repositories and installation targets.
set -eu
source_root="$(cd "$(dirname "$0")/../.." && pwd -P)"
base=$(mktemp -d)
trap 'rm -rf -- "$base"' EXIT
repo="$base/repo"
remote="$base/origin"
target="$base/claude home"
codex="$base/codex home"
skills="$base/codex skills"
mkdir -p "$repo/global" "$repo/scripts"
{
    printf '#!/usr/bin/env bash\n'
    cat <<'SH'
if [ -n "${AUTO_SYNC_TEST_PEER-}" ] && [ "${2-}" = codex ]; then
    # Fire the second clone's hook while the first is still holding the target lock.
    (
        unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX
        git -C "$AUTO_SYNC_TEST_PEER" commit -qm peer
    ) > "$AUTO_SYNC_TEST_PEER/peer.log" 2>&1 || exit 1
fi
SH
    cat "$source_root/install.sh"
} > "$repo/install.sh"
cp "$source_root/scripts/auto-sync.sh" "$source_root/scripts/auto-sync-hook.sh" \
    "$source_root/scripts/update-codex-config.awk" "$repo/scripts/"
printf '{}\n' > "$repo/global/settings.json"
printf 'test instructions\n' > "$repo/global/AGENTS.md"
git init -q -b main "$repo"
cd "$repo"
git config user.name Fixture
git config user.email fixture@example.invalid
git config commit.gpgsign false
git add .
git commit -qm initial
git clone -q "$repo" "$remote"
git -C "$remote" config user.name Fixture
git -C "$remote" config user.email fixture@example.invalid
git -C "$remote" config commit.gpgsign false
git remote add origin "$remote"
git config branch.main.remote origin
git config branch.main.merge refs/heads/main

add_skill() {
    mkdir -p "$1/global/skills/$2"
    printf 'skill %s\n' "$2" > "$1/global/skills/$2/SKILL.md"
    git -C "$1" add global
}
assert_installed() { test -f "$1/$2/SKILL.md"; }
count_installs() { printf '%s\n' "$1" | awk '/auto-sync: installing/{n++} END{print n+0}'; }

bash scripts/auto-sync.sh enable --tool claude --target "$target"
test ! -e "$target"
bash install.sh --tool codex --target "$codex" --skills-target "$skills" --enable-auto-sync
test -f "$codex/config.toml"
test -f .git/agent-settings-auto-sync/codex.config

add_skill "$remote" ff
git -C "$remote" commit -qm upstream
out=$(git pull --ff-only 2>&1)
test "$(count_installs "$out")" -eq 2
assert_installed "$target/skills" ff
assert_installed "$skills" ff
out=$(git pull --ff-only 2>&1)
test "$(count_installs "$out")" -eq 0

# Exercise a diverged merge pull, then a rebase pull with one rewritten commit.
printf 'local\n' > local.txt
git add local.txt
git commit -qm local
add_skill "$remote" merge
git -C "$remote" commit -qm upstream-merge
out=$(git pull --no-rebase --no-edit 2>&1)
test "$(count_installs "$out")" -eq 2
assert_installed "$skills" merge
git -C "$remote" fetch -q "$repo" main
git -C "$remote" merge -q --ff-only FETCH_HEAD
printf 'replay\n' > local.txt
git commit -qam replay
add_skill "$remote" rebase
git -C "$remote" commit -qm upstream-rebase
out=$(git pull --rebase 2>&1)
test "$(count_installs "$out")" -eq 2
assert_installed "$skills" rebase

# Stage a local squash; the install must wait for its commit.
git switch -qc feature
add_skill "$repo" squash
git commit -qm squash-input
test ! -e "$skills/squash"
git switch -q main
out=$(git merge --squash feature 2>&1)
test "$(count_installs "$out")" -eq 0
test ! -e "$skills/squash"
out=$(git commit -qm squash 2>&1)
test "$(count_installs "$out")" -eq 2
assert_installed "$skills" squash
out=$(sh .git/hooks/post-commit 2>&1)
test "$(count_installs "$out")" -eq 0

# If one tool fails, another still applies and a docs-only commit stays quiet.
printf 'model_reasoning_effort = "low"\n' > "$codex/config.toml"
add_skill "$repo" failure
out=$(AGENT_SETTINGS_TEST_FAULTS=failcreate:config.toml git commit -qm failure 2>&1)
test "$(count_installs "$out")" -eq 2
printf '%s\n' "$out" | grep -q 'installation failed'
assert_installed "$target/skills" failure
test ! -e "$skills/failure"
printf 'doc\n' > notes.md
git add notes.md
out=$(git commit -qm docs 2>&1)
test "$(count_installs "$out")" -eq 0

# Test a busy shared skills target and verify that the other tool still installs.
mkdir "$skills/.agent-settings-auto-sync.lock"
add_skill "$repo" isolated
out=$(git commit -qm shared-target 2>&1)
printf '%s\n' "$out" | grep -q 'skills target is busy'
assert_installed "$target/skills" isolated
test ! -e "$skills/isolated"
rmdir "$skills/.agent-settings-auto-sync.lock"

# The hook exits before calling a changed local installer or working from a worktree.
printf '\n# local installer change\n' >> install.sh
add_skill "$repo" dirty
out=$(git commit -qm dirty 2>&1)
printf '%s\n' "$out" | grep -q 'Local changes in installation inputs'
test "$(count_installs "$out")" -eq 0
git restore install.sh
git worktree add -qb linked "$base/worktree"
add_skill "$base/worktree" linked
out=$(git -C "$base/worktree" commit -qm linked 2>&1)
test "$(count_installs "$out")" -eq 0

if bash install.sh --tool codex --target "$base/dry" --enable-auto-sync --dry-run >/dev/null; then
    test ! -e "$base/dry"
    test "$(git config --file .git/agent-settings-auto-sync/codex.config install.target)" = "$codex"
else
    exit 1
fi
mkdir "$base/invalid"
printf 'model_reasoning_effort = "low"\nmodel_reasoning_effort = "medium"\n' > "$base/invalid/config.toml"
if bash install.sh --tool codex --target "$base/invalid" --enable-auto-sync >/dev/null 2>&1; then exit 1; fi
test "$(git config --file .git/agent-settings-auto-sync/codex.config install.target)" = "$codex"

# A second clone sees the same active target lock even under a different path spelling.
peer="$base/peer"
git clone -q "$repo" "$peer"
git -C "$peer" config user.name Fixture
git -C "$peer" config user.email fixture@example.invalid
git -C "$peer" config commit.gpgsign false
mkdir "$base/alias"
mkdir "$base/peer-home"
ln -s "$base" "$base/alias/parent"
(cd "$peer" && bash scripts/auto-sync.sh enable --tool codex --target "$base/peer-home" --skills-target "$base/alias/parent/codex skills")
add_skill "$peer" peer
add_skill "$repo" overlap
out=$(AUTO_SYNC_TEST_PEER="$peer" git commit -qm overlap 2>&1)
test "$(count_installs "$out")" -eq 2
grep -q 'skills target is busy' "$peer/peer.log"
test ! -e "$skills/peer"
test ! -e "$base/peer-home/config.toml"
assert_installed "$skills" overlap

# The existing installer still removes managed orphan links when called by a hook.
git rm -q global/skills/ff/SKILL.md
out=$(git commit -qm remove-skill 2>&1)
test "$(count_installs "$out")" -eq 2
test ! -L "$target/skills/ff"
test ! -L "$skills/ff"
grep -q 'model_reasoning_effort = "high"' "$codex/config.toml"

# An existing copy is updated even on filesystems without symbolic links.
rm -- "$target/settings.json"
cp global/settings.json "$target/settings.json"
printf '{"outputStyle":"test"}\n' > global/settings.json
git add global/settings.json
out=$(AGENT_SETTINGS_TEST_FAULTS=nosymlink git commit -qm copied-settings 2>&1)
test "$(count_installs "$out")" -eq 2
test ! -L "$target/settings.json"
cmp global/settings.json "$target/settings.json"

bash scripts/auto-sync.sh disable codex
test -x .git/hooks/post-commit
bash scripts/auto-sync.sh disable claude
test ! -e .git/hooks/post-commit
git config core.hooksPath "$base/custom-hooks"
if bash scripts/auto-sync.sh enable --tool codex --target "$codex"; then exit 1; fi
test "$(git config core.hooksPath)" = "$base/custom-hooks"
if out=$(bash install.sh --tool codex --target "$base/register-failure" --enable-auto-sync 2>&1); then exit 1; fi
printf '%s\n' "$out" | grep -q 'Installation succeeded, but auto-sync registration failed'
test -f "$base/register-failure/config.toml"
test ! -e .git/agent-settings-auto-sync/codex.config
git config --unset core.hooksPath
printf '#!/bin/sh\nexit 0\n' > .git/hooks/post-commit
if bash scripts/auto-sync.sh enable --tool codex --target "$codex"; then exit 1; fi
test "$(cat .git/hooks/post-commit)" = "$(printf '#!/bin/sh\nexit 0\n')"
echo 'PASS auto-sync'
