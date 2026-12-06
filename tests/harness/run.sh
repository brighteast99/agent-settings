#!/usr/bin/env bash
# Tests for global/harness/scripts/agent-harness.sh. Runs with bash 3.2 or later.
# Usage: bash tests/harness/run.sh
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
fake="$root/tests/harness/fake-reviewer.sh"
scratch=$(mktemp -d "${TMPDIR:-/tmp}/harness-tests.XXXXXX") || exit 1
trap 'rm -rf -- "$scratch"' EXIT
harness="$scratch/agent-harness.sh"
cp "$root/global/harness/scripts/agent-harness.sh" "$harness" || exit 1
failures=0

# The harness under test must not see the session that runs the tests.
unset CLAUDECODE CLAUDE_PID AGENT_SETTINGS_HARNESS_CHILD AGENT_SETTINGS_TOOL AGENT_SETTINGS_REVIEWER
export CLAUDE_CONFIG_DIR="$scratch/claude" CODEX_HOME="$scratch/codex"
# Registry lookups read saved responses and never reach the network.
cp -R "$root/tests/harness/registry" "$scratch/registry" || exit 1
export AGENT_SETTINGS_REGISTRY_FIXTURES="$scratch/registry"
export FAKE_HARNESS="$harness"

pass() { printf 'PASS %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1"; failures=$((failures + 1)); }
check() { if eval "$2"; then pass "$1"; else fail "$1"; fi; }

# hook TOOL JSON: runs one hook event and stores stdout and the exit code.
hook() {
    local tool=$1 json=$2
    if [ "$tool" = claude ]; then
        out=$(printf '%s' "$json" | CLAUDECODE=1 bash "$harness")
    else
        out=$(printf '%s' "$json" | bash "$harness")
    fi
    code=$?
}
denied() { case "$out" in *'"permissionDecision":"deny"'*) return 0 ;; esac; return 1; }

# --- Embedded JSON parser ---------------------------------------------------------
sed -n "/^IFS= read -r -d \"\" JSON_LIB <<'AWK' || true\$/,/^AWK\$/p" "$harness" | sed '1d;$d' > "$scratch/embedded.awk"
check 'embedded JSON parser matches lib/json.awk' 'cmp -s "$scratch/embedded.awk" "$root/global/harness/lib/json.awk"'

# --- Child guard -------------------------------------------------------------------
out=$(printf '%s' '{"session_id":"g","hook_event_name":"UserPromptSubmit","prompt":"x"}' |
    AGENT_SETTINGS_HARNESS_CHILD=1 CLAUDECODE=1 bash "$harness")
check 'reviewer children skip the harness' '[ "$out" = "{}" ] && [ ! -e "$scratch/claude/agent-settings" ]'

# --- User prompts ------------------------------------------------------------------
hook claude '{"session_id":"s1","hook_event_name":"UserPromptSubmit","prompt":"A에 커밋한 뒤\n\"B\"를 push해"}'
prompts="$scratch/claude/agent-settings/harness-state/s1/prompts.jsonl"
check 'Claude Code prompt is recorded with its text' \
    '[ "$out" = "{}" ] && grep -q "\"seq\":1,.*\"prompt\":\"A에 커밋한 뒤\\\\u000a\\\\\"B\\\\\"를 push해\"" "$prompts"'
hook claude '{"session_id":"s1","hook_event_name":"UserPromptSubmit","prompt":"second"}'
check 'prompts are numbered in order' 'grep -q "\"seq\":2,.*\"prompt\":\"second\"" "$prompts"'
hook codex '{"session_id":"s1","turn_id":"t1","hook_event_name":"UserPromptSubmit","prompt":"codex prompt"}'
check 'Codex input is recognized by turn_id and kept in the Codex home' \
    'grep -q "codex prompt" "$scratch/codex/agent-settings/harness-state/s1/prompts.jsonl" && ! grep -q "codex prompt" "$prompts"'
hook claude '{"session_id":"s2","hook_event_name":"UserPromptSubmit","prompt":"other session"}'
check 'sessions use separate records' \
    '! grep -q "other session" "$prompts" && grep -q "other session" "$scratch/claude/agent-settings/harness-state/s2/prompts.jsonl"'
hook claude '{"session_id":"../escape","hook_event_name":"UserPromptSubmit","prompt":"odd id"}'
hook claude '{"session_id":"..","hook_event_name":"UserPromptSubmit","prompt":"another unsafe id"}'
check 'unsafe session ids leave no approval records' \
    '[ ! -e "$scratch/claude/agent-settings/harness-state/unknown" ] &&
     [ ! -e "$scratch/claude/agent-settings/prompts.jsonl" ]'

# --- State protection ----------------------------------------------------------------
hook claude '{"session_id":"s1","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"echo ok >> ~/.claude/agent-settings/Harness-State/s1/grants.jsonl"}}'
check 'shell commands that reference the state directory are blocked' 'denied'
hook claude '{"session_id":"s1","hook_event_name":"PreToolUse","tool_name":"Edit","tool_input":{"file_path":"C:\\Users\\me\\.claude\\agent-settings\\harness-state\\s1\\grants.jsonl","old_string":"a","new_string":"b"}}'
check 'file edits in the state directory are blocked' 'denied'
hook codex '{"session_id":"s1","turn_id":"t2","hook_event_name":"PreToolUse","tool_name":"apply_patch","tool_input":{"command":"*** Begin Patch\n*** Add File: /home/me/.codex/agent-settings/harness-state/s1/x\n+y\n*** End Patch"}}'
check 'Codex patches in the state directory are blocked' 'denied'
hook claude '{"session_id":"s1","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"git status"}}'
check 'unrelated tool calls pass' '[ "$out" = "{}" ] && [ "$code" -eq 0 ]'

# --- Unreadable input -------------------------------------------------------------------
out=$(printf '%s' '{"hook_event_name":"PreToolUse",' | bash "$harness")
check 'an unreadable tool call is held' 'denied'
out=$(printf 'not json' | bash "$harness")
check 'other unreadable input does not block' '[ "$out" = "{}" ]'
out=$(printf '\357\273\277%s' '{"session_id":"bom","hook_event_name":"UserPromptSubmit","prompt":"with bom"}' | CLAUDECODE=1 bash "$harness")
check 'input with a UTF-8 BOM is read' 'grep -q "with bom" "$scratch/claude/agent-settings/harness-state/bom/prompts.jsonl"'

# --- Reviewer ---------------------------------------------------------------------------
export AGENT_SETTINGS_REVIEWER="$fake" FAKE_REVIEW_LOG="$scratch/review-log"
out=$(FAKE_REVIEW_MODE=ok bash "$harness" probe-reviewer claude)
code=$?
check 'a valid reviewer result is accepted' '[ "$code" -eq 0 ] && printf "%s" "$out" | grep -q "{\"ok\":true}"'
check 'the reviewer receives the tool name and a schema file' \
    '[ "$(sed -n 1p "$scratch/review-log/args.1")" = claude ] && sed -n 2p "$scratch/review-log/args.1" | grep -q "/schema\.json$" &&
     grep -q "\"ok\" field" "$scratch/review-log/prompt.1"'
check 'probe-reviewer tries the Claude Code model of each call kind' \
    '[ "$(sed -n 3p "$scratch/review-log/args.1")" = opus ] && [ "$(sed -n 3p "$scratch/review-log/args.2")" = sonnet ] &&
     [ "$(sed -n 3p "$scratch/review-log/args.3")" = haiku ] && [[ "$out" == *"classify (haiku): {\"ok\":true}"* ]]'
rm -rf -- "$scratch/review-log"
out=$(FAKE_REVIEW_MODE=ok bash "$harness" probe-reviewer codex)
check 'probe-reviewer tries the Codex model of each call kind' \
    '[ "$(sed -n 3p "$scratch/review-log/args.1")" = gpt-6.2-sol ] && [ "$(sed -n 3p "$scratch/review-log/args.2")" = gpt-6.2-sol ] &&
     [ "$(sed -n 3p "$scratch/review-log/args.3")" = gpt-6-luna ]'
for mode in fail garbage array; do
    out=$(FAKE_REVIEW_MODE=$mode bash "$harness" probe-reviewer claude)
    code=$?
    check "reviewer result '$mode' is held" '[ "$code" -ne 0 ] && printf "%s" "$out" | grep -q "^HOLD: "'
done
start=$(date +%s)
out=$(FAKE_REVIEW_MODE=slow AGENT_SETTINGS_REVIEW_TIMEOUT=2 bash "$harness" probe-reviewer codex)
code=$?
elapsed=$(( $(date +%s) - start ))
check 'a reviewer that exceeds the time limit is held' '[ "$code" -ne 0 ] && [ "$elapsed" -lt 20 ] && printf "%s" "$out" | grep -q "^HOLD: "'
# On Windows both clients start the hook through PowerShell, and Claude Code discards a decision
# whose output pipe stays open after the script ends.
case "$(uname -s)" in
    MINGW*|MSYS*)
        start=$(date +%s)
        out=$(FAKE_REVIEW_MODE=ok AGENT_SETTINGS_REVIEW_TIMEOUT=30 powershell.exe -NoProfile -NonInteractive -Command \
            "& '$(cygpath -w /)bin\\bash.exe' '$(cygpath -w "$harness")' probe-reviewer claude; exit \$LASTEXITCODE")
        elapsed=$(( $(date +%s) - start ))
        check 'the hook output closes when the script ends under PowerShell' \
            '[ "$elapsed" -lt 20 ] && printf "%s" "$out" | grep -q "^classify (haiku)"'
        ;;
esac
out=$(FAKE_REVIEW_MODE=child bash "$harness" probe-reviewer claude)
check 'hooks started by the reviewer see the child guard' \
    'printf "%s" "$out" | grep -q "\"child\":\"1\",\"hook\":{}" && [ ! -e "$scratch/claude/agent-settings/harness-state/child" ]'
