# Called from install.sh after validating the target and acquiring its lock.
harness_active=0
harness_error() { add_result failed harness "$1"; }

harness_hash() {
    local result
    if command -v sha256sum >/dev/null 2>&1; then
        result=$(sha256sum < "$1") || return 1
    else
        result=$(shasum -a 256 < "$1") || return 1
    fi
    printf '%s\n' "${result%% *}"
}

harness_stamp() {
    if [ -L "$1" ]; then
        printf 'link:%s:' "$(readlink "$1")"
    elif [ -f "$1" ]; then
        printf 'file:'
    elif [ ! -e "$1" ]; then
        printf 'missing\n'
        return
    else
        return 1
    fi
    harness_hash "$1"
}

harness_install_script() {
    local file="$1" digest="$2" previous="$3" src dst existing temp
    src="$payload/harness/scripts/$file"
    dst="$hook_dir/$file"
    [ "$(harness_hash "$src")" = "$digest" ] || return 1
    if [ -L "$dst" ]; then
        [ "$(readlink "$dst")" = "$src" ] || return 1
        if [ "$previous" = - ]; then return 1; fi
        return 0
    elif [ -f "$dst" ]; then
        existing=$(harness_hash "$dst") || return 1
        [ "$previous" != - ] && { [ "$existing" = "$previous" ] || [ "$existing" = "$digest" ]; } || return 1
        [ "$existing" != "$digest" ] || return 0
    elif [ -e "$dst" ]; then
        return 1
    fi
    temp=$(mktemp "$hook_dir/.install.XXXXXX") || return 1
    if [ "$can_symlink" -eq 1 ]; then
        rm -f -- "$temp" && ln -s "$src" "$temp" || { rm -f -- "$temp"; return 1; }
    elif ! cp -- "$src" "$temp"; then
        rm -f -- "$temp"
        return 1
    else
        copied_any=1
    fi
    mv -f -- "$temp" "$dst"
}

harness_remove_scripts() {
    local file digest dst link
    while IFS="$(printf '\t')" read -r file digest; do
        case "$file" in *[!A-Za-z0-9._-]*|'') return 1 ;; esac
        dst="$hook_dir/$file"
        if [ -L "$dst" ]; then
            link=$(readlink "$dst")
            [ "$link" != "$payload/harness/scripts/$file" ] || rm -- "$dst" || return 1
        elif [ -f "$dst" ] && [ "$(harness_hash "$dst")" = "$digest" ]; then
            rm -- "$dst" || return 1
        fi
    done < "$1"
}

harness_finish() {
    local temp retired
    if [ -f "$journal/next-state" ]; then
        temp=$(mktemp "$target/.hook-state.XXXXXX") || return 1
        cp -- "$journal/next-state" "$temp" && mv -f -- "$temp" "$hook_state" || {
            rm -f -- "$temp"
            return 1
        }
    fi
    if has_fault harness-before-cleanup; then return 1; fi
    harness_remove_scripts "$journal/removals" || return 1
    retired=$(mktemp -d "$target/.hook-retired.XXXXXX") || return 1
    if ! mv -- "$journal" "$retired/record"; then
        rmdir -- "$retired"
        return 1
    fi
    if has_fault harness-after-retire; then return 1; fi
    rm -f -- "$retired/record/expected" "$retired/record/previous" "$retired/record/next-state" \
        "$retired/record/removals" "$retired/record/scripts" "$retired/record/prepared"
    rmdir -- "$retired/record" "$retired"
}

