# Merge only controller-owned hook groups. Inputs from the caller are snapshots.
# Run from the installer's scratch directory; generated paths are not commands.
function fail(reason) {
    print reason > "/dev/stderr"
    exit 2
}
function object(node) { return type[node] == "object" }
function array(node) { return type[node] == "array" }
function string(node) { return type[node] == "string" }
function get_string(node, name,    child) {
    child = json_get(node, name)
    if (!string(child)) fail("Expected a string field in hook configuration: " name)
    return value[child]
}
function read_document(path,    result, record, status) {
    result = ""
    while ((status = (getline record < path)) > 0) result = result record "\n"
    close(path)
    if (status < 0) fail("Could not read hook input: " path)
    return json_parse(result)
}
function shell_quote(text,    i, c, q, out) {
    q = sprintf("%c", 39)
    out = q
    for (i = 1; i <= length(text); i++) {
        c = substr(text, i, 1)
        out = out (c == q ? q "\\" q q : c)
    }
    return out q
}
function make_command(script, digest, event,    path, guard, code) {
    path = ENVIRON["AGENT_SETTINGS_HOOK_DIR"] "/" script
    if (tool == "claude") return "bash " shell_quote(path)
    code = event == "PreToolUse" ? 2 : 1
    # Keep executable code in the approved declaration; nothing mutable is sourced.
    guard = "src=$1; expected=$2; blocked=$3; " \
        "fail() { echo 'Hook script verification failed. Reinstall and review the hook in Codex.' >&2; exit \"$blocked\"; }; " \
        "umask 077; tmp=$(mktemp \"${TMPDIR:-/tmp}/agent-settings-hook.XXXXXX\") || fail; " \
        "trap 'rm -f -- \"$tmp\"' EXIT; cp -- \"$src\" \"$tmp\" || fail; " \
        "if command -v sha256sum >/dev/null 2>&1; then actual=$(sha256sum < \"$tmp\") || fail; " \
        "else actual=$(shasum -a 256 < \"$tmp\") || fail; fi; " \
        "[ \"${actual%% *}\" = \"$expected\" ] || fail; bash \"$tmp\""
    return "bash -c " shell_quote(guard) " hook " shell_quote(path) " " shell_quote(digest) " " code
}
function event_supported(name) {
    return name == "SessionStart" || name == "UserPromptSubmit" || name == "PreToolUse" ||
        name == "PostToolUse" || name == "PostToolUseFailure" || name == "Stop" || name == "SubagentStart" || name == "SubagentStop"
}
function metadata(node, name, data) { json_set(node, name, json_scalar("string", data)) }
function empty_group(    group) {
    group = json_node("object")
    json_set(group, "hooks", json_node("array"))
    return group
}
function append_record(event, id, file, digest, group,    rec) {
    rec = json_node("object")
    metadata(rec, "id", id)
    metadata(rec, "event", event)
    metadata(rec, "file", file)
    metadata(rec, "digest", digest)
    json_set(rec, "group", group)
    json_append(records, rec)
}
function installable_handlers(format,    i,j,k,event,groups,group,handlers,handler,g,matcher,file,digest,id,kind,async) {
    if (!object(format)) fail("Expected a hook declaration object.")
    groups = json_get(format,"hooks")
    if (!groups) return
    if (!object(groups)) fail("Expected the hooks field to be an object.")
    for (i = 1; i <= size[groups]; i++) {
        event = label[groups,i]
        if (!event_supported(event)) {
            print "Skipping unsupported hook event: " event > "notes"
            continue
        }
        group = item[groups,i]
        if (!array(group)) fail("Expected a hook group array.")
        for (j = 1; j <= size[group]; j++) {
            g = item[group,j]
            if (!object(g)) fail("Expected a hook group object.")
            matcher = json_get(g,"matcher")
            if (matcher && !string(matcher)) fail("Expected a matcher string.")
            handlers = json_get(g,"hooks")
            if (!array(handlers)) fail("Expected a hook handler array.")
            for (k = 1; k <= size[handlers]; k++) {
                handler = item[handlers,k]
                if (!object(handler)) fail("Expected a hook handler object.")
                kind = get_string(handler,"type")
                if (kind != "command") {
                    print "Skipping unsupported hook handler in " event > "notes"
                    continue
                }
                async = json_get(handler, "async")
                if (tool == "codex" && event == "PreToolUse" && async &&
                    !(type[async] == "literal" && value[async] == "false")) {
                    print "Skipping asynchronous Codex PreToolUse hook" > "notes"
                    continue
                }
                file = get_string(handler,"command")
                if (file !~ /^[A-Za-z0-9][A-Za-z0-9._-]*\.sh$/ || !(file in available) ||
                    json_get(handler, "commandWindows") || json_get(handler, "command_windows")) {
                    print "Skipping missing or invalid hook script in " event > "notes"
                    continue
                }
                digest = available[file]
                id = json_quote(event) ":" (matcher ? json_quote(value[matcher]) : "null") ":" json_quote(file)
                if (id in desired) fail("Repeated repository hook identity.")
                desired[id] = empty_group()
                ordered[++desired_count] = id
                if (matcher) json_set(desired[id], "matcher", matcher)
                metadata(handler, "command", make_command(file,digest,event))
                json_append(json_get(desired[id],"hooks"),handler)
                events[id] = event
                files[id] = file
                digests[id] = digest
            }
        }
    }
}
function find_group(groups, group,    n, i, slot) {
    for (i = 1; i <= size[groups]; i++) {
        if (json_same(item[groups,i],group)) { slot = i; n++ }
    }
    if (n > 1) return -1
    return slot + 0
}
function merge_legacy_value(target, name, source,    prior,i) {
    prior = json_get(target,name)
    if (!object(source) || !prior || !object(prior)) {
        json_set(target,name,source)
        return
    }
    for (i = 1; i <= size[source]; i++) merge_legacy_value(prior,label[source,i],item[source,i])
}
function merge_declarations(target, previous,    i,id,event,groups,slot,rec,group,tool_groups,owned,prior,did_change,file) {
    tool_groups = json_get(target, "hooks")
    if (tool_groups && !object(tool_groups)) fail("Invalid user hooks declaration.")
    if (!tool_groups) tool_groups = json_node("object")
    owned = json_get(previous, "records")
    if (owned && !array(owned)) fail("Invalid managed hook state.")
    records = json_node("array")
    for (i = 1; i <= size[owned]; i++) {
        rec = item[owned,i]
        id = get_string(rec,"id")
        event = get_string(rec,"event")
        file = get_string(rec,"file")
        prior = json_get(rec,"group")
        if (!event_supported(event) || !object(prior) || file !~ /^[A-Za-z0-9][A-Za-z0-9._-]*\.sh$/ || id in seen)
            fail("Invalid managed hook state.")
        seen[id] = 1
        if ((file in owned_files) && owned_files[file] != get_string(rec, "digest")) fail("Inconsistent hook state.")
        owned_files[file] = get_string(rec, "digest")
        old_commands[file,++command_counts[file]] = value[json_get(item[json_get(prior, "hooks"),1], "command")]
        groups = json_get(tool_groups,event)
        if (groups && !array(groups)) fail("Invalid user hook group array.")
        slot = find_group(groups,prior)
        if (slot <= 0) {
            print "Preserved a changed or ambiguous user hook in " event > "notes"
            protected_files[file] = 1
            json_append(records,rec)
            continue
        }
        if (id in desired) {
            group = desired[id]
            if (!json_same(prior,group)) {
                if (tool == "codex" && (event in inline_events || "*" in inline_events))
                    fail("Could not separate a managed hook from an inline Codex hook in " event)
                item[groups,slot] = group
            }
            append_record(event,id,files[id],digests[id],group)
        } else {
            if (slot == size[groups]) size[groups]--
            else if (tool == "codex") item[groups,slot] = empty_group()
            else {
                for (; slot < size[groups]; slot++) item[groups,slot] = item[groups,slot+1]
                size[groups]--
            }
            print "Removing managed hook in " event > "notes"
        }
    }
    for (i = 1; i <= desired_count; i++) {
        id = ordered[i]
        if (id in seen) continue
        event = events[id]
        group = desired[id]
        groups = json_get(tool_groups,event)
        if (groups && !array(groups)) fail("Invalid user hook group array.")
        slot = find_group(groups,group)
        if (slot != 0) {
            print "Preserved an existing equivalent hook in " event > "notes"
            continue
        }
        if (tool == "codex" && (event in inline_events || "*" in inline_events))
            fail("Could not separate a managed hook from an inline Codex hook in " event)
        if (!groups) {
            groups = json_node("array")
            json_set(tool_groups,event,groups)
        }
        json_append(groups, group)
        append_record(event,id,files[id],digests[id],group)
        print "Adding managed hook in " event > "notes"
    }
    if (size[tool_groups]) json_set(target,"hooks",tool_groups)
}
function referenced(file,    events,i,j,k,m,h,groups,command,path) {
    if (has_inline_hooks) return 1
    path = ENVIRON["AGENT_SETTINGS_HOOK_DIR"] "/" file
    events = json_get(cloned, "hooks")
    for (i=1; i<=size[events]; i++) {
        groups = item[events,i]
        for (j=1; j<=size[groups]; j++) {
            h = json_get(item[groups,j], "hooks")
            for (k=1; k<=size[h]; k++) {
                command = value[json_get(item[h,k], "command")]
                if (index(command, path)) return 1
                for (m=1; m<=command_counts[file]; m++)
                    if (old_commands[file,m] && index(command, old_commands[file,m])) return 1
            }
        }
    }
    return 0
}
BEGIN {
    while ((getline line < "scripts") > 0) {
        split(line, fields, "\t")
        available[fields[1]] = fields[2]
    }
    while ((getline line < "inline") > 0) { inline_events[line] = 1; has_inline_hooks = 1 }
    original = read_document("target")
    cloned = json_parse(json_print(original))
    source = read_document("manifest")
    previous = read_document("state")
    if (!object(original) || !object(previous)) fail("Expected a user settings object and managed state object.")
    installable_handlers(source)
    merge_declarations(cloned, previous)
    for (i=1; i<=size[records]; i++) {
        record = item[records,i]
        file = get_string(record,"file")
        if (file in protected_files && get_string(record,"digest") != owned_files[file])
            fail("A user-edited hook shares the script being updated: " file)
    }
    if (tool == "claude") {
        base = read_document("base-settings")
        if (!object(base)) fail("Claude Code payload settings must be an object.")
        for (i=1; i<=size[base]; i++) {
            name = label[base,i]
            # Every payload key is managed except the hook declaration, which the hook records own.
            if (name != "hooks") merge_legacy_value(cloned,name,item[base,i])
        }
    }
    if (!json_same(original,cloned)) print json_print(cloned) > "after"
    if (size[records] || json_get(previous,"records")) {
        package_state = json_node("object")
        json_set(package_state,"records",records)
        if (!json_same(package_state, previous)) print json_print(package_state) > "state-after"
    }
    for (i=1; i<=size[records]; i++) {
        record = item[records,i]
        file = get_string(record,"file")
        id = get_string(record,"id")
        if (id in desired && json_same(json_get(record,"group"),desired[id])) {
            if (!(file in to_install)) print file "\t" digests[id] "\t" (file in owned_files ? owned_files[file] : "-") > "install-scripts"
            to_install[file] = 1
        }
        keep_files[file] = 1
    }
    for (file in owned_files)
        if (!(file in keep_files) && !referenced(file)) print file "\t" owned_files[file] > "remove-scripts"
}
