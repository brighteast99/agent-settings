# JSON nodes keep object names decoded and scalar values in their original form.
# All parsing uses LC_ALL=C so byte offsets and UTF-8 escape decoding agree.
function json_error(message) {
    print "Invalid JSON at byte " position ": " message > "/dev/stderr"
    exit 2
}
function json_space() {
    while (substr(input, position, 1) ~ /^[ \r\n\t]$/) position++
}
function json_hex(word, i, n, digit) {
    if (word !~ /^[0-9a-fA-F]+$/ || length(word) != 4) json_error("invalid Unicode escape")
    for (i = 1; i <= 4; i++) {
        digit = index("0123456789abcdef", tolower(substr(word, i, 1))) - 1
        n = n * 16 + digit
    }
    return n
}
function json_utf8(n) {
    if (n < 128) return sprintf("%c", n)
    if (n < 2048) return sprintf("%c%c", 192 + int(n / 64), 128 + n % 64)
    if (n < 65536) return sprintf("%c%c%c", 224 + int(n / 4096), 128 + int(n / 64) % 64, 128 + n % 64)
    return sprintf("%c%c%c%c", 240 + int(n / 262144), 128 + int(n / 4096) % 64, 128 + int(n / 64) % 64, 128 + n % 64)
}
BEGIN { for (octet = 1; octet < 256; octet++) ordinal[sprintf("%c", octet)] = octet }
function json_validate_utf8(text,    i, byte, remaining, lower, upper) {
    lower = 128
    upper = 191
    for (i = 1; i <= length(text); i++) {
        byte = ordinal[substr(text,i,1)]
        if (remaining) {
            if (byte < lower || byte > upper) json_error("invalid UTF-8")
            remaining--
            lower = 128
            upper = 191
        } else if (byte > 127) {
            if (byte >= 194 && byte <= 223) remaining = 1
            else if (byte >= 224 && byte <= 239) {
                remaining = 2
                if (byte == 224) lower = 160
                if (byte == 237) upper = 159
            } else if (byte >= 240 && byte <= 244) {
                remaining = 3
                if (byte == 240) lower = 144
                if (byte == 244) upper = 143
            } else json_error("invalid UTF-8")
        }
    }
    if (remaining) json_error("truncated UTF-8")
}
function json_string(    ch, e, s, code, tail) {
    if (substr(input, position++, 1) != "\"") json_error("expected string")
    while (position <= length(input)) {
        ch = substr(input, position++, 1)
        if (ch == "\"") return s
        if (ch == "\\") {
            e = substr(input, position++, 1)
            if (e == "\"" || e == "\\" || e == "/") s = s e
            else if (e == "b") s = s sprintf("%c", 8)
            else if (e == "f") s = s sprintf("%c", 12)
            else if (e == "n") s = s "\n"
            else if (e == "r") s = s "\r"
            else if (e == "t") s = s "\t"
            else if (e == "u") {
                code = json_hex(substr(input, position, 4))
                position += 4
                if (code >= 55296 && code < 56320) {
                    if (substr(input, position, 2) != "\\u") json_error("unpaired Unicode surrogate")
                    tail = json_hex(substr(input, position + 2, 4))
                    if (tail < 56320 || tail >= 57344) json_error("unpaired Unicode surrogate")
                    position += 6
                    code = 65536 + (code - 55296) * 1024 + tail - 56320
                } else if (code >= 56320 && code < 57344) json_error("unpaired Unicode surrogate")
                if (code == 0) json_error("escaped NUL cannot be preserved")
                s = s json_utf8(code)
            } else json_error("invalid escape")
        } else {
            if (ch ~ /[[:cntrl:]]/ && ch != sprintf("%c", 127)) json_error("invalid control character")
            s = s ch
        }
    }
    json_error("unterminated string")
}
function json_node(kind) {
    number++
    type[number] = kind
    return number
}
function json_get(node, name) {
    return ((node, name) in property ? property[node, name] : 0)
}
function json_append(node, child, name) {
    item[node, ++size[node]] = child
    if (type[node] == "object") {
        property[node, name] = child
        label[node, size[node]] = name
    }
}
function json_value(depth,    ch, name, child, node, begin, k, token) {
    if (depth > 128) json_error("nesting limit exceeded")
    json_space()
    ch = substr(input, position, 1)
    begin = position
    if (ch == "{" || ch == "[") {
        node = json_node(ch == "{" ? "object" : "array")
        k = ch == "{" ? "}" : "]"
        position++
        json_space()
        if (substr(input, position, 1) == k) { position++; return node }
        while (1) {
            json_space()
            name = ""
            if (type[node] == "object") {
                name = json_string()
                if ((node, name) in property) json_error("duplicate object key")
                json_space()
                if (substr(input, position++, 1) != ":") json_error("expected colon")
            }
            child = json_value(depth + 1)
            json_append(node, child, name)
            json_space()
            ch = substr(input, position++, 1)
            if (ch == k) return node
            if (ch != ",") json_error("expected comma or closing delimiter")
        }
    }
    if (ch == "\"") {
        node = json_node("string")
        value[node] = json_string()
    } else {
        token = substr(input, position)
        if (match(token, /^(true|false|null)/)) node = json_node("literal")
        else if (match(token, /^-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][-+]?[0-9]+)?/)) node = json_node("number")
        else json_error("expected value")
        value[node] = substr(token, 1, RLENGTH)
        position += RLENGTH
    }
    raw[node] = substr(input, begin, position - begin)
    return node
}
function json_parse(text,    result) {
    input = text
    position = 1
    json_validate_utf8(text)
    result = json_value(0)
    json_space()
    if (position <= length(input)) json_error("trailing data")
    return result
}
function json_quote(text,    i, c, out, ctrl) {
    out = "\""
    for (i = 1; i <= length(text); i++) {
        c = substr(text, i, 1)
        if (c == "\\" || c == "\"") out = out "\\" c
        else if (c ~ /[[:cntrl:]]/ && c != sprintf("%c", 127)) {
            for (ctrl = 0; ctrl < 32; ctrl++) if (c == sprintf("%c", ctrl)) break
            out = out sprintf("\\u%04x", ctrl)
        } else out = out c
    }
    return out "\""
}
function json_print(node,    k, out, i, child) {
    k = type[node]
    if (k != "array" && k != "object") return raw[node]
    out = k == "object" ? "{" : "["
    for (i = 1; i <= size[node]; i++) {
        child = item[node, i]
        if (i > 1) out = out ","
        if (k == "object") out = out json_quote(label[node, i]) ":"
        out = out json_print(child)
    }
    return out (k == "object" ? "}" : "]")
}
function json_same(left, right,    k, i, other) {
    if (!left || !right) return left == right
    k = type[left]
    if (k != type[right]) return 0
    if (k != "array" && k != "object") return ("" value[left]) == ("" value[right])
    if (size[left] != size[right]) return 0
    for (i = 1; i <= size[left]; i++) {
        other = k == "object" ? json_get(right, label[left, i]) : item[right, i]
        if (!json_same(item[left, i], other)) return 0
    }
    return 1
}
function json_set(node, name, child,    i) {
    if ((node, name) in property) {
        for (i = 1; i <= size[node]; i++) if (label[node, i] == name) break
        item[node, i] = child
        property[node, name] = child
    } else json_append(node, child, name)
}
function json_scalar(kind, text,    node) {
    node = json_node(kind)
    value[node] = text
    raw[node] = kind == "string" ? json_quote(text) : text
    return node
}