sync_harness() {
    local source="$payload/harness" manifest settings snapshot prepare current before expect backup pending
    local file path digest previous note missing_script=0
    manifest="$source/$tool.unix.json"
    hook_dir="$target/hooks/agent-settings"
    hook_state="$target/.agent-settings-harness.json"
    journal="$target/.agent-settings-harness-pending"
    if ! exists_any "$manifest" && ! exists_any "$hook_state" && ! exists_any "$journal"; then return 0; fi
    harness_active=1
    settings="$target/hooks.json"
    [ "$tool" != claude ] || settings="$target/settings.json"
    if [ -L "$source" ] || [ -L "$source/scripts" ] || [ -L "$manifest" ] ||
        [ -L "$hook_state" ] || [ -L "$journal" ] || [ -L "$target/hooks" ] || [ -L "$hook_dir" ]; then
        harness_error "Linked hook input or state path."
        return 1
    fi
    if [ -L "$settings" ] && { [ "$tool" != claude ] || [ "$(readlink "$settings")" != "$payload/settings.json" ]; }; then
        harness_error "Existing settings link is not owned by this clone."
        return 1
    fi

    prepare="$work_dir/harness"
    mkdir "$prepare" || return 1
    snapshot="$prepare/target"
    current=$(harness_stamp "$settings") || { harness_error "Invalid hook configuration path."; return 1; }
    if exists_any "$journal"; then
        if [ ! -f "$journal/expected" ] || [ ! -f "$journal/previous" ] || [ ! -f "$journal/removals" ] || [ ! -f "$journal/scripts" ]; then
            harness_error "Incomplete hook recovery record. Retain the original settings and review the record."
            return 1
        fi
        if [ "$dry_run" -eq 1 ]; then
            harness_error "A previous hook installation needs recovery. Rerun without --dry-run."
            return 1
        fi
        if [ "$current" = "$(cat "$journal/expected")" ] && [ -f "$journal/prepared" ]; then
            harness_finish || { harness_error "Could not recover managed hook state."; return 1; }
        elif [ "$current" != "$(cat "$journal/previous")" ]; then
            harness_error "User settings changed after an interrupted install; recovery was skipped."
            return 1
        else
            : > "$prepare/resuming"
        fi
    fi

    for file in target state manifest base-settings; do printf '{}\n' > "$prepare/$file"; done
    for file in inline scripts; do : > "$prepare/$file"; done
    [ "$current" = missing ] || cp -- "$settings" "$snapshot" || return 1
    ! exists_any "$hook_state" || cp -- "$hook_state" "$prepare/state" || return 1
    ! exists_any "$manifest" || cp -- "$manifest" "$prepare/manifest" || return 1
    if [ "$tool" = claude ]; then
        ! exists_any "$payload/settings.json" || cp -- "$payload/settings.json" "$prepare/base-settings" || return 1
    elif exists_any "$target/config.toml"; then
        if [ -L "$target/config.toml" ] || ! LC_ALL=C awk -v inspect_only=1 \
            -f "$repo_root/scripts/update-codex-config.awk" -f "$source/lib/json.awk" \
            -f "$source/lib/toml-hooks.awk" "$target/config.toml" > "$prepare/inline"; then
            harness_error "Could not inspect inline Codex hooks."
            return 1
        fi
    fi
    for path in "$source/scripts/"*.sh; do
        [ -f "$path" ] && [ ! -L "$path" ] || continue
        file=${path##*/}
        case "$file" in *[!A-Za-z0-9._-]*|'') continue ;; esac
        digest=$(harness_hash "$path") || return 1
        printf '%s\t%s\n' "$file" "$digest" >> "$prepare/scripts"
    done
    for file in target state manifest base-settings; do
        LC_ALL=C tr -d '\000' < "$prepare/$file" > "$prepare/nul-check" || return 1
        if ! cmp -s "$prepare/$file" "$prepare/nul-check"; then
            harness_error "Invalid NUL byte in hook configuration."
            return 1
        fi
    done
    if ! (cd "$prepare" && AGENT_SETTINGS_HOOK_DIR="$hook_dir" LC_ALL=C awk -v tool="$tool" \
        -f "$source/lib/json.awk" -f "$source/lib/merge.awk" </dev/null) 2> "$prepare/error"; then
        harness_error "$(cat "$prepare/error")"
        return 1
    fi
    if [ -f "$prepare/notes" ]; then
        while IFS= read -r note; do printf '%s\n' "$note"; done < "$prepare/notes"
    fi
    # Materialize a regular Claude settings file on the first applicable install,
    # even if the equivalent managed content was already present in the link.
    if [ "$tool" = claude ] && [ -L "$settings" ] && [ -f "$prepare/state-after" ] && [ ! -f "$prepare/after" ]; then
        cp -- "$snapshot" "$prepare/after" || return 1
    fi
    [ -f "$prepare/install-scripts" ] || : > "$prepare/install-scripts"
    [ -f "$prepare/remove-scripts" ] || : > "$prepare/remove-scripts"
    if [ ! -d "$journal" ]; then
        while IFS="$(printf '\t')" read -r file digest previous; do
            path="$hook_dir/$file"
            if ! exists_any "$path"; then missing_script=1; continue; fi
            if [ "$previous" = - ] ||
                { [ -L "$path" ] && [ "$(readlink "$path")" != "$source/scripts/$file" ]; } ||
                { [ ! -L "$path" ] && { [ ! -f "$path" ] || [ "$(harness_hash "$path")" != "$previous" ]; }; }; then
                harness_error "Hook script conflict: $file"
                return 1
            fi
        done < "$prepare/install-scripts"
    fi
    if [ ! -f "$prepare/state-after" ] && [ ! -f "$prepare/after" ] && [ ! -d "$journal" ] &&
        [ "$missing_script" -eq 0 ]; then
        add_result unchanged "${settings##*/}" "harness"
        return
    fi
    if [ "$dry_run" -eq 1 ]; then
        add_result would-update "${settings##*/}" "harness"
        return
    fi

    expect="$current"
    if [ -f "$prepare/after" ]; then
        expect="file:$(harness_hash "$prepare/after")" || return 1
    fi

    if [ -d "$journal" ]; then
        if [ "$expect" != "$(cat "$journal/expected")" ]; then
            harness_error "Repository or user settings changed during interrupted install."
            return 1
        fi
    else
        pending=$(mktemp -d "$target/.hook-journal.XXXXXX") || return 1
        if ! { printf '%s\n' "$current" > "$pending/previous" && printf '%s\n' "$expect" > "$pending/expected" &&
            cp -- "$prepare/install-scripts" "$pending/scripts" && cp -- "$prepare/remove-scripts" "$pending/removals" &&
            { [ ! -f "$prepare/state-after" ] || cp -- "$prepare/state-after" "$pending/next-state"; } &&
            mv -- "$pending" "$journal"; }; then
            rm -f -- "$pending/previous" "$pending/expected" "$pending/scripts" "$pending/removals" "$pending/next-state"
            rmdir -- "$pending"
            harness_error "Could not prepare hook recovery record."
            return 1
        fi
    fi
    if [ -s "$journal/scripts" ]; then
        mkdir -p -- "$hook_dir" || return 1
        while IFS="$(printf '\t')" read -r file digest previous; do
            case "$file" in *[!A-Za-z0-9._-]*|'') return 1 ;; esac
            if ! harness_install_script "$file" "$digest" "$previous"; then
                # On resume the file might already have the exact planned content.
                if ! [ -f "$prepare/resuming" ] || ! harness_install_script "$file" "$digest" "$digest"; then
                    harness_error "Hook script conflict: $file"
                    return 1
                fi
            fi
        done < "$journal/scripts"
    fi
    if has_fault harness-after-scripts; then harness_error "Injected hook installation interruption."; return 1; fi
    : > "$journal/prepared" || return 1
    if [ -f "$prepare/after" ]; then
        if [ "$current" != missing ]; then
            get_backup_root || return 1
            backup="$backup_root/${settings##*/}"
            cp -p -- "$snapshot" "$backup" || return 1
        fi
        pending=$(mktemp "$target/.hook-config.XXXXXX") || return 1
        if ! cp -- "$prepare/after" "$pending" ||
            [ "$(harness_stamp "$settings")" != "$current" ] ||
            ! mv -f -- "$pending" "$settings"; then
            rm -f -- "$pending"
            harness_error "User settings changed or could not be replaced; rerun the installer."
            return 1
        fi
        add_result updated "${settings##*/}" "harness"
    fi
    if has_fault harness-after-declaration; then harness_error "Injected hook installation interruption."; return 1; fi
    harness_finish || { harness_error "Could not finalize managed hook state."; return 1; }
}
