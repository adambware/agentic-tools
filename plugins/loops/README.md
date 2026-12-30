# loops

> **Status: experiment.** Works for the author's own projects; expect rough edges.

Three command-line tools for working with coding agents:

- **`loops env-check`** catches mismatched tool versions across a repo, and other environment problems.
- **`loops zone`** rates how risky a change is, from rules the repo writes down.
- **`loop-metrics`** tracks how your agent sessions go over time.

They ship as two self-contained Node bundles: `bin/loops.mjs` (`env-check` and `zone`) and `bin/loop-metrics.mjs`.

## env-check

A repo lists its checks in `.loops/env-check.toml`. `env-check` runs them and prints one line per result, with a fix
for every failure. Here `go.mod` and CI say Go 1.26.1 and the Dockerfile says 1.25.4. From the root of this repo:

```bash
engine="$PWD/plugins/loops/bin/loops.mjs"
demo="$(mktemp -d)/mismatch"
cp -R plugins/loops/fixtures/env-check/mismatch "$demo"
cd "$demo" && git init -q && git add -A
node "$engine" env-check --static
```

```
FAIL a.pins.go  go-mod:go.mod=1.26.1, dockerfile:Dockerfile=1.25.4, setup-go:.github/workflows/ci.yml=1.26.1 disagree (exact) — fix: align the pinned versions, or loosen compare in .loops/env-check.toml
env-check: 1 FAIL, 0 WARN, 0 PASS, 0 SKIP
```

The exit code is 1, so it can gate CI. It can also compare your installed tools with the pins, and check Compose
projects, `node_modules` and scripts of your own. Full reference: [docs/env-check.md](docs/env-check.md), including
the [config file](docs/env-check.md#config-reference) and the
[GitHub Action](docs/env-check.md#run-the-static-checks-in-ci).

## zone

`risk-zones.md` is a file you write at the root of your repo. A table maps file patterns to `red`, `yellow` or
`green`, and a short list says how to review each zone. A change gets the highest zone of any file in it.

```bash
loops zone --paths README.md src/app.ts .github/workflows/release.yml
```

```
zone: red
prod: yes (l7: required; prod-touching: 1 path)
evidence: orchestration
driving rows:
  red  `.github/workflows/release.yml`  1 path: .github/workflows/release.yml
paths: 3 (red 1, yellow 1, green 1)
ship: Full review, plus one extra reviewer
judgment left to L0: <category>, <one extra review chosen at L0>; docs-only / trivial S0 rows;
  one-way changes (migration, deleted history, published release, public post) are red regardless
```

`L0`, `L7` and `S0` are labels from the author's own review process: `L0` is the triage step before review, `L7` is
the extra step for a change that touches production, and `S0` is the smallest size of change. With no `--paths`,
`zone` reads the change from git. Full reference: [docs/zone.md](docs/zone.md), including the
[file format](docs/zone.md#file-format).

## loop-metrics

```bash
node ~/bin/loop-metrics --dry-run
```

Reads Claude Code's local session transcripts and prints one row of JSON: sessions, tokens, context size, compactions
and Workflow runs over the last 7 and 30 days. Without `--dry-run` it also appends the row to
`~/.claude/metrics/loops.jsonl`. It never reads message text, and everything stays local unless you name your repos in
a config, in which case it also reads merged PRs through `gh`. Full reference:
[docs/loop-metrics.md](docs/loop-metrics.md), including a
[weekly schedule](docs/loop-metrics.md#schedule-launchd-weekly).

## Install

As a Claude Code plugin, in one step (Claude Code 2.1.275 or later):

```
/plugin install loops --marketplace adambware/agentic-tools
```

Or in two:

```
/plugin marketplace add adambware/agentic-tools
/plugin install loops@agentic-tools
```

The plugin only puts `loops.mjs` on the path of commands Claude runs. For your own terminal, a repo's
`bin/env-check` wrapper, or `loop-metrics`, link the tools from a checkout of this repo. Don't link to the plugin
cache, whose path changes on every update. You need Node 18 or later, and `~/bin` on your `PATH`.

```bash
mkdir -p ~/bin
ln -sf "/path/to/agentic-tools/plugins/loops/bin/loops.mjs" ~/bin/loops
ln -sf "/path/to/agentic-tools/plugins/loops/bin/loop-metrics.mjs" ~/bin/loop-metrics
```

CI can use the [GitHub Action](docs/env-check.md#run-the-static-checks-in-ci) with no install.

## Known limits

- **Token counts read low.** `session_tokens` leaves out subagents, so tokens per merged PR is an underestimate.
- **Escaped bugs are a rough guess.** `loop-metrics` infers them from later fix PRs, and counts Go and Python test files
  such as `app_test.go` as product code.
- **`zone --paths` expects paths from the repo root.** From a subdirectory it can give a wrong zone with no error.
- **`env-check` can miss CI's Go version.** `a.pins.go` can pass while a CI job without `setup-go` uses the Go that
  came with the runner.

Open work is in [TODOS.md](TODOS.md).

## Develop

```bash
cd plugins/loops && npm ci && npm run check
```

Source is TypeScript in `src/`. `npm run check` type-checks, tests and rebuilds `bin/`. Commit the rebuilt `bin/` with
its source, because CI fails on a stale bundle. Tests use synthetic fixtures only; never commit real transcripts.
