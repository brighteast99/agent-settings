#!/usr/bin/env bash
# Apply agent-settings with bash 3.2 and system utilities.
set -u

# ---------------------------------------------------------------------------
# Arguments and configuration
# ---------------------------------------------------------------------------

usage() {
    echo "Usage: bash install.sh [--tool claude|codex] [--target <dir>] [--skills-target <dir>] [--dry-run] [--enable-auto-sync]"
}

target=""
tool=""
skills_target=""
dry_run=0
enable_auto_sync=0
register_auto_sync=0
while [ $# -gt 0 ]; do
    case "$1" in
        --tool) [ "$#" -ge 2 ] || { usage >&2; exit 2; }; tool="$2"; shift 2 ;;
        --tool=*) tool="${1#--tool=}"; shift ;;
        --skills-target) [ "$#" -ge 2 ] || { usage >&2; exit 2; }; skills_target="$2"; shift 2 ;;
        --skills-target=*) skills_target="${1#--skills-target=}"; shift ;;
        --target) [ $# -ge 2 ] || { usage >&2; exit 2; }; target="$2"; shift 2 ;;
        --target=*) target="${1#--target=}"; shift ;;
        --dry-run) dry_run=1; shift ;;
        --enable-auto-sync) enable_auto_sync=1; shift ;;
        --register-auto-sync) register_auto_sync=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

if [ -z "$tool" ]; then
    if [ ! -t 0 ]; then
        echo "Specify --tool claude or --tool codex in non-interactive mode." >&2
        exit 2
    fi
    while :; do
        printf 'Apply settings to [1] Claude Code, [2] Codex, or [q] Cancel: ' >&2
        IFS= read -r choice || exit 0
        case "$choice" in
            1|claude) tool=claude; break ;;
            2|codex) tool=codex; break ;;
            ''|q|Q) exit 0 ;;
            *) echo "Choose 1, 2, or q." >&2 ;;
        esac
    done
fi

repo_root="$(cd "$(dirname "$0")" && pwd -P)" || exit 1
payload="$repo_root/global"
top_files="CLAUDE.md settings.json"
item_dirs="skills agents commands output-styles hooks"

case "$tool" in
    claude)
        if [ -n "$skills_target" ]; then echo "--skills-target requires Codex." >&2; exit 2; fi
        target="${target:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}}"
        ;;
    codex)
        if [ -n "$target" ]; then skills_target="${skills_target:-$target/skills}"; fi
        target="${target:-${CODEX_HOME:-$HOME/.codex}}"
        skills_target="${skills_target:-$HOME/.agents/skills}"
        top_files="AGENTS.md"
        item_dirs="skills"
        ;;
    *) usage >&2; exit 2 ;;
esac

