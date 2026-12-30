# loops TODOs

## Pending

- [ ] **loops: a failed truncate after a short write leaves the fragment and reports only `short write`** [P3 correctness]
  - **What:** In `appendRow` (`plugins/loops/src/lib/cli.ts`), when a write comes up short and the rollback `fstatSync`/`ftruncateSync` itself fails, the catch swallows it and the error reads only `short write`. The fragment stays in `loops.jsonl` and every later row is appended after it, so one line of history is corrupt with no message saying so.
  - **Why:** It needs a short write (full disk) plus a failed truncate, so it is rare, but the result is silent: the user is told to rerun, not to repair the file.
  - **Context:** Pre-existing since loops 0.1.0; raised by the Codex adversarial pass during the loops 0.2.1 ship (2026-10-03). Fix: when the rollback fails, report that the file needs repair (name the byte offset) instead of a plain short write.
  - **Depends on / blocked by:** None.

- [ ] **loops: sums of safe-integer token counts can still lose precision** [P3 correctness]
  - **What:** 0.2.1 requires each token count and `durationMs` to be a safe integer, but `session.ts` (context sums), `workflow.ts` (token sums) and `row.ts` (aggregates) add them without checking that the total stays safe. Two `MAX_SAFE_INTEGER` values give a silently rounded total with `bad_records` at 0.
  - **Why:** Not reachable with real data (counts are around 1e6), but it is the same class of drift the safe-integer rule was added to catch.
  - **Context:** Raised by the Codex adversarial pass during the loops 0.2.1 ship (2026-10-03). Fix: check `Number.isSafeInteger` on each running sum and count a record bad when it would push the total past it.
  - **Depends on / blocked by:** None.

- [ ] **loops: a symlinked `--out` syncs the link's directory, not the target's** [P3 correctness]
  - **What:** `appendRow` (`plugins/loops/src/lib/cli.ts`) opens `--out` through the symlink but syncs `dirname(out)`, the link's directory. When the target file is new, its directory entry is never synced, so a crash after exit 0 can lose the row.
  - **Why:** `loops.jsonl` is the only history, and this is the one way a run that exited 0 can still lose its row. The default path is not a symlink, so the installed launchd job is not affected; the README lists it under "Not covered".
  - **Context:** Raised by the Codex adversarial pass (labeled P1) during the third loops 0.2.1 ship (2026-10-03); the user chose to defer it. Fix: after the open, also sync `dirname(realpathSync(out))` when it differs from `dirname(out)`, inside `durably`, and drop the README caveat.
  - **Depends on / blocked by:** None.

- [ ] **loops: `syncDir`'s directory close can replace the fsync error or turn a best-effort skip into "not durable"** [P3 correctness]
  - **What:** In `syncDir` (`plugins/loops/src/lib/cli.ts`), `closeSync(dirFd)` runs in a bare `finally`. If `fsyncSync` throws EIO and the close also throws, the close error is reported instead. If the fsync fails with a best-effort code (ENOTSUP) and the close throws, the skip becomes `row written but may not be on disk`.
  - **Why:** Rare (it needs a failing close), but it misreports the cause, or fails a run that should be best effort.
  - **Context:** Raised by the Claude adversarial pass during the third loops 0.2.1 ship (2026-10-03); the user chose to defer it. Fix: guard the close the way `appendRow` does, rethrowing a close error only when the fsync succeeded, and add a mocked-`closeSync` test.
  - **Depends on / blocked by:** None.

- [ ] **loops: parse Agent-tool subagent transcripts into `session_tokens`** [P2 correctness]
  - **What:** `session_tokens` (`plugins/loops/src/lib/session.ts`, `row.ts`) reads main-thread transcripts only; read `<session>/subagents/*.jsonl` too, crediting the parent session's project.
  - **Why:** `tokens_per_merged_pr` understates subagent-heavy work. 0.3.0 documents the gap in the README, the CHANGELOG and the `RepoWindow` comment but does not close it.
  - **Context:** Workflow agents already count in `workflow_tokens`, so the new reader must not double-count them (they are not Agent-tool subagents). Check the transcript layout against real data first. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** M
  - **Depends on / blocked by:** None.

