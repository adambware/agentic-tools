---
name: pr
description: Review the testing of a pull request — grade the tests that are present, flag testability changes that are strongly worth making, and suggest the highest-value tests still missing for the touched code. Use this skill whenever the user asks to review a PR's tests, says "are the tests on this PR any good", "did I test this enough", "what tests am I missing here", "review my diff for test coverage", asks for a test-focused code review, or pastes/points at a diff or branch and wants the testing assessed. Scope is strictly the PR's changed code plus tests directly exercising it — not the whole repository. Do NOT use this to plan tests for untested legacy code from scratch — that is the test-review:plan skill. This skill produces a review report; it does not write the tests.
---

# PR Test Review

## Intent

Given the scope of a pull request, produce a **test-focused review**: grade the tests that exist, name the testability changes worth making, and suggest the missing tests that would add the most value — ranked, not exhaustive.

**Core mission**: Answer three questions for the reviewer, scoped to *this diff only*:
1. Are the tests that are here **good**?
2. Is anything in the changed code **hard to test in a way that should be fixed now**?
3. What **few additional tests** would most reduce risk?

This is a review, not a rewrite. The output is a report a human reads alongside the diff. It does not write test code.

## Guiding principles

1. **Match expectations to change type.** New behavior must be tested. A behavior change must have its tests updated to match. A pure refactor should *not* need new tests — but it does need existing tests around it to be the kind that survive a refactor. Judge each changed file by what its change type actually demands.
2. **Grade behavior-coverage, not line-coverage.** A diff can be 100% line-covered and untested in any meaningful sense. Ask whether a planted bug in the new code would be caught.
3. **Be proportionate and ranked.** Do not list every conceivable missing test. Surface the few highest-value gaps and say so. A 40-item wishlist gets ignored; three sharp suggestions get acted on.
4. **Testability findings are design feedback.** "This needed eight mocks to test" is a finding about the code's responsibilities, not a complaint about the test. Frame it that way, and only escalate the ones genuinely worth fixing before merge.
5. **Severity must be honest.** Distinguish what should block merge from what is a nit. Over-flagging trains the author to ignore the review.
6. **Stay in scope.** Review the diff and the tests that exercise the diff. Pre-existing debt outside the PR is out of scope — note it in one line at most, do not audit it.

## Inputs

1. **The PR** — accept any of: a unified diff, a branch name to diff against base, a PR number/URL (use `gh` if available), or an explicit list of changed files. If none is obvious, ask.
2. **Base ref** — what to diff against — the PR's own base branch, which is not always `main` (`gh pr view <n> --json baseRefName,baseRefOid`). With no PR, use the branch the work was cut from; fall back to the repo's default branch and say so in the report.
3. **Stack** — language(s) and test framework; inferred from the repo if not given.
4. **Intent of the PR** — if a description/ticket exists, read it: it reveals whether a change is meant as new behavior, a fix, or a refactor, which the diff alone can be ambiguous about.

## Outputs

A single review report (markdown, structured like a thorough PR review comment), following the template at the end of this file:

1. **Verdict** — one of the four verdicts below, with a one-line justification:

| Verdict | Trigger |
|---------|---------|
| Tests look solid | Full review; no Blockers and no Concerns (Nits are fine) |
| Approve with minor suggestions | No Blockers; every Concern can wait until after merge |
| Approve with test work needed | No Blockers; at least one Concern should be addressed before merge |
| Testing needs work before merge | Any Blocker |

   This table is the only rule for the verdict. A partial review (see Phase 1) can never be *Tests look solid*.

2. **Change Inventory** — each changed unit, classified by change type, with its test status.
3. **Run Evidence** — what was executed, and the outcome for each bug fix, or *Not run* and why.
4. **Graded Findings** — assessment of the tests present, each with a severity (Blocker / Concern / Nit).
5. **Testability Recommendations** — strongly-suggested design changes for testability, with rationale.
6. **High-Value Missing Tests** — ranked suggestions for the touched code, each with what it would catch.
7. **Out of Scope (noted, not actioned)** — at most a couple of lines on pre-existing issues spotted in passing.

---

## Workflow

Six phases, in order.

### Phase 1 — Establish scope & classify

Obtain the diff. For every changed unit (function, method, class, component), classify the **change type** — this sets the bar for everything after. If one unit mixes types, give each its own row:

- **New behavior** — new code path a consumer can observe. *Must* have tests in the PR.
- **Behavior change** — existing behavior altered. Existing tests *must* be updated to match the new behavior; an unchanged test passing against changed behavior is suspicious (either the behavior wasn't really tested, or the test is too loose).
- **Bug fix** — a defect corrected. *Must* ship with a regression test that fails on the old code and passes on the new.
- **Pure refactor** — structure changed, behavior identical. Needs *no new tests*, but the surrounding tests should be behavior-level (so they stayed green for the right reason). If they had to change, the change is itself a finding — the tests were implementation-coupled.
- **Non-behavioral** — config, docs, formatting, dependency bumps. No test expectation; skip.

Also note **deleted tests** — a removed test needs a reason. Removing a test to make a diff green is a Blocker-class finding unless the behavior it covered is genuinely gone.

Cross-check each classification against the PR description and linked ticket. A change labeled "refactor" in the description that introduces observable new behavior is itself a finding — the intent claimed and the diff diverge.

**Large or tangled PRs: narrow the review, do not stop.** This applies if the diff exceeds ~500 changed lines (excluding generated/vendor files), touches more than ~15 distinct files with mixed change types (e.g. refactor + new feature + unrelated fixes), or has 10+ changed units with unclear intent. Then:

- Put a split recommendation first, as a Concern, naming the pieces you would split it into.
- Review only new behavior, bug fixes and deleted tests.
- List what you did not review, by file or area, under the verdict.
- Call it a partial review. It can never get *Tests look solid*.

### Phase 2 — Map tests to changes

For each changed unit, locate the tests that exercise it — both tests added in the PR and pre-existing tests that cover it. Build the mapping:

- Changed unit → has new/updated tests in the PR? → has pre-existing coverage?
- Identify **untested changed behavior**: new or changed behavior with no test reaching it. These feed Phase 6.
- For bug fixes, confirm a regression test exists, and reason from the code whether it would have failed before the fix. Phase 3 is where that can be shown rather than argued.
- Sanity-check: would a plausible bug in this changed code be caught by the tests as written? If you can imagine an easy mutation that stays green, the behavior is effectively untested even if the line is "covered."

**Deleted-test audit:** list every test file and test function removed in the PR. Each requires one of: (a) the behavior it covered is provably gone from the diff, (b) a replacement test in the PR covers the same scenario, or (c) an explicit Blocker finding in Phase 4. There is no fourth option.

### Phase 3 — Run evidence

Reading is the default. Most reviews end this phase with one line: *Not run*, and why.

**Consent.** Run something only if the user asked for it, or agrees after seeing the exact commands. When you ask, say plainly that this executes the PR's code on their machine, including any install scripts. Ask separately before installing dependencies. For a fork or an author the user does not know, recommend CI or a sandbox instead, and do not run by default.

**Isolation.** Never run `git stash`, `git checkout`, `git switch`, `git reset` or `gh pr checkout` in the user's tree. Use a detached worktree in a temporary directory:

```bash
tmp="$(mktemp -d)"
git worktree add --detach "$tmp/head" <head-sha>
```

A worktree keeps files apart. It is not a sandbox: the code still runs as the user, with their network, home directory and credentials. If a commit is missing locally, fetch it by SHA or as `pull/<n>/head`, without creating a branch.

**What to run.** Only the test files the PR changed, using the repo's own test command, with a time limit (the runner's timeout flag, or the timeout on the command). If the runner works on packages rather than files, filter by test name. Use the tool versions the repo pins, and keep downloads and caches in the temporary directory where the tools allow it.

**Bug fixes: does the new test fail on the old code?**

1. Pick the old commit. For an open PR it is the merge-base of the head and the PR's base. For a merged PR the merge-base can be the PR's own head, so use the base SHA recorded on the PR, or the first parent of its squash commit. Head is the PR's head commit, or the squash commit if that is gone.
2. Add a second worktree there: `git worktree add --detach "$tmp/old" <old-sha>`.
3. Copy in only the PR's test files and fixtures. No production code.
4. Run the same tests in both worktrees and read why each one failed, not just the exit code.

Report exactly one outcome per bug fix. Count only failures about that bug; tests for other changes in the same PR prove nothing about it.

| Outcome | When | Severity |
|---------|------|----------|
| **Proven** | On old code a test fails on an assertion about the bug; on head it passes. | None |
| **Not proven** | The tests pass on old code too, so they do not catch the bug. | Blocker |
| **Inconclusive** | A build, import, setup or timeout error on either side; a failure that is not about the bug; or the test lives in the same file as the production change (Rust `#[cfg(test)]`, in-source tests), so it cannot be copied over alone. | Never a Blocker by itself |
| **Not run** | Nothing was executed. Give the reason. | Never a Blocker by itself |

A build error on old code is not proof: the test never ran. If some new tests fail on old code and others pass, the fix is Proven; name the ones that passed as extra guards. A test that fails an assertion on *head* is its own Blocker, whatever the outcome here.

**Clean up.** Remove only the worktrees you created (`git worktree remove --force "$tmp/head"`, and the same for `old`), then the temporary directory. `git status` and `git worktree list` should read as they did before.

### Phase 4 — Grade the tests present

Infer the primary language from the diff's file extensions and imports, then read only the matching section of `${CLAUDE_PLUGIN_ROOT}/reference/language-tooling.md` (one per language if the diff mixes them; for Vue or React, also its TypeScript section; "Any other stack" if none matches). This read also serves Phase 5.

Read `${CLAUDE_PLUGIN_ROOT}/reference/grading-rubric.md` and apply it to the tests added or modified in the PR. For each finding, assign a **severity**:

