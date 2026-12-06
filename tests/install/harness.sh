#!/usr/bin/env bash
set -eu
root="$(cd "$(dirname "$0")/../.." && pwd -P)"
fixtures="$root/tests/install/fixtures/harness"
parser="$root/global/harness/lib/json.awk"

# The same fixtures and expected values are used by harness.ps1.
check_preservation() {
    LC_ALL=C awk -f "$parser" -f - "$fixtures/preserve.json" <<'AWK'
{ text = text $0 "\n" }
END {
    tree = json_parse(text)
    if (type[json_get(tree, "hooks")] != "object") exit 1
    big = json_get(tree, "arbitrary")
    if (raw[big] != "9007199254740993") exit 1
    context = json_get(tree, "Arbitrary")
    if (value[json_get(context, "Name")] != "first" || value[json_get(context, "name")] != "second") exit 1
    if (!json_same(tree, json_parse(json_print(tree)))) exit 1
}
AWK
}
check_invalid() {
    if LC_ALL=C awk -f "$parser" -f - "$1" 2>/dev/null <<'AWK'
{ text = text $0 "\n" }
END { root = json_parse(text) }
AWK
    then
        echo "Accepted invalid fixture: $1" >&2
        return 1
    fi
}
check_preservation
check_invalid "$fixtures/duplicate.json"
check_invalid "$fixtures/invalid.json"
inline=$(LC_ALL=C awk -v inspect_only=1 -f "$root/scripts/update-codex-config.awk" \
    -f "$parser" -f "$root/global/harness/lib/toml-hooks.awk" "$fixtures/with-inline-hooks.toml")
test "$inline" = Stop
echo 'PASS harness JSON fixtures'

