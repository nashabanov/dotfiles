#!/usr/bin/env bash
set -euo pipefail

prompt_name=$1
shift
backend=${1-codex}
if [[ "$backend" != codex && "$backend" != claude ]] ||
    [[ $# -gt 1 && ( $2 != --via || $# -lt 3 || -z ${3-} ) ]]; then
    printf 'Usage: mise run %s [codex|claude [--via command [arg ...]]]\n' "${MISE_TASK_NAME:-agent:audit}" >&2
    exit 2
fi
launcher=("$backend")
if [[ $# -gt 1 ]]; then
    shift 2
    launcher=("$@")
fi

lib_dir=$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
prompt="$lib_dir/../prompts/$prompt_name"
if [[ "$prompt_name" == code-review/SKILL.md ]]; then
    prompt="$AGENT_REVIEW_SNAPSHOT/prompt"
fi
if [[ ! -f "$prompt" || ! -r "$prompt" || ! -s "$prompt" ]]; then
    printf 'audit: missing, unreadable or empty prompt: %s\n' "$prompt" >&2
    exit 1
fi
if ! type -P -- "${launcher[0]}" >/dev/null; then
    printf 'audit: %s executable not found on PATH\n' "${launcher[0]}" >&2
    exit 127
fi

cd -- "${MISE_ORIGINAL_CWD:-$PWD}"
export MISE_AUTO_INSTALL=false
evidence=
case "$prompt_name" in
    harness-audit.md|repository-audit.md)
        evidence=$(python3 -I "$lib_dir/planning-probes.py" "$prompt_name" "$backend" "${launcher[@]}")
        prompt="$evidence/evaluation.md"
        ;;
esac
interactive=false
if [[ -t 0 && -t 1 ]]; then interactive=true; fi

case "$backend" in
    codex)
        flags=(--strict-config --sandbox read-only
            --disable hooks --disable plugins --disable apps --enable skip_host_skill_discovery
            --disable shell_snapshot --disable skill_mcp_dependency_install
            --disable multi_agent --disable multi_agent_v2
            -c 'shell_environment_policy.inherit="core"' -c project_doc_max_bytes=0
            -c allow_login_shell=false -c 'web_search="disabled"')
        launcher+=(--no-daemon --ask-for-approval never)
        if [[ "$interactive" == false ]]; then
            exec "${launcher[@]}" exec "${flags[@]}" --ignore-user-config --ignore-rules \
                --ephemeral --skip-git-repo-check --color never - < "$prompt"
        fi

        # The TUI lacks exec's --ignore-user-config, --ignore-rules and --ephemeral.
        session_dir=$(mktemp -d)
        trap 'rm -rf -- "$session_dir"' EXIT
        config_dir=${CODEX_HOME:-$HOME/.codex}
        if [[ -f "$config_dir/auth.json" ]]; then
            ln -s "$config_dir/auth.json" "$session_dir/auth.json"
        fi
        repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || repo_root=$(pwd -P)
        python3 -I - "$repo_root" "$(pwd -P)" "$config_dir" > "$session_dir/config.toml" <<'PYCONFIG'
import json
import sys

def quote(value):
    return json.dumps(value, ensure_ascii=False)

for path in dict.fromkeys(sys.argv[1:3]):
    print(f'[projects.{quote(path)}]\ntrust_level = "untrusted"')
# Shell inspection should see the ordinary audit target.
print(f'[shell_environment_policy.set]\nCODEX_HOME = {quote(sys.argv[3])}')
PYCONFIG
        CODEX_HOME="$session_dir" "${launcher[@]}" "${flags[@]}" -- "$(< "$prompt")"
        ;;
    claude)
        # Restricted file tools need explicit roots when invoked below the repo
        # root or when inspecting global agent configuration.
        set --
        [[ -z "$evidence" ]] || set -- "$@" --add-dir "$evidence"
        repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || repo_root=""
        if [[ -n "$repo_root" && "$repo_root" != "$PWD" ]]; then
            set -- "$@" --add-dir "$repo_root"
        fi
        if [[ "$prompt_name" == code-review/SKILL.md ]]; then
            set -- "$@" --add-dir "$AGENT_REVIEW_SNAPSHOT"
        fi
        if [[ "$prompt_name" == harness-audit.md ]]; then
            for dir in "${CODEX_HOME:-$HOME/.codex}" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}" \
                "$HOME/.agents" "${XDG_CONFIG_HOME:-$HOME/.config}/opencode"; do
                [[ ! -d "$dir" ]] || set -- "$@" --add-dir "$dir"
            done
        fi
        launcher+=(--restricted --bare --disable-slash-commands
            --setting-sources '' --settings '{"disableAllHooks":true}' --strict-mcp-config --disallowedTools 'mcp__*'
            --permission-mode dontAsk --tools 'Read,Glob,Grep' --allowedTools 'Read,Glob,Grep' "$@")
        if [[ "$interactive" == true ]]; then
            export CLAUDE_CODE_SKIP_PROMPT_HISTORY=1
            exec "${launcher[@]}" -- "$(< "$prompt")"
        fi
        exec "${launcher[@]}" --print --output-format text --no-session-persistence < "$prompt"
        ;;
esac
