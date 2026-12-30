# agentic-tools

Claude Code plugins that take a second look at an agent's work: its plans, its code and its tests.

## Quick Start

```bash
# Add this marketplace (once per machine)
/plugin marketplace add adambware/agentic-tools

# Install a plugin into your current project
/plugin install pr-test-reviewer@agentic-tools
```

## Ready to use

| Plugin | What it does |
|---|---|
| [`pr-test-reviewer`](plugins/pr-test-reviewer/) | Reviews the tests in a pull request: grades what is there and names the few missing tests worth adding. |
| [`test-plan-explorer`](plugins/test-plan-explorer/) | Writes a risk-ranked test plan for under-tested code before any test is written. |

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