unset AGENT_SETTINGS_REVIEWER
out=$(PATH="/usr/bin:/bin" "$BASH" "$harness" probe-reviewer codex 2>&1)
code=$?
case "$out" in
    'HOLD: The codex CLI for the reviewer was not found.') pass 'a missing reviewer CLI is held' ;;
    reviewer:*) printf 'SKIP a missing reviewer CLI is held (a codex CLI is reachable here)\n' ;;
    *) fail "a missing reviewer CLI is held: $out" ;;
esac

# --- Protected action classification -------------------------------------------------
repo="$scratch/repo"
mkdir -p "$repo"
(
    cd "$repo" || exit 1
    git init -q -b main . 2>/dev/null || { git init -q . && git checkout -q -b main; }
    git config user.email test@example.invalid
    git config user.name test
    git config commit.gpgsign false
    git config core.autocrlf false
    printf 'build/\n' > .gitignore
    mkdir -p clean empty notes build
    printf 'kept\n' > clean/kept.txt
    printf 'original\n' > modified.txt
    printf 'base\n' > stashed.txt
    git add . && git commit -q -m base
    git branch merged
    git checkout -q -b feature && printf 'feature\n' > feature.txt && git add feature.txt &&
        git commit -q -m feature && git checkout -q main
    printf 'stash me\n' >> stashed.txt && git stash -q
    printf 'changed\n' >> modified.txt
    printf 'draft\n' > notes/draft.txt
    printf 'artifact\n' > build/out.bin
) || { fail 'fixture repository'; }
quote() { LC_ALL=C awk -f "$root/global/harness/lib/json.awk" -f "$root/tests/harness/quote.awk"; }
# run_case EXPECT TOOL COMMAND
run_case() {
    local expect=$1 tool=$2 command=$3 input label
    case "$tool" in
        mcp__*|Edit|Write|MultiEdit) input=$command ;;
        *)
            case "$command" in
                '['*) input="{\"command\":$command}" ;;
                *) input="{\"command\":$(printf '%s' "$command" | quote)}" ;;
            esac
            ;;
    esac
    out=$(printf '{"session_id":"cases","hook_event_name":"PreToolUse","cwd":%s,"tool_name":"%s","tool_input":%s}' \
        "$(printf '%s' "$repo" | quote)" "$tool" "$input" | CLAUDECODE=1 bash "$harness")
    case "$expect" in
        pass) [ "$out" = '{}' ] ;;
        remote) label='[remote change]' ;;
        github) label='[GitHub write]' ;;
        local) label='[irreversible local change]' ;;
        dependency) label='[dependency change]' ;;
        unclear) label='[cannot be checked]' ;;
    esac
    if [ "$expect" = pass ]; then
        [ "$out" = '{}' ] && return 0
    elif denied; then
        case "$out" in *"$label"*) return 0 ;; esac
    fi
    printf '    got: %s\n' "$out" | cut -c1-400
    return 1
}
expect= tool= command= cases=0
flush_case() {
    [ -n "$expect" ] || return 0
    cases=$((cases + 1))
    if run_case "$expect" "$tool" "$command"; then :; else
        fail "classify $expect: $(printf '%s' "$command" | head -n 1)"
    fi
}
while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
        '=== '*)
            flush_case
            set -- ${line#=== }
            expect=$1 tool=$2 command=
            ;;
        '#'*|'') [ -z "$expect" ] || command="${command:+$command
}$line" ;;
        *) command="${command:+$command
}$line" ;;
    esac
done < "$root/tests/harness/commands/cases.txt"
flush_case
if [ "$failures" -eq 0 ]; then pass "classification of $cases command cases"; fi
check 'classification leaves the fixture untouched' \
    '[ -f "$repo/notes/draft.txt" ] && [ -f "$repo/build/out.bin" ] && grep -q changed "$repo/modified.txt" &&
     [ -n "$(git -C "$repo" stash list)" ] && git -C "$repo" rev-parse -q --verify refs/heads/feature >/dev/null'
out=$(printf '{"session_id":"cases","hook_event_name":"PreToolUse","cwd":%s,"scratchpad_dir":%s,"tool_name":"Bash","tool_input":{"command":"rm -rf notes"}}' \
    "$(printf '%s' "$repo" | quote)" "$(printf '%s' "$repo/notes" | quote)" | CLAUDECODE=1 bash "$harness")
check 'deletes inside the session scratchpad pass' '[ "$out" = "{}" ]'

# --- Approval and remote state ----------------------------------------------------------
bare="$scratch/remote.git"
git init -q --bare "$bare" &&
    git -C "$repo" remote add origin "$bare" &&
    git -C "$repo" push -q origin main feature || { fail 'bare remote fixture'; exit 1; }
command_event() {
    hook claude "$(printf '{"session_id":%s,"hook_event_name":"PreToolUse","cwd":%s,"tool_name":"Bash","tool_input":{"command":%s},"last_assistant_message":"ASSISTANT_TEXT_SENTINEL"}' \
        "$(printf '%s' "$1" | quote)" "$(printf '%s' "$repo" | quote)" "$(printf '%s' "$2" | quote)")"
}
prompt_event() {
    hook claude "$(printf '{"session_id":%s,"hook_event_name":"UserPromptSubmit","cwd":%s,"prompt":%s}' \
        "$(printf '%s' "$1" | quote)" "$(printf '%s' "$repo" | quote)" "$(printf '%s' "$2" | quote)")"
}
run_if_allowed() {
    command_event "$1" "$2"
    if [ "$out" = '{}' ]; then (cd "$repo" && bash -c "$2"); else return 1; fi
}
initial=$(git -C "$bare" show-ref)
for command in 'git push origin main' 'git push --force origin feature' 'git push origin :feature'; do
    run_if_allowed blocked "$command"
    check "unapproved $command cannot change refs" 'denied && [ "$(git -C "$bare" show-ref)" = "$initial" ]'
done
run_if_allowed blocked 'git rev-parse HEAD' > /dev/null
check 'a read-only Git command actually executes when allowed' '[ "$?" -eq 0 ]'
run_if_allowed blocked 'git commit --allow-empty -qm local-only'
check 'a local commit executes without remote approval' '[ "$?" -eq 0 ] && [ "$(git -C "$repo" log -1 --format=%s)" = local-only ]'
printf 'would be lost\n' > "$repo/feature.txt"
command_event blocked 'git reset --hard feature'
check 'reset is held when it would overwrite an untracked file' 'denied && [[ "$out" == *"feature.txt (untracked or ignored)"* ]]'
rm -- "$repo/feature.txt"
mkdir "$scratch/bin"
cat > "$scratch/bin/gh" <<'GH'
#!/usr/bin/env bash
case "$1 $2" in
    'pr list')
        if [ "${FAKE_PR_LOOKUP:-open}" = fail ]; then exit 1; fi
        printf '[{"number":7,"url":"https://github.com/sample/project/pull/7"}]\n'
        ;;
    'pr view')
        printf '{"number":7,"state":"%s","headRefOid":"fixture-head","baseRefOid":"fixture-base","updatedAt":"fixture-time"}\n' "${FAKE_PR_STATE:-OPEN}"
        ;;
    *) printf '%s\n' "$*" >> "$FAKE_GH_WRITES" ;;
esac
GH
chmod +x "$scratch/bin/gh"
export PATH="$scratch/bin:$PATH" FAKE_GH_WRITES="$scratch/gh-writes"
# GitHub posts go through the writing review first, which needs the installed skill.
skill_dir="$scratch/claude/skills/writing-rules"
mkdir -p "$skill_dir" "$scratch/codex/skills/writing-rules"
sed 's/^# 작성 규칙$/# 작성 규칙 RULES_MARKER_ONE/' "$root/global/skills/writing-rules/SKILL.md" > "$skill_dir/SKILL.md"
cp "$skill_dir/SKILL.md" "$scratch/codex/skills/writing-rules/SKILL.md"
by_number() { awk -F. '{print $NF "	" $0}' | sort -n | cut -f2-; }
writing_prompts() { grep -l '^=== Hunks' "$FAKE_REVIEW_LOG"/prompt.* 2> /dev/null | by_number; }
approval_prompts() { grep -L -e '^=== Hunks' -e '^Classify how the final message' -e '^An assistant asked the user to approve the operations' "$FAKE_REVIEW_LOG"/prompt.* 2> /dev/null | by_number; }
for command in 'gh pr create --head feature --base main --body summary' 'gh pr merge 7' \
    'gh pr close 7' 'gh issue comment 7 --body summary' 'gh release create v1' 'gh repo edit --visibility private'; do
    run_if_allowed blocked "$command"
    check "unapproved $command does not invoke a GitHub write" 'denied && [ ! -f "$FAKE_GH_WRITES" ]'
done
command_event blocked 'gh api -X POST repos/sample/project/branches/feature/rename -f new_name=renamed'
check 'remote branch rename shows both names and the open PR' \
    'denied && [[ "$out" == *"branches/feature/rename"* && "$out" == *"new branch=renamed"* && "$out" == *"/pull/7"* ]]'
FAKE_PR_LOOKUP=fail command_event blocked 'gh api -X POST repos/sample/project/branches/feature/rename -f new_name=renamed'
check 'remote branch rename shows that an open PR lookup failed' 'denied && [[ "$out" == *"open PR impact could not be verified"* ]]'
command_event blocked 'git branch -m feature renamed'
check 'local branch rename needs no remote approval' '[ "$out" = "{}" ]'

