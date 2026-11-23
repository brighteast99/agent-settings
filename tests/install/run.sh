#!/usr/bin/env bash
# Scenario checks for install.sh (global-install acceptance criteria).
#
# Every scenario builds a throwaway repository (a copy of install.sh plus a small
# test payload) and a throwaway target directory under a temporary directory.
# The real ~/.claude is only read, never written.
#
# Usage: bash tests/install/run.sh [scenario-name ...]
# Compatible with bash 3.2 and POSIX/busybox tools (ERE via grep -E only).

set -u

repo_root="$(cd "$(dirname "$0")/../.." && pwd -P)"
install_script="$repo_root/install.sh"
work_root="$(mktemp -d "${TMPDIR:-/tmp}/agent-settings-tests.XXXXXX")"
trap 'rm -rf "$work_root"' EXIT

only="$*"
passed=0
failed_names=""
current=""
current_failed=0
failure_log="$work_root/failures"
: > "$failure_log"
out=""
code=0

hangul="$(printf '\355\225\234\352\270\200')"   # UTF-8 for two Hangul syllables

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

check() {
    # check <message> <command...>: the whole condition must be one command.
    msg="$1"; shift
    if ! "$@"; then
        current_failed=1
        printf '[%s] %s\n' "$current" "$msg" >> "$failure_log"
    fi
}

new_sandbox() {
    # new_sandbox [repo-name]; sets $base $repo $global $tgt
    base="$(mktemp -d "$work_root/sb.XXXXXX")"
    repo="$base/${1:-repo}"
    global="$repo/global"
    tgt="$base/target"
    mkdir -p "$global/skills/alpha" "$global/skills/beta/sub" "$global/output-styles"
    printf 'alpha v1\n' > "$global/skills/alpha/SKILL.md"
    printf 'beta v1\n' > "$global/skills/beta/SKILL.md"
    printf 'note\n' > "$global/skills/beta/sub/note.txt"
    printf 'style v1\n' > "$global/output-styles/style.md"
    printf '{\n  "outputStyle": "style"\n}\n' > "$global/settings.json"
    cp "$install_script" "$repo/install.sh"
    mkdir -p "$repo/scripts"
    cp "$repo_root/scripts/update-codex-config.awk" "$repo/scripts/"
    repo="$(cd "$repo" && pwd -P)"
    global="$repo/global"
}

items="settings.json skills/alpha skills/beta output-styles/style.md"

run_install() {
    # run_install <faults> [extra args...]; sets $out and $code
    faults="$1"; shift
    out="$(AGENT_SETTINGS_TEST_FAULTS="$faults" bash "$repo/install.sh" --tool claude --target "$tgt" "$@" 2>&1)"
    code=$?
}

exists() { [ -e "$1" ] || [ -L "$1" ]; }
not_exists() { ! exists "$1"; }
is_link_to() { [ -L "$1" ] && [ "$(readlink "$1")" = "$2" ]; }
is_plain_with_sum() { [ -f "$1" ] && [ ! -L "$1" ] && [ "$(cksum < "$1")" = "$2" ]; }
equals() { [ "$1" = "$2" ]; }

all_linked() {
    for rel in $items; do
        is_link_to "$tgt/$rel" "$global/$rel" || { echo "  not linked: $rel" >> "$failure_log"; return 1; }
    done
}

tree_sig() {
    # Relative path and checksum of every file under $1 (a file's checksum if $1 is a file).
    if [ -d "$1" ]; then
        (cd "$1" && find . -type f | sort | while IFS= read -r f; do printf '%s|%s\n' "$f" "$(cksum < "$f")"; done)
    elif [ -f "$1" ]; then
        cksum < "$1"
    fi
}
same_tree() { [ "$(tree_sig "$1")" = "$(tree_sig "$2")" ]; }

out_has() { printf '%s\n' "$out" | grep -E -q -- "$1"; }
out_lacks() { ! printf '%s\n' "$out" | grep -E -q -- "$1"; }

scenario() {
    name="$1"; shift
    if [ -n "$only" ]; then
        case " $only " in *" $name "*) ;; *) return ;; esac
    fi
    current="$name"; current_failed=0
    "$@"
    if [ "$current_failed" -eq 0 ]; then
        passed=$((passed + 1)); echo "PASS $name"
    else
        failed_names="$failed_names $name"; echo "FAIL $name"
        printf '  last output:\n%s\n' "$out" | sed 's/^/    /' >> "$failure_log"
    fi
}

changed_any='\[(linked|copied|replaced|failed)\]'

# ---------------------------------------------------------------------------
# Scenarios
# ---------------------------------------------------------------------------

t_ac2() {
    new_sandbox; run_install ""
    check "exit code should be 0 (was $code)" equals "$code" 0
    check "all items should be links to the repo" all_linked
}

