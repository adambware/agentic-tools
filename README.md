# agentic-tools

Claude Code plugins that take a second look at an agent's work: its plans, its code and its tests.

Here is part of what `test-review` says about [a real bug fix](https://github.com/fairbearlab/descry/pull/53), after running its new tests on the code before and after the fix ([full review](plugins/test-review/examples/pr-review-descry-53.md)):

> **Verdict: Tests look solid**
> The regression tests fail on the old code by showing the leaked credential and pass on head. Both sides of the new `@` rule are pinned, and only nits remain.
>
> **Proven** — One bug fix: `RedactURL` printed credentials from URLs that `url.Parse` misreads. On old code, all six rows for those shapes fail on the assertion about the leak. On head they pass.

## Quick Start

```bash
# Add this marketplace (once per machine)
/plugin marketplace add adambware/agentic-tools

# Install a plugin into your current project
/plugin install test-review@agentic-tools
```

## Ready to use

| Plugin | What it does |
|---|---|
| [`test-review`](plugins/test-review/) | Reviews the tests in a pull request, and writes a risk-ranked test plan for under-tested code. |

## In progress

| Plugin | What it does |
|---|---|
| [`plan-critique`](plugins/plan-critique/) | Sends a finished plan to two reviewers, Claude and Codex, before you approve it. |
| [`ab-code-review`](plugins/ab-code-review/) | Two-model review of your branch. |

These two are being merged into one plugin. Known issues are being fixed as part of the merge.

## Experiments

| Plugin | What it does |
|---|---|
| [`loops`](plugins/loops/) | Three command-line tools: `env-check` catches mismatched tool versions across a repo, `zone` rates how risky a change is, and `loop-metrics` tracks how agent sessions go over time. |
| [`nightshift`](plugins/nightshift/) | Reviews a codebase for security and user-experience problems, and has a second agent try to disprove every finding before it is recorded. |

## Small extras

| Plugin | What it does |
|---|---|
| [`onboardme`](plugins/onboardme/) | One-page tour of an unfamiliar codebase, built by tracing one real request. |
| [`dev-doctor`](plugins/dev-doctor/) | Read-only check of your local development environment. |
| [`ship-lean`](plugins/ship-lean/) | Add-on for gstack's `/ship`. Does nothing without gstack. |

## More

- [CONTRIBUTING.md](CONTRIBUTING.md): how to add a plugin
- [TESTING.md](TESTING.md): how to run the tests
- [CHANGELOG.md](CHANGELOG.md): what changed
- [TODOS.md](TODOS.md): open work, by plugin
- [LICENSE](LICENSE): MIT
