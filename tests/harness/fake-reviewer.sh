#!/usr/bin/env bash
# Stand-in for the reviewer CLI. Called as: fake-reviewer.sh TOOL SCHEMA_FILE MODEL < PROMPT
# FAKE_REVIEW_MODE: ok (default), fail, slow, garbage, array, child
# FAKE_REVIEW_RESPONSE: file whose content is returned in ok mode for approval decisions
# FAKE_INTERPRET: file with one message interpretation (a JSON object starting with {"seq":N,) per line;
#   messages without a line are answered as directives without ranges
# FAKE_KIND: answer to response kind calls (default completion)
# FAKE_REASONS: answer to approval request reason calls (default true)
# FAKE_REVIEW_LOG: directory that receives the prompt and arguments of each call
# FAKE_RULE: rule name of writing findings (default current_state)
# FAKE_HUNK_FORMAT: how writing findings name the hunk: plain (default), suffix ("H3: path"), padded ("H03"), unknown ("H999")
# Writing reviews report a finding for each hunk with an added line containing VIOLATION, and accept
# an exception when a user message that mentions the finding contains "accept".
set -u
log=${FAKE_REVIEW_LOG:-}
prompt=$(mktemp "${TMPDIR:-/tmp}/fake-review.XXXXXX") || exit 1
trap 'rm -f -- "$prompt"' EXIT
cat > "$prompt"
if [ -n "$log" ]; then
    mkdir -p "$log"
    n=$(( $(ls "$log" | grep -c '^prompt\.') + 1 ))
    cp "$prompt" "$log/prompt.$n"
    printf '%s\n' "$@" > "$log/args.$n"
fi

interpret_review() {
    local seq line out= separator=
    for seq in $(sed -n 's/^=== Message \([0-9]*\)$/\1/p' "$prompt"); do
        line=
        [ -z "${FAKE_INTERPRET:-}" ] || line=$(grep -m 1 "^{\"seq\":$seq," "$FAKE_INTERPRET" 2> /dev/null)
        [ -n "$line" ] || line="{\"seq\":$seq,\"approved_requests\":[],\"directive\":true,\"ranges\":[],\"revocations\":[],\"unsupported\":\"\"}"
        out="$out$separator$line"
        separator=,
    done
    printf '{"messages":[%s]}\n' "$out"
}

writing_review() {
    awk -v fmt="${FAKE_HUNK_FORMAT:-plain}" -v rule="${FAKE_RULE:-current_state}" '
        function quote(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); return "\"" s "\"" }
        function label(h) {
            if (fmt == "suffix") return h ": docs/guide.md"
            if (fmt == "padded") return "H0" substr(h, 2)
            if (fmt == "unknown") return "H999"
            return h
        }
        /^=== Hunks/ { section = "hunks"; next }
        /^=== Exception requests/ { section = "exceptions"; next }
        section == "hunks" && /^--- H[0-9]+: / { hunk = $2; sub(/:$/, "", hunk); next }
        section == "hunks" && /^\+/ && /VIOLATION/ && !(hunk in flagged) {
            flagged[hunk] = 1
            line = $0; sub(/^\+ */, "", line); sub(/ .*/, "", line)
            findings = findings (findings == "" ? "" : ",") \
                "{\"hunk\":" quote(label(hunk)) ",\"line\":" line ",\"rule\":\"" rule "\",\"problem\":\"The line needs the change history.\",\"fix\":\"Describe the current behavior.\"}"
            next
        }
        section == "exceptions" && /^--- W-/ { id = $2; sub(/:$/, "", id); ids[++count] = id; next }
        section == "exceptions" && /^\{"seq":/ && /accept/ {
            seq = $0; sub(/^\{"seq":/, "", seq); sub(/,.*/, "", seq); accepted[id] = seq
        }
        END {
            for (i = 1; i <= count; i++) {
                id = ids[i]
                exceptions = exceptions (i > 1 ? "," : "") "{\"id\":" quote(id) ",\"approved\":" \
                    (id in accepted ? "true" : "false") ",\"message\":" (id in accepted ? accepted[id] : 0) "}"
            }
            printf "{\"findings\":[%s],\"exceptions\":[%s]}\n", findings, exceptions
        }
    ' "$prompt"
}

case "${FAKE_REVIEW_MODE:-ok}" in
    ok)
        if grep -q '"revocations"' "${2:-/dev/null}" 2> /dev/null; then
            interpret_review
        elif grep -q '"findings"' "${2:-/dev/null}" 2> /dev/null; then
            writing_review
        elif grep -q '"kind"' "${2:-/dev/null}" 2> /dev/null; then
            printf '{"kind":"%s"}\n' "${FAKE_KIND:-completion}"
        elif grep -q '"reasons_given"' "${2:-/dev/null}" 2> /dev/null; then
            printf '{"reasons_given":%s}\n' "${FAKE_REASONS:-true}"
        elif [ -n "${FAKE_REVIEW_RESPONSE:-}" ]; then
            cat "$FAKE_REVIEW_RESPONSE"
        else
            printf '{"ok":true}\n'
        fi
        ;;
    fail) echo 'simulated reviewer failure' >&2; exit 7 ;;
    slow) sleep 30; printf '{"ok":true}\n' ;;
    garbage) printf 'not json\n' ;;
    array) printf '[true]\n' ;;
    child)
        # Reports what a hook started by the reviewer CLI would see.
        printf '{"child":"%s","hook":%s}\n' "${AGENT_SETTINGS_HARNESS_CHILD:-}" \
            "$(printf '%s' '{"session_id":"child","hook_event_name":"UserPromptSubmit","prompt":"x"}' | bash "$FAKE_HARNESS")"
        ;;
esac