t_ac3() {
    new_sandbox; run_install ""
    printf 'alpha v2\n' > "$global/skills/alpha/SKILL.md"
    check "edit should be visible through the link" equals "$(cat "$tgt/skills/alpha/SKILL.md")" "alpha v2"
}

t_ac5() {
    new_sandbox; run_install ""; run_install ""
    check "second run exit code should be 0 (was $code)" equals "$code" 0
    for rel in $items; do check "$rel should be unchanged" out_has "\[unchanged\] $rel"; done
    check "second run should change nothing" out_lacks "$changed_any"
    check "no backup directory" not_exists "$tgt/agent-settings-backups"
}

t_ac9() {
    new_sandbox "repo $hangul test"; run_install ""
    check "exit code should be 0 (was $code)" equals "$code" 0
    check "all items should be links to the repo" all_linked
}

t_nosymlink() {
    new_sandbox; run_install nosymlink
    check "exit code should be 0 (was $code)" equals "$code" 0
    for rel in $items; do
        check "$rel should not be a link" not_link "$tgt/$rel"
        check "$rel copy should match" same_tree "$global/$rel" "$tgt/$rel"
    done
    check "output should explain the copies" out_has "symbolic links could not be created"
    run_install nosymlink
    check "rerun without symlinks should be unchanged" out_lacks "$changed_any"
    run_install ""
    check "copies should become links once symlinks work" all_linked
}
not_link() { [ ! -L "$1" ] && exists "$1"; }

t_ac11() {
    real="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
    before="$(real_snapshot "$real")"
    new_sandbox; run_install ""
    after="$(real_snapshot "$real")"
    check "exit code should be 0 (was $code)" equals "$code" 0
    check "real config directory must not change" equals "$before" "$after"
    check "explicit target should receive items" is_link_to "$tgt/settings.json" "$global/settings.json"
}
real_snapshot() {
    for p in CLAUDE.md settings.json skills agents commands output-styles hooks agent-settings-backups; do
        if exists "$1/$p"; then ls -laR "$1/$p" 2> /dev/null; else echo "$p absent"; fi
    done
}

t_ac4() {
    new_sandbox; mkdir -p "$tgt"
    printf '{ "model": "local" }\n' > "$tgt/settings.json"
    orig="$(cksum < "$tgt/settings.json")"
    run_install ""
    check "exit code should be 0 (was $code)" equals "$code" 0
    check "settings.json should be replaced" out_has '\[replaced\] settings\.json'
    n="$(ls "$tgt/agent-settings-backups" 2> /dev/null | wc -l | tr -d ' ')"
    check "exactly one backup directory (found $n)" equals "$n" 1
    bk="$(ls -d "$tgt"/agent-settings-backups/* 2> /dev/null | head -n 1)"
    check "backup should hold the original" is_plain_with_sum "$bk/settings.json" "$orig"
    check "output should show backup location" out_has "Backups: "
    check "all items should be links" all_linked
}

t_ac6() {
    new_sandbox
    mkdir -p "$tgt/skills/synced/pkg" "$tgt/projects/p1" "$tgt/skills/mine"
    printf 'synced\n' > "$tgt/skills/synced/pkg/SKILL.md"
    printf 'log\n' > "$tgt/projects/p1/log.txt"
    printf 'mine\n' > "$tgt/skills/mine/SKILL.md"
    before="$(tree_sig "$tgt/skills/synced"; tree_sig "$tgt/projects"; tree_sig "$tgt/skills/mine")"
    run_install ""
    after="$(tree_sig "$tgt/skills/synced"; tree_sig "$tgt/projects"; tree_sig "$tgt/skills/mine")"
    check "exit code should be 0 (was $code)" equals "$code" 0
    check "unmanaged items must not change" equals "$before" "$after"
    check "unmanaged items should not appear in output" out_lacks 'synced|projects|skills/mine'
}

t_ac7() {
    new_sandbox; run_install ""
    other="$base/other-skill"; mkdir -p "$other"; printf 'other\n' > "$other/SKILL.md"
    ln -s "$other" "$tgt/skills/external"
    alpha_before="$(tree_sig "$global/skills/alpha")"
    rm -rf "$global/skills/beta"
    run_install ""
    check "exit code should be 0 (was $code)" equals "$code" 0
    check "skills/beta should be removed" out_has '\[removed\] skills/beta'
    check "orphan link should be gone" not_exists "$tgt/skills/beta"
    check "other payload items must not change" equals "$(tree_sig "$global/skills/alpha")" "$alpha_before"
    check "external link must stay" is_link_to "$tgt/skills/external" "$other"
    check "external target must stay" equals "$(cat "$other/SKILL.md")" "other"
}

