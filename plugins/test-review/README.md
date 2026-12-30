# test-review

Reviews the tests in a pull request, and writes a risk-ranked test plan for under-tested code.

Neither skill writes tests. Each one gives you a short document to read and decide from.

## Install

```bash
/plugin install test-review --marketplace adambware/agentic-tools
```

That is one step on Claude Code 2.1.275 or later. On older versions:

```bash
/plugin marketplace add adambware/agentic-tools
/plugin install test-review@agentic-tools
```

Renamed from pr-test-reviewer and test-plan-explorer; if the plugin is missing after an update, run `/plugin install test-review@agentic-tools`.

## `/test-review:pr`

Point it at a PR number, a branch or a diff, or ask "are the tests on this PR any good?" It answers three questions about the changed code only:

1. Are the tests that are here good?
2. Is anything hard to test in a way worth fixing now?
3. Which few missing tests would reduce the most risk?

You get one of four verdicts, findings ranked Blocker, Concern or Nit, and a short list of missing tests, each with the bug it would catch.

**It can check that a bug fix's test really catches the bug.** With your go-ahead it runs the PR's changed tests against the code before the fix and after it, and reports one of:

| Outcome | Meaning |
|---|---|
| Proven | The test fails on the old code because of the bug, and passes on the new code |
| Not proven | The test passes on the old code too, so it does not catch the bug |
| Inconclusive | Something else got in the way, such as a build error |
| Not run | Nothing was executed, with the reason |

Running tests executes the PR's code on your machine. The skill shows you the commands first and works in temporary git worktrees, so your checkout is left alone. A worktree is not a sandbox: for code you don't trust, use CI.

Sample: [review of descry PR 53](examples/pr-review-descry-53.md), with the [raw test output](examples/pr-review-descry-53.evidence.txt).

## `/test-review:plan`

Point it at a file, package or directory with weak tests, or ask "what should I test here?" It ranks what is there by how bad a silent failure would be and how likely one is, then stops so you can correct the ranking. After that it works out how a test can reach each target and writes `TEST_PLAN.md`: the tests worth writing, what each one asserts, and what it chose to skip and why.

It won't overwrite an existing `TEST_PLAN.md` without asking.

Sample: [plan for rolodex `internal/blocker`](examples/test-plan-rolodex-blocker.md).

## Languages

Specific guidance for Go, TypeScript, Vue, React, PHP/Laravel and Python. For anything else the skills follow the test command and existing tests they find in your repo.