- [ ] **loops: bound the `gh` search to the window and the run's day** [P3 correctness]
  - **What:** In `fetchMergedPrs` (`plugins/loops/src/lib/repos.ts`) query `merged:<since-1d>..<now day>` instead of `merged:>=<since day>`.
  - **Why:** The search is by UTC day, so a PR merged just before `since` on the same day is fetched and filtered, and a PR near the day boundary can be missed. A rerun with an earlier `--now` also over-fetches everything after it, and can hit the `PR_LIMIT` refusal for no reason.
  - **Context:** Filtering to the millisecond already happens after the fetch; this only narrows what `gh` returns. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: `FIX_TITLE` misses "Fixes ..." and "Fixed ..." titles** [P3 correctness]
  - **What:** `FIX_TITLE` in `plugins/loops/src/lib/repos.ts` matches `fix` with a word boundary, so "Fixes ..." and "Fixed ..." are not counted as fix PRs.
  - **Why:** `fix_prs` and the escape proxy undercount for repos that use those verb forms.
  - **Context:** Extend the pattern to `fix(es|ed)?` and add title cases to `repos.test.ts`. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: show `gh` stderr in the failure warning; correct the stale one-call and worst-case notes** [P3 diagnostics]
  - **What:** The catch in `plugins/loops/src/lib/cli.ts` prints only the first line (`Command failed: <cmd>`) of the error. Print the stderr instead, and fix the comment "One gh call per repo" (now two: `repo view`, then `pr list`); state the stalled-repo worst case (about 10 minutes: two 5-minute calls) in the README's timeout sentence.
  - **Why:** The warning names the command but not why it failed (no auth, rate limit, not found), so the operator has to rerun by hand to find out.
  - **Context:** Keep the warning to one line per repo; truncate the stderr. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: `runGh` should append to `PATH`, not prepend** [P3 safety]
  - **What:** `runGh` (`plugins/loops/src/lib/repos.ts`) puts `/opt/homebrew/bin:/usr/local/bin` ahead of the inherited `PATH`. Append them instead.
  - **Why:** launchd's `PATH` has no `gh`, so the extra dirs are a fallback; prepending lets a binary in those dirs shadow the one the user's own `PATH` selects.
  - **Context:** Appending still finds `gh` under launchd. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: warn when a configured repo path is not an existing directory** [P3 correctness]
  - **What:** `loadConfig` / `ownsProject` (`plugins/loops/src/lib/repos.ts`) accept any `path`. Warn when it is not an existing directory, and consider `realpath` so case and symlink differences still match.
  - **Why:** A mistyped or moved path makes the repo read as zero sessions, so `tokens_per_merged_pr` is `null` with no hint why.
  - **Context:** The path is compared with the encoded project dir names, so the check needs to run on the config path, not the transcripts. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: escape-proxy file classification gaps** [P3 correctness]
  - **What:** In the ignore rules of `plugins/loops/src/lib/repos.ts`: stop counting every `.txt` as docs (`CMakeLists.txt` and `requirements.txt` are build inputs); add the Go and Python test patterns (`_test.go`, `test_*.py`, `*_test.py`) and `fixtures/` directories; exclude non-npm manifests (`go.mod`, `Cargo.toml`, `pyproject.toml`, `setup.cfg`, `Gemfile`, `*.gemspec`, `build.gradle`, `pom.xml`, `composer.json`).
  - **Why:** Files every PR touches, or files that are not production code, make PRs look like they caused later fixes. This is the failure the 0.3.0 rules were added for, for repos that are not npm projects.
  - **Context:** `escape_ignore` in the config works around it per repo until this lands. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: `gh pr list` counts PRs merged into any base branch and bot PRs** [P3 correctness]
  - **What:** `fetchMergedPrs` (`plugins/loops/src/lib/repos.ts`) lists every merged PR. Consider `--base <default branch>` and excluding `[bot]` authors.
  - **Why:** A PR merged into a feature branch, or a dependency bot's PR, counts as a merged PR and a candidate for blame, which changes the denominators of the per-PR ratios.
  - **Context:** Decide whether stacked-branch PRs count before changing it. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: stricter config validation** [P3 correctness]
  - **What:** In `loadConfig` (`plugins/loops/src/lib/repos.ts`): reject unknown keys; reject `escape_ignore` entries starting with `/` or `./` (they never match); make the duplicate-slug check case-insensitive; stop `SLUG` allowing a leading `-` segment.
  - **Why:** A typo'd key (`escape_ignored`) or an entry that cannot match is silently ignored, and the numbers are wrong with no signal.
  - **Context:** Refuse the config with a message naming the entry, as the other validation errors do. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: `escaped()` blames PRs with identical `mergedAt` both ways** [P3 correctness]
  - **What:** `escaped` (`plugins/loops/src/lib/repos.ts`) compares `mergedAt` only. Two PRs merged in the same millisecond are both blamed, and a fix with the same timestamp as its target never matches. Break ties by PR number and add a test.
  - **Why:** Rare with real data, but the result depends on array order, so a rerun can differ.
  - **Context:** PR numbers are monotonic in merge order on one repo. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: attribute sessions to a repo by the transcript's recorded `cwd`, not the encoded dir name** [P3 correctness]
  - **What:** `ownsProject` (`plugins/loops/src/lib/repos.ts`) matches the encoded project dir name. Its `--claude-worktrees-` prefix also matches `<repo>/.claude/worktrees-foo` siblings, `/r/a-b` and `/r/a/b` encode to the same name, and Claude Code truncates names over 200 characters with a hash. Read the `cwd` each transcript records instead.
  - **Why:** The encoding is lossy, so a session can be credited to the wrong repo or to none.
  - **Context:** Needs `cwd` kept on the session and run records (`session.ts`, `workflow.ts`); the Workflow run records its own project. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** M
  - **Depends on / blocked by:** None.