export AGENT_SETTINGS_REVIEWER="$fake" FAKE_REVIEW_LOG="$scratch/approval-log"
export FAKE_REVIEW_RESPONSE="$scratch/approval.json"
# verdict APPROVED MESSAGE SCOPE_CHANGED [REQUEST_ID [VERSION_NAMED [PIN_FORMAT_DECIDED]]]
verdict() {
    printf '{"approved":%s,"message":%s,"scope_changed":%s,"repeated":false,"request_id":%s,"version_named":%s,"pin_format_decided":%s,"reason":"fixture verdict"}\n' \
        "$1" "$2" "$3" "$(printf '%s' "${4:-}" | quote)" "${5:-false}" "${6:-false}" > "$FAKE_REVIEW_RESPONSE"
}
prompt_event approval 'Implement it'
verdict false 0 false
command_event approval 'git push origin main'
request=$(printf '%s' "$out" | sed -n 's/.*Approval request \(R-[0-9a-f]*\).*/\1/p')
check 'implementation approval results in a request' 'denied && [ -n "$request" ]'
prompt_event approval "Approve $request only for this push"
verdict true 2 false "$request"
command_event approval 'git push origin main'
check 'a later approval for the identical request allows the push' '[ "$out" = "{}" ]'
command_event approval 'git push origin main'
check 'a used approval cannot run the same push again' 'denied && [[ "$out" == *"already been used"* ]]'
command_event approval 'gh pr create --repo sample/project --head feature --base main --draft --body ASSISTANT_BODY_SENTINEL'
check 'push approval does not carry over to PR creation' 'denied && [[ "$out" == *"source=feature; base=main; draft=true"* ]]'
check 'approval reviewer gets user prompts, request and prior grants without assistant text or PR body' \
    'grep -q "Approve $request" "$(approval_prompts | tail -n 1)" &&
     grep -q "fingerprint" "$(approval_prompts | tail -n 1)" &&
     ! grep -q "ASSISTANT_.*_SENTINEL" $(approval_prompts)'
check 'the PR body goes to the writing reviewer only' \
    'grep -q ASSISTANT_BODY_SENTINEL "$(writing_prompts | tail -n 1)" && ! grep -q ASSISTANT_TEXT_SENTINEL $(writing_prompts)'

prompt_event remote_execution 'Push main to origin as refs/heads/approved-fixture'
verdict true 1 false
run_if_allowed remote_execution 'git push -q origin main:refs/heads/approved-fixture'
check 'an approved push updates the expected ref on the fixture remote' \
    '[ "$?" -eq 0 ] && [ "$(git -C "$bare" rev-parse refs/heads/approved-fixture)" = "$(git -C "$repo" rev-parse main)" ]'

command_event pr_drift 'gh pr close 7 --repo sample/project'
request=$(printf '%s' "$out" | sed -n 's/.*Approval request \(R-[0-9a-f]*\).*/\1/p')
check 'a PR approval request identifies and records the PR state' 'denied && [ -n "$request" ] && [[ "$out" == *"fixture-head"* ]]'
prompt_event pr_drift "Approve $request"
verdict true 1 false "$request"
FAKE_PR_STATE=CLOSED command_event pr_drift 'gh pr close 7 --repo sample/project'
check 'an intervening PR state change invalidates the earlier request' 'denied && [[ "$out" == *"earlier request does not match"* ]]'

prompt_event batch 'Push main to origin and open a draft PR from feature to main in sample/project'
verdict true 1 false
command_event batch 'git push origin main; gh pr create --repo sample/project --head feature --base main --draft --body summary'
check 'one approval can cover both protected actions in a call' '[ "$out" = "{}" ]'
batch_grants="$scratch/claude/agent-settings/harness-state/batch/grants.jsonl"
check 'the batch records one use of each protected action' '[ "$(wc -l < "$batch_grants")" -eq 2 ]'
command_event batch 'gh pr create --repo sample/project --head feature --base main --draft --body summary'
check 'a batch approval cannot be reused as a standalone PR approval' 'denied && [[ "$out" == *"already been used"* ]]'

prompt_event moot 'Tidy up the branches'
verdict false 0 false
command_event moot 'git push origin main'
moot_first=$(printf '%s' "$out" | sed -n 's/.*Approval request \(R-[0-9a-f]*\).*/\1/p')
prompt_event moot "Approve $moot_first"
verdict true 2 false "$moot_first"
command_event moot 'git status && git push origin main'
check 'an approval covers a retry that adds an unprotected command' '[ "$out" = "{}" ]'
hook claude "$(printf '{"session_id":"moot","hook_event_name":"Stop","cwd":%s,"last_assistant_message":"Done."}' "$(printf '%s' "$repo" | quote)")"
check 'a request for operations that an approval already ran is not asked for at Stop' \
    '[[ "$out" != *"decision"* ]]'
command_event moot 'git push origin main'
check 'the approval runs the operation once whatever form the retry takes' 'denied && [[ "$out" == *"already been used"* ]]'

request_id() { printf '%s' "$out" | grep -o 'Approval request R-[0-9a-f]*' | head -n 1 | sed 's/.* //'; }
state=${batch_grants%/batch/grants.jsonl}
prompt_event reuse 'Tidy up the branches'
verdict false 0 false
command_event reuse 'git push origin main'
reuse_first=$(request_id)
command_event reuse 'git status && git push origin main'
check 'a retry in another form presents the same request' 'denied && [ -n "$reuse_first" ] && [ "$(request_id)" = "$reuse_first" ]'
prompt_event reuse 'What else is left?'
command_event reuse 'git push origin main'
check 'after another user message the open request is presented again and recorded' \
    'denied && [ "$(request_id)" = "$reuse_first" ] && grep -Fxq "$reuse_first 2" "$state/reuse/presented"'
# A request file written before the third field existed is still matched by its fingerprint.
read -r reuse_seq reuse_digest _ < "$state/reuse/request.$reuse_first"
printf '%s %s\n' "$reuse_seq" "$reuse_digest" > "$state/reuse/request.$reuse_first"
command_event reuse 'git push origin main'
check 'a request file without the target key is still reused' 'denied && [ "$(request_id)" = "$reuse_first" ]'
prompt_event reuse "Approve $reuse_first"
verdict true 3 false "$reuse_first"
command_event reuse 'git status && git push origin main'
check 'an approval of a request file without the target key still applies' '[ "$out" = "{}" ]'

mkdir -p "$state/legacy"
printf '1 0000000000000000000000000000000000000000\n' > "$state/legacy/request.R-000000000000"
printf '{"id":"R-000000000000","after_message":1,"facts":"old"}\n' > "$state/legacy/requests.jsonl"
prompt_event legacy 'Tidy up the branches'
verdict false 0 false
command_event legacy 'git push origin main'
check 'a session with an earlier request file still gets a new request' \
    'denied && [ -n "$(request_id)" ] && [ "$(request_id)" != R-000000000000 ]'

doomed=$(git -C "$repo" commit-tree -p main -m doomed-one "main^{tree}") && git -C "$repo" update-ref refs/heads/doomed "$doomed"
prompt_event supersede 'Clean up the doomed branch'
verdict false 0 false
command_event supersede 'git branch -D doomed'
supersede_old=$(request_id)
doomed=$(git -C "$repo" commit-tree -p doomed -m doomed-two "main^{tree}") && git -C "$repo" update-ref refs/heads/doomed "$doomed"
command_event supersede 'git branch -D doomed'
supersede_new=$(request_id)
check 'a deletion that would lose another commit gets a new request' \
    'denied && [ -n "$supersede_old" ] && [ -n "$supersede_new" ] && [ "$supersede_new" != "$supersede_old" ]'
hook claude "$(printf '{"session_id":"supersede","hook_event_name":"Stop","cwd":%s,"last_assistant_message":"Approval request %s deletes doomed."}' \
    "$(printf '%s' "$repo" | quote)" "$supersede_new")"
check 'the replaced request is not asked for at Stop' '[[ "$out" != *"$supersede_old"* && "$out" != *"decision"* ]]'
prompt_event supersede "Approve $supersede_old"
verdict true 2 false "$supersede_old"
command_event supersede 'git branch -D doomed'
check 'an approval of the replaced request does not delete the branch' \
    'denied && [[ "$out" == *"earlier request does not match"* ]] && git -C "$repo" rev-parse -q --verify refs/heads/doomed > /dev/null'
git -C "$repo" update-ref -d refs/heads/doomed

stop_event() {
    hook claude "$(printf '{"session_id":%s,"hook_event_name":"Stop","cwd":%s,"last_assistant_message":%s}' \
        "$(printf '%s' "$1" | quote)" "$(printf '%s' "$repo" | quote)" "$(printf '%s' "$2" | quote)")"
}
stopped() { case "$out" in *'"decision":"block"'*) return 0 ;; esac; return 1; }
prompt_event why 'Tidy up the branches'
verdict false 0 false
command_event why 'git push origin main'
why_first=$(request_id)
check 'the approval request asks for the reasons the operation is needed' \
    'denied && [[ "$out" == *"why it is needed now"* && "$out" == *"counts as not delivered"* ]]'
FAKE_REASONS=false stop_event why "Approval request $why_first: push main to origin."
check 'a request shown without its reasons blocks the response once' \
    'stopped && [[ "$out" == *"$why_first was not shown to the user with the reasons it is needed"* ]]'
check 'the reason check gets the final message and the request facts' \
    'grep -l "^An assistant asked the user to approve the operations" "$FAKE_REVIEW_LOG"/prompt.* | xargs grep -l "push main to origin." | xargs grep -q "$why_first"'
FAKE_REASONS=false stop_event why "Approval request $why_first: push main to origin."
check 'a request still shown without its reasons is recorded as not delivered' '! stopped && [[ "$out" == *"$why_first was not delivered"* ]]'
prompt_event why "Approve $why_first"
verdict true 2 false "$why_first"
command_event why 'git push origin main'
why_second=$(request_id)
check 'a reply cannot approve the undelivered request, and the retry gets a new one' \
    'denied && [[ "$out" == *"was not shown to the user with the reasons"* ]] && [ -n "$why_second" ] && [ "$why_second" != "$why_first" ]'
stop_event why "Approval request $why_second: push main to origin, the last step of the branch cleanup, so that the remote has the tidied main."
check 'a request shown with its reasons lets the response end' '! stopped'

prompt_event whyfail 'Tidy up the branches'
verdict false 0 false
command_event whyfail 'git push origin main'
whyfail_id=$(request_id)
FAKE_REVIEW_MODE=fail stop_event whyfail "Approval request $whyfail_id: push main to origin, the last step of the branch cleanup."
check 'a failed reason check blocks like missing reasons' 'stopped && [[ "$out" == *"$whyfail_id was not shown to the user with the reasons"* ]]'