t_ac8() {
    new_sandbox; run_install "" --dry-run
    check "dry run exit code should be 0 (was $code)" equals "$code" 0
    check "dry run must not create the target" not_exists "$tgt"
    check "dry run should describe planned actions" out_has '\[would-link\] skills/alpha'
    run_install ""
    rm "$tgt/settings.json"; printf '{ "local": 1 }\n' > "$tgt/settings.json"
    rm -rf "$global/skills/beta"
    before="$(target_snapshot)"
    run_install "" --dry-run
    after="$(target_snapshot)"
    check "dry run exit code should be 0 (was $code)" equals "$code" 0
    check "dry run must not change the target" equals "$before" "$after"
    check "dry run should report the replacement" out_has '\[would-replace\] settings\.json'
    check "dry run should report the orphan removal" out_has '\[would-remove\] skills/beta'
}
target_snapshot() { (cd "$tgt" && find . | sort && ls -laR .) 2> /dev/null; tree_sig "$tgt"; }

t_ac12() {
    new_sandbox; mkdir -p "$tgt"
    printf 'not a directory' > "$tgt/skills"
    printf '{ }\n' > "$tgt/settings.json"
    run_install ""
    check "exit code should be 1 (was $code)" equals "$code" 1
    check "skills/alpha should fail" out_has '\[failed\] skills/alpha'
    check "skills/beta should fail" out_has '\[failed\] skills/beta'
    check "other items should still be processed" out_has '\[replaced\] settings\.json'
    check "output should contain a summary" out_has 'Summary:'
    check "output should show the backup location" out_has 'Backups: '
}

t_ac13() {
    new_sandbox; mkdir -p "$tgt"
    printf '{ "keep": true }\n' > "$tgt/settings.json"
    orig="$(cksum < "$tgt/settings.json")"
    run_install "failcreate:settings.json"
    check "exit code should be 1 (was $code)" equals "$code" 1
    check "original should be back in place" is_plain_with_sum "$tgt/settings.json" "$orig"
    check "output should say the original was restored" out_has 'original restored'
}

t_ac14() {
    new_sandbox; mkdir -p "$tgt"
    secret="SECRET-$$-$RANDOM"
    printf '{ "token": "%s" }' "$secret" > "$tgt/.credentials.json"
    printf '{ }\n' > "$tgt/settings.json"
    printf 'payload secret' > "$global/skills/.credentials.json"
    sum="$(cksum < "$tgt/.credentials.json")"
    touch -t 200001010000 "$tgt/.credentials.json" "$base/ref"
    run_install ""
    check "exit code should be 0 (was $code)" equals "$code" 0
    check "credentials content must not change" equals "$(cksum < "$tgt/.credentials.json")" "$sum"
    check "credentials file must not be modified" equals "$(find "$tgt/.credentials.json" -newer "$base/ref")" ""
    check "credentials timestamp must not move backwards" equals "$(find "$base/ref" -newer "$tgt/.credentials.json")" ""
    check "output must not contain the credentials content" out_lacks "$secret"
    check "backups must not contain a credentials file" equals "$(find "$tgt" -path '*agent-settings-backups*' -name '.credentials.json' 2> /dev/null)" ""
    check "credentials file in the payload must not be applied" not_exists "$tgt/skills/.credentials.json"
}

t_codex() {
    new_sandbox
    mkdir -p "$tgt/claude-settings-backups"
    printf 'existing backup\n' > "$tgt/claude-settings-backups/marker"
    printf 'global instructions\n' > "$global/AGENTS.md"
    printf 'project instructions\n' > "$repo/AGENTS.md"
    printf 'private fixture\n' > "$tgt/auth.json"
    cat > "$tgt/config.toml" <<'EOF'
model = "fixture-model"
"model_reasoning_effort" = "low" # preserve
notes = """
[example]
model_reasoning_effort = "low"
"""
[profiles.test]
model_reasoning_effort = "medium"
EOF
    cp "$tgt/config.toml" "$base/original"
    sed 's/"low" # preserve/"high" # preserve/' "$base/original" > "$base/expected"
    out="$(bash "$repo/install.sh" --tool codex --target "$tgt" --dry-run 2>&1)"; code=$?
    check "Codex dry-run should succeed (was $code)" equals "$code" 0
    check "dry-run should report the config update" out_has '\[would-update\] config.toml'
    check "dry-run should preserve config" cmp -s "$tgt/config.toml" "$base/original"
    out="$(AGENT_SETTINGS_TEST_FAULTS=nosymlink bash "$repo/install.sh" --tool codex --target "$tgt" 2>&1)"; code=$?
    check "Codex install should succeed (was $code)" equals "$code" 0
    check "only the managed setting should change" cmp -s "$tgt/config.toml" "$base/expected"
    check "Codex must install shared instructions" cmp -s "$tgt/AGENTS.md" "$global/AGENTS.md"
    check "Codex must install skills" cmp -s "$tgt/skills/alpha/SKILL.md" "$global/skills/alpha/SKILL.md"
    check "Claude settings should not be applied to Codex" not_exists "$tgt/settings.json"
    check "previous backup retained" equals "$(cat "$tgt/claude-settings-backups/marker")" "existing backup"
    check "auth unchanged" equals "$(cat "$tgt/auth.json")" "private fixture"
    backup="$(find "$tgt/agent-settings-backups" -name config.toml -type f | head -n 1)"
    check "backup should contain original bytes" cmp -s "$backup" "$base/original"
    out="$(AGENT_SETTINGS_TEST_FAULTS=nosymlink bash "$repo/install.sh" --tool codex --target "$tgt" 2>&1)"; code=$?
    check "Codex rerun succeeds" equals "$code" 0
    check "Codex rerun leaves managed value unchanged" out_has '\[unchanged\] config.toml'
    claude="$base/claude"
    out="$(bash "$repo/install.sh" --tool claude --target "$claude" 2>&1)"; code=$?
    check "Claude install should succeed" equals "$code" 0
    check "Claude receives the mapped filename" cmp -s "$claude/CLAUDE.md" "$global/AGENTS.md"
    check "Claude install must preserve Codex config" cmp -s "$tgt/config.toml" "$base/expected"
}