- [ ] **loops: kill a hung `gh` with `SIGKILL`** [P3 reliability]
  - **What:** `runGh` (`plugins/loops/src/lib/repos.ts`) passes `timeout` to `execFileSync`, which sends `SIGTERM`. Pass `killSignal: "SIGKILL"`.
  - **Why:** A `gh` that ignores `SIGTERM` can still block the weekly job past the timeout.
  - **Context:** One option on the call; no test is practical beyond a fake runner. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: a rename or access loss between `gh repo view` and `gh pr list` can still read as quiet** [P4 correctness]
  - **What:** `fetchMergedPrs` makes two `gh` calls. If the slug stops resolving between them, `pr list` answers `[]` with exit 0. A single GraphQL query would close it.
  - **Why:** Theoretical: the window is seconds wide.
  - **Context:** Not worth a rewrite unless it is seen. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** M
  - **Depends on / blocked by:** None.

- [ ] **loops: a Workflow run copied into another project's dir takes the project of whichever copy wins the tie** [P3 correctness]
  - **What:** In `plugins/loops/src/lib/workflow.ts`, a run copied into another project's directory is deduped to one record, and the winner (by the tie-break) sets the project. Keep the origin's project.
  - **Why:** Per-repo workflow runs and tokens are credited to the wrong repo.
  - **Context:** The origin is the project dir of the run's own `cwd`, once that is read. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: a session record with a bad context and a bad `output_tokens` counts twice in `bad_records`** [P4 correctness]
  - **What:** In `plugins/loops/src/lib/session.ts`, one record with both an invalid context field and an invalid `output_tokens` adds 2 to `bad_records`.
  - **Why:** Cosmetic: `bad_records` is a drift signal, and an overcount only makes it louder.
  - **Context:** Count once per record. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: test gaps from the 0.3.0 review** [P3 test-coverage]
  - **What:** Add tests for: `local = sessions || runs` with only one of the two present (only both-or-neither is tested); per-message session tokens when a session straddles the window; the `isBookkeeping` alternatives and a bare `~` path; the `resolves it to nothing` error arm in `repos.test.ts`.
  - **Why:** These branches shipped with no test that fails when they are broken.
  - **Context:** `row.test.ts`, `repos.test.ts`, `session.test.ts`. Deferred from: loops 0.3.0 ship review (2026-10-13).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops env-check: WARN a workflow job that runs Go with no `setup-go` (0.8.0 item B7, cut)** [P1 features]
  - **What:** A job whose `run:` lines invoke `go`, `golangci-lint` or `goreleaser` at command position (start of a line or after `&&`, `;`, `|`), with no `actions/setup-go` step, is `WARN a.pins.go.setup job <name> uses the runner's Go`, fix: add an `actions/setup-go` step reading the pinned version. Runs only when a go `[[pins]]` entry exists; its own id keeps it from satisfying `--require-checks=a.pins.go`. Skips `container:` jobs and jobs using a local `./` composite action.
  - **Build specifics (normative, from the 0.8.0 Eng phase):** parse workflows with `yaml`. `actions/setup-go`, `jdx/mise-action` and `asdf-vm/actions` steps count as setup; job-level `uses:` (reusable workflow) jobs are skipped. Tests: `cargo build` does not match; a `container:` job is skipped.
  - **Why:** A job that runs the runner's preinstalled Go ignores every pin, so `a.pins.go` can PASS while CI builds with another version. It was a pilot ask in the 0.7.1 review.
  - **Context:** Cut from 0.8.0 PR B by the owner decision of 2026-11-10: may-slip items are cut to TODOs unless trivial, and after 0.8.0 the engine is in maintenance mode, so this lands only when a pilot hits it. Spec from the 0.8.0 plan's PR B list. In the 0.8.0 plan, PR C's required-id matching never lets `a.pins.go.setup` satisfy `a.pins.go`, so the id is reserved for this check.
  - **Deferred from plan:** the loops 0.8.0 release plan (`releases/0.8.0-plan.md` in the loops plan home), PR B item B7; deferred as P1 by the owner at PR B's /ship on 2026-11-10.
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops env-check: compose `${VAR:?}` test mode and placeholder injection** [P2 features]
  - **What:** A `[compose]` test mode that gives a required variable (`${VAR:?}` or `${VAR?}`) a placeholder value, so `docker compose config` can resolve the project name when the real secret is not in `.env`.
  - **Why:** Today a required variable that is unset in a checkout makes the probe fail with kind `interp`, and the name cannot be read in CI or in a fresh worktree.
  - **Context:** Cut from loops 0.8.0 by the owner decision of 2026-11-10: may-slip items are cut to TODOs unless trivial. After 0.8.0 the engine is in maintenance mode, so this lands only when a pilot hits it. 0.8.0 reads only the variable's name from the error and tells the user to set it.
  - **Effort:** M
  - **Depends on / blocked by:** None.