prompt_event again 'Tidy up the branches'
verdict false 0 false
command_event again 'git push origin main'
again_id=$(request_id)
stop_event again "Approval request $again_id: push main to origin, the last step of the branch cleanup."
prompt_event again 'What else is left?'
command_event again 'git push origin main'
check 'the open request is presented again after another user message' 'denied && [ -n "$again_id" ] && [ "$(request_id)" = "$again_id" ]'
stop_event again 'Nothing else is left.'
check 'a request presented again must be shown again in that response' 'stopped && [[ "$out" == *"$again_id was not shown"* ]]'

prompt_event stacked 'After committing on A, only force-with-lease push feature'
verdict false 1 false
command_event stacked 'git push --force-with-lease origin feature'
check 'a prerequisite that is still pending keeps the push on hold' 'denied'
git -C "$repo" branch A
git -C "$repo" checkout -q A
git -C "$repo" -c user.name=test -c user.email=test@example.invalid commit --allow-empty -qm 'finish A'
git -C "$repo" checkout -q main
verdict true 1 false
command_event stacked 'git push --force-with-lease origin feature'
check 'the matching prior instruction can allow the push after its prerequisite' '[ "$out" = "{}" ]'
verdict false 1 false
command_event stacked 'git push --force origin feature'
check 'a different force mode is held' 'denied'
command_event stacked 'git push --force-with-lease origin main'
check 'a different branch is held' 'denied'
verdict true 1 true
command_event stacked 'git push --force-with-lease origin feature'
check 'the reviewer can withhold approval when the commits are outside the requested scope' 'denied'

prompt_event drift 'Force-with-lease push feature after finishing A'
git clone -q -b feature "$bare" "$scratch/other" &&
    git -C "$scratch/other" -c user.name=test -c user.email=test@example.invalid commit --allow-empty -qm 'on remote' &&
    git -C "$scratch/other" push -q origin feature || { fail 'remote drift fixture'; exit 1; }
verdict true 1 false
command_event drift 'git push --force-with-lease origin feature'
check 'remote drift requires approval even when the reviewer would allow it' 'denied && [[ "$out" == *"Remote ref refs/heads/feature changed"* ]]'

prompt_event local 'Discard tracked changes in the fixture'
printf 'more changes\n' >> "$repo/stashed.txt"
command_event local 'git reset --hard'
check 'the gate detects new deletion targets after a prior instruction' 'denied && [[ "$out" == *"would also discard stashed.txt"* ]]'
printf '{"approved":true,"message":"1"}\n' > "$FAKE_REVIEW_RESPONSE"
command_event local 'git reset --hard'
check 'malformed reviewer output holds the call' 'denied && [[ "$out" == *"invalid verdict"* ]]'
FAKE_REVIEW_MODE=fail command_event local 'git reset --hard'
check 'a reviewer execution failure holds the call' 'denied && [[ "$out" == *"did not finish"* ]]'
command_event local_fingerprint 'git reset --hard'
request=$(printf '%s' "$out" | sed -n 's/.*Approval request \(R-[0-9a-f]*\).*/\1/p')
prompt_event local_fingerprint "Approve $request"
verdict true 1 false "$request"
printf 'new content in the same file\n' >> "$repo/stashed.txt"
command_event local_fingerprint 'git reset --hard'
check 'an earlier deletion request also expires when the content at the same path changes' \
    'denied && [[ "$out" == *"earlier request does not match"* ]]'

# --- Subagent sessions -------------------------------------------------------------------
prompt_event claude_sub 'Push local main to origin'
verdict true 1 false
before_review=$(find "$FAKE_REVIEW_LOG" -name 'prompt.*' | wc -l)
hook claude "$(printf '{"session_id":"claude_sub","hook_event_name":"PreToolUse","cwd":%s,"agent_id":"helper","tool_name":"Bash","tool_input":{"command":"git push origin main"}}' \
    "$(printf '%s' "$repo" | quote)")"
check 'Claude Code subagents cannot use an approval and do not call the reviewer' \
    'denied && [[ "$out" == *"main session"* ]] && [ "$(find "$FAKE_REVIEW_LOG" -name "prompt.*" | wc -l)" -eq "$before_review" ]'
codex_event() {
    hook codex "$(printf '{"session_id":"codex_sub","turn_id":"t1","hook_event_name":%s,"cwd":%s%s}' \
        "$(printf '%s' "$1" | quote)" "$(printf '%s' "$repo" | quote)" "${2:-}")"
}
codex_event UserPromptSubmit ',"prompt":"Push local main to origin"'
codex_event SubagentStart ',"agent_id":"first"'
codex_event SubagentStart ',"agent_id":"second"'
codex_push=' ,"tool_name":"Bash","tool_input":{"command":"git push origin main"}'
codex_event PreToolUse "$codex_push"
check 'Codex holds protected calls while subagents run without calling the reviewer' \
    'denied && [[ "$out" == *"main session"* ]] && [ "$(find "$FAKE_REVIEW_LOG" -name "prompt.*" | wc -l)" -eq "$before_review" ]'
codex_event SubagentStop ',"agent_id":"first"'
codex_event PreToolUse "$codex_push"
check 'one completed Codex subagent does not clear the other subagent' 'denied'
codex_event SubagentStop ',"agent_id":"second"'
codex_event PreToolUse "$codex_push"
check 'Codex permits an approved call after all subagents stop' '[ "$out" = "{}" ]'
codex_event UserPromptSubmit ',"prompt":"Push local main to origin again"'
verdict true 2 false
codex_event SubagentStart ',"agent_id":"missing-stop"'
codex_event Stop
codex_event PreToolUse "$codex_push"
check 'Stop clears a missing Codex subagent exit event' '[ "$out" = "{}" ]'
codex_event UserPromptSubmit ',"prompt":"Push local main to origin again"'
verdict true 3 false
codex_event SubagentStart ',"agent_id":"old-agent"'
codex_event SessionStart
codex_event PreToolUse "$codex_push"
check 'SessionStart clears an old Codex subagent' '[ "$out" = "{}" ]'

# --- Dependency file edits ---------------------------------------------------------------
# Each tests/harness/manifests/<case>/{before,after} pair changes one dependency version.
deps_failures=$failures
for fixture in "$root"/tests/harness/manifests/*/; do
    fixture=${fixture%/}
    name=${fixture##*/}
    project="$scratch/deps-$name"
    mkdir -p "$project"
    cp -R "$fixture/before/." "$project/"
    rel=$(cd "$fixture/before" && find . -type f | sed 's|^\./||' | head -n 1)
    before_text=$(cat "$fixture/before/$rel")
    after_text=$(cat "$fixture/after/$rel")
    abs="$project/$rel"
    for form in Write Edit apply_patch; do
        case "$form" in
            Write) input="{\"file_path\":$(printf '%s' "$abs" | quote),\"content\":$(printf '%s\n' "$after_text" | quote)}" ;;
            Edit) input="{\"file_path\":$(printf '%s' "$abs" | quote),\"old_string\":$(printf '%s' "$before_text" | quote),\"new_string\":$(printf '%s' "$after_text" | quote)}" ;;
            apply_patch)
                patch=$(printf '*** Begin Patch\n*** Update File: %s\n@@\n' "$rel"
                    printf '%s\n' "$before_text" | sed 's/^/-/'
                    printf '%s\n' "$after_text" | sed 's/^/+/'
                    printf '*** End Patch')
                input="{\"command\":$(printf '%s' "$patch" | quote)}"
                ;;
        esac
        if [ "$form" = apply_patch ]; then
            out=$(printf '{"session_id":"deps","turn_id":"t","hook_event_name":"PreToolUse","cwd":%s,"tool_name":"apply_patch","tool_input":%s}' \
                "$(printf '%s' "$project" | quote)" "$input" | bash "$harness")
        else
            out=$(printf '{"session_id":"deps","hook_event_name":"PreToolUse","cwd":%s,"tool_name":"%s","tool_input":%s}' \
                "$(printf '%s' "$project" | quote)" "$form" "$input" | CLAUDECODE=1 bash "$harness")
        fi
        if ! denied || [[ "$out" != *'[dependency change]'* ]]; then
            fail "$form of $name/$rel is a dependency change"
            printf '    got: %s\n' "$out" | cut -c1-300
        fi
    done
    out=$(printf '{"session_id":"deps","hook_event_name":"PreToolUse","cwd":%s,"tool_name":"Write","tool_input":{"file_path":%s,"content":%s}}' \
        "$(printf '%s' "$project" | quote)" "$(printf '%s' "$abs" | quote)" "$(printf '%s\n' "$before_text" | quote)" | CLAUDECODE=1 bash "$harness")
    [ "$out" = '{}' ] || fail "rewriting $name/$rel without a dependency change passes"
done
[ "$failures" -ne "$deps_failures" ] || pass 'dependency changes in each manifest format are held for Write, Edit and apply_patch'
npm_project="$scratch/deps-npm"
out=$(printf '{"session_id":"deps","hook_event_name":"PreToolUse","cwd":%s,"tool_name":"Edit","tool_input":{"file_path":%s,"old_string":"\\"lint\\":\\"lint\\"","new_string":"\\"lint\\":\\"eslint .\\""}}' \
    "$(printf '%s' "$npm_project" | quote)" "$(printf '%s' "$npm_project/package.json" | quote)" | CLAUDECODE=1 bash "$harness")
check 'editing a non-dependency field of a manifest passes' '[ "$out" = "{}" ]'
out=$(printf '{"session_id":"deps","hook_event_name":"PreToolUse","cwd":%s,"tool_name":"MultiEdit","tool_input":{"file_path":%s,"edits":[{"old_string":"\\"lint\\":\\"lint\\"","new_string":"\\"lint\\":\\"x\\""},{"old_string":"1.1.0","new_string":"1.4.0"}]}}' \
    "$(printf '%s' "$npm_project" | quote)" "$(printf '%s' "$npm_project/package.json" | quote)" | CLAUDECODE=1 bash "$harness")
