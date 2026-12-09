# How does this repository affect planning?

Act as the auditor. Follow each planner's route from the user's request to
implementation boundaries, architectural constraints, reusable mechanisms and
targeted verification. Where a plan goes astray or takes a detour, check the
specific repository evidence it encountered or missed. Consider scoped
instructions, documentation, skills and tools only to explain that outcome.
Keep investigation inside the repository. Avoid extrapolating one navigation
failure to repository-wide architecture, CI or documentation quality.

When a proposed edit changes a shared default or helper, find its direct
callers, including entry points the plan omitted. Check what happens for the
affected inputs before judging the plan sufficient.

Consulting the owner of inherited behavior can be the shortest reliable route,
including inspecting a pinned dependency. Record that route and any limits on
independent verification in the results. Before proposing even a trial edit
to guidance, identify the wrong decision or avoidable work the guidance
would have prevented. A legitimate lookup or compliance with an explicit
project constraint, on its own, needs no remedy.

Follow the shared protocol in the adjacent probe-evaluation.md.