# Resolve existing ancestors physically, retaining missing suffixes for dry-run.
normalize_target() {
    local path="$1" base parent
    case "$path" in /*) ;; *) path="$PWD/$path" ;; esac
    while [ "$path" != / ] && [ "${path%/}" != "$path" ]; do path="${path%/}"; done
    [ ! -L "$path" ] || return 1
    if [ -d "$path" ]; then (cd "$path" && pwd -P); return; fi
    [ ! -e "$path" ] || return 1
    base="${path##*/}"
    parent="$(normalize_target "${path%/*}/")" || return 1
    case "$base" in .) printf '%s\n' "$parent" ;; ..) dirname "$parent" ;; *) printf '%s/%s\n' "${parent%/}" "$base" ;; esac
}

target="$(normalize_target "$target")" || { echo "Invalid or linked settings directory." >&2; exit 2; }
if [ "$tool" = codex ]; then
    skills_target="$(normalize_target "$skills_target")" || { echo "Invalid or linked skills directory." >&2; exit 2; }
else
    skills_target="$target/skills"
fi

overlaps() {
    case "$1/" in "$2/"*) return 0 ;; esac
    case "$2/" in "$1/"*) return 0 ;; esac
    return 1
}

if [ "$target" = / ] || [ "$skills_target" = / ] ||
    overlaps "$target" "$repo_root" || overlaps "$skills_target" "$repo_root"; then
    # A test target may be inside the checkout, but never inside the payload
    # or an ancestor of the checkout.
    case "$repo_root/" in "$target/"*|"$skills_target/"*) echo "Unsafe target directory." >&2; exit 2 ;; esac
    if overlaps "$target" "$payload" || overlaps "$skills_target" "$payload"; then
        echo "Target overlaps the payload." >&2; exit 2
    fi
fi
if [ "$tool" = codex ] && [ "$skills_target" != "$target/skills" ] && overlaps "$target" "$skills_target"; then
    echo "Settings and skills directories overlap." >&2; exit 2
fi

register_install() {
    bash "$repo_root/scripts/auto-sync.sh" register "$tool" "$target" "$skills_target"
}

if [ "$register_auto_sync" -eq 1 ]; then
    if [ "$dry_run" -eq 1 ]; then exit 0; fi
    register_install
    exit $?
fi

faults="${AGENT_SETTINGS_TEST_FAULTS-${AGENT_CONFIG_TEST_FAULTS-${CLAUDE_SETTINGS_TEST_FAULTS:-}}}"
has_fault() {
    case ",$faults," in
        *",$1,"*) return 0 ;;
    esac
    return 1
}

# Never managed even if present in the payload: credentials and machine-local files.
is_excluded() {
    case "$1" in
        .credentials.json|settings.local.json|auth.json) return 0 ;;
    esac
    return 1
}

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/agent-settings-run.XXXXXX")" || { echo "Cannot create a temporary directory." >&2; exit 1; }
settings_lock=""
cleanup_install() {
    if [ -n "$settings_lock" ]; then rmdir -- "$settings_lock"; fi
    rm -rf "$work_dir"
}
trap cleanup_install EXIT
trap 'exit 1' HUP INT TERM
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
        if [ -L "$target/agent-settings-backups" ]; then return 1; fi
        candidate="$target/agent-settings-backups/$run_stamp"
        n=1
        while exists_any "$candidate"; do
            candidate="$target/agent-settings-backups/$run_stamp-$n"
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

destination_for() {
    case "$1" in
        skills/*) printf '%s/%s\n' "$skills_target" "${1#skills/}" ;;
        *) printf '%s/%s\n' "$target" "$1" ;;
    esac
}

sync_item() {
    rel="$1"
    src="$payload/$rel"
    dst="$(destination_for "$rel")"
    if [ "$rel" = CLAUDE.md ] && [ -f "$payload/AGENTS.md" ]; then src="$payload/AGENTS.md"; fi
    if [ -L "$(dirname "$dst")" ]; then add_result failed "$rel" "linked parent"; return; fi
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
        if [ "$name" = CLAUDE.md ] && [ -f "$payload/AGENTS.md" ]; then printf '%s\n' "$name"; continue; fi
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
        scan_dir="$target/$dir"
        [ "$dir" != skills ] || scan_dir="$skills_target"
        [ -d "$scan_dir" ] && [ ! -L "$scan_dir" ] || continue
        for entry in "$scan_dir"/* "$scan_dir"/.[!.]* "$scan_dir"/..?*; do
            exists_any "$entry" || continue
            printf '%s\n' "$dir/$(basename "$entry")"
        done
    done >> "$work_dir/candidates"
    while IFS= read -r rel; do
        path="$(destination_for "$rel")"
        is_excluded "${rel##*/}" && continue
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
echo "Agent:      $tool"
echo "Target:     $target"
echo "Skills:     $skills_target"
[ "$dry_run" -eq 1 ] && echo "Dry run: nothing will be changed."
if [ "$can_symlink" -eq 0 ]; then
    echo "WARNING: Symbolic links cannot be created here; falling back to copies." >&2
fi

if [ "$dry_run" -eq 0 ] && [ ! -d "$target" ]; then
    mkdir -p "$target" || { echo "Cannot create target directory: $target" >&2; exit 1; }
    target="$(cd "$target" && pwd -P)"
fi