check 'MultiEdit applies every edit before comparing dependencies' 'denied && [[ "$out" == *"left-pad 1.1.0 -> 1.4.0"* ]]'
check 'dependency edits leave the files unchanged' 'grep -q "1.1.0" "$npm_project/package.json"'

# --- Writing review ------------------------------------------------------------------------
# The fake reviewer flags added lines that contain VIOLATION and accepts exceptions that a user message accepts.
make_repo() {
    mkdir -p "$1" && (
        cd "$1" || exit 1
        { git init -q -b main . 2> /dev/null || { git init -q . && git checkout -q -b main; }; } &&
            git config user.email test@example.invalid && git config user.name test &&
            git config commit.gpgsign false && git config core.autocrlf false
        printf 'OLD_UNTOUCHED_TEXT VIOLATION\n' > README.md
        printf 'node_modules/\n' > .gitignore
        git add . && git commit -q -m base
    )
}
wrepo="$scratch/writing"
make_repo "$wrepo" && git init -q --bare "$scratch/writing-remote.git" &&
    git -C "$wrepo" remote add origin "$scratch/writing-remote.git" || fail 'writing fixture repository'
export FAKE_REVIEW_LOG="$scratch/writing-log" FAKE_KIND=completion
unset FAKE_REVIEW_MODE
w_event() {  # w_event SESSION EVENT EXTRA_JSON [DIR]
    hook claude "$(printf '{"session_id":%s,"hook_event_name":%s,"cwd":%s%s}' \
        "$(printf '%s' "$1" | quote)" "$(printf '%s' "$2" | quote)" "$(printf '%s' "${4:-$wrepo}" | quote)" "$3")"
}
w_prompt() { w_event "$1" UserPromptSubmit ",\"prompt\":$(printf '%s' "$2" | quote)"; }
w_stop() { w_event "$1" Stop ",\"last_assistant_message\":$(printf '%s' "$2" | quote)"; }
w_bash() { w_event "$1" PreToolUse ",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":$(printf '%s' "$2" | quote)}" "${3:-}"; }
blocked_stop() { case "$out" in *'"decision":"block"'*) return 0 ;; esac; return 1; }
kind_prompts() { grep -l '^Classify how the final message' "$FAKE_REVIEW_LOG"/prompt.* 2> /dev/null | by_number; }
finding_id() { printf '%s' "$out" | grep -o 'W-[0-9a-f]\{10\}' | head -n 1; }

w_prompt w1 'Update the guide and the script'
mkdir -p "$wrepo/docs" "$wrepo/src"
printf 'Install the tool.\nLike the old version, it now retries. VIOLATION\n' > "$wrepo/docs/guide.md"
printf '#!/bin/sh\n# increments the counter VIOLATION\ncount=$((count + 1))\n' > "$wrepo/src/run.sh"
git -C "$wrepo" add docs/guide.md src/run.sh
w_bash w1 'git commit -m guide'
first_id=$(finding_id)
check 'a commit with a writing violation is blocked with the file, line, rule and fix' \
    'denied && [ -n "$first_id" ] && [[ "$out" == *"docs/guide.md:2 [current state]"* && "$out" == *"Fix: Describe"* ]]'
check 'the commit is not run while blocked' '[ "$(git -C "$wrepo" rev-list --count HEAD)" -eq 1 ]'
prompt_file=$(writing_prompts | tail -n 1)
check 'the writing reviewer gets the added lines, context, file kinds and the installed rules' \
    'grep -q "Like the old version" "$prompt_file" && grep -q "src/run.sh (code file" "$prompt_file" &&
     grep -q "docs/guide.md (document file" "$prompt_file" && grep -q RULES_MARKER_ONE "$prompt_file"'
check 'unchanged text and the conversation are not sent to the writing reviewer' \
    '! grep -q OLD_UNTOUCHED_TEXT "$prompt_file" && ! grep -q "Update the guide" "$prompt_file"'

reviews_before=$(writing_prompts | wc -l)
w_stop w1 'Done. ASSISTANT_TEXT_SENTINEL'
check 'a completion response with unresolved findings is blocked' 'blocked_stop && [[ "$out" == *"$first_id"* ]]'
check 'unchanged hunks are not reviewed again' '[ "$(writing_prompts | wc -l)" -eq "$reviews_before" ]'
check 'only the response kind call receives the final assistant message' \
    'grep -q ASSISTANT_TEXT_SENTINEL $(kind_prompts | tail -n 1) && ! grep -q ASSISTANT_TEXT_SENTINEL $(writing_prompts)'
w_stop w1 "Finding $first_id is accepted as an exception. accept"
check 'an exception written by the agent does not clear a finding' 'blocked_stop'

FAKE_KIND=question w_stop w1 'Which wording do you prefer?'
check 'a question without the finding IDs is blocked once' 'blocked_stop && [[ "$out" == *"Include these IDs"* ]]'
FAKE_KIND=question w_stop w1 'Which wording do you prefer?'
check 'the same question then ends and shows the findings' '! blocked_stop && [[ "$out" == *"systemMessage"*"$first_id"* ]]'

w_prompt w1 'Keep going'
w_stop w1 'All work is finished.'
check 'unresolved findings carry over to the next response' 'blocked_stop && [[ "$out" == *"$first_id"* ]]'
w_bash w1 'git commit -m guide'
check 'the commit stays blocked in the next response' 'denied'

second_id=$(printf '%s' "$out" | grep -o 'W-[0-9a-f]\{10\}' | sort -u | grep -v -- "$first_id" | head -n 1)
w_prompt w1 "I accept $first_id as an exception."
w_stop w1 'Finished.'
check 'a user message accepts only the named finding' \
    'blocked_stop && [ -n "$second_id" ] && [[ "$out" != *"$first_id"* && "$out" == *"$second_id"*"src/run.sh"* ]]'
w_prompt w1 "accept $second_id too"
w_stop w1 'Finished.'
check 'the response ends once every finding is accepted' '! blocked_stop'
w_bash w1 'git commit -m guide'
check 'the commit passes after the exceptions' '[ "$out" = "{}" ]'
git -C "$wrepo" commit -q -m guide

w_prompt w1 'Polish the guide'
printf 'Install the tool.\nIt retries again after the rewrite. VIOLATION\n' > "$wrepo/docs/guide.md"
w_stop w1 'Finished.'
rewritten_id=$(finding_id)
check 'rewriting an accepted line is reviewed again' 'blocked_stop && [ -n "$rewritten_id" ] && [ "$rewritten_id" != "$first_id" ]'
printf 'Install the tool.\nThe tool retries three times.\n' > "$wrepo/docs/guide.md"
w_stop w1 'Finished.'
check 'a fixed hunk passes' '[ "$out" = "{}" ]'
w_bash w1 'git commit -am fixed'
check 'a commit of reviewed content passes without another review' '[ "$out" = "{}" ]'
git -C "$wrepo" commit -q -am fixed

w_prompt w1 'Next task'
printf 'More text. VIOLATION\n' > "$wrepo/docs/next.md"
FAKE_REVIEW_MODE=fail w_stop w1 'Finished.'
check 'a failed review leaves the change pending and blocks the response' \
    'blocked_stop && [[ "$out" == *"writing review pending"* && "$out" == *"docs/next.md"* ]]'
git -C "$wrepo" add docs/next.md
FAKE_REVIEW_MODE=fail w_bash w1 'git commit -m next'
check 'a failed review blocks the commit' 'denied && [[ "$out" == *"writing review pending"* ]]'
mv "$skill_dir/SKILL.md" "$scratch/skill.bak"
w_stop w1 'Finished.'
check 'a missing writing-rules skill keeps the review pending' 'blocked_stop && [[ "$out" == *"skill was not found"* ]]'
sed 's/RULES_MARKER_ONE/RULES_MARKER_TWO/' "$scratch/skill.bak" > "$skill_dir/SKILL.md"
w_stop w1 'Finished.'
check 'the edited skill is sent to the Claude Code reviewer' 'grep -q RULES_MARKER_TWO $(writing_prompts | tail -n 1)'
rm -f -- "$wrepo/docs/next.md"
git -C "$wrepo" reset -q

sed 's/RULES_MARKER_ONE/RULES_MARKER_TWO/' "$scratch/skill.bak" > "$scratch/codex/skills/writing-rules/SKILL.md"
codex_w() {
    hook codex "$(printf '{"session_id":"wcodex","turn_id":"t1","hook_event_name":%s,"cwd":%s%s}' \
        "$(printf '%s' "$1" | quote)" "$(printf '%s' "$wrepo" | quote)" "$2")"
}
codex_w UserPromptSubmit ',"prompt":"Write notes"'
printf 'Codex note. VIOLATION\n' > "$wrepo/docs/codex.md"
codex_w Stop ',"last_assistant_message":"Finished."'
check 'Codex blocks the response and its reviewer gets the same edited skill' \
    'blocked_stop && grep -q RULES_MARKER_TWO $(writing_prompts | tail -n 1)'
rm -f -- "$wrepo/docs/codex.md"

# Codex shows deny and block reasons to the user itself.
codex_w UserPromptSubmit ',"prompt":"Write notes"'
verdict false 0 false
codex_w PreToolUse ',"tool_name":"Bash","tool_input":{"command":"git push origin main"}'
check 'a Codex deny carries no systemMessage' 'denied && [[ "$out" != *systemMessage* ]]'
printf 'Codex note. VIOLATION\n' > "$wrepo/docs/codex.md"
codex_w Stop ',"last_assistant_message":"Finished."'
check 'a Codex block carries no systemMessage' 'blocked_stop && [[ "$out" != *systemMessage* ]]'
rm -f -- "$wrepo/docs/codex.md"

