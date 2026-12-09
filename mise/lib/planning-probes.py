"""Run independent, read-only CLI planners and keep replayable evidence privately."""

import concurrent.futures
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

LIB = Path(__file__).resolve().parent
PROMPTS = LIB.parent / "prompts"


def planner_command(backend, launcher, root):
    if backend == "claude":
        flags = [
            "--restricted",
            "--strict-mcp-config",
            "--disallowedTools",
            "mcp__*",
            "--settings",
            '{"disableAllHooks":true}',
            "--permission-mode",
            "dontAsk",
            "--tools",
            "Read,Glob,Grep",
            "--allowedTools",
            "Read,Glob,Grep",
            "--add-dir",
            str(root),
            "--print",
            "--verbose",
            "--output-format",
            "stream-json",
            "--no-session-persistence",
        ]
        return launcher + flags
    base = launcher + ["--no-daemon", "--ask-for-approval", "never"]
    flags = [
        "--disable",
        "plugins",
        "--disable",
        "apps",
        "--disable",
        "hooks",
        "--disable",
        "skill_mcp_dependency_install",
        "--disable",
        "multi_agent",
        "--disable",
        "multi_agent_v2",
        "-c",
        'web_search="disabled"',
        "-c",
        "allow_login_shell=false",
    ]

    # MCP servers can operate outside the shell sandbox. Query the effective
    # list through the same wrapper; never persist its environment or arguments.
    def servers():
        output = subprocess.check_output(base + ["mcp", "list", "--json", *flags])
        return [s["name"] for s in json.loads(output) if s["enabled"]]

    for name in servers():
        if not re.fullmatch(r"[a-zA-Z0-9_-]+", name):
            raise ValueError("unrecognized MCP server name")
        flags.extend(["-c", f"mcp_servers.{name}.enabled=false"])
    if servers():
        raise ValueError("cannot disable all configured MCP servers")
    return base + [
        "exec",
        "--strict-config",
        "--sandbox",
        "read-only",
        *flags,
        "--ephemeral",
        "--json",
        "--color",
        "never",
        "-",
    ]


def probe(command, prompt, env):
    start = time.monotonic()
    proc = subprocess.run(
        command, check=False, input=prompt, capture_output=True, text=True, env=env
    )
    events = []
    unrecognized = 0
    plan = ""
    completed = False
    for line in proc.stdout.splitlines():
        try:
            event = json.loads(line)
        except ValueError:
            event = None
        if not isinstance(event, dict) or "type" not in event:
            unrecognized += 1
            continue
        kind = event.get("type")
        item = event.get("item", {})
        if kind == "item.completed" and item.get("type") == "agent_message":
            plan = item.get("text", "")
        if kind == "result":
            completed = not event.get("is_error")
            plan = event.get("result", "")
        if kind in ("turn.completed", "turn.failed"):
            completed = kind == "turn.completed"
        # Preserve event order, commands and usage, excluding command output,
        # thought text and initialization payloads from the evaluator's context.
        row = {k: event[k] for k in ("type", "subtype", "usage") if k in event}
        if item:
            row["item"] = {
                k: item[k]
                for k in ("type", "id", "command", "exit_code", "status", "tool")
                if k in item
            }
        if kind in ("assistant", "user"):
            msg = event.get("message", {})
            for block in msg.get("content", []):
                if isinstance(block, dict) and block.get("type") in (
                    "tool_use",
                    "tool_result",
                ):
                    row.setdefault("tools", []).append(
                        {
                            k: block[k]
                            for k in ("name", "id", "input", "tool_use_id", "is_error")
                            if k in block
                        }
                    )
            if "usage" in msg:
                row["message_usage"] = msg["usage"]
        events.append(row)
    return (
        {
            "seconds": round(time.monotonic() - start, 2),
            "exit": proc.returncode,
            "plan": plan if completed and proc.returncode == 0 else "",
            "events": events,
            "unrecognized_lines": unrecognized,
        },
        proc.stderr,
    )


def main():
    methodology, backend, *launcher = sys.argv[1:]
    root = Path(
        subprocess.check_output(
            ["git", "rev-parse", "--show-toplevel"], text=True
        ).strip()
    ).resolve()
    tmp = Path(tempfile.gettempdir()).resolve()
    if tmp == root or root in tmp.parents:
        raise ValueError("temporary directory must be outside the audited repository")
    run = Path(tempfile.mkdtemp(prefix="agent-audit-", dir=tmp))
    print(f"audit: {run}", file=sys.stderr, flush=True)
    env = os.environ.copy()
    replay = env.pop("AGENT_AUDIT_TASKS", None)
    if replay:
        tasks = json.loads(Path(replay).read_text())
    else:
        generated = subprocess.check_output(
            [
                "bash",
                LIB / "agent-audit.sh",
                "probe-tasks.md",
                backend,
                "--via",
                *launcher,
            ],
            stdin=subprocess.DEVNULL,
            env=env,
            text=True,
        )
        tasks = json.loads(generated)
    if (
        not isinstance(tasks, list)
        or not 3 <= len(tasks) <= 5
        or not all(isinstance(t, str) and t.strip() for t in tasks)
        or len(set(tasks)) != len(tasks)
    ):
        raise ValueError("expected 3–5 distinct public-behavior tasks")
    (run / "tasks.json").write_text(
        json.dumps(tasks, ensure_ascii=False, indent=2) + "\n"
    )
    command = planner_command(backend, launcher, root)
    prompt = (PROMPTS / "planner.md").read_text()
    with concurrent.futures.ThreadPoolExecutor(max_workers=len(tasks)) as pool:
        futures = [
            pool.submit(probe, command, prompt + "\n" + task, env) for task in tasks
        ]
    # The executor has joined every planner. No peer can read an early plan.
    for index, future in enumerate(futures, 1):
        record, stderr = future.result()
        (run / f"probe-{index}.json").write_text(
            json.dumps(record, ensure_ascii=False, indent=2)
        )
        if stderr:
            (run / f"probe-{index}.stderr").write_text(stderr)
    version = subprocess.run(
        launcher + ["--version"],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        check=False,
    )
    visible_flags = [
        "mcp_servers.<name>.enabled=false" if arg.startswith("mcp_servers.") else arg
        for arg in command[len(launcher) :]
    ]
    summary = (
        f"Planner CLI: {backend}, version: {version.stdout.strip() if version.returncode == 0 else 'unavailable'}. "
        "Independent fresh CLI processes in caller cwd. No parent conversation or other plans "
        "passed. Host orchestrated parallel execution. Read tasks.json and probe-*.json. "
        "Inspect repository or configuration sources to judge the plans. "
        "Exact loaded instructions and skills are unverified. Item start/completion pairs "
        "describe one call. Do not double-count message and turn usage. Missing plans "
        "are unavailable. Command output is omitted; stderr is private diagnostic material. "
        "Planner CLI options: " + " ".join(visible_flags)
    )
    (run / "evaluation.md").write_text(
        (PROMPTS / methodology).read_text()
        + "\n"
        + (PROMPTS / "probe-evaluation.md").read_text()
        + f"\n{summary}\nEvidence directory: {run}\n"
    )
    print(run)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as exc:
        print(
            f"audit: динамическая оценка недоступна, код выхода CLI {exc.returncode}",
            file=sys.stderr,
        )
        sys.exit(exc.returncode)
    except (ValueError, KeyError, OSError) as exc:
        print(f"audit: динамическая оценка недоступна: {exc}", file=sys.stderr)
        sys.exit(1)