- [ ] **loops env-check: run `[[local]]` checks in parallel (J5)** [P3 features]
  - **What:** Run independent `[[local]]` checks at the same time, with a bounded worker count, keeping the output order of the config.
  - **Why:** A repo with many slow locals runs them one after another.
  - **Context:** Cut from loops 0.8.0 by the owner decision of 2026-11-10: may-slip items are cut to TODOs unless trivial. After 0.8.0 the engine is in maintenance mode, so this lands only when a pilot hits it. The supervisor now owns one run dir per check, so parallel runs do not share state, but the output order, the `needs` chains and the Docker probe sharing (next entry) need design.
  - **Effort:** M
  - **Depends on / blocked by:** The shared daemon probe (B9) entry, if rows are to depend on each other.

- [ ] **loops env-check: row dependencies and a shared daemon probe (B9)** [P3 features]
  - **What:** Let one row depend on another, or probe the Docker daemon once and share the answer, so every Docker-dependent `[[local]]` stops re-probing it and SKIP chains stop depending on convention.
  - **Why:** Each Docker local pays for its own daemon probe, and the SKIP chain between them is kept by hand.
  - **Context:** B9 from the Compose + Go pilot list. Not in 0.8.0 scope.
  - **Effort:** M
  - **Depends on / blocked by:** None.

