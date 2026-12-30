# loops zone

Reference for `loops zone`, one of the three tools in the [loops plugin](../README.md). To install it, see
[Install](../README.md#install).

`loops --version`, `loops zone`, `loops env-check`. Node 18+, no install step. Exit codes: 0 ok,
1 an `env-check` FAIL, 2 usage or config error (the message goes to stderr).

Classifies a change against the repo's `risk-zones.md` (default `<repo root>/risk-zones.md`).

```bash
loops zone                      # merge-base diff vs origin/HEAD, origin/main, then main, plus dirty and untracked files
loops zone --committed --base origin/main
loops zone --paths a.go b/c.md  # skip git
git diff --name-only -z main... | loops zone --stdin -z --json
```

Flags: `--base REF`, `--committed` (leave out uncommitted and untracked files), `--paths P...`,
`--stdin [-z]` (newline or NUL separated), `--file F`, `--json`, `--explain` (one line per path
with the rows that matched). Renames count both sides; deletions count. Submodule pointer moves and
edits to tracked content inside a submodule count whatever `.gitmodules` or `diff.ignoreSubmodules` say (`ignore=all`
included); untracked files inside a submodule do not. A path with a line break, CR or NUL is rejected with exit 2
only when it comes from `--paths` or `--stdin`; filenames reported by git are classified as they are. `--stdin` exits 2 when `-z` does not match
the input: NUL in the input without `-z`, or newlines but no NUL with `-z`. An empty change prints
`zone: none`. In text and `--explain` output, a path that contains a control character (line break, escape, tab, DEL) is printed JSON-quoted, e.g. `"src/x\nzone: green"`, so a file name cannot add fake lines; plain names print unquoted, and `--json` is unchanged.

```
zone: red
prod: yes (l7: required; prod-touching: 2 paths; 1 unmatched (counted as no))
evidence: config, orchestration
driving rows:
  red  `.github/workflows/**`  2 paths: .github/workflows/ci.yml, .github/workflows/release.yml
paths: 9 (red 3, yellow 4 incl. 1 unmatched, green 2)
ship: /ship — red zone (<category>): full review + <one extra review chosen at L0>
judgment left to L0: <category>, <one extra review chosen at L0>; docs-only / trivial S0 rows;
  one-way changes (migration, deleted history, published release, public post) are red regardless
```

The zone is never in the exit code; read `--json` (`zone`, `prod`, `evidence`, `counts`,
`driving_rows`, `paths`, `ship`). The `ship:` line is the file's `## Ship prefix` bullet for the
zone, verbatim (a missing bullet is exit 2). When every path is green, an `alt:` line lists the
`docs-only` and `trivial S0` bullets for the triager to choose from.

## File format

The file format, parsed strictly (any violation is exit 2 with `file:line`):

- A header blockquote line containing `Schema version 1`. Other versions are rejected.
- A `## Zones` section with a table. Columns are found by name: `Glob`, `Zone`, `Prod`,
  `Evidence class`, `Why`. A row needs the full column count, a Zone of `green`, `yellow` or `red`,
  a Prod of `yes`, `no` or `?`, and at least one backticked glob in the Glob cell (other text in
  the cell is prose).
- Globs match repo-relative paths, case-sensitively. `*` is `[^/]*` (it matches dotfiles, unlike
  bash), `?` is one non-`/` character, `**/` is zero or more directories, any other `**` (such as a
  trailing `/**`) matches anything. `{a,b}` braces nest. `[...]`, `!`, a leading `/`, `{a..b}` and
  unbalanced braces are errors, so a typo cannot silently match nothing.
- A path takes the highest zone of every matching row; a path no row matches is yellow. The
  change takes the highest zone of its paths. A path is prod-touching if any matching row says
  `yes` or `?`; its evidence is the union of the matching rows' classes (minus `none`).
- A `## Ship prefix` section with `- <zone>: "<text>"` bullets (`red`, `yellow`, `green`, and
  optionally `docs-only` and `trivial S0`).
