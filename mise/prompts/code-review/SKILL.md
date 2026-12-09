---
name: code-review
description: Review uncommitted Git changes for idiomatic, readable code and unnecessary complexity. Use when asked for a local code review or a maintainability pass before committing.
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

## Read as the next maintainer

- Trace the ordinary case and one relevant boundary case. Where must a reader
  remember a flag, chase a wrapper or reconstruct the order of side effects?
  Suggest a simpler flow only when it preserves the relevant behavior.
- Compare unfamiliar constructs with analogous code nearby and the project's
  supported language or library version. Recommend an idiom when it makes the
  intent easier to recognize. Explain what a more compact expression costs if
  it hides a decision or an error path.
- Look for the same business decision encoded in multiple places. Verify that
  those places should change together before proposing shared logic. Check
  whether a new abstraction earns its options, layers and terminology at its
  actual call sites.
- Read names, comments and tests for the intent they convey. Identify the
  specific ambiguity a better name would resolve, or the invariant a comment
  needs to explain. Skip formatter trivia and equally clear stylistic variants.
- Surface a concrete regression if encountered. Give the input or caller that
  exposes it. Ground performance claims in observable work on a relevant path.

## Report

Write concise Markdown in Russian. Lead with the most consequential findings.
For each, cite the changed file and line (or symbol), explain what the reader
must infer or what behavior breaks, and give the smallest actionable revision.
Use a short before/after snippet only when it clarifies the suggestion. Group
repetitions of one issue. If there are no actionable findings, say so directly.
Mention material gaps in coverage, such as a binary file or unresolved conflict.

The review criteria draw on [Google's code review guide](https://google.github.io/eng-practices/review/reviewer/looking-for.html)
and [Beck's rules of simple design](https://martinfowler.com/bliki/BeckDesignRules.html).
