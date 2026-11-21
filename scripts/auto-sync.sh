#!/usr/bin/env bash
# Manage local Git auto-sync registrations using bash 3.2.
set -u
umask 077

action="${1:-status}"
if [ "$#" -gt 0 ]; then shift; fi
root="$(cd "$(dirname "$0")/.." && pwd -P)" || exit 1

if [ "$action" = enable ]; then
    if [ "$#" -eq 0 ]; then echo "Specify --tool claude or --tool codex." >&2; exit 2; fi
    exec bash "$root/install.sh" "$@" --register-auto-sync
fi

die() { printf 'agent-settings auto-sync: %s\n' "$*" >&2; exit 1; }

cd "$root" || exit 1
git_dir=$(git rev-parse --absolute-git-dir) || exit 1
common_dir=$(git rev-parse --path-format=absolute --git-common-dir) || exit 1
[ "$root" = "$(git rev-parse --show-toplevel)" ] &&
    [ "$git_dir" = "$common_dir" ] &&
    [ "$(git symbolic-ref -q HEAD)" = refs/heads/main ] ||
    die 'Use the main branch of the primary checkout.'

state="$git_dir/agent-settings-auto-sync"
hooks="$git_dir/hooks"
template="$root/scripts/auto-sync-hook.sh"

if [ "$action" = status ]; then
    for tool in claude codex; do
        config="$state/$tool.config"
        if [ -f "$config" ]; then
            printf '%s: enabled\n' "$tool"
            git config --file "$config" --get install.target
            git config --file "$config" --get install.skills
            if [ -f "$state/$tool.last" ]; then tail -n 1 "$state/$tool.last"; fi
        else
            printf '%s: disabled\n' "$tool"
        fi
    done
    exit 0
fi

tool=${1-}
case "$tool" in claude|codex) ;; *) die 'Specify claude or codex.' ;; esac
case "$action:$#" in register:3|disable:1) ;; *) die 'Use enable, status, or disable.' ;; esac
exists() { [ -e "$1" ] || [ -L "$1" ]; }

[ ! -L "$state" ] || die 'Registration directory is linked.'
mkdir -p -- "$state" || exit 1
mkdir "$state/busy" 2>/dev/null || die 'Another auto-sync operation is active.'
created_hooks=''
pending=''
cleanup() {
    for hook in $created_hooks; do rm -f -- "$hooks/$hook"; done
    if [ -n "$pending" ]; then rm -f -- "$pending"; fi
    rmdir "$state/busy"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

config="$state/$tool.config"
if [ "$action" = disable ]; then
    rm -f -- "$config" "$state/$tool.last" || exit 1
    if ! exists "$state/claude.config" && ! exists "$state/codex.config"; then
        for hook in post-merge post-commit post-rewrite; do
            installed="$hooks/$hook"
            if [ -f "$state/hook-template" ] && [ -f "$installed" ] &&
                [ ! -L "$installed" ] && cmp -s "$state/hook-template" "$installed"; then
                rm -f -- "$installed" || exit 1
            fi
        done
    fi
    printf '%s: disabled\n' "$tool"
    exit 0
fi

if exists "$config" && { [ ! -f "$config" ] || [ -L "$config" ]; }; then
    die 'Expected a regular registration file.'
fi

[ ! -L "$hooks" ] || die 'Git hooks directory is linked.'
git config --get core.hooksPath >/dev/null
[ "$?" -eq 1 ] || die 'Custom core.hooksPath; existing hooks were preserved.'
mkdir -p -- "$hooks" || exit 1
owner="$state/hook-template"
for hook in post-merge post-commit post-rewrite; do
    installed="$hooks/$hook"
    if exists "$installed"; then
        [ ! -L "$installed" ] && [ -f "$owner" ] &&
            cmp -s "$owner" "$installed" || die "Existing $hook hook was preserved."
    fi
done
if [ -f "$owner" ] && ! cmp -s "$owner" "$template"; then
    for hook in post-merge post-commit post-rewrite; do
        if exists "$hooks/$hook"; then
            die 'Disable both registrations before updating the local auto-sync hooks.'
        fi
    done
fi
cp -- "$template" "$owner" || exit 1
for hook in post-merge post-commit post-rewrite; do
    installed="$hooks/$hook"
    if ! exists "$installed"; then
        (set -C; cat "$owner" > "$installed") || die "Cannot create $hook."
        created_hooks="$created_hooks $hook"
        chmod +x "$installed" || exit 1
    fi
done

pending=$(mktemp "$state/config.XXXXXX") || exit 1
git config --file "$pending" install.target "$2" &&
    git config --file "$pending" install.skills "$3" &&
    git config --file "$pending" install.baseline "$(git rev-parse HEAD)" &&
    mv -f -- "$pending" "$config" || exit 1
created_hooks=''
printf '%s: enabled. Scripts from future main commits run with your user permissions.\n' "$tool"
