#!/usr/bin/env bash
# Apply this repository's global/ payload to the Claude Code config directory.
#
# Each managed item (top-level CLAUDE.md and settings.json, and every entry
# directly under skills/, agents/, commands/, output-styles/, hooks/) is
# symlinked into the target directory so that 'git pull' updates it in place.
# If symbolic links cannot be created, items are copied instead.
#
# Usage:
#   bash install.sh [--target <dir>] [--dry-run]
#
# Test only:
#   CLAUDE_SETTINGS_TEST_FAULTS  comma-separated fault injections
#     nosymlink              treat symbolic link creation as failed
#     failcreate:<relpath>   fail creating the new item for <relpath>
#
# Compatible with bash 3.2 (macOS default) and POSIX/GNU/BSD/busybox tools:
# no associative arrays, no mapfile, no 'readlink -f'.

set -u

# ---------------------------------------------------------------------------
# Arguments and configuration
# ---------------------------------------------------------------------------

usage() {
    echo "Usage: bash install.sh [--target <dir>] [--dry-run]"
}

target=""
dry_run=0
while [ $# -gt 0 ]; do
    case "$1" in
        --target) [ $# -ge 2 ] || { usage >&2; exit 2; }; target="$2"; shift 2 ;;
        --target=*) target="${1#--target=}"; shift ;;
        --dry-run) dry_run=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

repo_root="$(cd "$(dirname "$0")" && pwd -P)"
payload="$repo_root/global"
top_files="CLAUDE.md settings.json"
item_dirs="skills agents commands output-styles hooks"

if [ -z "$target" ]; then
    target="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