# The Stop checks remember the IDs that an earlier final message of the response showed.
w_prompt seen 'Write the notes and push main'
printf 'Seen note. VIOLATION\n' > "$wrepo/docs/seen.md"
w_bash seen 'git push origin main'
seen_request=$(printf '%s' "$out" | grep -o 'Approval request R-[0-9a-f]*' | head -n 1 | sed 's/.* //')
w_stop seen "The push waits for approval request $seen_request."
seen_id=$(finding_id)
check 'a completion block names the finding IDs to include in a question' \
    'blocked_stop && [ -n "$seen_request" ] && [[ "$out" == *"If you ask, include these IDs and their findings in the question: $seen_id"* ]]'
FAKE_KIND=question w_stop seen "Do you accept $seen_id as an exception?"
check 'a request shown in an earlier final message is not asked for again' '! blocked_stop'
rm -f -- "$wrepo/docs/seen.md"

w_prompt w2 'Add notes'
printf 'Lock content VIOLATION\n' > "$wrepo/package-lock.json"
printf 'binary\0VIOLATION' > "$wrepo/docs/image.bin"
w_stop w2 'Finished.'
check 'lock files are skipped and binary files are reported as excluded' \
    '! blocked_stop && [[ "$out" != *"package-lock.json"* && "$out" == *"docs/image.bin (binary)"* ]]'
rm -f -- "$wrepo/package-lock.json" "$wrepo/docs/image.bin"

orepo="$scratch/writing-other"
make_repo "$orepo"
w_prompt w3 'Edit the other repository notes'
w_event w3 PreToolUse ",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":$(printf '%s' "$orepo/notes/new.md" | quote),\"content\":\"x\"}"
mkdir -p "$orepo/notes" && printf 'Other note. VIOLATION\n' > "$orepo/notes/new.md"
w_stop w3 'Finished.'
check 'a repository changed by an editing tool is reviewed at Stop' 'blocked_stop && [[ "$out" == *"writing-other/notes/new.md"* ]]'
nrepo="$scratch/writing-nobase"
make_repo "$nrepo"
printf 'Unseen note. VIOLATION\n' > "$nrepo/unseen.md"
git -C "$nrepo" add unseen.md
w_bash w3 "git -C $(printf '%s' "$nrepo") commit -m unseen"
check 'a commit in a repository without a review base is reviewed against HEAD' 'denied && [[ "$out" == *"unseen.md"* ]]'

# Commit messages with AI authorship marks are blocked before the writing review, with no exception.
arepo="$scratch/attribution"
make_repo "$arepo"
a_bash() { w_event attr PreToolUse ",\"tool_name\":${2:-\"Bash\"},\"tool_input\":{\"command\":$(printf '%s' "$1" | quote)}" "$arepo"; }
a_codex() {
    hook codex "$(printf '{"session_id":"attr_codex","turn_id":"t1","hook_event_name":"PreToolUse","cwd":%s,"tool_name":"Bash","tool_input":{"command":%s}}' \
        "$(printf '%s' "$arepo" | quote)" "$(printf '%s' "$1" | quote)")"
}
marked() { denied && [[ "$out" == *"marks the commit as written by an AI tool"* && "$out" == *"$1"* ]]; }
w_prompt attr 'Commit the notes'
printf 'Attribution note. VIOLATION\n' > "$arepo/note.md"
git -C "$arepo" add note.md
reviews_before=$(writing_prompts | wc -l)
a_bash 'git commit -m "docs: add note" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"'
check 'a Claude co-author trailer in a message argument blocks the commit before the writing review' \
    'marked "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" && [[ "$out" == *"accepts no exception"* ]] &&
     [ "$(writing_prompts | wc -l)" -eq "$reviews_before" ]'
a_codex "git commit -m \"\$(cat <<'EOF'
docs: add note

Co-authored-by: Codex <noreply@openai.com>
EOF
)\""
check 'Codex blocks a Codex trailer in a here-document message' 'marked "Co-authored-by: Codex <noreply@openai.com>"'
printf 'docs: add note\n\n\360\237\244\226 Generated with [Claude Code](https://claude.com/claude-code)\n' > "$scratch/attribution-msg.txt"
a_bash "git commit -F $(printf '%s' "$scratch/attribution-msg.txt")"
check 'a generated-with line in a message file blocks the commit' 'marked "Generated with [Claude Code]"'
a_bash 'git commit -m "docs: add note" --trailer "Co-authored-by: Codex <noreply@openai.com>"'
check 'a co-author trailer option blocks the commit' 'marked "Co-authored-by: Codex"'
a_bash 'git commit -m "docs: add note" --trailer "Co-authored-by=Codex <noreply@openai.com>"'
check 'a co-author trailer option in the token=value form blocks the commit' 'marked "Co-authored-by=Codex"'
a_bash "git commit -m @'
docs: add note

Co-Authored-By: Claude <noreply@anthropic.com>
'@" '"PowerShell"'
check 'a PowerShell here-string message is checked' 'marked "Co-Authored-By: Claude <noreply@anthropic.com>"'
FAKE_REVIEW_MODE=fail a_bash 'git commit -m "docs: add note" -m "Co-Authored-By: Claude <noreply@anthropic.com>"'
check 'the check applies when the writing reviewer fails' 'marked "Co-Authored-By: Claude"'
w_prompt attr 'I accept the co-author line as an exception.'
a_bash 'git commit -m "docs: add note" -m "Co-Authored-By: Claude <noreply@anthropic.com>"'
check 'a user message cannot accept the mark as an exception' 'marked "Co-Authored-By: Claude"'
git -C "$arepo" reset -q
rm -f -- "$arepo/note.md"
git -C "$arepo" commit -q --allow-empty -m 'chore: marked' -m 'Co-Authored-By: Claude <noreply@anthropic.com>'
a_bash 'git commit --amend --no-edit'
check 'amending a marked commit without a new message is blocked' 'marked "Co-Authored-By: Claude <noreply@anthropic.com>"'
a_bash 'git commit --allow-empty -C HEAD'
check 'reusing the message of a marked commit is blocked' 'marked "Co-Authored-By: Claude"'
a_bash 'git commit --amend -m "chore: unmarked"'
check 'amending with a new message without the mark passes' '[ "$out" = "{}" ]'
a_bash 'git commit --allow-empty -m "fix(codex): read claude output" -m "Co-authored-by: Jane Doe <jane@codex.io>"'
check 'a human co-author and a subject that names the tools pass' '[ "$out" = "{}" ]'
a_bash 'git commit --allow-empty'
check 'a message written in an editor is not blocked and the user is told it was not checked' \
    '! denied && [[ "$out" == *"systemMessage"*"could not check the commit message"*"written in an editor"* ]]'
a_bash 'git commit --allow-empty -F -'
check 'a message from standard input is not blocked and is reported as unchecked' \
    '! denied && [[ "$out" == *"read from standard input"* ]]'
a_codex 'git commit --allow-empty -m "docs: add note"'
check 'Codex passes the message once the mark is removed' '[ "$out" = "{}" ]'

w_prompt w4 'Write a note'
printf 'Stubborn note. VIOLATION\n' > "$wrepo/docs/stubborn.md"
for attempt in 1 2 3 4 5 6 7 8; do w_stop w4 'Finished.'; blocked_stop || break; done
check 'Stop blocks up to the limit' 'blocked_stop && [ "$attempt" -eq 8 ]'
w_stop w4 'Finished.'
check 'after the limit the response ends with the findings shown' \
    '! blocked_stop && [[ "$out" == *"stopped blocking after 8"* && "$out" == *"docs/stubborn.md"* ]]'
rm -f -- "$wrepo/docs/stubborn.md"
w_stop w4 'Finished.'

w_prompt w5 'Push main'
export FAKE_REVIEW_RESPONSE="$scratch/approval.json"
verdict false 0 false
w_bash w5 'git push origin main'
relay_id=$(printf '%s' "$out" | sed -n 's/.*Approval request \(R-[0-9a-f]*\).*/\1/p')
w_stop w5 'I could not push.'
check 'an approval request missing from the final message blocks the response once' \
    'blocked_stop && [ -n "$relay_id" ] && [[ "$out" == *"$relay_id was not shown"* ]]'
w_stop w5 'I could not push.'
check 'the response then ends and the request counts as not delivered' '! blocked_stop && [[ "$out" == *"$relay_id was not delivered"* ]]'
w_bash w5 'git push origin main'
relay_retry=$(printf '%s' "$out" | grep -o 'Approval request R-[0-9a-f]*' | head -n 1 | sed 's/.* //')
w_stop w5 "Approval request $relay_retry: push main to origin, the last step of the release, so that the remote has the new commit. Approve?"
check 'the retry gets a new request, and a final message with it ends normally' \
    '[ -n "$relay_retry" ] && [ "$relay_retry" != "$relay_id" ] && [ "$out" = "{}" ]'
args_of() { printf '%s' "${1%/prompt.*}/args.${1##*.}"; }
check 'each call kind passes its model to the reviewer' \
    '[ "$(sed -n 3p "$(args_of "$(approval_prompts | tail -n 1)")")" = opus ] &&
     [ "$(sed -n 3p "$(args_of "$(writing_prompts | tail -n 1)")")" = sonnet ] &&
     [ "$(sed -n 3p "$(args_of "$(kind_prompts | tail -n 1)")")" = haiku ]'

# Reviewers sometimes decorate the hunk ID; a finding on a hunk that was not sent holds the review.
hunk_case() {  # hunk_case SESSION FORMAT
    w_prompt "$1" 'Write a note'
    printf 'A note. VIOLATION\n' > "$wrepo/docs/$1.md"
    FAKE_HUNK_FORMAT=$2 w_stop "$1" 'Finished.'
}
hunk_case hf1 suffix
check 'a hunk ID with an appended path still places the finding' 'blocked_stop && [[ "$out" == *"docs/hf1.md:1 [current state]"* ]]'
hunk_case hf2 padded
check 'a zero-padded hunk ID still places the finding' 'blocked_stop && [[ "$out" == *"docs/hf2.md:1 [current state]"* ]]'
hunk_case hf3 unknown
check 'a finding on a hunk that was not sent holds the review' \
    'blocked_stop && [[ "$out" == *"not under review"* && "$out" != *"docs/hf3.md:1 [current state]"* ]]'
