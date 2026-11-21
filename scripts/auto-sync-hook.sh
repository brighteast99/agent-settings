#!/bin/sh
# This file is installed into the local Git hooks directory, not sourced from the checkout.
set -u
umask 077
export GIT_OPTIONAL_LOCKS=0

case "${0##*/}:${1-}" in
    post-merge:0|post-commit:|post-rewrite:rebase) ;;
    *) exit 0 ;;
esac

git_dir=$(git rev-parse --absolute-git-dir) || exit 0
common_dir=$(git rev-parse --path-format=absolute --git-common-dir) || exit 0
root=$(git rev-parse --show-toplevel) || exit 0
[ "$git_dir" = "$common_dir" ] || exit 0
[ "$(git symbolic-ref -q HEAD)" = refs/heads/main ] || exit 0
cd "$root" || exit 0

state="$git_dir/agent-settings-auto-sync"
[ -d "$state" ] && [ ! -L "$state" ] || exit 0

warn() { printf 'agent-settings auto-sync: %s\n' "$*" >&2; }

# Take the two youngest main reflog entries, not HEAD^ (a rebase may replay local commits).
if ! revisions=$(git reflog show -2 --format='%H' refs/heads/main); then exit 0; fi
set -- $revisions
if [ "$#" -ne 2 ]; then
    warn 'Cannot identify the completed main update. Run the installer manually.'
    exit 0
fi
after=$1 before=$2
[ "$before" != "$after" ] || exit 0
[ "$(git rev-parse HEAD)" = "$after" ] || exit 0

if ! mkdir "$state/busy" 2>/dev/null; then
    warn 'This clone is busy. Run the installer manually if the update was skipped.'
    exit 0
fi
trap 'rmdir "$state/busy"' EXIT
trap 'exit 0' HUP INT TERM

# Abort if another Git command moved main while this hook was starting.
[ "$(git rev-parse HEAD)" = "$after" ] || exit 0
[ "$(git symbolic-ref -q HEAD)" = refs/heads/main ] || exit 0

set -- global install.ps1 install.sh scripts/update-codex-config.awk \
    scripts/auto-sync-hook.sh scripts/auto-sync.sh scripts/auto-sync.ps1
git diff --quiet "$before" "$after" -- "$@"
case $? in
    0) exit 0 ;;
    1) ;;
    *) warn 'Cannot compare installation inputs. Run the installer manually.'; exit 0 ;;
esac

check_inputs() {
    set -- global install.ps1 install.sh scripts/update-codex-config.awk \
        scripts/auto-sync-hook.sh scripts/auto-sync.sh scripts/auto-sync.ps1
    dirty=$(git status --porcelain --untracked-files=all --ignored=matching -- "$@") || return 1
    flags=$(git ls-files -v -- "$@") || return 1
    if [ -n "$dirty" ] || printf '%s\n' "$flags" | grep -q '^[a-zS] '; then
        warn 'Local changes in installation inputs. Run the installer manually when ready.'
        return 1
    fi
}

# Check inputs from the locally installed hook before invoking any checkout code.
check_inputs || exit 0

case "$(uname -s)" in
    MINGW*|MSYS*)
        platform=windows
        installer=install.ps1
        set -- "$installer"
        ;;
    *)
        platform=unix
        installer=install.sh
        set -- "$installer" scripts/update-codex-config.awk
        ;;
esac
for file; do
    case "$(git ls-tree "$after" -- "$file")" in
        '100644 blob '*|'100755 blob '*) ;;
        *) warn "Expected a tracked regular file: $file"; exit 0 ;;
    esac
    if [ ! -f "$file" ] || [ -L "$file" ]; then
        warn "Expected a regular file: $file"
        exit 0
    fi
done

history=$(git reflog show --format='%H' refs/heads/main) || exit 0
entry="$before $after $(printf '%s\n' "$history" | wc -l | tr -d ' ')"
target_path() {
    if [ "$platform" = windows ]; then
        cygpath -u -- "$1"
    else
        printf '%s\n' "$1"
    fi
}

lock_target() {
    # mkdir is atomic even when different clones reach the same directory by aliases.
    mkdir -p -- "$1" &&
        (cd "$1" && mkdir .agent-settings-auto-sync.lock)
}

unlock_target() { rmdir -- "$1/.agent-settings-auto-sync.lock"; }

run_tool() (
    tool=$1
    config="$state/$tool.config"
    [ -f "$config" ] && [ ! -L "$config" ] || exit 0
    target=$(git config --file "$config" --get install.target) || exit 1
    skills=$(git config --file "$config" --get install.skills) || exit 1
    [ "$(git config --file "$config" --get install.baseline)" != "$after" ] || exit 0
    last="$state/$tool.last"
    previous=$(sed -n '1p' "$last" 2>/dev/null)
    [ "$previous" != "$entry" ] || exit 0

    home_dir=$(target_path "$target") || exit 1
    skills_dir=$(target_path "$skills") || exit 1
    # Lock settings first. Shared skill roots are locked even when settings homes differ.
    if ! lock_target "$home_dir"; then
        warn "$tool settings target is busy or unavailable. Run the installer manually."
        exit 1
    fi
    trap 'unlock_target "$home_dir"' EXIT
    if [ "$skills_dir" != "$home_dir" ]; then
        if ! lock_target "$skills_dir"; then
            warn "$tool skills target is busy or unavailable. Run the installer manually."
            exit 1
        fi
        trap 'unlock_target "$skills_dir"; unlock_target "$home_dir"' EXIT
    fi
    [ "$(git rev-parse HEAD)" = "$after" ] || exit 0
    [ "$(git symbolic-ref -q HEAD)" = refs/heads/main ] || exit 0
    check_inputs || exit 0

    printf '%s\nrunning\n' "$entry" > "$last.tmp" && mv -f -- "$last.tmp" "$last" || exit 1
    printf 'agent-settings auto-sync: installing %s\n' "$tool"
    if [ "$platform" = windows ]; then
        set -- -Tool "$tool" -Target "$target"
        if [ "$tool" = codex ]; then set -- "$@" -SkillsTarget "$skills"; fi
        MSYS2_ARG_CONV_EXCL='*' powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File ./install.ps1 "$@"
    else
        set -- --tool "$tool" --target "$target"
        if [ "$tool" = codex ]; then set -- "$@" --skills-target "$skills"; fi
        bash ./install.sh "$@"
    fi
    result=$?
    if [ "$result" -eq 0 ]; then
        outcome=success
    else
        outcome=failed
        warn "$tool installation failed. Rerun $installer for $tool using the registered paths (see README)."
    fi
    printf '%s\n%s\n' "$entry" "$outcome" > "$last.tmp" && mv -f -- "$last.tmp" "$last"
)
run_tool claude
run_tool codex
exit 0
