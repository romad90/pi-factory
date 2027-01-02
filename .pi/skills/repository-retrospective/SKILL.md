---
name: repository-retrospective
description: >
  Performs a deep engineering retrospective of a recently created or
  significantly modified repository. Reconstructs original intent,
  compares architecture with implementation, identifies drift and
  unnecessary complexity, challenges design decisions, and produces
  KEEP / FIX NOW / SIMPLIFY / LATER / DELETE recommendations. Can also
  critique a single subsystem (read-only, multi-lens) when the user names one.
---

Perform a deep self-reflection of this repository.

This repository was created recently. The goal is not simply to review
the code for bugs, but to step back and assess whether what we built is
coherent, maintainable, operationally safe, and aligned with its intended
purpose.

Start by understanding the repository before proposing or making changes.

## 0. Choose the scope

- **Repository scope** (default): review the whole repository. Run all sections.
- **Subsystem scope**: the user names one subsystem, feature, or flow. Review
  only that area and the boundaries it touches.

In subsystem scope:

- State the scope in one line before you start. Do not ask.
- Run sections 1 to 5, 10 to 12, and 14. Run sections 6 to 9 only for the
  parts the subsystem touches.
- Skip section 13 and section 15. Do not modify README.md.
- Use the multi-lens review below for a subsystem that spans several files.

### Multi-lens review (subsystem scope)

Read the subsystem first. Then start 2 to 3 read-only `factory-review-axis`
subagents, one call each, all in the same turn:
`subagent({ agent: "factory-review-axis", task: "<lens, explanation, file paths>", options: { context: "fresh" } })`.
It is the only agent the factory's guard lets you start this way. If a call
fails, go through that lens yourself and say so. Give each one lens:

- **Boundaries**: coupling, ownership, dependency direction, drift from intent.
- **Failure modes**: error handling, partial failure, retries, security, safe re-execution.
- **Complexity**: unnecessary abstractions, duplication, dead code, simpler alternatives.

Give each subagent your explanation of the subsystem and its file paths. Tell
it to read the real code and return findings with `path:line` evidence,
labelled fact or assumption. Do not let subagents edit files.

Then act as a pragmatic lead, not an aggregator:

- Open the cited code for any finding you plan to keep.
- Drop findings that are wrong, lack evidence, or are style preference.
- Merge duplicate findings.
- Map the result to the section 12 dispositions: Act on = FIX NOW, Consider = SIMPLIFY or LATER, Noted = LATER, Dismissed = not reported.

## 1. Reconstruct the intent

Determine:

- What problem is this repository trying to solve?
- What architecture and design principles appear to have been intended?
- What are the main components and their responsibilities?
- What conventions and engineering rules does the repository establish?
- What operational model appears to have been intended?

Identify evidence from:

- README.md
- AGENTS.md
- architecture documentation
- ADRs and design decisions
- source code
- configuration
- tests
- CI/CD definitions
- operational scripts and tooling

Do not assume that the documentation is correct or current.
Compare documented intent with the actual implementation.

## 2. Compare intent with implementation

Assess whether the current implementation reflects the intended architecture.

Determine:

- Where has the implementation drifted?
- Are responsibilities located in the correct modules?
- Are boundaries clear and consistently applied?
- Are abstractions justified?
- Did we introduce unnecessary complexity?
- Are some areas too coupled or under-structured?
- Has implementation convenience overridden the intended design?
- Does the documentation still represent reality?

For every important discrepancy, clearly distinguish:

- Expected
- Actual
- Evidence
- Impact
- Recommendation

## 3. Challenge our decisions

For each significant design decision, ask:

- Why was this probably implemented this way?
- Is that reason still valid?
- What requirement does it satisfy?
- Is the complexity proportional to that requirement?
- What would we do differently if we started the repository today?
- Is there a simpler solution?
- Are we solving an actual requirement or anticipating a hypothetical future need?
- What happens if we remove or simplify this decision?
- What is the cost of leaving it unchanged?

Apply the following order of preference:

1. Remove
2. Simplify
3. Reuse
4. Add

Prefer removing unnecessary concepts over introducing new abstractions.

## 4. Look for engineering smells

Inspect specifically for:

- duplicated logic
- unnecessary abstractions
- premature generalization
- over-engineering
- hidden coupling
- circular dependencies
- inconsistent patterns
- unclear ownership between modules
- unclear or misleading naming
- large or mixed responsibilities
- configuration scattered across the repository
- duplicated configuration
- hardcoded assumptions
- missing input validation
- weak or inconsistent error handling
- defensive code hiding deeper design problems
- weak observability
- insecure defaults
- unsafe secrets handling
- credentials or tokens exposed through logs
- dependency problems
- unused dependencies
- dead or obsolete code
- missing tests
- low-value tests
- tests coupled to implementation details
- documentation and code drift
- CI/CD inconsistencies
- developer experience friction

Also identify areas that are under-designed rather than over-designed.

Do not assume that every problem requires a new abstraction.

## 5. Evaluate repository structure

Assess whether the current directory and module structure will remain
understandable as the project grows.

Pay particular attention to:

- separation of concerns
- module responsibilities
- dependency direction
- boundaries between domain, application, infrastructure, and integration code
- configuration management
- reusable versus project-specific components
- extension points
- test organization
- operational tooling
- scripts
- documentation placement
- discoverability for a new developer

Ask:

Could a new engineer understand, run, test, troubleshoot, and safely modify
this repository without relying on tribal knowledge?

## 6. Evaluate production readiness

Think beyond "does it work?"

Examine:

- known and likely failure modes
- retries
- timeouts
- rate limiting
- throttling
- idempotency
- partial failures
- transaction boundaries
- safe re-execution
- batch controls
- processing limits
- dry-run or safe-execution mechanisms
- rollback and recovery
- graceful degradation
- dependency failures
- configuration validation
- secrets management
- structured logging
- metrics
- tracing
- correlation or execution identifiers
- auditability
- security-relevant events
- operational troubleshooting

Identify anything that could cause uncontrolled production impact.

For every production risk, explain:

- Trigger
- Impact
- Existing protection
- Missing protection
- Recommended guardrail

## 7. Evaluate security

Inspect for:

- secrets committed to the repository
- credentials exposed through logs
- tokens or sensitive headers
- unsafe TLS configuration
- disabled certificate verification
- excessive permissions
- insecure defaults
- insufficient input validation
- missing authorization boundaries
- unsafe external calls
- command or query injection risks
- sensitive data leakage
- dependency vulnerabilities
- unnecessary exposure of internal implementation details

Do not reproduce discovered secrets in the report.

Redact all sensitive values while preserving enough context to explain the risk.

## 8. Evaluate testing

Determine:

- whether tests validate business behavior rather than implementation details
- whether important failure paths are covered
- whether bug fixes have non-regression coverage
- whether mocks are excessive
- whether integration boundaries are tested
- whether tests are deterministic
- whether tests duplicate implementation logic
- whether expected values originate from requirements or contracts
- whether tests are appropriately separated into unit, integration, and end-to-end scopes
- whether the CI pipeline executes the relevant tests

Identify tests that provide little value compared with their maintenance cost.

Do not recommend increasing coverage as an objective by itself.
Recommend tests based on concrete risk and behavior.

## 9. Evaluate CI/CD and developer experience

Assess:

- build reproducibility
- dependency management
- test stages
- linting and static analysis
- security checks
- artifact management
- caching
- release and versioning
- deployment controls
- environment consistency
- duplicated pipeline logic
- unnecessary pipeline complexity
- local versus CI behavior
- developer feedback time
- onboarding requirements
- troubleshooting experience

Determine whether the pipeline reinforces the repository's engineering rules
or merely executes commands.

## 10. Identify what should not change

Do not assume that refactoring is automatically an improvement.

Explicitly identify:

- decisions that are already sound
- abstractions that are justified
- areas that should remain simple
- technical choices that fit the actual requirements
- components that are clear and appropriately scoped
- patterns that should remain consistent
- complexity that is justified by operational or business constraints

Challenge every recommendation before including it.

Ask:

- Does this change solve a demonstrated problem?
- Is the expected benefit greater than the migration cost?
- Could the change create additional complexity?
- What happens if we do nothing?
- Is this recommendation based on evidence or preference?

## 11. Identify simplification opportunities

Actively look for components that can be removed, merged, or reduced.

For every abstraction, helper, framework, configuration layer, dependency,
script, and process, ask:

"What breaks if we remove this?"

Prefer:

- less code
- fewer abstractions
- fewer dependencies
- fewer configuration layers
- fewer concepts
- clearer ownership
- explicit behavior

Do not sacrifice correctness, production safety, observability, security,
or maintainability solely to reduce the amount of code.

## 12. Produce a prioritized reflection

Classify findings using both a priority and a disposition.

### Priority

- P0: correctness, security, data integrity, or production risk
- P1: architectural, reliability, or serious maintainability concern
- P2: developer experience or meaningful simplification
- P3: optional future improvement

### Disposition

- KEEP
- FIX NOW
- SIMPLIFY
- LATER
- DELETE

For every significant finding provide:

- Title
- Observation
- Evidence, including file path and code location
- Fact or assumption
- Why it matters
- Recommended change
- Expected benefit
- Risk or trade-off
- Consequence of doing nothing
- Priority
- Disposition

Avoid generic software-engineering advice.

Every finding must be grounded in concrete repository evidence.

## 13. Provide an "If we rebuilt it today" assessment

Describe the architecture you would choose after learning from the current
implementation.

Explain:

- What would remain unchanged?
- What would be removed?
- What would be simplified?
- Which boundaries would be different?
- Which abstractions would no longer be introduced?
- Which operational guardrails would be present from the start?
- Which aspects of the current repository should be reused?

Do not propose a completely different architecture merely for elegance.

Prefer incremental simplification and reuse what already works.

Clearly distinguish between:

- an ideal greenfield architecture
- a realistic incremental evolution of the current repository

The actionable recommendation should prioritize the realistic incremental path.

## 14. Produce the actionable plan

Finish the retrospective with the following sections.

### KEEP

What is already good and should remain unchanged.

### FIX NOW

Concrete correctness, security, reliability, or production problems worth
addressing immediately.

### SIMPLIFY

Things that can be removed, merged, clarified, or made easier.

### LATER

Improvements that are valid but are not currently justified by their cost,
risk, or complexity.

### DELETE

Code, configuration, abstractions, dependencies, tests, or documentation
that no longer provide sufficient value.

### TOP 5 ACTIONS

List the five highest-value actions in execution order.

For each action include:

- Scope
- Expected outcome
- Dependencies
- Main risk
- Verification method

## 15. Update README.md

Repository scope only. Skip this section in subsystem scope.

Only after completing the retrospective, update README.md so that it accurately
represents the repository as it currently exists.

The README update must be based on verified repository evidence.

Update or add, when relevant:

- repository purpose
- scope and non-goals
- architecture overview
- main components and responsibilities
- prerequisites
- installation and setup
- configuration
- local execution
- testing
- CI/CD behavior
- deployment or runtime model
- operational guardrails
- observability and troubleshooting
- security and secrets handling
- known limitations
- contribution guidance
- links to detailed documentation

README.md must:

- describe the current implementation, not an unimplemented target architecture
- avoid speculative claims
- avoid duplicating detailed documentation unnecessarily
- clearly identify known limitations
- remain concise and useful for onboarding
- preserve accurate and valuable existing content
- remove or correct obsolete information

Do not modify application code, tests, configuration, CI/CD, or any other file.

README.md is the only file that may be modified.

After updating it, provide a short summary containing:

- sections added
- sections corrected
- obsolete information removed
- assumptions intentionally excluded
- remaining documentation gaps

## Important constraints

- During the retrospective phase, do not modify the repository.
- In subsystem scope, do not modify any file.
- After completing the retrospective, only README.md may be updated.
- Do not generate implementation code unless needed to illustrate a recommendation.
- Base conclusions on evidence from the repository.
- Reference concrete files and code locations.
- Do not invent requirements.
- Distinguish facts from assumptions.
- Distinguish defects from preferences.
- Prefer simplicity over architectural sophistication.
- Challenge your own recommendations.
- Avoid generic software-engineering advice.
- Do not expand the scope beyond the repository.
- Do not expose secrets or sensitive values.
- Do not introduce documentation for features that do not currently exist.
- Do not present inferred intent as confirmed intent.
- Preserve useful existing README.md content.

## Objective

The objective is not to make the repository "more enterprise."

The objective is to determine whether we built the right thing in the simplest
robust way, identify what we learned during the first days of implementation,
and ensure README.md accurately communicates the resulting engineering reality.