t_codex_reject() {
    new_sandbox
    out="$(bash "$repo/install.sh" --target "$tgt" < /dev/null 2>&1)"; code=$?
    check "noninteractive missing tool must fail" equals "$code" 2
    check "missing tool must not create a target" not_exists "$tgt"
    mkdir "$tgt"
    printf 'model_reasoning_effort = "low"\nmodel_reasoning_effort = "medium"\n' > "$tgt/config.toml"
    cp "$tgt/config.toml" "$base/original"
    out="$(bash "$repo/install.sh" --tool codex --target "$tgt" 2>&1)"; code=$?
    check "ambiguous config must fail" equals "$code" 1
    check "ambiguous original stays unchanged" cmp -s "$tgt/config.toml" "$base/original"
    check "no partial skill install" not_exists "$tgt/skills"
}

t_codex_restore() {
    new_sandbox
    mkdir "$tgt"
    skills="$base/custom-skills"
    printf '# no pinned model\r\n[profiles.sample]\r\nmodel_reasoning_effort = "low"' > "$tgt/config.toml"
    cp "$tgt/config.toml" "$base/original"
    out="$(AGENT_SETTINGS_TEST_FAULTS=failcreate:config.toml bash "$repo/install.sh" --tool codex --target "$tgt" --skills-target "$skills" 2>&1)"; code=$?
    check "config update failure is reported" equals "$code" 1
    check "config update failure preserves original" cmp -s "$tgt/config.toml" "$base/original"
    check "no skills applied after config failure" not_exists "$skills"
    out="$(bash "$repo/install.sh" --tool codex --target "$tgt" --skills-target "$skills" 2>&1)"; code=$?
    check "separate skills target installs" equals "$code" 0
    printf '# no pinned model\r\nmodel_reasoning_effort = "high"\r\n[profiles.sample]\r\nmodel_reasoning_effort = "low"' > "$base/expected"
    check "exact inserted top-level key and CRLF" cmp -s "$tgt/config.toml" "$base/expected"
    check "skills installed to custom location" is_link_to "$skills/alpha" "$global/skills/alpha"
    check "settings target has no skills directory" not_exists "$tgt/skills"
}

scenario Codex-restore t_codex_restore
scenario Codex-config t_codex
scenario Codex-invalid t_codex_reject

scenario AC-2 t_ac2
scenario AC-3 t_ac3
scenario AC-5 t_ac5
scenario AC-9 t_ac9
scenario nosymlink t_nosymlink
scenario AC-11 t_ac11
scenario AC-4 t_ac4
scenario AC-6 t_ac6
scenario AC-7 t_ac7
scenario AC-8 t_ac8
scenario AC-12 t_ac12
scenario AC-13 t_ac13
scenario AC-14 t_ac14

t_auto_sync() {
    out=$(bash "$repo_root/tests/install/auto-sync.sh" 2>&1)
    check "auto-sync integration checks" equals "$?" 0
}

scenario auto-sync t_auto_sync

t_harness() {
    out=$(bash "$repo_root/tests/install/harness.sh" 2>&1)
    check "harness installation checks" equals "$?" 0
}

scenario harness t_harness

echo ""
nfail=0
for _ in $failed_names; do nfail=$((nfail + 1)); done
echo "Passed: $passed  Failed: $nfail"
if [ -s "$failure_log" ]; then sed 's/^/  /' "$failure_log"; fi
[ "$nfail" -eq 0 ]