scratch=$(mktemp -d "${TMPDIR:-/tmp}/harness '한' &.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
repo="$scratch/repo"
mkdir -p "$repo/global/harness/scripts" "$repo/scripts"
cp "$root/install.sh" "$repo/"
cp "$root/scripts/update-codex-config.awk" "$root/scripts/auto-sync.sh" \
    "$root/scripts/auto-sync-hook.sh" "$repo/scripts/"
cp -R "$root/global/harness/lib" "$repo/global/harness/"
cat >> "$repo/global/harness/lib/install-hooks.sh" <<'SH'

if [ -n "${HARNESS_TEST_HOLD-}" ]; then
    : > "$HARNESS_TEST_HOLD/holding"
    for wait_for_install in 1 2 3 4 5 6 7 8 9 10; do
        [ ! -f "$HARNESS_TEST_HOLD/release" ] || break
        sleep 1
    done
fi
SH
cp "$root/global/settings.json" "$repo/global/"
printf '%s\n' 'echo "harness fixture"' > "$repo/global/harness/scripts/sample.sh"
sed 's/\.EXT/.sh/g' "$fixtures/unsupported.json" > "$repo/global/harness/codex.unix.json"
out=$(bash "$repo/install.sh" --tool codex --target "$scratch/unsupported")
printf '%s\n' "$out" | grep -q 'Skipping unsupported hook event: SessionEnd'
printf '%s\n' "$out" | grep -q 'Skipping unsupported hook handler'
printf '%s\n' "$out" | grep -q 'Skipping missing or invalid hook script'
printf '%s\n' "$out" | grep -q 'Skipping asynchronous Codex PreToolUse hook'
test ! -e "$scratch/unsupported/hooks.json"
cat > "$repo/global/harness/claude.unix.json" <<'JSON'
{"hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"sample.sh"}]}]}}
JSON
cp "$repo/global/harness/claude.unix.json" "$repo/global/harness/codex.unix.json"
out=$(bash "$repo/install.sh" --tool codex --target "$scratch/dry-run" --dry-run)
printf '%s\n' "$out" | grep -q 'Adding managed hook in PreToolUse'
test ! -e "$scratch/dry-run"
mkdir -p "$scratch/claude own"
cp "$fixtures/preserve.json" "$scratch/claude own/settings.json"
bash "$repo/install.sh" --tool claude --target "$scratch/claude own"
test -L "$scratch/claude own/hooks/agent-settings/sample.sh"
grep -q '9007199254740993' "$scratch/claude own/settings.json"
grep -q '"personal-model":{"effortLevel":"low"}' "$scratch/claude own/settings.json"
bash "$repo/install.sh" --tool codex --target "$scratch/codex own"
test -f "$scratch/codex own/hooks.json"
test -L "$scratch/codex own/hooks/agent-settings/sample.sh"
cp "$scratch/codex own/hooks.json" "$scratch/original-hooks.json"
bash "$repo/install.sh" --tool codex --target "$scratch/codex own" >/dev/null
cmp "$scratch/codex own/hooks.json" "$scratch/original-hooks.json"
rm -- "$scratch/codex own/hooks/agent-settings/sample.sh"
bash "$repo/install.sh" --tool codex --target "$scratch/codex own" >/dev/null
test -L "$scratch/codex own/hooks/agent-settings/sample.sh"
cmp "$scratch/codex own/hooks.json" "$scratch/original-hooks.json"
mkdir "$scratch/invalid"
cp "$fixtures/duplicate.json" "$scratch/invalid/hooks.json"
if bash "$repo/install.sh" --tool codex --target "$scratch/invalid" >/dev/null 2>&1; then
    echo 'The installer accepted ambiguous user hooks.' >&2
    exit 1
fi
cmp "$fixtures/duplicate.json" "$scratch/invalid/hooks.json"
conflict="$scratch/conflict"
mkdir -p "$conflict/hooks/agent-settings"
printf 'personal script\n' > "$conflict/hooks/agent-settings/sample.sh"
if bash "$repo/install.sh" --tool codex --target "$conflict" >/dev/null 2>&1; then
    echo 'The installer accepted a personal script at the managed path.' >&2
    exit 1
fi
test "$(cat "$conflict/hooks/agent-settings/sample.sh")" = 'personal script'
test ! -e "$conflict/hooks.json"
echo 'PASS harness managed settings smoke test'

# Every top-level payload key except hooks is a managed key of a regular Claude Code settings file.
cp "$repo/global/settings.json" "$scratch/payload.saved"
printf '%s\n' '{"outputStyle":"style","attribution":{"commit":"","pr":"","sessionUrl":false},"extraText":"repo","hooks":{"Stop":[{"hooks":[{"type":"command","command":"payload-only.sh"}]}]}}' \
    > "$repo/global/settings.json"
keys="$scratch/claude keys"
mkdir -p "$keys"
printf '%s\n' '{"attribution":false,"extraText":"mine","personal":{"keep":true},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"mine.sh"}]}]}}' \
    > "$keys/settings.json"
cp "$keys/settings.json" "$scratch/keys.before"
printf 'secret\n' > "$keys/.credentials.json"
bash "$repo/install.sh" --tool claude --target "$keys" >/dev/null
for expected in '"attribution":{"commit":"","pr":"","sessionUrl":false}' '"extraText":"repo"' '"outputStyle":"style"' \
    '"personal":{"keep":true}' 'mine.sh'; do
    grep -qF "$expected" "$keys/settings.json"
done
if grep -q 'payload-only.sh' "$keys/settings.json"; then
    echo 'The payload hook declaration was merged as a managed key.' >&2
    exit 1
fi
backup=$(find "$keys" -path '*agent-settings-backups*' -name settings.json | head -n 1)
test -n "$backup"
cmp "$backup" "$scratch/keys.before"
test "$(cat "$keys/.credentials.json")" = secret
cp "$scratch/payload.saved" "$repo/global/settings.json"
echo 'PASS harness Claude Code managed keys'

cp "$repo/global/harness/codex.unix.json" "$scratch/manifest.saved"
handler='[{"hooks":[{"type":"command","command":"sample.sh"}]}]'
printf '{"hooks":{"UserPromptSubmit":%s,"SubagentStart":%s,"SubagentStop":%s}}\n' "$handler" "$handler" "$handler" \
    > "$repo/global/harness/codex.unix.json"
cp "$repo/global/harness/codex.unix.json" "$repo/global/harness/claude.unix.json"
for tool in claude codex; do
    out=$(bash "$repo/install.sh" --tool "$tool" --target "$scratch/events-$tool")
    if printf '%s\n' "$out" | grep -q 'Skipping'; then
        echo "New hook events were skipped for $tool." >&2
        exit 1
    fi
    file=hooks.json
    [ "$tool" = codex ] || file=settings.json
    for event in UserPromptSubmit SubagentStart SubagentStop; do
        grep -q "\"$event\"" "$scratch/events-$tool/$file"
    done
done
cp "$scratch/manifest.saved" "$repo/global/harness/codex.unix.json"
cp "$scratch/manifest.saved" "$repo/global/harness/claude.unix.json"
echo 'PASS harness new hook events'

command=$(LC_ALL=C awk -f "$parser" -f - "$scratch/codex own/hooks.json" <<'AWK'
{ input_text = input_text $0 "\n" }
END {
    root = json_parse(input_text)
    event = json_get(json_get(root,"hooks"),"PreToolUse")
    print value[json_get(item[json_get(item[event,1],"hooks"),1],"command")]
}
AWK
)
test "$(bash -c "$command")" = 'harness fixture'
printf '%s\n' 'echo "changed harness"' > "$repo/global/harness/scripts/sample.sh"
status=0
bash -c "$command" > "$scratch/guard-output" 2> "$scratch/guard-error" || status=$?
test "$status" -eq 2
test ! -s "$scratch/guard-output"
grep -q 'verification failed' "$scratch/guard-error"

for interruption in harness-after-scripts harness-after-declaration harness-before-cleanup; do
    dest="$scratch/$interruption"
    if AGENT_SETTINGS_TEST_FAULTS="$interruption" bash "$repo/install.sh" --tool codex --target "$dest" >/dev/null 2>&1; then
        echo "Expected an interrupted install at $interruption" >&2
        exit 1
    fi
    test -d "$dest/.agent-settings-harness-pending"
    bash "$repo/install.sh" --tool codex --target "$dest" >/dev/null
    test ! -e "$dest/.agent-settings-harness-pending"
    test -f "$dest/.agent-settings-harness.json"
done
dest="$scratch/harness-after-retire"
if AGENT_SETTINGS_TEST_FAULTS=harness-after-retire bash "$repo/install.sh" --tool codex --target "$dest" >/dev/null 2>&1; then
    echo 'Expected interruption while clearing the retired journal.' >&2
    exit 1
fi
test ! -e "$dest/.agent-settings-harness-pending"
bash "$repo/install.sh" --tool codex --target "$dest" >/dev/null
test -f "$dest/.agent-settings-harness.json"

# Preserve the index of a personal group that follows a removed managed group.
profile="$scratch/codex own/hooks.json"
LC_ALL=C awk -f "$parser" -f - "$profile" > "$scratch/with-personal" <<'AWK'
{ input_text = input_text $0 "\n" }
END {
    root = json_parse(input_text)
    groups = json_get(json_get(root,"hooks"),"PreToolUse")
    json_append(groups, json_parse("{\"hooks\":[{\"type\":\"command\",\"command\":\"echo personal\"}]}"))
    print json_print(root)
}
AWK
mv -- "$scratch/with-personal" "$profile"
reuse="$scratch/reused"
bash "$repo/install.sh" --tool codex --target "$reuse" >/dev/null
LC_ALL=C awk -f "$parser" -f - "$reuse/hooks.json" > "$scratch/reuse-profile" <<'AWK'
{ input_text = input_text $0 "\n" }
END {
    root = json_parse(input_text)
    groups = json_get(json_get(root,"hooks"),"PreToolUse")
    personal = json_parse(json_print(item[groups,1]))
    json_set(personal, "matcher", json_scalar("string", "personal"))
    json_append(groups, personal)
    print json_print(root)
}
AWK
mv -- "$scratch/reuse-profile" "$reuse/hooks.json"
printf '{"hooks":{}}\n' > "$repo/global/harness/codex.unix.json"
bash "$repo/install.sh" --tool codex --target "$scratch/codex own" >/dev/null
grep -Fq '{"hooks":[]},{"hooks":[{"type":"command","command":"echo personal"}]}' "$profile"
test ! -e "$scratch/codex own/hooks/agent-settings/sample.sh"
bash "$repo/install.sh" --tool codex --target "$reuse" >/dev/null
test -L "$reuse/hooks/agent-settings/sample.sh"
grep -Fq '"matcher":"personal"' "$reuse/hooks.json"

cd "$repo"
git init -qb main
git config user.name Harness-Test
git config user.email harness-test@example.invalid
git config commit.gpgsign false
git add .
git commit -qm base
mkdir "$scratch/target area"
auto="$scratch/target area/auto home"
bash scripts/auto-sync.sh enable --tool codex --target "$auto"
test ! -e "$auto"
cp global/harness/claude.unix.json global/harness/codex.unix.json
git add global/harness/codex.unix.json
out=$(git commit -qm harness-update 2>&1)
test -f "$auto/hooks.json"
test -L "$auto/hooks/agent-settings/sample.sh"
printf '%s\n' "$out" | grep -q 'auto-sync: installing codex'

# The deployed 004 hook invokes the same locked installer as a manual run.
ln -s "$scratch/target area" "$scratch/auto alias"
HARNESS_TEST_HOLD="$scratch" bash install.sh --tool codex --target "$scratch/auto alias/auto home" > "$scratch/manual-log" 2>&1 &
manual_pid=$!
for attempt in 1 2 3 4 5; do
    [ ! -f "$scratch/holding" ] || break
    sleep 1
done
if [ ! -f "$scratch/holding" ]; then
    wait "$manual_pid"
    exit 1
fi
printf '# harmless update\n' >> global/harness/scripts/sample.sh
git add global/harness/scripts/sample.sh
out=$(git commit -qm simultaneous 2>&1)
: > "$scratch/release"
wait "$manual_pid"
printf '%s\n' "$out" | grep -q 'Settings target is busy'
printf '{"hooks":{}}\n' > global/harness/codex.unix.json
git add global/harness/codex.unix.json
git commit -qm remove-harness
test ! -e "$auto/hooks/agent-settings/sample.sh"
cp global/harness/claude.unix.json global/harness/codex.unix.json

# Inject an independent edit just after preparing the live replacement.
mkdir -p "$scratch/bin" "$scratch/externally-edited"
external="$scratch/externally-edited/hooks.json"
printf '%s\n' '{"description":"before"}' > "$external"
cat > "$scratch/bin/cp" <<'SH'
#!/bin/sh
"$HARNESS_TEST_REAL_CP" "$@" || exit $?
for arg; do
    case "$arg" in
        */.hook-config.*) printf '%s\n' '{"description":"external edit"}' > "$HARNESS_TEST_USER_FILE" ;;
    esac
done
SH
chmod +x "$scratch/bin/cp"
if HARNESS_TEST_REAL_CP="$(command -v cp)" HARNESS_TEST_USER_FILE="$external" \
    PATH="$scratch/bin:$PATH" bash install.sh --tool codex --target "$scratch/externally-edited" >/dev/null 2>&1; then
    echo 'Concurrent user edit was not detected.' >&2
    exit 1
fi
test "$(cat "$external")" = '{"description":"external edit"}'
echo 'PASS harness verification, recovery and 004 reapplication'