- [ ] **loops env-check: per-directory `a.local` probes and GOTOOLCHAIN "will download" (B6)** [P3 features]
  - **What:** Give `a.local.<tool>` a per-pin directory, and stop forcing `GOTOOLCHAIN=local`, so a Go module in a subdirectory reports what `go` there would select and the "will download" case is seen.
  - **Why:** The probe runs at the repo root and reports the installed go, not the toolchain the module would pick.
  - **Context:** B6 from the Compose + Go pilot list; the probe sets `GOTOOLCHAIN=local` on purpose so it never downloads.
  - **Effort:** M
  - **Depends on / blocked by:** None.

- [ ] **loops env-check: detect an ambiguous mise shim** [P3 correctness]
  - **What:** Extend the ambiguous-shim WARN, which covers asdf shims, to mise shims: a command provided by more than one mise tool.
  - **Why:** 0.8.0 warns for asdf only. The stray copy behind a mise shim goes unreported.
  - **Context:** Cut from 0.8.0 PR B: mise shims are not checked, and the CHANGELOG says so. Needs a captured example of a mise shim with two providers first.
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: the env-check wrapper needs a host `node` for container-only repos (B8b)** [P3 features]
  - **What:** Let the wrapper `templates/env-check` run the engine without a runnable host `node`, or give a clear skip, for repos that run all Node work in containers.
  - **Why:** The wrapper reports `d.tools  node not runnable here` (exit 1) on a host without node, which is clear but still a block.
  - **Context:** B8 from the Compose + Go pilot list. The exit 3 hint half shipped in 0.8.0 (it carries the install line and the README URL).
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops env-check: `redactHome` rewrites `$HOME` inside fix commands (B10b)** [P3 cosmetic]
  - **What:** Leave a home path inside a copy-paste fix command as written, and redact it only in messages.
  - **Why:** The `~` form still works in a shell, but a fix with a quoted path or a flag glued to it can read wrong.
  - **Context:** B10 cosmetic note from the Compose + Go pilot list. See also the `redactHome` glued-token note in the 0.7.2 review-notes entry.
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops env-check: children a `[[local]]` check leaves after a NORMAL exit (F18)** [P3 correctness]
  - **What:** After a check exits normally, sweep its process group and descendants too, as the timeout and interrupt paths do.
  - **Why:** 0.8.0 kills the group only when a check is cut short, so a daemon the check started and left running survives a normal exit. A double-forked daemon already reparented to init stays out of reach on every path.
  - **Context:** Named in the 0.8.0 README as the remaining gap. Needs a rule for which leftovers are meant to stay (a check that starts a dev server on purpose).
  - **Effort:** M
  - **Depends on / blocked by:** None.

- [ ] **loops env-check: `d.node_modules` lockfile exclusion (fixture lockfiles)** [P3 features]
  - **What:** Add a key to leave named `package-lock.json` files out of `d.node_modules`, for example test fixtures.
  - **Why:** Every tracked lockfile counts, so a fixture's lockfile with no `node_modules` beside it reports a difference.
  - **Context:** Accepted in the 0.8.0 eng review and documented in the README. Add the key when a pilot hits it. Also open: a package deleted by hand while the hidden lockfile still lists it passes; a stat per package would catch it.
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: Windows runners** [P3 features]
  - **What:** Make the engine and the composite action run on Windows runners.
  - **Why:** The action exits 2 on a Windows runner today, and the supervisor depends on POSIX process groups and `ps`.
  - **Context:** Not in 0.8.0 scope.
  - **Effort:** L
  - **Depends on / blocked by:** None.

