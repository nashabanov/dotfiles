#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture"/{bin,.config,global/tasks,caller/nested}
export CODEX_HOME="$fixture/.codex" CLAUDE_CONFIG_DIR="$fixture/.claude" XDG_CONFIG_HOME="$fixture/.config"
mkdir -p "$CODEX_HOME" "$CLAUDE_CONFIG_DIR" "$fixture/.agents" "$XDG_CONFIG_HOME/opencode"
git init -q "$fixture/caller"
export MISE_CONFIG_DIR="$fixture/.config/mise" MISE_DATA_DIR="$fixture/data"
export MISE_CACHE_DIR="$fixture/cache" MISE_STATE_DIR="$fixture/state"
export MISE_GLOBAL_CONFIG_FILE="$MISE_CONFIG_DIR/config.toml"
ln -s "$fixture/global" "$MISE_CONFIG_DIR"
touch "$MISE_GLOBAL_CONFIG_FILE"
cp -R "$root/mise/tasks/agent" "$fixture/global/tasks/"
cp -R "$root/mise/lib" "$fixture/global/"
ln -s "$root/mise/prompts" "$fixture/global/prompts"
mkdir "$fixture/tmp"
export TMPDIR="$fixture/tmp"
export AUDIT_LOG="$fixture" PATH="$fixture/bin:$PATH"
cat > "$fixture/bin/codex" <<'STUB'
#!/usr/bin/env bash
set -eu
for arg in "$@"; do
    case "$arg" in
        --version) echo 'mock v1'; exit 0 ;;
        mcp) echo "${MOCK_SERVERS:-[]}"; exit 0 ;;
        --json|stream-json)
            input=$(cat)
            [[ "$input" == *'Do not modify files.'* ]]
            task=${input##*$'\n'}
            [[ "$task" == 'Task A' || "$task" == 'Task B' || "$task" == 'Task C' ]]
            if [[ "$arg" == --json ]]; then
                [[ " $* " == *' --sandbox read-only '* && " $* " != *' --ignore-user-config '* ]]
                printf '{"type":"item.completed","item":{"type":"agent_message","text":"%s"}}\n' "$task"
                if [[ "$task" != "${MOCK_INCOMPLETE_TASK:-}" ]]; then
                    echo '{"type":"turn.completed","usage":{"input_tokens":10}}'
                fi
            else
                [[ " $* " == *' --tools Read,Glob,Grep '* ]]
                printf '{"type":"result","result":"%s","usage":{"input_tokens":10}}\n' "$task"
            fi
            exit 0 ;;
    esac
done
printf '%s\n' "${0##*/}" "$@" > "$AUDIT_LOG/args"
pwd -P > "$AUDIT_LOG/cwd"
if [[ -t 0 && -t 1 ]]; then
    printf '%s\n' "${!#}" > "$AUDIT_LOG/prompt"
    if [[ "${0##*/}" == codex ]]; then
        printf '%s' "$CODEX_HOME" > "$AUDIT_LOG/session-dir"
        grep -Fq 'trust_level = "untrusted"' "$CODEX_HOME/config.toml" || exit 1
    fi
else
    cat > "$AUDIT_LOG/prompt"
fi
if [[ -n ${AGENT_REVIEW_SNAPSHOT:-} ]]; then
    cp "$AGENT_REVIEW_SNAPSHOT"/{status,staged.diff,unstaged.diff} "$AUDIT_LOG/"
fi
echo diagnostic >&2
if grep -q '^Using only the caller' "$AUDIT_LOG/prompt"; then
    echo '["Task A","Task B","Task C"]'
else
    echo '# Audit'
fi
exit "${MOCK_STATUS:-0}"
STUB
chmod +x "$fixture/bin/codex"
ln -s codex "$fixture/bin/claude"
cat > "$fixture/bin/o3" <<'STUB'
#!/usr/bin/env bash
set -eu
[[ "$1" == agent && "$3" == 'two words' ]]
backend=$2
shift 3
exec "$AUDIT_LOG/bin/$backend" "$@"
STUB
chmod +x "$fixture/bin/o3"
mise() { HOME="$fixture" command mise "$@"; }
cd "$fixture/caller/nested"
mise tasks ls --no-header > "$fixture/tasks"
repo_root=$(git rev-parse --show-toplevel)

# Match neighboring argv entries. A value alone cannot tell --disable from --enable.
assert_pair() {
    awk -v flag="$1" -v value="$2" 'prev == flag && $0 == value { found=1 } { prev=$0 } END { exit !found }' "$fixture/args"
}

check_error() {
    local expected=$1 message=$2 status=0
    shift 2
    "$@" > report.md 2> diagnostic || status=$?
    [[ "$status" == "$expected" && ! -s report.md ]]
    grep -Fq -- "$message" diagnostic
}
mise run --skip-tools --no-deps agent:audit > report.md 2> diagnostic
grep -Fxq codex "$fixture/args"
grep -Fq "$(head -1 "$root/mise/prompts/harness-audit.md")" "$fixture/prompt"
for task in audit repo-audit; do
    name="agent:$task"
    prompt=harness-audit.md
    [[ "$task" == audit ]] || prompt=repository-audit.md
    grep -Fq "$name " "$fixture/tasks"
    for backend in codex claude; do
        mise run "$name" "$backend" > report.md 2> diagnostic
        printf '# Audit\n' | cmp - report.md
        grep -Fxq diagnostic diagnostic
        [[ "$(cat "$fixture/cwd")" == "$(pwd -P)" ]]
        grep -Fq "$(head -1 "$root/mise/prompts/$prompt")" "$fixture/prompt"
        evidence=$(sed -n 's/^Evidence directory: //p' "$fixture/prompt")
        for task_id in 1:A 2:B 3:C; do
            grep -Fq "\"plan\": \"Task ${task_id#*:}\"" "$evidence/probe-${task_id%:*}.json"
        done
        if [[ "$backend" == claude ]]; then
            assert_pair --tools 'Read,Glob,Grep'
            assert_pair --allowedTools 'Read,Glob,Grep'
            assert_pair --permission-mode dontAsk
            assert_pair --disallowedTools 'mcp__*'
            for flag in --restricted --bare --strict-mcp-config; do grep -Fxq -- "$flag" "$fixture/args"; done
            printf '%s\n' "$repo_root" "$evidence" > "$fixture/expected-dirs"
            if [[ "$task" == audit ]]; then
                printf '%s\n' "$CODEX_HOME" "$CLAUDE_CONFIG_DIR" "$fixture/.agents" "$XDG_CONFIG_HOME/opencode" >> "$fixture/expected-dirs"
            fi
            awk '$0 == "--add-dir" { getline; print }' "$fixture/args" | sort > "$fixture/actual-dirs"
            sort "$fixture/expected-dirs" | cmp - "$fixture/actual-dirs"
        else
            assert_pair --ask-for-approval never
            assert_pair --sandbox read-only
            for feature in hooks plugins apps; do assert_pair --disable "$feature"; done
            for flag in exec --ignore-user-config --ignore-rules; do grep -Fxq -- "$flag" "$fixture/args"; done
        fi
    done
    # Give mise and the mock launcher terminal file descriptors, as a shell would.
    for backend in codex claude; do
        HOME="$fixture" python3 - "$name" "$backend" <<'PYTTY'
import os
import pty
import subprocess
import sys

master, slave = pty.openpty()
try:
    subprocess.run(["mise", "run", sys.argv[1], sys.argv[2], "--via", "o3", "agent",
                    sys.argv[2], "two words"], stdin=slave, stdout=slave, check=True, timeout=15)
finally:
    os.close(slave)
    os.close(master)
PYTTY
        grep -Fq "$(head -1 "$root/mise/prompts/$prompt")" "$fixture/prompt"
        evidence=$(sed -n 's/^Evidence directory: //p' "$fixture/prompt")
        for task_id in 1:A 2:B 3:C; do
            grep -Fq "\"plan\": \"Task ${task_id#*:}\"" "$evidence/probe-${task_id%:*}.json"
        done
        if grep -Eq '^(exec|--print|--ephemeral|--no-session-persistence)$' "$fixture/args"; then exit 1; fi
        if [[ "$backend" == codex ]]; then
            [[ ! -e "$(cat "$fixture/session-dir")" ]]
            grep -Fxq read-only "$fixture/args"
        else
            grep -Fxq -- --restricted "$fixture/args"
        fi
    done
done
# The restricted Claude backend needs both Git layers even when called below root.
printf 'staged value\n' > ../tracked
git add ../tracked
printf 'working value\n' > ../tracked
touch '../new source'
for backend in codex claude; do
    mise run agent:code-review "$backend" > report.md 2> diagnostic
    grep -Fxq '+staged value' "$fixture/staged.diff"
    grep -Fxq '+working value' "$fixture/unstaged.diff"
    grep -Fq 'new source' "$fixture/status"
    grep -Fxq 'name: code-review' "$fixture/prompt"
    if [[ "$backend" == claude ]]; then
        assert_pair --add-dir "$repo_root"
        assert_pair --tools 'Read,Glob,Grep'
    fi
done
export AGENT_AUDIT_TASKS="$evidence/tasks.json"
mise run agent:audit codex > /dev/null
cp "$fixture/args" "$fixture/direct-args"
mise run agent:audit codex --via o3 agent codex 'two words' > report.md 2> diagnostic
cmp "$fixture/direct-args" "$fixture/args"
printf '# Audit\n' | cmp - report.md
grep -Fxq diagnostic diagnostic

check_error 2 'codex|claude' mise run agent:audit unknown
check_error 2 'codex|claude' mise run agent:audit codex extra
check_error 2 'codex|claude' mise run agent:audit codex --via
check_error 127 'absent-audit-launcher' mise run agent:audit codex --via absent-audit-launcher
check_error 127 'executable not found' env PATH=/usr/bin:/bin "$MISE_CONFIG_DIR/tasks/agent/audit" claude
status=0
MOCK_STATUS=23 mise run agent:audit claude > report.md 2> diagnostic || status=$?
[[ "$status" == 23 ]]
MOCK_INCOMPLETE_TASK='Task B' mise run agent:audit codex > report.md 2> diagnostic
partial=$(sed -n 's/^Evidence directory: //p' "$fixture/prompt")
grep -q '"plan": ""' "$partial/probe-2.json"
grep -q '"plan": "Task C"' "$partial/probe-3.json"
check_error 1 'cannot disable' env MOCK_SERVERS='[{"enabled":true,"name":"still-active"}]' "$fixture/global/tasks/agent/audit"
echo '["Only one"]' > "$fixture/invalid.json"
check_error 1 '3–5' env AGENT_AUDIT_TASKS="$fixture/invalid.json" "$fixture/global/tasks/agent/audit"
unlink "$fixture/global/prompts"
check_error 1 harness-audit.md mise run agent:audit
check_error 1 repository-audit.md mise run agent:repo-audit
echo 'PASS: both global audits dispatch the correct prompt and preserve cwd, output and exit status'
