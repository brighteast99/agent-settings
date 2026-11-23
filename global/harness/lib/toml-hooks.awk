# Reuse the existing TOML lexical scan. Detect declarations separately from
# hooks.state, which belongs to Codex and must not influence installer ownership.
function hook_key_part(text,    match_text, decoded) {
    sub(/^[ \t]+/, "", text)
    if (match(text, /^[A-Za-z0-9_-]+/)) {
        key_tail = substr(text, RLENGTH + 1)
        return substr(text, 1, RLENGTH)
    }
    if (match(text, /^"([^"\\]|\\.)*"/)) {
        match_text = substr(text, 1, RLENGTH)
        key_tail = substr(text, RLENGTH + 1)
        return value[json_parse(match_text)]
    }
    if (match(text, /^\047[^\047]*\047/)) {
        decoded = substr(text, 2, RLENGTH - 2)
        key_tail = substr(text, RLENGTH + 1)
        return decoded
    }
    key_tail = text
    return ""
}
function inspect_line(text,    is_table, first, second, rest) {
    sub(/^[ \t]+/, "", text)
    if (!length(text) || substr(text, 1, 1) == "#") return
    is_table = substr(text, 1, 1) == "["
    if (!is_table && !at_root && !inside_hooks) return
    if (is_table) sub(/^\[\[?/, "", text)
    first = hook_key_part(text)
    rest = key_tail
    sub(/^[ \t]+/, "", rest)
    if (is_table) {
        at_root = 0
        inside_hooks = first == "hooks" && substr(rest, 1, 1) == "]"
    }
    if (first != "hooks") {
        if (!is_table && inside_hooks && first != "state") declarations[first] = 1
        return
    }
    if (substr(rest, 1, 1) == ".") {
        second = hook_key_part(substr(rest, 2))
        if (second != "state") declarations[second == "" ? "*" : second] = 1
    } else if (!is_table || substr(rest, 1, 1) != "]") declarations["*"] = 1
}
BEGIN { at_root = 1 }
{
    # gawk, mawk and BusyBox all run the primary scanner first, so use a
    # separate pass to retain state before each line, even on multiline values.
    lines[FNR] = $0
}
END {
    quote = ""
    depth = 0
    for (line_no = 1; line_no <= FNR; line_no++) {
        line_with_hooks = lines[line_no]
        sub(/\r$/, "", line_with_hooks)
        if (quote == "" && depth == 0) inspect_line(line_with_hooks)
        scan(line_with_hooks)
    }
    if (bad || quote != "" || depth != 0) exit 2
    for (event_with_hooks in declarations) print event_with_hooks
}
