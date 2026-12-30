> **About this sample.** Claude ran `/test-review:pr` on [fairbearlab/descry PR 53](https://github.com/fairbearlab/descry/pull/53), which was already merged.
>
> - Commit: `2d2c6c3` (squash of head `b1063f2`), compared with `5c0935f`
> - Date: 2026-12-30. Model: Claude Opus 5.6. Skill: test-review 2.0.0.
> - The code under review was itself co-written with Claude.
> - Claude also stood in for the user who asks for the review and agrees to run the tests. Raw output of both test runs: [pr-review-descry-53.evidence.txt](pr-review-descry-53.evidence.txt).
> - This is the second run. The first turned up gaps in the skill's instructions, which were fixed before this one. Nothing below this box was edited.

# Test Review: fix(check): RedactURL prints `<unparseable>` for misparsed credential URLs (#53)

## Verdict
**Tests look solid**
The regression tests fail on the old code by showing the leaked credential and pass on head. Both sides of the new `@` rule are pinned, and only nits remain.

## Change Inventory
| Changed unit | Change type | Tests in PR? | Pre-existing coverage? |
|--------------|-------------|--------------|------------------------|
| `check.RedactURL` / `redact`: credentials in opaque URLs, or in userinfo containing `/`, `?` or `#`, are no longer printed | fix | yes: 6 `TestRedactURL` rows, 4 `FuzzRedactURL` seeds and a new invariant | no: no earlier row or seed used these shapes |
| `check.RedactURL` / `redact`: a harmless literal `@` in the path, query or fragment now prints `<unparseable>` | change | yes: rows for path, query and a second `@`; the fragment is covered through the `#` password row | no |
| `check.RedactURL`: second `redact` pass, with the placeholder when a rendering does not redact to itself | new | yes: `%40 beside a space…` row and an idempotence seed. The `again != once` half has no test; the PR says no input was found that reaches it | partial: `FuzzRedactURLIdempotent` already stated the property |
| `CHANGELOG.md`, `TODOS.md`, `docs/OPERATIONS.md` | non-behavioral | no | no |

No tests were deleted. The description matches the diff, including the readability cost for URLs like `/users/@me`.

## Run Evidence
**Proven** — One bug fix: `RedactURL` printed credentials from URLs that `url.Parse` misreads. On old code, all six rows for those shapes fail on the assertion about the leak. On head they pass.

Run in detached worktrees with the pinned toolchain (`go version go1.26.10 linux/amd64`). Only `check/check_test.go` and `check/fuzz_test.go` were copied onto the old commit.

```
go test -race -count=1 -timeout 120s -v -run '^(TestRedactURL|FuzzRedactURL|FuzzRedactURLIdempotent)$' ./check/
```

Old code, `5c0935fb18a7864e8af6d264b195f53bd73c4a27` (the PR's base SHA), exit status 1:

```
check_test.go:52: RedactURL("https:user:secret@host/p") = "https:user:secret@host/p", want "<unparseable>"
check_test.go:52: RedactURL("https:ghp_token@host") = "https:ghp_token@host", want "<unparseable>"
check_test.go:52: RedactURL("https://user:12/34@host/p") = "https://user:12/34@host/p", want "<unparseable>"
check_test.go:52: RedactURL("https://user:12?34@host/p") = "https://user:12?34@host/p", want "<unparseable>"
check_test.go:52: RedactURL("https://user:12#34@host/p") = "https://user:12#34@host/p", want "<unparseable>"
check_test.go:52: RedactURL("https://tok/en@host/p") = "https://tok/en@host/p", want "<unparseable>"
```

Head, `b1063f2972761a785ce3b6bce00a7cc9846f7e19`, exit status 0:

```
--- PASS: TestRedactURL (0.00s)
--- PASS: FuzzRedactURL (0.00s)
--- PASS: FuzzRedactURLIdempotent (0.00s)
ok  	github.com/fairbearlab/descry/check
```

- `FuzzRedactURL` also fails on old code for the four misparse seeds (#13–#16), on the new "no stray `@`" invariant.
- Four other rows fail on old code, but they cover the behavior change and the second pass, so they are not counted as proof: second `@`, `@` in the path, `@` in the query, and `%40` beside a space.
- These additions pass on old code too and serve as extra guards: rows `scheme-less host:port…`, `opaque label without @…`, `escaped %40 in the path…` and `escaped %40 in the password…`; `FuzzRedactURL` seeds `a%40b%20c` and `//@@`; and all four new `FuzzRedactURLIdempotent` seeds.
- The fuzz targets ran on their seed inputs only. No open-ended fuzzing was done.

## Graded Findings
### What's done well
- `TestRedactURL` tests the exported function with literal expected outputs, one input per named row. A failure shows exactly what leaked.
- The rows guard against over-rejection as well as leaks: `localhost:8080`, `svc:api` and an escaped `%40` must still print. A fix that rejected every opaque URL would fail.
- The new `FuzzRedactURL` invariant checks the output for any stray `@`, so it covers shapes nobody listed. The old invariant returned early when `url.Parse` found no userinfo, which is why it missed this bug.
- The `%40 beside a space` row exercises the second pass specifically: the first pass accepts that input, so removing the second pass would print a literal `@`.

### Nits
- `check/fuzz_test.go`, file header — It still calls `RedactURL` "a thin wrapper over url.Parse + (*url.URL).Redacted()" whose failure mode is a parse failure. That is no longer true → mention the `@` rule and the second pass.
- `check/fuzz_test.go`, `FuzzRedactURL` — The new block already parses `got` into `g` and fails if it does not parse. The later `u2` re-parses and their error checks are now redundant → reuse `g`.
- `check/check_test.go` and `check/fuzz_test.go`, `// Value: protects=…; fails_when=…` comments — Each is one very long line of key=value text that is hard to read beside the short rows → one plain sentence, such as "first pass accepts this; net/url then prints %40 as @".

## Out of Scope (noted, not actioned)
- The `fuzz` job in `.github/workflows/perf.yml` runs `FuzzTargetLabel` but neither `RedactURL` fuzz target, so CI checks those only on their seeds.