fi
case "$target" in
    /*) ;;
    *) target="$PWD/$target" ;;
esac
if [ -d "$target" ]; then
    target="$(cd "$target" && pwd -P)"
fi

faults="${CLAUDE_SETTINGS_TEST_FAULTS:-}"
has_fault() {
    case ",$faults," in
        *",$1,"*) return 0 ;;
    esac
    return 1
}

# Never managed even if present in the payload: credentials and machine-local files.
is_excluded() {
    case "$1" in
        .credentials.json|settings.local.json) return 0 ;;
    esac
    return 1
}

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/claude-settings-run.XXXXXX")" || { echo "Cannot create a temporary directory." >&2; exit 1; }
trap 'rm -rf "$work_dir"' EXIT
results_file="$work_dir/results"
: > "$results_file"

# ---------------------------------------------------------------------------
# Helpers (never follow links)
# ---------------------------------------------------------------------------

exists_any() { [ -e "$1" ] || [ -L "$1" ]; }

add_result() {
    # add_result <status> <relpath> [detail]
    printf '%s\n' "$1" >> "$results_file"
    if [ -n "${3:-}" ]; then
        printf '[%s] %s  (%s)\n' "$1" "$2" "$3"
    else
        printf '[%s] %s\n' "$1" "$2"
    fi
}

same_content() {
    if [ -d "$1" ] && [ -d "$2" ]; then
        diff -r -q "$1" "$2" > /dev/null 2>&1
    elif [ -f "$1" ] && [ -f "$2" ]; then
        cmp -s "$1" "$2"
    else
        return 1
    fi
}

# Try a symbolic link once per run, outside the target, so that a dry run never
# touches the target. Some environments (e.g. Git Bash without native symlinks)
# "succeed" by copying, so the result must actually be a link.
probe_symlink() {
    has_fault nosymlink && return 1
    probe="$work_dir/probe"
    mkdir "$probe" && : > "$probe/src" || return 1
    ln -s "$probe/src" "$probe/link" 2> /dev/null || return 1
    [ -L "$probe/link" ]
}

can_symlink=0
probe_symlink && can_symlink=1
copied_any=0

planned_create() {
    if [ "$can_symlink" -eq 1 ]; then echo link; else echo copy; fi
}

# create_item <rel> <src> <dst>: sets $created_how to linked|copied on success; returns 1 on failure
# with the reason in $create_error.
create_error=""
created_how=""
create_item() {
    create_error=""
    created_how=""
    if has_fault "failcreate:$1"; then create_error="injected failure (failcreate:$1)"; return 1; fi
    parent="$(dirname "$3")"
    if ! mkdir -p "$parent" 2> "$work_dir/err"; then
        create_error="$(cat "$work_dir/err")"
        [ -n "$create_error" ] || create_error="cannot create $parent"
        return 1
    fi
    if [ "$can_symlink" -eq 1 ] && ln -s "$2" "$3" 2> /dev/null && [ -L "$3" ]; then
        created_how=linked
        return 0
    fi
    # A failed or fake (copying) ln may leave something behind; only clean up a non-link copy we just made.
    if exists_any "$3" && [ ! -L "$3" ] && same_content "$2" "$3"; then
        copied_any=1
        created_how=copied
        return 0
    fi
    if ! cp -R "$2" "$3" 2> "$work_dir/err"; then
        create_error="$(cat "$work_dir/err")"
        [ -n "$create_error" ] || create_error="copy failed"
        return 1
    fi
    copied_any=1
    created_how=copied
}

backup_root=""
run_stamp="$(date +%Y%m%d-%H%M%S)"
get_backup_root() {
    if [ -z "$backup_root" ]; then
        candidate="$target/claude-settings-backups/$run_stamp"
        n=1
        while exists_any "$candidate"; do
            candidate="$target/claude-settings-backups/$run_stamp-$n"
            n=$((n + 1))
        done
        mkdir -p "$candidate" || return 1
        backup_root="$candidate"
    fi
    return 0
}

# Replace an existing destination: move it into the backup directory, create the
# new item, and move the original back if creation fails (NFR-1).
update_item() {
    rel="$1"; src="$2"; dst="$3"
    if ! get_backup_root; then add_result failed "$rel" "could not create the backup directory"; return; fi
    backup="$backup_root/$rel"
    if ! mkdir -p "$(dirname "$backup")" || ! mv "$dst" "$backup" 2> "$work_dir/err"; then
        add_result failed "$rel" "could not back up existing item: $(cat "$work_dir/err" 2> /dev/null)"
        return
    fi
    if create_item "$rel" "$src" "$dst"; then
        add_result replaced "$rel" "$created_how; backup: $backup"
        return
    fi
    reason="$create_error"
    if ! exists_any "$dst" && mv "$backup" "$dst" 2> /dev/null; then
        add_result failed "$rel" "$reason; original restored"
    else
        add_result failed "$rel" "$reason; original kept at $backup"
    fi
}

sync_item() {
    rel="$1"
    src="$payload/$rel"
    dst="$target/$rel"
    if ! exists_any "$dst"; then
        if [ "$dry_run" -eq 1 ]; then add_result "would-$(planned_create)" "$rel"; return; fi
        if create_item "$rel" "$src" "$dst"; then
            add_result "$created_how" "$rel"
        else
            add_result failed "$rel" "$create_error"
        fi
        return
    fi
    if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
        add_result unchanged "$rel"
        return
    fi
    if [ ! -L "$dst" ] && [ "$can_symlink" -eq 0 ] && same_content "$src" "$dst"; then
        add_result unchanged "$rel" copy
        return
    fi
    if [ "$dry_run" -eq 1 ]; then add_result would-replace "$rel" "backup, then $(planned_create)"; return; fi
    update_item "$rel" "$src" "$dst"
}

# Print managed item paths (relative to the payload), one per line.
list_items() {
    for name in $top_files; do
        exists_any "$payload/$name" && printf '%s\n' "$name"
    done
    for dir in $item_dirs; do
        [ -d "$payload/$dir" ] || continue
        for entry in "$payload/$dir"/* "$payload/$dir"/.[!.]* "$payload/$dir"/..?*; do
            exists_any "$entry" || continue
            base="$(basename "$entry")"
            if is_excluded "$base"; then
                echo "WARNING: Skipping excluded file in payload: $dir/$base" >&2
                continue
            fi
            printf '%s\n' "$dir/$base"
        done
    done
}

# Remove links in the target that point into this repository's payload but whose
# source no longer exists. Plain files, directories and other links are left alone.
remove_orphans() {
    for name in $top_files; do printf '%s\n' "$name"; done > "$work_dir/candidates"
    for dir in $item_dirs; do
        [ -d "$target/$dir" ] || continue
        for entry in "$target/$dir"/* "$target/$dir"/.[!.]* "$target/$dir"/..?*; do
            exists_any "$entry" || continue
            printf '%s\n' "$dir/$(basename "$entry")"
        done
    done >> "$work_dir/candidates"
    while IFS= read -r rel; do
        path="$target/$rel"
        [ -L "$path" ] || continue
        link_target="$(readlink "$path")"
        case "$link_target" in
            "$payload"/*) ;;
            *) continue ;;
        esac
        exists_any "$link_target" && continue
        if [ "$dry_run" -eq 1 ]; then add_result would-remove "$rel" "orphan link"; continue; fi
        if rm -- "$path" 2> "$work_dir/err"; then
            add_result removed "$rel" "orphan link"
        else
            add_result failed "$rel" "could not remove orphan link: $(cat "$work_dir/err")"
        fi
    done < "$work_dir/candidates"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

if [ ! -d "$payload" ]; then
    echo "Payload directory not found: $payload" >&2
    exit 1
fi

echo "Repository: $repo_root"
echo "Target:     $target"
[ "$dry_run" -eq 1 ] && echo "Dry run: nothing will be changed."
if [ "$can_symlink" -eq 0 ]; then
    echo "WARNING: Symbolic links cannot be created here; falling back to copies." >&2
fi

if [ "$dry_run" -eq 0 ] && [ ! -d "$target" ]; then
    mkdir -p "$target" || { echo "Cannot create target directory: $target" >&2; exit 1; }
    target="$(cd "$target" && pwd -P)"
fi

list_items > "$work_dir/items"
while IFS= read -r rel; do
    sync_item "$rel"
done < "$work_dir/items"
remove_orphans

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------

echo ""
echo "Summary:"
sort "$results_file" | uniq -c | while read -r count status; do
    printf '  %-14s %s\n' "$status" "$count"
done

if [ -n "$backup_root" ] && [ -d "$backup_root" ]; then
    echo ""
    echo "Backups: $backup_root"
fi

if [ "$dry_run" -eq 1 ]; then
    echo ""
    echo "Dry run: no changes were made."
fi

if [ "$copied_any" -eq 1 ] || { [ "$dry_run" -eq 1 ] && [ "$can_symlink" -eq 0 ] && [ -s "$results_file" ]; }; then
    echo ""
    echo "Some items were copied because symbolic links could not be created."
    echo "Copied items are not updated by 'git pull'; run this script again after updating the repository."
    echo "Check that the target directory's filesystem supports symbolic links."
    echo "Then run this script again; the copies will be replaced with links."
fi

if grep -qx failed "$results_file"; then
    exit 1
fi
exit 0