if [ "$dry_run" -eq 0 ]; then
    if ! mkdir -- "$target/.agent-settings-install.lock" 2>/dev/null; then
        echo "Settings target is busy or unavailable. Retry when the active install finishes." >&2
        exit 1
    fi
    settings_lock="$target/.agent-settings-install.lock"
fi

sync_codex_config() {
    local config="$target/config.toml" snapshot="$work_dir/config-before"
    local desired="$work_dir/config-after" existing=0 final_lf=0 pending backup
    if [ -L "$config" ] || { exists_any "$config" && [ ! -f "$config" ]; }; then
        add_result failed config.toml "expected a regular file"; return
    fi
    if [ -f "$config" ]; then
        cp -p "$config" "$snapshot" 2>/dev/null || { add_result failed config.toml "could not read settings"; return; }
        existing=1
    else
        : > "$snapshot"
    fi
    if [ "$(tail -c 1 "$snapshot" | od -An -tu1 | tr -d '[:space:]')" = 10 ]; then final_lf=1; fi
    if ! LC_ALL=C awk -v final_lf="$final_lf" -f "$repo_root/scripts/update-codex-config.awk" "$snapshot" > "$desired"; then
        add_result failed config.toml "unsupported or ambiguous TOML structure"; return
    fi
    if [ "$existing" -eq 1 ] && cmp -s "$snapshot" "$desired"; then add_result unchanged config.toml; return; fi
    if [ "$dry_run" -eq 1 ]; then add_result would-update config.toml "managed reasoning effort"; return; fi

    pending="$(mktemp "$target/.agent-settings.XXXXXX")" || { add_result failed config.toml "temporary file failed"; return; }
    # The temporary file is private. Keep its permissions on replacement.
    if ! cat "$desired" > "$pending"; then
        rm -f -- "$pending"; add_result failed config.toml "could not prepare update"; return
    fi
    if [ "$existing" -eq 1 ]; then
        if ! get_backup_root; then rm -f -- "$pending"; add_result failed config.toml "could not create backup"; return; fi
        backup="$backup_root/config.toml"
        if ! cp -p "$snapshot" "$backup"; then rm -f -- "$pending"; add_result failed config.toml "could not back up settings"; return; fi
    fi
    if has_fault failcreate:config.toml || [ -L "$config" ] ||
        { [ "$existing" -eq 1 ] && ! cmp -s "$config" "$snapshot"; } ||
        { [ "$existing" -eq 0 ] && exists_any "$config"; } ||
        ! mv -f -- "$pending" "$config"; then
        rm -f -- "$pending"
        add_result failed config.toml "could not install settings safely"
        return
    fi
    add_result updated config.toml "managed reasoning effort"
}

harness_library="$payload/harness/lib/install-hooks.sh"
if [ -f "$harness_library" ] && [ ! -L "$harness_library" ]; then
    if [ -L "$payload/harness" ] || [ -L "$payload/harness/lib" ]; then
        echo "Harness library directory is linked." >&2
        exit 1
    fi
    . "$harness_library"
    if ! sync_harness; then exit 1; fi
    if [ "$tool" = claude ] && [ "$harness_active" -eq 1 ]; then top_files="CLAUDE.md"; fi
fi

if [ "$tool" = codex ]; then
    if exists_any "$target/AGENTS.override.md"; then echo "Note: Codex may load AGENTS.override.md before AGENTS.md."; fi
    sync_codex_config
    echo "Claude-specific settings and output styles use Codex equivalents; Claude-only directories are skipped."
fi

if ! grep -qx failed "$results_file"; then
    list_items > "$work_dir/items"
    while IFS= read -r rel; do
        sync_item "$rel"
    done < "$work_dir/items"
    remove_orphans
fi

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
if [ -n "$settings_lock" ]; then
    rmdir -- "$settings_lock" || exit 1
    settings_lock=""
fi
if [ "$enable_auto_sync" -eq 1 ] && [ "$dry_run" -eq 0 ]; then
    if ! register_install; then
        echo "Installation succeeded, but auto-sync registration failed." >&2
        exit 1
    fi
fi
exit 0