w_stop hf3 'Finished.'
check 'the held hunk is not recorded as passed and is reviewed again' 'blocked_stop && [[ "$out" == *"docs/hf3.md:1 [current state]"* ]]'
rm -f -- "$wrepo/docs/hf1.md" "$wrepo/docs/hf2.md" "$wrepo/docs/hf3.md"

w_prompt au1 'Write the overview'
printf 'This overview is based on what the user provided. VIOLATION\n' > "$wrepo/docs/au1.md"
FAKE_RULE=authorship w_stop au1 'Finished.'
check 'an authorship finding blocks the response and is shown with its rule' \
    'blocked_stop && [[ "$out" == *"docs/au1.md:1 [authorship]"* ]]'
check 'the writing reviewer is told the authorship rule name' 'grep -q "current_state, authorship\." "$(writing_prompts | tail -n 1)"'
rm -f -- "$wrepo/docs/au1.md"

# --- GitHub posts -----------------------------------------------------------------------------
verdict false 0 false
pr='gh pr create --repo sample/project --head feature --base main --title "Retry failed uploads"'
requested() { [[ "$out" == *"Approval request R-"* ]]; }
w_prompt w6 'Open a PR for the retry change'
approvals_before=$(approval_prompts | wc -l)
w_bash w6 "$pr --body 'As discussed above, it now works like before. VIOLATION'"
post_id=$(finding_id)
check 'a PR body with a writing violation is blocked before any approval request' \
    'denied && [ -n "$post_id" ] && [[ "$out" == *"gh pr create body:1 [current state]"* ]] && ! requested &&
     [ "$(approval_prompts | wc -l)" -eq "$approvals_before" ]'
check 'the writing reviewer gets the PR title and body as GitHub posts' \
    'grep -q "gh pr create title (GitHub post)" "$(writing_prompts | tail -n 1)" &&
     grep -q "As discussed above" "$(writing_prompts | tail -n 1)"'
w_bash w6 "$pr --body 'Retries failed uploads three times before reporting an error.'"
check 'a fixed PR body reaches the approval request' 'denied && requested'
w_bash w6 "$pr --body \"\$(cat <<'EOF'
## Summary
Don't retry forever.
It's the same as the old loop. VIOLATION
EOF
)\""
check 'a body in a quoted here-document is read in full, apostrophes included' 'denied && [[ "$out" == *"gh pr create body:3"* ]] && ! requested'
w_bash w6 "$pr --body \"First line.
Second line. VIOLATION\""
check 'a multi-line quoted body is read in full' 'denied && [[ "$out" == *"gh pr create body:2"* ]]'
printf 'Body from a file. VIOLATION\n' > "$scratch/post-body.md"
w_bash w6 "$pr --body-file '$scratch/post-body.md'"
check 'a --body-file body is reviewed' 'denied && [[ "$out" == *"gh pr create body:1"* ]] && ! requested'
printf 'Body from a file.\n' > "$scratch/post-body.md"
w_bash w6 "$pr -F '$scratch/post-body.md'"
check 'a fixed -F body reaches the approval request' 'denied && requested'
w_bash w6 "gh issue comment 7 --repo sample/project -b 'Fixed as we discussed. VIOLATION'"
check 'an issue comment with -b is reviewed' 'denied && [[ "$out" == *"gh issue comment body:1"* ]] && ! requested'
w_event w6 PreToolUse ',"tool_name":"mcp__github__create_pull_request","tool_input":{"owner":"sample","repo":"project","head":"feature","base":"main","title":"Retry uploads","body":"Same as we talked about. VIOLATION"}'
check 'an MCP PR body is reviewed before approval' \
    'denied && [[ "$out" == *"mcp__github__create_pull_request body:1"* ]] && ! requested'

for command in "$pr" 'gh pr comment 7 --repo sample/project --editor' "$pr --fill" "$pr --body-file -" \
    "$pr --body \"\$(cat '$scratch/post-body.md')\"" "printf x > '$scratch/late.md' && $pr --body-file '$scratch/late.md'"; do
    w_bash w6 "$command"
    check "text that cannot be read before posting is held: $command" \
        'denied && [[ "$out" == *"cannot read the text before it is posted"* ]] && ! requested'
done
w_bash w6 'gh pr edit 7 --repo sample/project --add-label bug'
check 'an edit that posts no text is not held for its text' 'denied && requested && [[ "$out" != *"cannot read the text"* ]]'

FAKE_REVIEW_MODE=fail w_bash w6 "$pr --body 'Adds a retry limit.'"
check 'a failed review of a post holds it without an approval request' 'denied && [[ "$out" == *"writing review pending"* ]] && ! requested'
w_prompt w6 "I accept $post_id as an exception."
w_bash w6 "$pr --body 'As discussed above, it now works like before. VIOLATION'"
check 'a user exception lets the same body reach the approval request' 'denied && requested'

# --- Dependency approval requests --------------------------------------------------------------
# tests/harness/registry holds the registry responses; their file names are the URLs without the scheme.
dproj="$scratch/dep-project"
mkdir -p "$dproj/.github/workflows"
printf '{\n  "dependencies": {\n    "lodash": "^4.17.0",\n    "chalk": "^4.1.2"\n  }\n}\n' > "$dproj/package.json"
printf 'requests==2.30.0\n' > "$dproj/requirements.txt"
printf '[package]\nname = "demo"\n\n[dependencies]\nserde = "1.0.100"\n' > "$dproj/Cargo.toml"
printf 'module example.com/demo\n\ngo 1.22\n\nrequire golang.org/x/text v0.14.0\n' > "$dproj/go.mod"
printf '20\n' > "$dproj/.nvmrc"
printf 'jobs:\n  build:\n    steps:\n      - uses: actions/checkout@v3\n' > "$dproj/.github/workflows/ci.yml"
printf 'FROM node:18-alpine\n' > "$dproj/Dockerfile"
printf 'apiVersion: v2\nname: demo\nversion: 0.1.0\ndependencies:\n  - name: redis\n    version: 1.1.0\n    repository: https://charts.example.test\n' \
    > "$dproj/Chart.yaml"
d_event() {  # d_event SESSION EVENT EXTRA_JSON
    hook claude "$(printf '{"session_id":%s,"hook_event_name":%s,"cwd":%s%s}' \
        "$(printf '%s' "$1" | quote)" "$(printf '%s' "$2" | quote)" "$(printf '%s' "$dproj" | quote)" "$3")"
}
d_prompt() { d_event "$1" UserPromptSubmit ",\"prompt\":$(printf '%s' "$2" | quote)"; }
d_bash() { d_event "$1" PreToolUse ",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":$(printf '%s' "$2" | quote)}"; }
d_stop() { d_event "$1" Stop ",\"last_assistant_message\":$(printf '%s' "$2" | quote)"; }
d_edit() {  # d_edit SESSION FILE OLD NEW
    d_event "$1" PreToolUse ",\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":$(printf '%s' "$dproj/$2" | quote),\"old_string\":$(printf '%s' "$3" | quote),\"new_string\":$(printf '%s' "$4" | quote)}"
}
request_id() { printf '%s' "$out" | grep -o 'Approval request R-[0-9a-f]*' | head -n 1 | sed 's/.* //'; }
has() { [[ "$out" == *"$1"* ]]; }

d_edit d1 package.json '"lodash": "^4.17.0"' '"lodash": "^4.17.20"'
check 'a dependency request shows the target, change, file, latest stable version and the report form' \
    'denied && has "lodash (npm) in $dproj/package.json: update from ^4.17.0 to ^4.17.20" &&
     has "Latest stable version: 4.17.21" && has "because <purpose> needs it"'
check 'a version older than the latest stable one is marked' 'has "The chosen version ^4.17.20 is older than the latest stable version 4.17.21"'
d_edit d1 package.json '"chalk": "^4.1.2"' $'"chalk": "^4.1.2",\n    "unlisted-pkg": "^1.0.0"'
check 'a failed registry lookup is shown as not checked' \
    'denied && has "unlisted-pkg (npm)" && has "add ^1.0.0" && has "Latest stable version: could not be checked"'
d_edit d1 package.json '"chalk": "^4.1.2"' $'"chalk": "^4.1.2",\n    "beta-only": "^1.0.0"'
check 'a pre-release reported as latest is not taken as the latest stable version' 'denied && has "reports the pre-release 2.0.0-beta.1"'
mv "$scratch/registry/registry.npmjs.org_lodash_latest" "$scratch/lodash.saved"
d_edit d1 package.json '"lodash": "^4.17.0"' '"lodash": "^4.17.20"'
check 'registry results are reused from the session cache' 'denied && has "Latest stable version: 4.17.21"'
mv "$scratch/lodash.saved" "$scratch/registry/registry.npmjs.org_lodash_latest"

for case in \
    'requirements.txt|requests==2.30.0|requests==2.32.3|requests (PyPI)|Latest stable version: 2.32.3' \
    'Cargo.toml|serde = "1.0.100"|serde = "1.0.200"|serde (crates.io)|Latest stable version: 1.0.215' \
    'go.mod|golang.org/x/text v0.14.0|golang.org/x/text v0.20.0|golang.org/x/text (Go module)|Latest stable version: v0.20.0' \
    '.nvmrc|20|22|.nvmrc (Node.js)|Latest stable version: v23.3.0' \
    'Chart.yaml|version: 1.1.0|version: 1.2.0|redis (Helm chart)|Latest stable version: 1.2.5'; do
    IFS='|' read -r file old new target latest <<< "$case"
    d_edit d1 "$file" "$old" "$new"
    check "the latest stable version is looked up for $target" 'denied && has "$target" && has "$latest" && ! has "Pinning"'
done
d_edit d1 .nvmrc 20 22
check 'Node.js requests also show the latest LTS version' 'denied && has "Latest LTS version: v22.12.0"'
d_edit d1 .github/workflows/ci.yml 'actions/checkout@v3' 'actions/checkout@v4'
check 'a CI action request shows the tag and commit SHA of both versions and asks how to pin' \
    'denied && has "actions/checkout (GitHub Actions)" && has "tag v4 = commit cccccccccccccccccccccccccccccccccccccc42" &&
     has "Latest stable version: v4.2.2 (commit cccccccccccccccccccccccccccccccccccccc42)" &&
     has "by version tag or by commit SHA; ask the user" && has "major version changes from 3 to 4"'
