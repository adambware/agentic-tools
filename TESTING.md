# Testing

This repository uses shell tests because the shipped artifacts are Claude Code
plugin manifests, Markdown skills, and shell scripts. The local suite requires
`bash`, `git`, and `jq` (`brew install jq` on macOS; preinstalled on
`ubuntu-latest`). Scripts under test must also run on macOS `/bin/bash` 3.2.

Run the suite:

```bash
bash tests/dev-doctor-test.sh
bash tests/test-review-test.sh   # contract checks on the test-review skills
```

The tests validate plugin JSON, shell syntax, real `dev-doctor` report
generation, machine-readable blocker behavior, and Compose collision-risk
reporting. Tests write only to one per-run temporary directory under
`${TMPDIR:-/tmp}`, removed on exit (set `KEEP_TMP=1` to keep it). CI runs every
`tests/*-test.sh`.

`tests/second-opinion-test.sh` runs the second-opinion hook and review script against stand-in `claude` and
`codex` commands, so it never calls a model. CI also runs it on macOS, under bash 3.2.

Validate the marketplace and every plugin manifest (needs the `claude` CLI; no
sign-in required). CI runs the same loop with a pinned CLI version:

```bash
claude plugin validate . --strict
for d in plugins/*/; do claude plugin validate "$d" --strict; done
```

The `loops` plugin is TypeScript and has its own suite (CI runs it on Node 24):

```bash
(cd plugins/loops && npm ci && npm run check)
```

`npm run check` runs typecheck, vitest, and the build. CI fails when the
committed `bin/*.mjs` bundle is stale, so commit the rebuilt `bin/` with its
source. The `action-fixtures` CI job also runs the composite action (`plugins/loops/action.yml`)
on the `fixtures/env-check/clean` and `mismatch` fixtures. The Compose tests skip when Docker Compose is absent; set
`LOOPS_REQUIRE_COMPOSE=1` to make a missing Compose fail instead, as CI does.
The `proc-macos` CI job also runs `src/lib/proc.test.ts` on `macos-latest`, since the
`[[local]]` supervisor's `ps` parsing and kill sequence differ there (BSD `ps`, launchd as init).

When adding a plugin:

- Validate every JSON manifest with `jq empty` and `claude plugin validate plugins/<name> --strict`.
- Parse every shell script with `bash -n`.
- Add at least one behavior test that runs the real script or hook.
- Keep test dependencies minimal and document any new required tool here.