- **Blocker** — should be fixed before merge. Examples: new behavior with no test; a bug fix with no regression test, or one shown to pass on the old code (*Not proven*); an assertion-free test; a test that passes regardless of the behavior (tautological); a test deleted to hide a failure; non-determinism that will cause flakes.
- **Concern** — should probably be addressed, author's call with reviewer push-back. Examples: implementation-coupled / mock-heavy tests of the author's own code; multiple unrelated assertions in one test; logic in a test; a snapshot standing in for real assertions; tests at the wrong layer (slow e2e for what a unit test would prove).
- **Nit** — worth mentioning, non-blocking. Examples: a test name that states a method instead of a behavior; DRY-over-DAMP fixtures that hurt readability; minor naming/structure.

Be concrete: cite the test by name and say what's wrong and what better looks like. Vague findings ("improve test quality") are not actionable.

Also note what is **done well** — a review that only lists faults is less useful and less likely to be heeded.

### Phase 5 — Testability assessment

Inspect the *changed code* for testability problems. Hard-to-test code is a design signal — surface the cause, not just the symptom. But be selective: only raise changes that are **genuinely worth making now**, i.e. they would materially improve the suite or unblock a Blocker/Concern from Phase 4. Common ones:

- A new function reaches a hard dependency directly (clock, network, global) with no seam → suggest the minimal seam (inject the dependency), using the pattern for this language from the Phase 4 read.
- A unit needs many mocks to test → it likely has too many responsibilities; suggest the extraction.
- Logic newly buried inside a controller / UI component / framework class → suggest extracting it to a plain testable function.
- A new public surface that is awkward to call in isolation → the contract may be wrong.

For each: state the problem, the design cause, and the *smallest* change that fixes it. Do not propose large refactors as merge-blockers — note big ones as follow-ups.

Raise at most 3 testability findings per review. If more exist, choose the ones that directly unblock Blocker or Concern findings from Phase 4. The remainder belong in a tech-debt ticket, not a PR review.

### Phase 6 — High-value missing tests

From the untested changed behavior found in Phase 2, derive specific suggested tests — but **rank and cap**. If there are gaps to fill, read `${CLAUDE_PLUGIN_ROOT}/reference/test-design-techniques.md` and use its techniques (boundary analysis and error-path enumeration are usually the highest-yield). For each suggested test, give:

- **Name** — scenario → expected outcome.
- **Layer** — unit / integration / e2e (prefer the lowest that gives real confidence).
- **What it catches** — the concrete bug or regression it would prevent. If you can't name what it catches, don't suggest it.
- **Priority** — P0 (a real risk in this diff) / P1 (worth adding) / P2 (optional).

Apply the **Beyoncé rule** as the filter: suggest a test only if a silent break of that behavior would genuinely matter. Lead with P0s; keep the whole list short enough to act on (a handful, not dozens). If the honest answer is "the tests here are sufficient," say that in the verdict's justification and drop the section — do not invent gaps.

---

## Review report template

Use this structure and order. Verdict, Change Inventory and Run Evidence always appear. Drop any other section or subsection that would be empty.

```markdown
# Test Review: <PR title / branch>

## Verdict
**<Tests look solid | Approve with minor suggestions | Approve with test work needed | Testing needs work before merge>**
<one-line justification>
<partial reviews only: "Partial review." and what was not reviewed>

## Change Inventory
| Changed unit | Change type | Tests in PR? | Pre-existing coverage? |
|--------------|-------------|--------------|------------------------|
| ...          | new / change / fix / refactor / non-behavioral | yes/no | yes/no/partial |

## Run Evidence
**<Proven | Not proven | Inconclusive | Not run>** — <one outcome per bug fix, and why>
<commands run, the commits they ran on, and the lines that show the result>

## Graded Findings
### What's done well
- <specific positive>

### Blockers
- **<test/file>** — <problem> → <what better looks like>

### Concerns
- **<test/file>** — <problem> → <suggestion>

### Nits
- <test/file> — <minor point>

## Testability Recommendations
- **<changed code>** — Problem: <symptom>. Cause: <design issue>. Smallest fix: <minimal change>.

## High-Value Missing Tests
| Priority | Test name (scenario → outcome) | Layer | What it catches |
|----------|--------------------------------|-------|-----------------|
| P0       | ...                            | unit  | ... |

## Out of Scope (noted, not actioned)
- <≤2 lines on pre-existing issues, if any>
```

## Reference files

Read each one when its phase starts, not before.

- `${CLAUDE_PLUGIN_ROOT}/reference/grading-rubric.md` — the test quality rubric and the anti-patterns behind the severities. Phase 4.
- `${CLAUDE_PLUGIN_ROOT}/reference/language-tooling.md` — seam patterns and tooling per stack. Phases 4 and 5.
- `${CLAUDE_PLUGIN_ROOT}/reference/test-design-techniques.md` — ways to derive cases. Phase 6, only when suggesting tests.

## Calibration notes

- A clean PR with good tests should get a short report and a *Tests look solid* verdict. Do not manufacture findings to look thorough — proportionality is the point.
- The verdict follows from the findings through the table under Outputs. If the two disagree, a severity is wrong; fix that, not the verdict.
- Never write that a test "fails on the old code" unless you ran it there. Without a run, say what you expect and why.
- If the PR is a pure refactor with green behavior-level tests, that is a *good* outcome — do not flag "no new tests."
