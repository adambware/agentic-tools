# loops env-check

Reference for `loops env-check`, one of the three tools in the [loops plugin](../README.md). To install it, see
[Install](../README.md#install). Features marked with a version, such as (0.8.0), need that version or later.

`loops --version`, `loops zone`, `loops env-check`. Node 18+, no install step. Exit codes: 0 ok,
1 an `env-check` FAIL, 2 usage or config error (the message goes to stderr).

- [Output and flags](#output-and-flags)
- [Static mode](#static-mode)
- [Skipping a check when a tool is missing (`needs`)](#skipping-a-check-when-a-tool-is-missing-needs)
- [node_modules against the lockfile (`d.node_modules`)](#node_modules-against-the-lockfile-dnode_modules)
- [Required checks](#required-checks)
- [Config reference](#config-reference)
- [Pins contract](#pins-contract)
- [Local tool versions (`a.local`)](#local-tool-versions-alocal)
- [Tools on PATH (`d.tools`)](#tools-on-path-dtools)
- [Compose project (`e.project`)](#compose-project-eproject)
- [Compose file checks (`e.container_name`, `e.none`)](#compose-file-checks-econtainer_name-enone)
- [Stale containers (`b.containers`)](#stale-containers-bcontainers)
- [Local check protocol](#local-check-protocol)
- [Wrapper](#wrapper)
- [Run the static checks in CI](#run-the-static-checks-in-ci)

## Output and flags

Runs the checks in `.loops/env-check.toml` at the repo root and prints one line per result:

```
LEVEL id  message — fix: what to do
env-check: 1 FAIL, 1 WARN, 6 PASS, 0 SKIP
```

Order is groups `a` (pins), `b` (containers), `c` (checkout), `d` (harness), `e` (compose), then `x`. `INFO` lines
are not counted. A run with no FAIL, WARN or PASS (only SKIP and INFO rows, or none: a SKIP is not a check) adds
`WARN x.none  no check ran — fix: add checks to .loops/env-check.toml (see the loops README)` after the other rows
(only `x.required` rows follow it; under `--static`:
`no check ran under --static (CI=true implies it)`, naming the checks that do run there); exit stays 0, except under
`--require-checks` (either form), where the same row is `FAIL x.none` and the exit is 1. Results with the same level and message fold into one line that ends
`(also: <ids>)`, so one root cause is one FAIL. Every WARN or FAIL carries a fix. Flags:
`--static` (also implied by `CI=true`), `--json`, `--quiet` (WARN and FAIL plus the summary),
`--require-checks[=<ids>]` (0.8.0, for CI: see **Required checks** below),
`--compose-project` (print the Compose project name for this checkout and exit 0 when `e.project` keeps it, with one
`env-check: warning:` line on stderr per FAIL that keeps it, then one per peer WARN (a peer WARN never changes the
exit, 0.8.0); exit 1 with each FAIL and its fix on stderr when a FAIL
withholds it (a configured file missing, a shell `COMPOSE_PROJECT_NAME` Compose rejects, unreadable git metadata, `git worktree list` failing
or not listing the main checkout, the name held by another checkout, a container of the name started from
another checkout or from none, `docker compose version` failing for any reason but a missing compose plugin (timed out, killed, refused or a non-zero exit), `docker ps` timing out, a failed configured run in the main
checkout when `main_project` is unset, the main checkout's shell `COMPOSE_PROJECT_NAME` differing from `main_project`), or when it is unknown (the main checkout with Compose unavailable, no
shell `COMPOSE_PROJECT_NAME` and no `main_project`); exit 2 without compose `mode = "test"`; it always asks Compose, ignoring `--static`
and `CI=true`). `$HOME` is shown as `~` everywhere (a quoted path under it as `~/'rest'`, so a printed command still runs; relayed output is redacted before it is cut, so a cut never shows part of home). Only a whole path is replaced, at a segment boundary on both sides: with `HOME=/Users/bob`, `/Users/bob2`, `/Users/bob.old` and `/x/Users/bob` are left as they are, punctuation alone after it (`/Users/bob.` ending a sentence, `/Users/bob...`) is not part of a name, and a PATH list's `:/Users/bob:` becomes `:~:`. A `HOME` that is not an absolute path (`HOME=build`) redacts nothing. `--json` is `{schema, engine, mode, root,
results: [{level, id, message, fix, also, source}], summary: {fail, warn, pass, skip}, exit}`.
Text output escapes every row (and each `--compose-project` stderr line) once: control characters, bidi controls and
the zero-width space as `\t`, `\u001b`…, and a `— fix:` or ` -- fix:` inside a message or fix as `\u2014 fix:` or
`\u002d- fix:`, so a row has one fix. `--json` values are the raw text (redacted, not escaped), with DEL, C1, U+2028/2029,
bidi and zero-width characters written as `\uXXXX` like JSON's own C0 escapes, so `JSON.parse` returns them exactly.
env-check's git commands, and (0.8.0) its `[[local]]` checks and `a.local` version probes, run without git's repo-local variables (the `git rev-parse --local-env-vars` set: `GIT_DIR`,
`GIT_WORK_TREE`, `GIT_CONFIG`…), so they read the checkout env-check runs in; `loops zone` keeps them. As git's
`prepare_other_repo_env` does, command-scope config (`GIT_CONFIG_PARAMETERS`, `GIT_CONFIG_COUNT`, e.g. `safe.directory`)
stays, and `GIT_INDEX_FILE` stays when it names an existing file directly in this checkout's own git-dir (the
`index.lock` of a `git commit -a` pre-commit hook, so `d.tracked` sees the commit's index); any other `GIT_INDEX_FILE`,
an absent one included (git would read it as an empty index), is dropped.

## Static mode

`--static` reads repo files only: no toolchain, tool or docker probes; one git rev-parse (`a.local.*`,
`b.containers`, `d.tools`, `d.sparse`, `d.node_modules` are not run, `git worktree list` is not read, `c.shared` is SKIP unless that
rev-parse fails, `e.project` does not resolve the name). The rev-parse gives `[[local]]` checks the same
`ENV_CHECK_WORKTREE` full mode does. Only `[[local]]` checks with `static = true` run.

## Skipping a check when a tool is missing (`needs`)

*Since 0.8.0.* A `[[local]]` with `needs = ["goreleaser"]` runs only when each name is on PATH and no asdf or mise shim
for it is unresolved. Otherwise the row is `SKIP <id> goreleaser not installed` with an install hint, and the check does
not run. Under `--static` this is a PATH lookup only; the shim manager is never asked. A name must be a command name,
not a path (exit 2). A needs-SKIP does not satisfy `--require-checks=<id>`: like any SKIP, it makes `x.required` FAIL.

## node_modules against the lockfile (`d.node_modules`)

*Since 0.8.0.* `[harness] node_modules = "fail"` (or `"warn"`; default `"off"`) checks that
`node_modules` holds what each tracked `package-lock.json` lists. It does not run under `--static`. It compares file
content only, never times: every package record's `version` and `integrity` in the lockfile against npm's own record
of the install, `node_modules/.package-lock.json`. One row per lockfile, at the configured level, names the first
difference: `node_modules/` missing, a package at another version or integrity, a package not installed, or an
installed package the lockfile does not list. A missing dev package says it may come from `--omit=dev`. The fix is
`npm ci` in that directory. Other rules:

- A package npm skips on this platform (its `os`, `cpu` or `libc` does not match) never differs. Nor does an optional
  package that only skipped packages depend on: npm skips it too.
- A missing optional package that this platform could install is a WARN, never a FAIL: npm skips an optional package
  whose install failed.
- `libc` matters only on Linux, as in npm: a package with a `libc` field is skipped on any other OS, and when the libc
  is unknown. loops reads the libc as npm does: the text of `/usr/bin/ldd`, else Node's process report.
- Workspaces: only the root lockfile and the root `node_modules` are compared, and each member link must exist. A
  lockfile inside a member (a path the root's `workspaces` globs match, read as npm reads them: `*`, `**`, `?`,
  `[...]`, `{a,b}` and `{1..3}`, and `!` negations) is not checked. A `file:` dependency is not a
  member: its own tracked lockfile is checked.
- A tracked lockfile that sparse checkout left out is INFO "not checked out". A deleted one is at the configured level.
- No tracked lockfile at all is INFO "no tracked package-lock.json to compare".
- No `node_modules/.package-lock.json` (npm 6, yarn or pnpm installs) is a WARN "cannot verify".
- `lockfileVersion` 2 and 3 are read; any other is INFO "unsupported lockfile".
- Every tracked lockfile counts, also a test fixture's, which has no `node_modules`.
- Only npm's record is read, not each package's directory: a package deleted by hand from `node_modules` while
  `node_modules/.package-lock.json` still lists it is not caught.

## Required checks

*Since 0.8.0.* `--require-checks` makes a CI run fail when a check it relies on stops running (a
deleted `[[pins]]` entry, a `[[local]]` that lost `static = true`). The value goes after `=`, never as the next
argument:

- `--require-checks` (bare): `x.none` (no check ran) is a FAIL, exit 1.
- `--require-checks=<ids>`: also bare, plus each id must produce at least one PASS, WARN or FAIL row. `<ids>` is a
  comma-separated list (spaces around commas are trimmed, duplicates dropped) of exact ids (`a.pins.go`) or globs
  (`a.pins.*`; `*` is the only metacharacter and matches any run of characters, dots included). An exact id is
  string equality: `a.pins.go.setup` never satisfies `a.pins.go`. Each unsatisfied id adds one row, in the order
  written, after `x.none` (last):
  `FAIL x.required  <id> not configured: no check produced this id` (for a glob, `an id matching it`), or
  `FAIL x.required  <id> produced only SKIP/INFO rows (<LEVEL> <row id>: <message>; ...)`, which quotes up to three of
  them (for example `a.local.go` under `--static`: `SKIP a.local.go: not run in --static mode`).
- An id in a built-in group (`a.` to `e.`) is satisfied only by env-check's own rows, never by a `[[local]]` row with
  a lookalike id or output (the not-configured row then says so); an `x.` id only by a `[[local]]` row. To require a
  repo check, give its `[[local]]` an `x.` id.
- Ids are matched before rows with the same level and message are folded, so an id listed in another row's
  `(also: ...)` counts.
- Exit 2: the space form (`--require-checks a.pins.go`: "write --require-checks=a.pins.go"), an empty value
  (`--require-checks=`), an empty item (`a.pins.go,,b.x`), an id that does not look like `<a-e or x>.<name>`
  (`pins.go`, `*.go`, `a.`), a reserved id (`x.none`, `x.required`), the flag given twice (one comma list holds every
  id), and `--require-checks` with `--compose-project`.
- `--quiet` still prints the `x.required` rows; `--json` carries them in `results` and counts them in `summary.fail`
  and `exit` (schema unchanged).

## Config reference

Unknown keys, wrong types, an unsupported `schema_version`, an `engine` range newer than this
CLI, a missing or non-executable local check, a local check `run` that is absolute or leaves the
repo, a `[[local]]` id `x.none` or `x.required` (reserved), `compare = "floor"` (removed in 0.6.0), and bad TOML are all exit 2.
The exit-2 error line of every `loops` command is redacted and escaped like a text row, the command name included.

```toml
schema_version = 1
engine = ">=0.4.0"                      # only ">=X.Y.Z"; an older CLI exits 2 "update agentic-tools"

[shared_checkout]                       # c.shared: FAIL in the main checkout, PASS in a linked worktree
hint = "git worktree add .claude/worktrees/<name> -b <branch> origin/main"
                                        # ENV_CHECK_ALLOW_MAIN=1 downgrades the FAIL to INFO
                                        # the worktree must be registered and own its git metadata:
                                        # a cp -R copy FAILs "copied?", a moved one FAILs "moved"
                                        # (fix: git worktree repair); an inherited GIT_DIR or
                                        # GIT_WORK_TREE naming another checkout FAILs (a hook's own
                                        # is silent; a relative one is read from cwd, and a GIT_DIR
                                        # naming a .git gitfile names where it points); unreadable git metadata FAILs, also under
                                        # --static. ALLOW_MAIN downgrades none of these

[[pins]]                                # a.pins.<tool> (sources agree), a.local.<tool> (local toolchain)
tool = "go"
sources = ["go-mod:go.mod", "tool-versions", "setup-go:.github/workflows/*.yml"]
compare = "minor"                       # exact (default) | minor | major
local = "warn"                          # warn (default) | fail | off: one level for any difference
# local = { major = "fail", minor = "warn", patch = "info" }  # 0.8.0: a level per first differing component
                                        # (each fail | warn | info | off; a missing one is warn)

[[pins]]
tool = "node"
sources = ["nvmrc", "engines", "dockerfile:build/Dockerfile"]
compare = "exact"                       # engines is a range: never compared with the pins
range = "check"                         # 0.8.0: info (default): one INFO row per range | check: the pin against
                                        # each range (PASS inside, WARN partly inside, FAIL outside)
optional = ["dockerfile:build/Dockerfile"]  # 0.8.0: sources (exactly as written in sources) read if present,
                                        # skipped if absent (a subset of sources, else exit 2); all absent = SKIP

[harness]                               # d.*
tools = ["git", "go", "make"]           # d.tools: on PATH; an asdf or mise shim must also resolve a version here
files = ["go.mod", "VERSION"]           # d.files: regular files (symlinks followed), present and non-empty; a directory FAILs; working tree only (untracked counts)
entrypoints = "auto"                    # d.entrypoints: executable; "auto" = ./paths run by tracked .github/workflows (INFO when there are none), or a list
tracked = true                          # d.tracked: no tracked file deleted, 100755 bits intact
sparse = "warn"                         # d.sparse: WARN when core.sparseCheckout is on (any git bool spelling) or unreadable, else PASS
node_modules = "fail"                   # 0.8.0: d.node_modules: fail|warn|off (default off), full mode only; each tracked
                                        # package-lock.json against node_modules/.package-lock.json (see below)

[compose]                               # e.*; omit the table for no compose checks
mode = "none"                           # none: FAIL if a compose file is tracked | test
files = ["compose.yml"]                 # test only: e.project and e.container_name
inputs = ["compose.yml", "docker/**"]   # test only: b.containers, globs over tracked files
containers = "fail"                     # fail (default) | warn: b.containers severity
derive = "dirname"                      # dirname (default) | slug-hash (<main, else wt>-<worktree slug>-<hash6>)
allow_container_name = ["app"]
main_project = "app"                    # 0.8.0, test only: the -p name the repo's wrappers give the main checkout; held from worktrees
main_files = ["compose.yml", "compose.dev.yml"]  # 0.8.0, test only: the main checkout's files (default: files)

[[local]]                               # a repo's own checks
id = "d.lint-lock"                      # <a-e or x>.<name>; x.none and x.required are reserved
run = ".loops/checks/lint-lock.sh"      # an executable, as a repo-relative path; listed explicitly, never auto-discovered
static = true                           # also run under --static (default false)
timeout_s = 15                          # 0.8.0: then SIGTERM, a 2 s grace, SIGKILL (was SIGKILL at once)
needs = ["goreleaser"]                  # 0.8.0: command names; if one is missing (or its asdf/mise shim resolves no
                                        # version), the row is SKIP "not installed" and the check does not run
```

## Pins contract

`a.pins.<tool>` compares exact pins only: every pair of pins must agree at the `compare`
depth, and the pin is the most specific one. A range is never compared with the pins: after the verdict, each distinct
(source, value) range adds one INFO row `<source>: "<value>" is a range, not compared`. When every source yields only ranges,
`a.pins.<tool>` is a FAIL (`no exact pin among sources (...); pin an exact version in a supported source`) and no
`a.local.<tool>` row runs. A value in the "anything else" column is a FAIL `unsupported form "<value>" in <file>:<line>; pin an exact
version`; a `<tool>-version-file` name missing from the second table is a FAIL `unsupported form: <tool>-version-file
<name> in <workflow>:<line> is not a supported version file (...); pin an exact version`. `compare =
"floor"` was removed in 0.6.0 (exit 2); use `range = "check"` instead.
These two tables are the only list of supported forms.

### Range check

*Since 0.8.0.* `range = "check"` in a `[[pins]]` entry (default `"info"`, today's INFO row) turns each range
row into the pin checked against that range, still with the id `a.pins.<tool>`, evaluated with semver (bundled). A
series pin is the set of versions it names (`20` is `20.x`, `1.26` is `1.26.x`): `PASS <source>: pin <pin> is inside
"<range>"` when the whole set is inside; `WARN ... is only partly inside` when part of it is (pin `20` against
`>=20.11`; fix: pin a version the range wholly allows, or widen the range); `FAIL ... is outside` when none of it is
(fix: pin a version inside the range, or change the range). The set is its releases, so a range whose overlap with the
series holds no release (`>20.0.0 <20.0.1` for pin `20`) is outside, a FAIL. The set is covered when the union of a range's `||`
alternatives covers it (`20` is inside `>=20.0.0 <20.5.0 || >=20.5.0 <21`). Every distinct pin is checked, not only the
most specific one, and the row reports the worst result (FAIL if any pin is outside, else WARN if any is only partly
inside, else INFO when a pin cannot be checked, else PASS), so it never depends on source order. With more than one
distinct pin, the row names the pin and its sources: `pin 20.1.0 (dockerfile:Dockerfile) is outside ">=20.11"`, `pins
20.12.0 (nvmrc:.nvmrc), 20 (dockerfile:Dockerfile) are inside ">=20"`. The range forms are exactly the "range" column below.
`engines` and workflow range inputs are read as npm semver (`<=20` is every 20.x, `~> v2` is `~2`); `requires-python`,
Poetry's `python` and a Pipfile range are read as PEP 440:

| PEP 440 | read as |
|---|---|
| `>=3.10`, `<3.13` | `>=3.10.0`, `<3.13.0` |
| `>3.11`, `<=3.11` | `>3.11.0`, `<=3.11.0` (a partial version is zero-padded, so pin `3.11` is only partly inside `<=3.11`) |
| `==3.12`, `==3.12.*` | `3.12.0`, `3.12.x` |
| `~=3.11`, `~=3.11.2` | `>=3.11.0 <4.0.0`, `>=3.11.2 <3.12.0` |
| `>=3.10, <3.13` | both (`,` is and) |
| `^3.11`, `~3.11` (Poetry) | as semver |

A range with `!=` or `===`, a prerelease (`>=3.13.0rc1`, `>=22.0.0-rc.1`), a PEP 440 operator (`~=`, `==`) or `,`
outside Python packaging metadata, an exact-looking value (`engines.node = "20"`, which is no range form), or any form semver rejects
stays INFO `... is a range, not compared (not a form range = "check" reads)`; so does a prerelease pin, or one semver
cannot read (a leading zero, `20.01.0`). While the pins disagree, each range stays INFO
`(the pins disagree)`; with no exact pin, each range stays INFO.

### Optional sources

*Since 0.8.0.* `optional = [...]` in a `[[pins]]` entry lists sources that are read when present and
skipped when absent. Each entry is a source specification exactly as written in `sources` (`"nvmrc"`,
`"tool-versions:.tool-versions"`), not a filename; one that is not in `sources` is a config error (exit 2) naming it.
Only absence is skipped: a missing file, or a glob that matches no tracked file. A present optional source that holds no
valid pin still FAILs, and a missing source not listed in `optional` still FAILs `<source>: <file> not found`. When
every source is optional and none is present, the row is `SKIP a.pins.<tool> no source present (all optional: ...)` and
no `a.local.<tool>` row runs. (Not a trailing `?` on the source: `?` is a glob character.)

### Pin sources

Pin source kinds are `kind` or `kind:path-or-glob` (a glob matches tracked files). A pin is one version or one
series: `1.26`, `v1.26.1`, `1.26.x`, `~1.26`, `^1`, `~> v2` (and node's `=20.11.1`). Every reader that takes a pin
(`.tool-versions`, `go.mod`, `volta.<tool>`, plain version files, Dockerfile `ARG` values, workflow inputs) accepts
exactly these forms; where the matrix lists no range, a range is a FAIL.

| kind | default file | pin (compared) | range (INFO, not compared) | anything else |
|---|---|---|---|---|
| `tool-versions` | `.tool-versions` | the first version field of every line for the tool (`node` also matches `nodejs`, `go` also `golang`; two such lines at different versions disagree), in any pin form (`=20.11.1`, `~20.11`, `^20`, `1.26.x`) | none | FAIL unsupported: a range (`>=20`), `system`, `latest`, `lts`, `ref:…`, `path:…`, `pypy3.9-7.3.11` |
| `nvmrc` | `.nvmrc` | the first non-blank, non-comment line (a trailing `# comment` is dropped, as nvm does) | none: a range (`>=20`, `^20.11`) is a FAIL `is a range, not a pinned version` | FAIL unsupported: `lts/*`, `lts/iron`, `lts/-1`, `node`, `stable`, `latest`, a version followed by other text; an empty or comment-only file is a FAIL `no version in <file>`, also when it is one of several glob matches |
| `node-version` | `.node-version` | as `nvmrc` | none (FAIL, as `nvmrc`) | FAIL unsupported, as `nvmrc` |
| `python-version` | `.python-version` | as `nvmrc`, without node's `=` (`=3.12.1` is a range) | none (FAIL, as `nvmrc`) | FAIL unsupported: `system`, `pypy3.9-7.3.11` |
| `go-mod` | `go.mod` | `toolchain goX`, else `go X`, in any pin form; the whole value up to a `//` comment is classified | none | FAIL unsupported: a range (`go >=1.20`), `go stable`, a version followed by other text (`go 1.26 latest`) |
| `engines` | `package.json` | none | `engines.<tool>`, always, even an exact-looking `20.11.0` | missing or not a string: FAIL |
| `dockerfile` | `Dockerfile` | `FROM [--flag] <image>:<version tag>` (image `golang` for go, else the tool name; variants such as `-alpine` dropped) and `ARG <TOOL>_VERSION=<v>` whose value (its whole shell word; quotes may wrap the whole value only) is a pin as written; an `ARG` line is split into shell words as Docker splits them, so an escaped quote (`ARG A=x\" NODE_VERSION=20`) does not hide the next pair; a tag that starts with `$<TOOL>_VERSION` (`node:${NODE_VERSION}-alpine`) is skipped, its `ARG` is the pin; a tag whose literal version a variant separator ends before its `$` (`node:18-${DISTRO}`, `node:20-alpine${X}`) reads that version; a tagless `FROM` naming an earlier `AS` stage alias is a stage reference and is skipped; an image whose name is a variable (`FROM ${BASE}`, `FROM $IMG:20`, `FROM ${BASE:-node:20}`) is expanded through the `ARG`s before the first `FROM` and then read as that literal image (0.8.0) | none; INFO `FROM <image> (line <n>): image set at build time, not compared` when that variable has no value there (no default, or an `ARG` declared only inside a stage); that INFO never stands in for a pin, so a stage of the tool image tagged `$<TOOL>_VERSION` whose `ARG` has no value still leaves the source with no version (FAIL `no <tool> version found`), also across a glob's files, and also when the image reaches that tag through another `ARG` (`ARG BASE=node:${NODE_VERSION}` then `FROM ${BASE}`, or `FROM ${IMG}:${NODE_VERSION}`, also with another unset variable after the tag such as `-${DISTRO}`), which adds no INFO row | FAIL unsupported: the tool image with no tag, a digest only, a non-version tag (`latest`, `lts-alpine3.20`), any other `$` tag (`node:lts-${X}`, `node:20.${MINOR}.0`, `node:20${SUFFIX}`, `python:3.13rc${BUILD}`), a `$` tag of another variable (`node:${OTHER}`), a prerelease the `$` may continue (`node:20-dev-${N}`, `node:22-rc-${N}`); an `ARG` value that is not a pin (`20 \|\| 22`, `20${SUFFIX}`, `"20"${SUFFIX}`, `${NODE_MAJOR}`, empty, `latest`, `20-alpine`); an `ARG` line naming `<TOOL>_VERSION` with an unterminated quote; an `escape` parser directive other than `\` |
| `setup-go` | `.github/workflows/*.{yml,yaml}` | each line of `go-version`, or `go-version-file` (second table) | each line of `go-version` that is a range (`>=1.20`, `^1.20`, `~1.20.3`) | FAIL unsupported: `latest`, `stable`, `oldstable`; FAIL `setup-go step without a version in <file>:<line>` for a step with neither `go-version` nor `go-version-file` (no `with:`, an empty `with:`, or only `cache:`/`check-latest:`) |
| `setup-node` | `.github/workflows/*.{yml,yaml}` | each line of `node-version`, or `node-version-file` (second table) | each line of `node-version` that is a range (`>=20`, `20 \|\| 22`, `18 - 20`) | FAIL unsupported: `latest`, `lts/*`, `node`, `current`; FAIL `setup-node step without a version in <file>:<line>` for a step with neither `node-version` nor `node-version-file` (the action has no default file) |
| `setup-python` | `.github/workflows/*.{yml,yaml}` | each line of `python-version`, or `python-version-file` (second table); a step with neither input reads `.python-version` at the repo root, as the action does from v4.7.0 | each line of `python-version` that is a range (`>=3.10`, `~=3.12`) | FAIL unsupported: `latest`, `pypy3.9`, `graalpy-24.0`; FAIL `setup-python step without a version in <file>:<line>` when that file is absent or the action ref is older than v4.7.0 |
| `golangci-action` | `.github/workflows/*.{yml,yaml}` | `with: version:` of `golangci/golangci-lint-action` (tool `golangci-lint`); a step with no `version`/`version-file` reads `github.com/golangci/golangci-lint/v2 vX` from `<working-directory>/go.mod`, as the action does (`golangci-lint vX` for v6.5 and later v6 refs); refs before v6.5.0, any `install-mode` other than `binary` (an empty `install-mode` is unset, so `binary`; 0.8.0), and a `working-directory` that is an expression, absolute or outside the checkout never read go.mod | a range `version:` | FAIL unsupported: `latest`; FAIL `golangci-lint-action step without a version in <file>:<line>` when go.mod is not read or has no such line (the action installs latest) |
| `goreleaser-action` | `.github/workflows/*.{yml,yaml}` | `with: version:` of `goreleaser/goreleaser-action` (tool `goreleaser`), e.g. `~> v2` | a range `version:` (`^2.5`); a step with no `version` is the action's default `~> v2` (v6 and later), an INFO range | FAIL unsupported: `latest`; FAIL `goreleaser-action step without a version in <file>:<line>` for refs v5 and older (default latest) |

### Version files

`<tool>-version-file` names are matched on the file's basename; any other name is a FAIL `unsupported form:
<tool>-version-file <name> in <workflow>:<line> is not a supported version file (...)`, with no plain-file fallback.

| `<tool>-version-file` name | reads | pin (compared) | range (INFO, not compared) |
|---|---|---|---|
| `go.mod`, `go.work` | `toolchain goX`, else `go X` | yes | none |
| `.tool-versions` | the tool's lines, as the `tool-versions` kind | yes | none |
| `package.json` | `volta.<tool>`, else `engines.<tool>` (neither is a FAIL) | `volta.<tool>`, in any pin form (a range there is a FAIL unsupported) | `engines.<tool>` |
| `pyproject.toml` | `[project] requires-python` when the file has a `project` table, else `[tool.poetry.dependencies] python` | none | always |
| `Pipfile` | `[requires] python_full_version`, else `python_version` | a pin | a range |
| `.nvmrc`, `.node-version`, `.python-version`, `.go-version` | the first non-blank, non-comment line, as the `nvmrc` kind | yes | none (a range, or an empty or comment-only file, is a FAIL) |

Workflow sources (`setup-*`, `golangci-action`, `goreleaser-action`) parse each workflow as YAML 1.2, as Actions does, and read every `jobs.*.steps[]` step (or a composite action's `runs.steps[]`) that uses the action. Any YAML form works: flow mappings, block scalars, a value on the next line, anchors and aliases. Action refs (`Actions/Setup-Node@v4`) and input names match case-insensitively, and a multi-line input (`python-version: |`) is read line by line. A workflow that does not parse is a FAIL. These are also a FAIL, not a skipped step: an input that is not a literal version (an expression like `${{ matrix.go }}`, a list or mapping); an empty input with no non-empty `-file` or version input beside it; an unquoted number that YAML reads differently from its text (`go-version: 1.20` reaches the action as 1.2, so quote it); a merge key (`<<:`) in `with:`; an alias with no anchor; and a `uses:` of the action outside a steps list. Keywords (`latest`, `stable`, `lts/*`, ...) are unsupported forms, as the matrix says. A step that uses the action but sets neither its version input nor its `-file` (no `with:`, an empty `with:`, or a `with:` with neither key) is never skipped, even beside a pinned step in the same or another matched workflow: setup-go and setup-node FAIL `<action> step without a version in <file>:<line>`; setup-python reads `.python-version` (FAIL when absent); golangci-lint-action reads the golangci-lint version in go.mod; goreleaser-action reports its default `~> v2` as a range. Each rule follows the action's upstream source (setup-go v7.0.0, setup-node v7.1.0, setup-python v7.1.0, golangci-lint-action v9.3.0, goreleaser-action v7.3.0).
A job that calls a reusable workflow (`jobs.<id>.uses`) is not read, and its `with:` inputs are never compared (their names belong to the called workflow). Under a glob, a workflow with no step that uses the action is skipped; when it calls a reusable workflow and another matched file gives the value, it adds an uncounted INFO row `<kind>:<file>: job <id> calls reusable workflow <ref> (line N), whose with: inputs are not read`. When no matched file gives a value, the FAIL names the files (up to 5, then `(+N more)`) and each one's reusable calls, and a named file with no step but a reusable call says so in its message and fix.
For node sources a single semver `=` is a pin (`=20.11.1`, `= v20.11.1`); `==` and, in `.python-version`, `=` are ranges. A value must start with a version (optionally `v`): implementation or keyword values that merely contain digits (`pypy3.9`, `graalpy-24.0`, `lts/-1`, `node:lts-alpine3.20`) are unsupported forms, never read as a version.
`pyproject.toml` and `Pipfile` are parsed as TOML (dotted keys and inline tables count); invalid TOML, a non-string value or a missing key is a FAIL. A named file that holds no version for the tool (a go.mod with no `go` line, a .tool-versions without the tool) is a FAIL. When a step sets both `<tool>-version` and `<tool>-version-file`, only the direct input is read and the file is ignored (it may even be missing), as the setup actions do.
Prereleases keep their identity: `22.0.0-rc.1`, `3.13.0rc1` and `1.26rc1` do not equal their release under `exact` (nor does `22` under `exact`). Under `minor`/`major` a prerelease is ignored only when it follows more components than the compare depth. So `22.0.0-rc.1` and `3.13.0rc1` match their line under `minor`, but a two-component prerelease such as `1.26rc1` or `3.13-dev` stays distinct from `1.26` and `1.26.x` under `minor`, as does `22-rc.1` under `major`. Only known prerelease shapes count: `-alpha`, `-beta`, `-rc`, `-pre`, `-preview`, `-dev`, `-next`, `-nightly`, `-canary`, `-snapshot`, `-ea`, and the attached PEP 440/Go forms `rc1`, `a2`, `b1`, `.dev0`. Any other suffix ends the version, both in Dockerfile `FROM` tags and in local `--version` output (an `ARG <TOOL>_VERSION=` value is classified as written, like any other pin, so `20-alpine` there is unsupported and `20-dev` is a prerelease): image variants (`-alpine`, `-slim-bookworm`, and a bare `-dev` straight after the version, the Chainguard/Wolfi dev image, so `node:20-dev` reads as 20; `-dev` followed by a number still counts as a prerelease), patchlevels (`3.1.4p223`), build ids, vendor suffixes (`-desktop.1`) and package revisions (`-1`).

Versions compare on the components both sides state, so `1.26` equals `1.26.1` under `exact`;
every pair of pins must agree, and the pin is the most specific one (a range never becomes the pin).
A configured source that is missing or yields neither a pin nor a range for the tool is a FAIL, never a PASS.
A Dockerfile is read as Docker reads its instructions: a line ending in `\` continues the instruction; a full-line
comment (`# …`) is dropped and never continued (inside a continued instruction it is dropped without ending it), as is
an empty line inside a continuation; the body of a `RUN`, `COPY` or `ADD` heredoc (`<<EOF`, `<<-"EOF"`, `<<\EOF`, `<<E"OF"`; a `<<` inside quotes is not one) is skipped up
to its delimiter line, and an unterminated heredoc is a FAIL, also on an instruction still open at end of file. Only the
default `\` escape is read: an `# escape=` parser directive that sets another escape character is an unsupported FAIL. An error names the physical line of the offending image
or value.
A `FROM` image whose name is a variable is resolved as Docker resolves it (0.8.0): only the `ARG`s declared before the
first `FROM` (the global scope, the only one `FROM` sees) count, a later definition there replaces an earlier one, a
value may use earlier global `ARG`s, and `${A:-default}`, `${A-default}`, `${A:+word}` and `${A+word}` are honored. The
result is read as if written literally: a non-tool image is skipped, a tool image with an unsupported tag FAILs at the
`FROM` line. When the variable has no value there (an `ARG` with no default, also one that redeclares an earlier
`ARG`, one declared only inside a stage, an empty value, another `${...}` modifier, or an expansion longer than 4096
characters, which an `ARG` that doubles an earlier one reaches quickly) the image is set at build time: an INFO row, never a FAIL, and the source yields no
pin from that `FROM`. The one exception is the tool image tagged with the tool's own `<TOOL>_VERSION` `ARG` while that
`ARG` has no value there (`ARG NODE_VERSION` with `ARG BASE=node:${NODE_VERSION}` and `FROM ${BASE}`, or `ARG IMG=node`
with `FROM ${IMG}:${NODE_VERSION}`): it is read as `FROM node:${NODE_VERSION}` is, with no INFO row, so unless the
source gives a pin elsewhere (an `ARG <TOOL>_VERSION=<v>` in the file, a stage with a literal tool-image tag, or another
file a glob matches), it FAILs `no <tool> version found`. The resolved image is the Dockerfile's default only: a Compose `build.args` entry (or
`docker build --build-arg`) can override it, and that override is not read.

## Local tool versions (`a.local`)

`a.local.*` runs the tool with `GOTOOLCHAIN=local GOPROXY=off MISE_AUTO_INSTALL=0` (`go version`, `node --version`,
`python3 --version`, otherwise `<tool> --version`), so Go downloads no toolchain and a mise shim installs no missing version; a probe that does
not answer in 10s is killed and reported as timed out at the pin's `local` level (`major` for a table). The local version must
match the pin at the `compare` depth; ranges do not bind it. `local` is one level for every difference (`"warn"`,
`"fail"`, `"off"`), or a table that picks one per component (0.8.0): `compare` decides first, so a patch difference
`compare = "minor"` accepts stays PASS; a rejected version is reported at the level of the first component that
differs, by the numeric components alone (`major`, `minor`, then `patch`, which also covers a prerelease of the same
release, so `1.26rc1` against `1.26` is `patch`); `info` makes it an INFO
row and `off` drops the row. A probe that gives no version (below) is reported at the `major` level; with every
component `off` the tool is not run. When the pins disagree (`a.pins.<tool>` FAILs), the tool is still probed (0.8.0)
and reported against each distinct pin, one row each at its own level, naming the pin's sources: `local <tool> <v>
does not match pin <pin> (<sources>)`, fix `align the pins first (a.pins.<tool>); env-check then names the version
to install`. A probe that gives no version says why: `<tool> not found on
PATH`, `<path> could not start (missing interpreter in its #! line?)` (a file on PATH whose `#!` interpreter is not
there, which the OS reports as it does a missing file), `<cmd> could not run (<error>)`, `<cmd> exited <code>: <first output line>`, or `<cmd> printed no version:
<first output line>`; the output line is cut to 120 characters with control characters escaped. When a `.tool-versions`
line pins the version as written (`golangci-lint 1.62.2`), the fix names `asdf install <tool> <version>` and
`mise install <tool>@<version>`; for `go` and `node`, whose line may say `golang` or `nodejs`, it names a bare
`asdf install` (or `mise install`) in that file's directory. Any other pin source, and a prerelease written as is
(`golangci-lint 2.0.0-rc.1`), keeps the generic install fix.
When the probed command resolves on PATH to an asdf shim, `a.local` also reads the shim's `# asdf-plugin: <plugin>
<version>` header lines (0.8.0; the whole shim, up to 1 MiB) and keeps those whose version is active here: `ASDF_<PLUGIN>_VERSION` (upper-cased,
dashes as underscores), else the nearest `.tool-versions` that lists the plugin walking up from the checkout, else
`$HOME/.tool-versions`; every version on a line counts. When more than one plugin provides the command (a tool
`go install`ed inside an asdf Go next to the tool's own plugin), the shim may run either copy, so a WARN row follows
the version row: `WARN a.local.<tool>  ambiguous shim: provided by <plugin> <v> and <plugin> <v> (shim <path>)`, fix
`find the stray copy (asdf which <tool>, then the bin dir of each listed provider; a Go-installed tool is in that Go
install's bin dir), remove it, then run asdf reshim; ask the machine owner if unsure`. Nothing runs for this (no
`asdf current`, no `installs/` scan), and mise shims are not checked.

## Tools on PATH (`d.tools`)

`d.tools` never runs a listed tool. A tool found on PATH that is an asdf shim (a script with a `# asdf-plugin:` header
line) or a mise shim (a symlink to the mise binary) is checked by asking its manager: `asdf which <tool>` or
`mise which <tool>`, from the repo root with a 10s limit. An asdf shim that execs asdf by an absolute path asks that
asdf; otherwise asdf is looked up on PATH. The `# asdf-plugin:` header must start within the shim's first 4 KiB; the
exec line is then read from the whole shim, up to 1 MiB (0.8.0; a bigger shim is read from its first 4 KiB only). A shim whose manager is not there, cannot run (`<manager> at <path> could not start (missing interpreter in its #! line?)`
for a manager whose `#!` interpreter is missing), times out, exits non-zero (its first output
line is shown, escaped) or prints no path is a FAIL row of its own, after any `missing on PATH` row. The one
exception follows mise's own fallback: a mise shim whose `mise which` exits 1 with '... is a mise bin however it is
not currently active' still PASSes when an executable copy of the tool that is no shim (neither asdf nor mise) sits on
PATH after the shim's own directory, since the shim runs that copy; the copy is found, never run. Any other mise error
(an untrusted or broken config, mise itself failing) stays a FAIL. asdf has no such fallback.
The shim handling was checked against a real mise (2026-11-04): mise v2026.11.0 (linux-arm64 release binary,
sha256 verified) in a throwaway container from node:22.12.0-bookworm-slim
(sha256:35531c52ce27b6575d69755c73e65d4468dba93a25644eed56dc12879cae9213, linux/aarch64, Debian 12), with a tool
installed through mise but active in no config, a system copy later on PATH, and the mise shims first. In that
state the shim does not fail: it runs the later copy on PATH (exit 0), while `mise which <tool>` exits 1
('... is a mise bin however it is not currently active'). The 0.7.0 engine FAILed that state though the tool runs;
d.tools now PASSes it by the fallback rule above. With no later copy, the shim exits 1 ('No version is set for
shim') and d.tools FAILs it. The macOS mise build was not probed; the shim code is shared.

## Compose project (`e.project`)

*Applies under `mode = "test"`.* loops asks Compose, never parses for it:
`docker compose [-f <configured files>] config --no-env-resolution --format json` reads `name`. A checkout's configured
files are `[compose] files`, or `main_files` for the main checkout when that is set (0.8.0): its runs, its project
directory (so its derived name), the missing-file check and the `container_name` scan all use them. For each checkout
it asks up to three runs without `-p`: the configured `-f` run (when that checkout has every file), plain
`docker compose` from the first configured file's directory (or its nearest existing ancestor; Compose walks up from
there), and plain `docker compose` from the checkout root (when that is another directory); a run that finds no
compose file is no answer. From a worktree it asks this checkout, the main checkout and every other worktree whose
directory exists; from the main checkout, only the main checkout.
Other checkouts are asked without any `COMPOSE_*`; this checkout with your shell as is and, when your shell sets
any `COMPOSE_*` (even empty), again without them. Every run sets `COMPOSE_EXPERIMENTAL_GIT_REMOTE=0`,
`COMPOSE_EXPERIMENTAL_OCI_REMOTE=0` and `GIT_ALLOW_PROTOCOL=file` over your shell and any `.env`, so a remote (git or
OCI) `include:` or `extends.file:` is never fetched; such a file is a failed run (below). A checkout's **name** is your shell's non-empty
`COMPOSE_PROJECT_NAME`, else a worktree's derived name, else the main checkout's `main_project` (0.8.0; the `-p`
name its wrappers pass, so Compose's own answer need not match), else the main checkout's configured answer.

The **held names** a worktree's name must not equal are, seen from a worktree: every other worktree's derived name
(a deleted one's too, until `git worktree prune`); every answer Compose gives for the main checkout and each other
worktree; `main_project`, always; the main checkout's plain derived name when any of its runs fails; and, for a
peer's run that fails on interpolation or exits non-zero, what a fallback read gives (below). Seen from the main
checkout, worktrees hold their derived names.

### Peer policy

*Since 0.8.0.* A failed run of another checkout (a peer worktree, or the main checkout seen from a worktree)
is no longer a FAIL here: it is one `WARN e.project` per peer ("... and N more runs"), and this checkout keeps its
name. The peer's own `env-check` run is where it FAILs, with the fix for that checkout. The fallback for a failed
peer run is `docker compose [-f files] config --no-env-resolution --no-interpolate --no-normalize --format json`
(without your shell's `COMPOSE_*`, remote loaders off, the same 10 s limit), whose name is only ever held, never used
as this checkout's: a literal `name:` is held as Compose normalizes it; a templated `name:` (`${STACK}`, `${PN:-x}`)
is resolved by loops from the peer project directory's `.env` alone (never your shell's environment), with Compose's
defaults (`:-` for unset or empty, `-` for unset), and held normalized when every variable resolves; loops also runs
once more without `--no-normalize` and holds that answer when a `.env` `COMPOSE_PROJECT_NAME` beat the template. When a
variable stays unresolved (unset in that `.env` with no default, or a `${VAR:?}` it lacks) and no `.env` name beats
it, nothing is held for the template and the WARN says its name reads a variable loops could not resolve; with no
`name:` it holds that second answer (the `.env` name or the directory name). Any fallback failure, a Compose without `--no-normalize`
included, holds nothing. Runs are deduped by directory and files, and after one fallback times out the rest skip it.
The accepted residual case: a name set only in the peer's shell (an exported `COMPOSE_PROJECT_NAME`, or a variable a
templated `name:` reads that its `.env` does not set, or that its shell overrides) cannot be checked until that
peer's stack runs; then the running-stack check sees it
through the container labels. The runbook is under "e.project peer warnings" below. e.project runs
every check and reports every FAIL, the ones that withhold the name first, except that a missing configured file, an
invalid shell `COMPOSE_PROJECT_NAME`, unreadable git metadata, a bad `git worktree list` and a failed `docker compose version` end evaluation
and are reported alone:
- in the main checkout, a shell `COMPOSE_PROJECT_NAME` other than `main_project` (a run there without `-p` would use
  another stack than the config names; fix: unset it, or set `main_project` to the shell's value): FAIL, withheld;
- a configured file missing here, a shell `COMPOSE_PROJECT_NAME` Compose rejects (it takes lowercase letters,
  digits, `-` and `_`, a letter or digit first; checked before asking Compose, even when Compose is unavailable), a
  failed `git rev-parse --git-dir --git-common-dir` (a worktree is then not known to be one), a
  `git worktree list` that fails or, from a worktree, does not list the main checkout first (fix: rerun
  `git worktree list --porcelain`), the name held by another checkout, or (main) equal to a worktree's derived
  name: FAIL, and the name is withheld. When a worktree's `derive = "dirname"` name is the main checkout's (both
  directories have one basename), the FAIL names both paths, and the fix is to rename the worktree's directory with
  `git worktree move <path> <new-path>` (offered when the project directory is the worktree root) or to set
  `derive = "slug-hash"`. slug-hash renames every worktree's project, so first stop each worktree's stack
  (`docker compose down`, without `-v`, which would delete its volumes). The default stays `dirname`;
- a container of the name started from another checkout's project directory or from outside every checkout
  (`working_dir` label): FAIL, withheld; a container of one of this checkout's answers: FAIL, the name is kept. The
  fix steers this checkout off that project (export another `COMPOSE_PROJECT_NAME`, or always pass `-p`) and names
  the stack's directory; it offers `docker compose -p <p> down` only when the `working_dir` label is missing or its
  directory is gone, since a stack whose directory exists may be running there on purpose;
- a worktree run without `-p` that would use a project other than its name, its derived name or (from its root)
  its own directory name, or a held one: FAIL, the name is kept; the fix names the `.env` to edit, or export
  `COMPOSE_PROJECT_NAME`, or always pass `-p` (unset an empty `COMPOSE_PROJECT_NAME` first).

`docker compose version` not found, or exiting non-zero with the Compose plugin absent (stderr says `unknown flag:
--short`, `'compose' is not a docker command` or `unknown command: docker compose`), is a SKIP; any other non-zero
exit (a daemon error, say), timing out, being killed or being refused (EACCES) is a FAIL, withheld. Any other Compose failure is a FAIL whose fix is the command to rerun as
`config --no-env-resolution -q` (Compose's error and exit, never the resolved model with its `.env` values),
directory and environment included, with the remote loaders off, or "upgrade Compose" when it is too old; a run that
exits 0 with unusable JSON or no project name has no error to rerun, so its fix says to check `docker compose version`
and upgrade Compose. A run that fails on a required variable (`${VAR:?}` or `${VAR?}` unset) names that variable, and
nothing else of Compose's stderr is relayed; in this checkout the fix is to set it in the project directory's `.env`
or export it (copy its line from `.env.example` when one defines it; ask the repo owner for a secret you do not have). loops does not copy Compose's output. Compose's own error line can still echo an interpolated value (`invalid containerPort:
<value>`), so read the rerun's output before sharing it. A failed run of this checkout withholds the name when it is
the main checkout's configured run in a main-checkout run with no `main_project` (that run is where the name comes
from), and keeps it for this checkout's other runs; another checkout's failed run is a peer WARN (above). If `docker ps` fails, the running-stack check did not run and the Result says so; if it times
out, that is a FAIL, withheld. `--static` / `CI=true` never ask Compose; `--compose-project` always does: exit 0 and
the name when it is kept (a warning on stderr for each FAIL that keeps it, then each peer WARN), exit 1 when it is
withheld or unknown; peer WARNs never change its exit.
Verified with Compose v5.1.2, v5.5.0 and v2.38.2 (needs `config --no-env-resolution`; v2.38.2 also fails on a
missing `env_file`; the remote-loader switches are verified locally on v5.5.0, and CI's corpus covers its runner's
Compose). From a worktree: up to 9 + 3·peers probes of about 50 ms each, plus `docker compose version`, one
`docker ps`, and up to two fallback runs per distinct failed peer run.

### Compose limits

Not covered:
- Another checkout's exported shell `COMPOSE_PROJECT_NAME` (the main checkout's or a worktree's), or a shell variable
  a peer's templated `name:` reads (one its `.env` does not set, or one its shell sets over the `.env` value), is
  invisible to loops; the running-stack check catches it only while a container
  of that stack exists. With `main_project` set, the `-p` the main checkout's wrappers pass is held.
- Named volumes of a stack whose containers were removed are not seen by the running-stack check (the asked names
  still cover them).
- Plain runs from other subdirectories (per-service compose files) are not asked.
- Only `docker compose` is asked; a standalone `docker-compose` binary is not.
- Compose versions other than v5.1.2, v5.5.0 and v2.38.2: only the "no configuration file provided" and too-old wordings
  are pinned.
- A stack started with a root `.env` `COMPOSE_FILE` leaves the same labels as `-f <file>`, so the `b.containers`
  repair may miss that `.env`.
- The running-stack check does not run when `docker ps` fails (the PASS, or the first FAIL, says so).
- A Docker-compatible shim without Compose (podman-docker, exit 125) still FAILs instead of SKIPping.

```
                 .loops/env-check.toml ─┐
  git worktree list ──► checkouts ──────┼──► composeProject (policy, env-checks.ts)
                                        │        │ docker compose version once: not found / plugin absent → SKIP; other exit ≠ 0, timeout → FAIL
                                        │        │ runs (no -p): configured -f, plain from the first file's dir, plain from the root
                                        │        │ own: shell as is (+ again without COMPOSE_*) ──► compose-config.ts ──► docker compose config
                                        │        │ from a worktree, main + peers: no COMPOSE_*     {name|noFile|error}   --no-env-resolution --format json
                                        │        │ every run: remote loaders off (git/OCI include, extends.file → failed run)
                                        │        │ a peer's failed run (interp | exit) ──► composeNameRaw (--no-interpolate --no-normalize): held only
                                        │        │ docker ps -a --format (Compose labels) ──► running stacks of the name and the answers
                                        │        ▼
                                        │   PASS N (COMPOSE_PROJECT_NAME | derived: slug-hash|dirname | main_project | compose)
                                        │   | every FAIL, withholding ones first (loops' text; fix = `config -q` rerun) | SKIP unavailable
                                        │   + one WARN per peer whose run failed (never withholds)
                                        │        │
                                        └──► b.containers (same docker ps listing; skipped on any e.project FAIL)
  --compose-project ─► composeProject ─► stdout name: exit 0 kept (+ stderr warnings), 1 withheld or unknown
  --static / CI=true ─► compose files present only  (never asks Compose or docker; --compose-project is the exception)
```

### e.project peer warnings

A row like `WARN e.project  peer worktree <path>: <run>: <Compose error>; this checkout keeps project <name> ...`
means another checkout's compose files did not resolve without its owner's shell, most often a fresh worktree with
no `.env` for a `${VAR:?}` reference. This checkout keeps its name: every name loops can know for the peer is held.
What is left unchecked is a name set only in that checkout's shell, until its stack runs.

1. Run `bin/env-check` in `<path>`. Its own `e.project` FAIL names the fix there; for a required variable it is
   "set VAR in `<path>/.env` or export it" (copy the line from `.env.example` when one defines it, or ask the repo
   owner for a secret you do not have).
2. If that worktree is abandoned, remove it: `git worktree remove <path>`. git refuses when it has uncommitted
   changes or untracked files, so look at them first; a directory that is already gone stays listed until
   `git worktree prune`.
3. For the main checkout (`WARN e.project  main checkout <path>: ...`), run `bin/env-check` there; there is no remove
   step. If its wrappers always pass `-p`, set `[compose] main_project` so that name is held whatever Compose says.

Under `--compose-project` the same text is an `env-check: warning: <message> — fix: <fix>` line on stderr, after any
FAIL lines; the name is still printed and the exit is unchanged.

## Compose file checks (`e.container_name`, `e.none`)

`e.container_name` WARNs on a fixed `container_name`
unless allowlisted, reading each service's key from the parsed files (flow mappings, quoted keys and merge keys count;
a block scalar's text does not), and WARNs when a configured compose file cannot be parsed. Under `mode = "none"`, `e.none` counts any tracked `compose` or `docker-compose` file
in any directory and any letter case, bare or with a `.` suffix (`ops/compose.prod.yaml`). A `-` suffixed name
(`docker-compose-dev.yml`) counts only when the file, its documents merged as Compose merges them, has a top-level Compose key (`services`,
`include`, `networks`, `volumes`, `configs`, `secrets` or `models`, also through a `<<` merge key), holds only keys
Compose allows (`name`, `version` and `x-*`, as in a `name:`-only overlay; `version` alone is an empty file to
Compose), or cannot be read or parsed as YAML, so a workflow such as
`.github/workflows/compose-lint.yml` does not.

## Stale containers (`b.containers`)

`b.containers` (compose `mode = "test"` with `inputs`, not under `--static`, skipped on any `e.project` FAIL) reads
the running containers of this checkout's project (`com.docker.compose.project` label) from e.project's
`docker ps -a` listing, and compares their creation time (whole seconds, so a container created just after a change
within the same second can read as stale) with the newest change to an `inputs` glob: the
later of the newest commit touching the inputs and the inputs' modification times on disk, so a pull,
merge or checkout that brings in an older-dated commit, or an uncommitted edit, still counts (a
checkout that rewrites an unchanged input can flag a fresh container; recreate the containers to clear it,
since a rebuild that hits the build cache leaves them running).
A container older than that change, or whose creation time loops cannot read, is `containers` severity (FAIL by default; when a stale container's time is unreadable and the level is FAIL, the fix also says to set `[compose] containers = "warn"`, since recreating the stack prints the same unreadable time); so is
a `git log` over the inputs that fails or prints no time (an empty log is the SKIP), and so is a tracked input whose
modification time loops cannot read (deleted from the working tree, or unreadable): `loops cannot read the
modification time of <file>`, never counted as time 0. The fix recreates the stack the
way it was started, run from the checkout root:
`docker compose -p <project> -f <file>... [--project-directory <dir>] [--env-file <file>]... up -d --build --force-recreate`.
It reads the stale containers' Compose labels when they all carry the same `config_files`, `working_dir` and
`environment_file`. The `-f` files are the `config_files` label (the override Compose loaded included), split only on
a comma that starts a new absolute path, when every entry is absolute and still exists; otherwise the configured
`[compose] files`. `--project-directory` is added when `working_dir` differs from the first file's directory as Compose spelled them,
and one `--env-file` per `environment_file` entry. Paths spelled under the checkout root print relative to it, as
Compose recorded them: a symlinked directory keeps its name, because Compose resolves `../` paths against it as
spelled, and a path recorded through another spelling of the root prints absolute. Docker present but
Compose unavailable, with no shell `COMPOSE_PROJECT_NAME`, leaves the project unknown in the main checkout (SKIP). Docker missing or down (`docker ps`
fails), no running container, or no commit touching the inputs is a SKIP, never a WARN.

## Local check protocol

A `[[local]]` check is run with the repo root as cwd, no arguments, and
a timeout. It must be read-only, offline, and never print secret values. `env-check` runs the repo's own code
(local checks, `<tool> --version`), so run it only in checkouts you trust, as you would `make`.
A small node supervisor in env-check's own process group starts the check in a new session, so the check has its own
process group and no controlling terminal; a terminal's Ctrl-C reaches the supervisor, not the check. The supervisor
holds the deadline and ends the check's whole group, so a child it started (`go` under a shell) does not keep running.
The kill sequence (0.8.0) is the same for every way a check is cut short:

1. The signal: SIGTERM at `timeout_s`, and when env-check dies or gets SIGTERM or SIGHUP; SIGINT when env-check is
   interrupted (Ctrl-C or SIGINT). It goes to the check's group and to every descendant the supervisor finds by walking
   `ps` from the check, so a `setsid` child whose parent is still running gets it too.
2. A grace of 2 s for all of them to exit. The supervisor stays for the whole grace, also when the check's first
   process exits at once or env-check has already died. A second Ctrl-C is ignored.
3. SIGKILL to the group and to every process it found, after one more `ps` walk. A trapped SIGTERM cannot outlive it.

If the supervisor itself dies (SIGKILLed, out of memory), env-check kills the check's group, but only after `ps` shows
the group's processes all started during this run and its leader started at the spawn, so a reused process id or
group id is never killed. A group whose leader has exited cannot be told from a newer one, and is left (`could not be
verified`). The row is then
`WARN <id>  supervisor lost; check group killed`, `... belongs to another process, nothing killed` when the group is
live but not this run's, or `... could not be verified, nothing killed` when env-check cannot tell; a FAIL the check printed first still stands. Rerun once, and report it if it repeats. One gap remains: a
double-forked daemon that its parent left before the timeout is reparented to init, so no `ps` walk finds it. A child
the check leaves running when it exits on its own is not killed either, and it can hold the run open, so `exec` long
commands.

The check prints one line per result on stdout:

```
(PASS|WARN|FAIL|SKIP|INFO) <id> <message>[ — fix: <fix>]
```

`<id>` must be the configured id or `<id>.<name>`. The fix starts at the first ` — fix: ` (` -- fix: ` also works);
later ones belong to the fix (escaped in text output). An empty fix counts as none, so a WARN or FAIL gets the default `address the message
above and re-run`. Trailing whitespace is ignored, so CRLF line endings are fine; tabs are allowed. The environment has `ENV_CHECK_ROOT`,
`ENV_CHECK_MODE` (`full` or `static`), `ENV_CHECK_WORKTREE` (`1` when this is not the main checkout, a `cp -R` copy
included, which a configured `c.shared` FAILs; `0` in the main checkout; empty when git could not be read; the same under `--static`), `ENV_CHECK_PROJECT`
(the name `--compose-project` would print: empty when `e.project` withholds it, when it is unknown and under `--static`), `ENV_CHECK_ID`, `GOPROXY=off`, `GOTOOLCHAIN=local`,
`MISE_AUTO_INSTALL=0` (mise's `auto_install` setting, which per upstream jdx/mise `settings.toml` also turns off its exec and
not-found auto-install, so a shim never installs a missing version), `NO_COLOR=1`.
It fails closed: an unparseable line, a line with a control character other than tab (ESC, a mid-line CR, NUL…), a Unicode line
separator, a bidi control or a zero-width space included, is `FAIL <id>.protocol`, which echoes it as a double-quoted string cut to 80 characters, with `\` and
`"` escaped; like every row, text output then escapes its control characters and fix separators (`\r`, `\u001b`, `\u2014`, `\u002d`), so the output line still has one fix, and `--json` carries it raw; no lines is a FAIL (`could not start (missing interpreter in its #! line?)` when the check's `#!` interpreter is not there,
`could not run (<signal or error>)` when it was killed); a nonzero
exit without a FAIL line adds one (with the first stderr line, cut to 120 characters and escaped the same way, unquoted);
a timeout adds a WARN, "not a pass",
after any lines printed before it (so a FAIL printed before the timeout still counts).

## Wrapper

`templates/env-check` is a 29-line POSIX `sh` wrapper to copy into a repo as
`bin/env-check` (`chmod +x`). It runs the first regular file among `$LOOPS_BIN`, `$HOME/bin/loops` and
`loops` on PATH as `loops env-check "$@"` (through `node` when the file is not executable). Exit codes of its own:

| Exit | When | Output |
|---|---|---|
| 1 | an engine exists but `node -e 0` fails (`node` not on PATH, or an asdf/mise shim with no version set) | `FAIL d.tools  node not runnable here (...) — fix: ...` on stderr, nothing on stdout |
| 2 | `LOOPS_BIN` is set but is not a file, or a candidate is a dangling symlink | `env-check: LOOPS_BIN=<x> is not a file` or `env-check: <path> is a broken link (target missing)` on stderr, nothing on stdout; it never falls back to another engine |
| 3 | no engine is installed | a hint on stderr, `env-check: not run` on stdout; contributors without the engine can ignore it |

Any other exit code comes from the engine.

### Re-copy the wrapper after upgrading loops

A repo keeps running the copy it took, so a release that changes
`templates/env-check` reaches a consumer only when it copies the template again. 0.7.1 added exits 1 and 2; 0.8.0
changes the exit 3 hint. The CHANGELOG says when a release changes the template. Three steps:

1. Copy `templates/env-check` over the repo's `bin/env-check`, and `chmod +x` it.
2. When you adopt a 0.8.0 key, set `engine = ">=0.8.0"` in `.loops/env-check.toml`, so an older engine says it is too old.
3. Run `bin/env-check` from the main checkout, then from a worktree, and check both are clean.

## Run the static checks in CI

The composite action at `plugins/loops` runs `node bin/loops.mjs env-check --static --require-checks[=<ids>]` once,
with your checkout as its working directory, writes the rows to the job's step summary in a `text` fence, and
exits with the engine's code (0 clean, 1 a FAIL row, 2 a usage or config error). It needs node 18 or newer: with
node missing or older it exits 2 with `add actions/setup-node`. Inputs:

| Input | Default | Meaning |
|---|---|---|
| `working-directory` | `.` | the checkout to check, relative to `$GITHUB_WORKSPACE` (an absolute path stays absolute) |
| `require-checks` | empty | the ids for `--require-checks=<ids>`; empty runs bare `--require-checks` |

It has no outputs. Pin it, and every other action, by a 40-hex commit SHA:

```yaml
name: env-check
on: [pull_request]
permissions:
  contents: read
jobs:
  env-check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@34e114876b0b11c390a56381ad16ebd13914f8d5 # v4.3.1
      - uses: actions/setup-node@49933ea5288caeca8642d1e84afbd3f7d6820020 # v4.4.0
        with:
          node-version: "24"
      - uses: adambware/agentic-tools/plugins/loops@<40-hex-sha> # main as of <date>
        with:
          require-checks: a.pins.go
```

Replace `<40-hex-sha>` with a commit of this repo that has the action (0.8.0 or later), and `<date>` with the day
you took it, so a reader knows how old the pin is. To find the current one:

```sh
git ls-remote https://github.com/adambware/agentic-tools refs/heads/main
```

A shallow checkout (`actions/checkout`'s default `fetch-depth: 1`) is fine: `--static` reads the working tree and
one `git rev-parse`, never history. The rows appear in the step's log and on the run's summary page.
Windows runners are not supported (the action exits 2 there); use `ubuntu-latest` or `macos-latest`. Moving the pin
to a newer SHA is how CI gets a newer engine; a repo whose `.loops/env-check.toml` sets `engine = ">=0.8.0"` fails
with "update agentic-tools" on an older pin.

Without the action (or to run other flags), check out agentic-tools at a SHA into a side path and run its bundle,
directly or through your repo's wrapper copy, which runs `$LOOPS_BIN` when it is set:

```yaml
      - uses: actions/checkout@34e114876b0b11c390a56381ad16ebd13914f8d5 # v4.3.1
        with:
          repository: adambware/agentic-tools
          ref: <40-hex-sha>
          path: .agentic-tools
      - run: node .agentic-tools/plugins/loops/bin/loops.mjs env-check --static --require-checks=a.pins.go
      # or, with templates/env-check copied to bin/env-check:
      # - run: bin/env-check --static --require-checks=a.pins.go
      #   env:
      #     LOOPS_BIN: .agentic-tools/plugins/loops/bin/loops.mjs
```

Keep the side path out of what your checks read: `.agentic-tools` is untracked in your repo, so tracked-file globs
and `d.tracked` never see it. Add `.agentic-tools/` to `.gitignore` if a check of yours walks the working tree.