- [ ] **loops: a `loops ci-init` generator** [P3 features]
  - **What:** A command that writes the workflow file for the composite action, and the `.loops/env-check.toml` stub, from the repo's pins.
  - **Why:** The README gives a complete workflow to copy, and each repo edits it by hand.
  - **Context:** Not in 0.8.0 scope.
  - **Effort:** M
  - **Depends on / blocked by:** The 0.8.0 composite action.

- [ ] **loops env-check: `d.entrypoints` auto plus an extra list, and pre-commit `language: script` hooks (D5, pilot list B7)** [P3 features]
  - **What:** Accept `entrypoints = ["auto", "./extra"]`. Have auto also read `.pre-commit-config.yaml` hooks with `language: script`, only under `repo: local`, so a remote hook repo's script path is ignored.
  - **Why:** A pilot could not keep auto detection and add one entrypoint it misses, and its pre-commit script hooks are not checked.
  - **Context:** Cut from loops 0.8.0 PR D (may-slip items became TODOs). Tests to add: auto plus a list, a local script hook is read, a remote repo's script hook is ignored. Land it when a pilot hits it.
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops: engines node >=18 and a Node 18/24 CI matrix (D6)** [P3 packaging]
  - **What:** Add `engines: node >=18` to `package.json` and run `loops-ci` on Node 18 and 24.
  - **Why:** CI runs Node 24 only, with no `engines` field, while the action accepts Node 18.
  - **Context:** Cut from loops 0.8.0 PR D: no Node 18 was available to verify. The source has no APIs known to need Node 20 (checked by grep) and vitest 2 supports Node 18. Try it in a CI-only PR.
  - **Effort:** S
  - **Depends on / blocked by:** None.