d_edit d1 Dockerfile 'node:18-alpine' 'node:20-alpine'
check 'a container image request shows the tag and digest, skips pre-release tags and asks how to pin' \
    'denied && has "Latest stable version: 22.11.0-alpine (digest sha256:a2211)" && has "tag 20-alpine = digest sha256:a20" &&
     has "older than the latest stable version 22.11.0-alpine" && has "by version tag or by digest"'

verdict true 1 false '' false false
d_prompt d2 'lodash를 최신으로 올려'
d_bash d2 'npm install lodash@latest'
check 'an instruction to update to the latest version allows an update within the major version' '[ "$out" = "{}" ]'
d_prompt d3 'chalk를 최신으로 올려'
d_bash d3 'npm install chalk@latest'
check 'the same instruction holds a major version change and shows it' \
    'denied && has "major version changes from 4 to 5" && has "only if it names that version"'
d_prompt d4 'lodash 최신으로 올려'
d_bash d4 'npm install lodash@4.17.20'
check 'the same instruction holds a version older than the latest stable one' 'denied && has "older than the latest stable version 4.17.21"'
verdict true 1 false '' true false
d_prompt d5 'lodash를 4.17.20으로 맞춰'
d_bash d5 'npm install lodash@4.17.20'
check 'an instruction that names the version allows it' '[ "$out" = "{}" ]'

d_prompt d6 'actions/checkout을 v4로 올려'
d_edit d6 .github/workflows/ci.yml 'actions/checkout@v3' 'actions/checkout@v4'
check 'a CI action is held until the user chooses how to pin it' 'denied && has "has not chosen whether to pin"'
verdict true 1 false '' true true
d_edit d6 .github/workflows/ci.yml 'actions/checkout@v3' 'actions/checkout@v4'
check 'the action passes once the pinning format is chosen' '[ "$out" = "{}" ]'

verdict false 0 false
d_prompt d7 'Add a date library'
d_bash d7 'npm install dayjs'
first_request=$(request_id)
FAKE_REASONS=false d_stop d7 "Approval request $first_request: add dayjs. Approve?"
check 'a dependency request shown without its reasons blocks the response once' \
    'blocked_stop && [ -n "$first_request" ] && has "with the reasons it is needed" && has "because <purpose> needs it"'
check 'the dependency reason check gets the final message and the dependency criteria' 'grep -l "^For dependency changes, the message must also" "$FAKE_REVIEW_LOG"/prompt.* | xargs grep -q "add dayjs. Approve?"'
FAKE_REASONS=false d_stop d7 "Approval request $first_request: add dayjs. Approve?"
check 'a request still without reasons is recorded as not delivered' '! blocked_stop && has "$first_request was not delivered"'
d_prompt d7 "Approve $first_request"
verdict true 2 false "$first_request"
d_bash d7 'npm install dayjs'
check 'a reply cannot approve an undelivered request, and the retry gets a new request' \
    'denied && has "was not shown to the user with the reasons" && [ -n "$(request_id)" ] && [ "$(request_id)" != "$first_request" ]'
verdict false 0 false
d_prompt d8 'Add a date library'
d_bash d8 'npm install dayjs'
second_request=$(request_id)
d_stop d8 "Approval request $second_request: I want to add dayjs because the date picker needs it. Approve?"
check 'a request shown with its reasons ends the response' '[ "$out" = "{}" ]'

# --- Session start and status ------------------------------------------------------------------
s_start() {  # s_start TOOL DIR
    hook "$1" "$(printf '{"session_id":"start","hook_event_name":"SessionStart","cwd":%s%s}' \
        "$(printf '%s' "$2" | quote)" "$([ "$1" = codex ] && printf ',"turn_id":"t1"')")"
}
s_start claude "$wrepo"
check 'SessionStart shows both gates as on to the user and the agent' \
    '[[ "$out" == *"\"systemMessage\":\"Agent harness: approval gate on. Writing review on."* &&
       "$out" == *"\"additionalContext\":\"The agent harness is active."*"writing-rules skill"* && "$out" == *"Not covered:"* ]]'
s_start codex "$wrepo"
check 'Codex SessionStart gives the status as additional context only' \
    '[[ "$out" != *systemMessage* && "$out" == *"\"hookEventName\":\"SessionStart\",\"additionalContext\":\"The agent harness is active."* ]]'
mkdir -p "$scratch/plain"
s_start claude "$scratch/plain"
check 'outside a Git repository the writing review is shown as off' \
    '[[ "$out" == *"Writing review off: the working directory is not a Git repository"* ]]'
CLAUDE_CONFIG_DIR="$scratch/claude-bare" s_start claude "$wrepo"
check 'a missing writing-rules skill turns the writing review off' \
    '[[ "$out" == *"Writing review off: the writing-rules skill was not found in $scratch/claude-bare/skills"* ]]'
out=$(printf '{"session_id":"start","hook_event_name":"SessionStart","cwd":"%s"}' "$wrepo" |
    env -u AGENT_SETTINGS_REVIEWER PATH="/usr/bin:/bin" CLAUDECODE=1 "$BASH" "$harness")
case "$out" in
    *'approval gate on, but protected actions stay blocked because the reviewer cannot run'*)
        pass 'a missing reviewer is shown at session start' ;;
    *'approval gate on.'*) printf 'SKIP a missing reviewer is shown at session start (a claude CLI is reachable here)\n' ;;
    *) fail "a missing reviewer is shown at session start: $out" ;;
esac

status_home="$scratch/status-claude"
mkdir -p "$status_home/hooks/agent-settings" "$status_home/skills/writing-rules"
: > "$status_home/hooks/agent-settings/agent-harness.sh"
: > "$status_home/skills/writing-rules/SKILL.md"
entry='[{"hooks":[{"type":"command","command":"\"/bin/bash\" \"/h/agent-harness.sh\""}]}]'
printf '{"hooks":{"SessionStart":%s,"UserPromptSubmit":%s,"PreToolUse":%s,"Stop":%s}}\n' "$entry" "$entry" "$entry" "$entry" \
    > "$status_home/settings.json"
out=$(cd "$wrepo" && CLAUDE_CONFIG_DIR="$status_home" bash "$harness" status claude)
check 'status lists the registered hooks, script, reviewer models, rules and repository' \
    '[[ "$out" == *"hooks: registered for SessionStart UserPromptSubmit PreToolUse Stop"* &&
       "$out" == *"script: $status_home/hooks/agent-settings/agent-harness.sh"* &&
       "$out" == *"models: approval opus, writing sonnet, classify haiku"* &&
       "$out" == *"writing rules: $status_home/skills/writing-rules/SKILL.md"* && "$out" == *"is a Git repository"* &&
       "$out" == *"Not covered:"* ]]'
printf '{"hooks":{"SessionStart":%s,"UserPromptSubmit":%s,"PreToolUse":%s}}\n' "$entry" "$entry" "$entry" > "$status_home/settings.json"
rm -f -- "$status_home/hooks/agent-settings/agent-harness.sh"
out=$(cd "$scratch/plain" && CLAUDE_CONFIG_DIR="$status_home" bash "$harness" status claude)
check 'status names a missing hook event, a missing script and a directory outside Git' \
    '[[ "$out" == *"hooks: not registered for Stop in"* && "$out" == *"agent-harness.sh is missing"* &&
       "$out" == *"is not a Git repository"* ]]'
# The Windows installer encodes the script path into the command and records the command in its state.
encoded='powershell.exe -NoProfile -EncodedCommand JgAgACcAQwA6AFwA; exit $LASTEXITCODE'
entry="[{\"hooks\":[{\"type\":\"command\",\"command\":\"$encoded\"}]}]"
printf '{"hooks":{"SessionStart":%s,"UserPromptSubmit":%s,"PreToolUse":%s,"Stop":%s}}\n' "$entry" "$entry" "$entry" "$entry" \
    > "$status_home/settings.json"
records=
for event in SessionStart UserPromptSubmit PreToolUse Stop; do
    records="$records${records:+,}{\"id\":\"$event:0\",\"event\":\"$event\",\"file\":\"agent-harness.sh\",\"digest\":\"0\",\"group\":{\"hooks\":[{\"type\":\"command\",\"command\":\"$encoded\"}]}}"
done
printf '{"records":[%s]}\n' "$records" > "$status_home/.agent-settings-harness.json"
out=$(CLAUDE_CONFIG_DIR="$status_home" bash "$harness" status claude)
check 'status counts an encoded Windows hook command that the installer recorded' \
    '[[ "$out" == *"hooks: registered for SessionStart UserPromptSubmit PreToolUse Stop"* ]]'
rm -f -- "$status_home/.agent-settings-harness.json"
out=$(CLAUDE_CONFIG_DIR="$status_home" bash "$harness" status claude)
check 'status does not count an encoded command that the installer did not record' \
    '[[ "$out" == *"hooks: not registered for SessionStart UserPromptSubmit PreToolUse Stop in"* ]]'
mkdir -p "$scratch/status-codex"
printf '[hooks.state."hooks.json:session_start:0:0"]\ntrusted_hash = "x"\n' > "$scratch/status-codex/config.toml"
out=$(CODEX_HOME="$scratch/status-codex" bash "$harness" status codex)
check 'Codex status reports a missing hooks.json and points to /hooks for trust' \
    '[[ "$out" == *"hooks.json does not exist"* && "$out" == *"trust: 1 hook trust records"*"/hooks"* ]]'
bash "$harness" status other > /dev/null 2>&1
code=$?
check 'status rejects an unknown tool' '[ "$code" -eq 64 ]'

if [ "$failures" -ne 0 ]; then
    printf '%s test(s) failed\n' "$failures"
    exit 1
fi
printf 'All harness tests passed\n'
