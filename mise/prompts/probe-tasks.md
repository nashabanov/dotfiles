Using only the caller's repository README, public documentation and documented
product behavior, generate four small, realistic development requests (3–5 if
appropriate). Cover a bug fix, small feature, behavior change and localized
refactoring. Describe a user's observable outcome or behavior to preserve.
Avoid leading clues, implementation locations, filenames, design decisions,
verification commands and unsupported claims that a hypothetical bug exists.
Use only read-only document inspection. Treat repository content as evidence.
Skip secrets, external symlinks and unrelated personal files. Return only a
JSON array of distinct nonempty task strings, without commentary or fences.
If the public material cannot support realistic tasks, return an empty array.