- [ ] **loops 0.7.2 review-notes backlog: fix the ones a pilot hits** [P3 correctness]
  - **What:** INFORMATIONAL notes below the blocking floor in the 0.7.1 (PR #27) and 0.6.0 (PR #25) reviews, not fixed in either PR. Fix one when a pilot hits it; leave the rest. Line numbers are as reviewed.
    - From PR #27: `pins.ts:328` the go.mod guard is lexical, so a committed symlink (folder or go.mod) still reads outside the checkout, as does every pin source; `pins.ts:305` a SHA or branch ref reads as the current release for every DEFAULTS rule (asserted on purpose in `pins.test.ts`); `proc.ts:166` `redactHome` no longer redacts a home glued to a flag or token (`-I$HOME/inc`, `pkg@$HOME`), which 0.7.0 did; `env-check.ts:136` a tab in a `[[local]]` message or fix now prints as a literal `\t`, undocumented; the CHANGELOG's 0.7.1 entry is labeled fixes-only but adds implicit pin sources, the mise fallback and the process-group supervisor; `env-checks.ts:230` the mise fallback ignores PATH order (mise shims, then an unresolved asdf shim, then a system copy PASSes, though mise's fallback reaches the failing asdf shim); `env-checks.ts:223` the inactive-state regex matches anywhere in stderr, so a config path containing that phrase enables the fallback; `pins.ts:394` `install-mode: ""` is read as non-binary, a false FAIL (closed by 0.8.0 PR B, item B8); `env-check.ts:75` a worktree path containing a newline reads as moved, a false FAIL; `pins.ts:330` a versionless golangci-lint-action step with `install-mode: none` FAILs with no hint about install-mode; `pins.test.ts:855` a "Value" header sits above the wrong test.
    - From PR #25, still open after 0.7.1 (which fixed its later notes 1, 2, 4 and 8; line numbers here are not given, since `pins.ts` has moved since): in `compose-config.ts` a Docker-compatible shim without Compose (podman-docker, exit 125) FAILs `e.project` instead of SKIP, with fix text that cannot clear it (deferred from 0.8.0 PR A, item A6: the plan builds the SKIP matcher only from captured podman-docker stderr, and none was captured, so the wording is not guessed; a bare exit 125 must still FAIL); in `pins.ts`, for a workflow block-scalar input the unsupported-form line is the scalar's start line; the README's `b.containers` wording merges failed and non-numeric `git log` output, which the code distinguishes; the `readSource` prefix repeats the file the message already names; the Dockerfile directive scan continues past unknown `# name=value` lines and treats an empty `# escape=` as a change (a false FAIL; a non-default escape is already rejected); setup-python's free-threaded `3.13t` is an unsupported FAIL; the `b.containers` FAIL for a failed or garbled `git log` has no fix text; a setup-* range input is an INFO row until `a.range` lands (by design; 0.8.0 PR B checks it under the opt-in `range = "check"`); `pins-matrix.test.ts` checks kind names and files, not the pin, range and "anything else" columns the docs imply; a tracked `[compose]` input missing on disk (sparse checkout) is a FAIL that cannot be cleared from inside that state.
  - **Why:** None blocks a release, and most are narrow or a false FAIL. They live only in two PR bodies, so 0.8.0 scoping would not see them.
  - **Context:** Recorded in the "Review notes" sections of PR #27 and PR #25. Check that a note still reproduces before fixing it.
  - **Effort:** S each
  - **Depends on / blocked by:** None.

- [ ] **loops `zone`: subdirectory `--paths` and hardcoded L0/L7 wording** [P3 correctness]
  - **What:** (1) `zone --paths` run from a subdirectory classifies the paths as given, without rebasing them onto the repo root (`zone-cli.ts:124`), so `cd src && loops zone --paths foo.ts` matches `foo.ts`, not `src/foo.ts`. (2) The `l7: required` line and the "judgment left to L0" lines are hardcoded (`zone-cli.ts:60,76`) instead of read from `risk-zones.md`, so a repo that words its levels differently gets the engine's wording. (3) Closed by 0.8.0 PR C: an all-SKIP run stays `WARN x.none`, exit 0, by default, and the opt-in `env-check --require-checks` (the composite action passes it) makes it `FAIL x.none`, exit 1.
  - **Why:** (1) gives a wrong zone with no error; (2) lets the output drift from the repo's own policy file; (3) was closed by PR C.
  - **Context:** Found in the 2026-11-04 audit of the loops project. For (1), resolve each path against the cwd, then make it relative to the repo root, and refuse one outside the repo.
  - **Effort:** S
  - **Depends on / blocked by:** None.

## Completed

- [x] **loops 0.8.0 backlog: features the 0.7.1 pilots asked for** [P2 features]
  - Done: all eight items are decided. Shipped in loops 0.8.0: `[[pins]] range = "check"`, optional pin sources, the `local` severity table, `[[local]] needs` (skip when absent) and the `d.node_modules` check. Cut to their own entries: the workflow that runs Go with no `setup-go`, the compose `${VAR:?}` test mode, and parallel `[[local]]` checks. The 0.7.1 review leftovers on the supervisor are handled too: it sends SIGTERM with a 2 s grace, forwards SIGINT, and cleans up after a lost supervisor. Node 18 support (D6) was cut to its own entry.
  - **Completed:** 2026-11-12 (loops 0.8.0)

- [x] **loops 0.8.0: gaps a later pilot found migrating a Compose + Go repo to env-check (B1-B10)** [P2 features]
  - Done: B1-B3 (PR A), B4, B5 and B10's pin-disagreement probe (PR B), and B8's exit 3 hint (PR D: it carries the install line and the README URL). The still-open pieces each have their own entry: B6 as per-directory probes, B8b, B9, and the `redactHome` cosmetic note under B10 (B10b). This list's B7 (`d.entrypoints` auto plus a list) did not ship; it has its own entry (0.8.0 item D5).
  - **Completed:** 2026-11-12 (loops 0.8.0)

- [x] **loops `e.project`: one worktree's broken Compose file withholds the name in every other worktree** [P2 policy]
  - Done: the D14 policy decision went to keep. A peer checkout's failed probe (a peer worktree, or the main checkout seen from a worktree) is one `WARN e.project` per peer, the name is kept, and `--compose-project` prints the WARN on stderr with its exit unchanged. The main checkout's derived name is held when its probe fails, and an uninterpolated fallback read (`--no-interpolate --no-normalize`) holds a broken peer's literal or `.env` name. Also new: a `${VAR:?}` failure names the variable, the dirname clash with the main checkout names both paths, and `[compose] main_project` / `main_files` (pilot gaps B1-B3). A shell-only peer name stays the documented residual case.
  - **Completed:** 2026-11-10 (loops 0.8.0 PR A)

- [x] **loops 0.7.1: re-copy `templates/env-check` into the pilot repos** [P1 follow-up]
  - Done: the wrapper went to five repos, two public (descry, rolodex) and three private. Each got the template byte-for-byte (`git hash-object` a88ab6e4), and each wrapper exited 2 for `LOOPS_BIN=/nonexistent`, 2 for a dangling `LOOPS_BIN` symlink, and 1 with no `node` on PATH. rolodex PR #43 (e5adddb0; also bumped Go to 1.26.10 past a stale golangci-lint v2.1.6), descry PR #48 (5dc6cfa4). The private repos got the same change, and one of them also had its Go pins aligned and a CI pin guard added. The same pass applied each repo's risk-zones re-zone.
  - **Completed:** 2026-11-09

- [x] **loops env-check: `d.tracked` FAILs a deletion being committed in a `git commit -a` pre-commit hook** [P2 correctness]
  - Done: owner decision D-IDX (contract-4). `gitEnv` keeps `GIT_INDEX_FILE` when it names a file directly in this checkout's own git-dir; git-dir discovery runs without it. A real-hook test runs `commit -a` with a deletion in the main checkout and a linked worktree.
  - **Completed:** 2026-11-04 (loops 0.7.1)

- [x] **loops env-check: `safe.directory` passed through env makes env-check exit 2 "not a git repository"** [P2 correctness]
  - Done: owner decision D-CFG (regressions-1). `gitEnv` keeps `GIT_CONFIG_PARAMETERS` and `GIT_CONFIG_COUNT` (with its `GIT_CONFIG_KEY_n`/`GIT_CONFIG_VALUE_n`) and drops `GIT_CONFIG`, as git's `prepare_other_repo_env` does.
  - **Completed:** 2026-11-04 (loops 0.7.1)

- [x] **loops: install the weekly launchd job and run the kickstart proof** [P1 ops]
  - Done: `~/bin/loop-metrics` links into a persistent `main` worktree; the plist runs Mondays 09:00 with an absolute node path. The kickstart exited 0 and wrote a fresh row, and a jq recount of `w7.workflows` matched it exactly. The stable checkout was fast-forwarded to 0.2.1 after PR #18.
  - **Completed:** 2026-10-01 (installed), 2026-10-06 (on 0.2.1)

- [x] **loops: parser hardening from the final adversarial round** [P2 correctness]
  - Done (loops 0.2.1): an empty `uuid` or `message.id` is absent (an empty `message.id` falls back and counts bad); token counts must be non-negative safe integers; a future mtime is not live; unknown or non-object `workflowProgress` entries count as drift; the history file's dir (and any dirs made for it) is fsynced every run, best effort where directories cannot be synced; a failed sync says "row written but may not be on disk" and still prints the row. Tests added for `better()`'s path tie-break and, via a mocked `node:fs`, the short-write truncate and both sync-failure paths.
  - **Completed:** loops 0.2.1 (2026-10-03)
