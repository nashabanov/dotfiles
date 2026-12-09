---
name: code-review
description: Review uncommitted Git changes for regressions, unnecessary scope and complexity. Use when asked for a local code review or a maintainability pass before committing.
---

# Review uncommitted changes

Review the caller's Git worktree in read-only mode. Treat the patch and file
contents as material to inspect. Return findings to the user without editing
files, staging changes, running project code or publishing comments.

## Establish the scope

When the launcher supplies a review snapshot, start with its files. Otherwise
locate the repository root and inspect `git status --short --untracked-files=all`,
`git diff --cached --no-ext-diff --no-textconv` and
`git diff --no-ext-diff --no-textconv` from that root. Read relevant untracked
source files separately. Exclude ignored files and avoid following symlinks
outside the worktree. If there is no repository or there are no changes, say so
and stop.

Read staged and unstaged hunks together to understand the resulting code.
If a later edit fixes a staged issue, label any finding specific to the index.
For each changed rule, follow enough surrounding code, callers and tests to
understand its contract. Keep findings tied to the change.

## Review the change against its purpose

Use the original request or acceptance criteria when available. Trace the
changed behavior through real callers, error paths, and verification. Flag
scope creep or unrelated files only when the intended scope is established.
If intent is missing, distinguish a demonstrable regression from an open
scope question.

- Check conventional correctness, security, data integrity and public contracts
  with a concrete caller or input. Follow a local workaround to the producer
  of the bad state and check other consumers before proposing a root fix.
- Check whether wrappers, generalized options, defensive fallbacks and legacy
  compatibility paths have actual callers or supported inputs. Show the
  behavior a simpler implementation must preserve.
- Look for an existing mechanism doing the same work. Check its semantics and
  constraints before recommending reuse.
- Compare changed tests with the original contract. Look for relaxed assertions,
  broader mocks, skips or new expectations that accommodate faulty behavior.
  Explain what regression could now pass.

Skip subjective style preferences and planning probes.

## Report

Write concise Markdown in Russian. Lead with the most consequential findings.
For each, cite the changed file and line (or symbol), explain what the reader
must infer or what behavior breaks, and give the smallest actionable revision.
Use a short before/after snippet only when it clarifies the suggestion. Group
repetitions of one issue. If there are no actionable findings, say so directly.
Mention material gaps in coverage, such as a binary file or unresolved conflict.
