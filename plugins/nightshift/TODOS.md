# nightshift TODOs

## Pending

- [ ] **`lock.stress.test.ts` fails CI at random — the substitution bound assumes injections are serialized with recovery** [P2 test-robustness]
  - **What:** `never lets two processes into the critical section` asserts `total.substitutions <= injected` (`src/lib/lock.stress.test.ts:207`) after injecting 25 abandoned locks into a live 8-child contention run. It intermittently observes 26. Reproduced locally 1-in-3 on 96a9b1c and 2-in-4 on cf5c7bc, and it reddened `nightshift-engine` on PR #13 with the identical `expected 26 to be less than or equal to 25`.
  - **Why:** It is a false alarm on a load-bearing safety test, which is the worst kind: the assertion that actually proves mutual exclusion — `total.violations === 0` — passes every time, including on the failing runs. A test that cries wolf on the recovery mutex trains everyone to re-run CI, which is exactly how a real de-serialized-recovery regression would get waved through.
  - **Context:** Pre-existing, untouched since `d55fc59` (A1). Surfaced during the PR #13 second review round, 2026-08-23, and confirmed NOT caused by that round — the round touches no lock code, and the failure reproduces on the parent commit. The likely mechanism is that the injector is not synchronized with the recovery mutex it is probing: `injectAbandonedLock` overwrites the lockfile on a fixed 60ms cadence, so an injection landing between a recoverer's stale-check and its write yields a second legitimate substitution for one injection. That is a harness race, not a lock defect.
  - **Depends on / blocked by:** None. The fix must keep the signal the bound exists for — the file header puts a de-serialized recovery at roughly 7x the injected count, so a tolerance well below that still detects it while surviving one straggler. Do not simply delete the bound.

- [ ] **`dedupe` reads before `record` locks — concurrent runs can both log a finding as new** [P1 correctness]
  - **What:** The workflow's stateful chain is `validate && dedupe && record && rollup`, four separate processes. `bin/dedupe` reads the current findings store to classify each candidate `new` / `recurring` / `suppressed` and writes `decisions.json`; only `bin/record`, a process later, takes A1's per-repo lock. Two concurrent runs of the same repo+lane can therefore both read the store before either writes, both classify the same candidate as `new`, and then serialize only the appends — producing two `new` decisions for one `dedupe_key`.
  - **Why:** The findings store folds last-write-wins per `dedupe_key`, so the FINDING list stays correct; the corruption is in the counts. Both runs stamp `confirmed` in their own run rows and both feed the FPR denominator, so the one number the digest and the dashboard exist to report drifts, silently and unrepeatably. Read-classify-write is a wider window than the interleaved-writes case `a7-ops-launcher.md` already reasons about: `bin/record`'s lock closes the write race, not this one.
  - **Context:** Raised against `nightshift.workflow.js:244` during the PR #13 review, 2026-08-23. `docs/v3/a1-run-isolation.md:31-32` does specify a per-repo lockfile "held for the whole durable phase", which is exactly what this is missing. Verified by reading the chain: `dedupe.mjs` has no lock acquisition at all and `record-run.ts:143` is where the lock is first taken. NOT fixed in PR #13 because the fix is the launcher-held lock that `a7-ops-launcher.md:343-356` deliberately defers, for a reason that still stands: A1's lock identifies its holder by a LIVE pid, so holding one across four `bin/` invocations and an hours-long headless run needs a companion holder process — a new `bin/lock --hold` with its own stale policy. Precondition is two concurrent runs of the same repo+lane, which `ns run --due` cannot produce (it is sequential) — it takes two operators, or two terminals.
  - **Depends on / blocked by:** None, but it IS the launcher-held-lock decision. Decide it with the first real concurrent run in front of you, as A7 says.

- [ ] **The dashboard verdict strip still derives failed runs from cost rows alone** [P2 correctness]
  - **What:** `latestFailedRuns` (`src/lib/dashboard-run.ts:340-364`) and `computeHygiene` (`:853`) decide what "needs you" by looking only for cost rows with `status: "error"`. A run row with `reviewed: 0` — which `runRowShortfall` now correctly renders as FAILED on the repo header — is invisible to them, so it counts as a *recovery* that clears an older cost-error alarm.
  - **Why:** The strip is the first thing on the living document and the only part most mornings get read at all. A repo whose one problem is a reviewed-nothing run can show "Nothing needs you" while the repo line directly beneath it says FAILED — the page contradicting itself, in the direction of false calm.
  - **Context:** Surfaced while fixing the lane status line during the PR #13 review, 2026-08-23. Same class of bug, one level up: two surfaces deciding "did this run succeed" independently. The fix is to feed `runRowShortfall` into the verdict/hygiene inputs the same way the lane line now does. Deliberately not done in that pass because the finding scoped to the status line, and changing `latestFailedRuns` alters four dashboard fixture snapshots plus the `failed-run verdict is cleared by a later successful run` suite — real work that deserves its own diff.
  - **Depends on / blocked by:** None.

- [ ] **`ns digest` spends real money and records no cost row** [P2 cost-accounting]
  - **What:** `cmd_digest` (`plugins/nightshift/bin/ns`) invokes `$CLAUDE_BIN -p` for a real model call but never calls `bin/record-cost.mjs` — the only two call sites are the run path and `ns cost add`. A live digest run on 2026-08-23 cost roughly $0.30-1 and left `costs.jsonl` at 5 rows, zero of them digest rows.
  - **Why:** Same class as the orphan-spend gap already known for runs, but worse: this spend is not merely unjoined to a run row, it is never written at all. `ns status` and the dashboard cost trend under-report every week the operator produces a digest.
  - **Context:** Found by the first live `ns digest` run during /ship of 3.0.0. Deliberately NOT fixed there because it needs a design call that should not be improvised at ship time: a digest is not a run, so what `run_id` and `lane` does its cost row carry, and does it belong in `costs.jsonl` at all or in a separate ledger? The sibling parser defect found by the same run WAS fixed in 3.0.0.
  - **Depends on / blocked by:** None. Touches A2 (`record-cost`) territory.

- [ ] **queue.jsonl scaling + last-write-wins correctness** [P3 prerequisite]
  - **What:** Before P3 builds the stateful backlog, decide queue.jsonl's growth + concurrency story — monthly sharding OR a `bin/rollup` compaction step (fold to one live record per `dedupe_key`) — and add a `ts` tiebreaker so "last-write-wins per `dedupe_key`" is well-defined after a branch merge.
  - **Why:** Append-only + LWW-per-key means superseded records accrete forever, and rendering `backlog.md` folds the whole file every triage (the review's `scale-1` concern, now on the product's most-read+written file). Without a `ts` tiebreaker, "last write" is line-order-dependent post-merge = nondeterministic triage state.
  - **Context:** Surfaced by /plan-eng-review (perf) + Codex outside-voice (#9). queue.jsonl is introduced in D5/P3 of `nightshift-vision.md`. Reuse the `daily.jsonl` ts-max-wins pattern + monthly-shard convention already in `run-loop.md` (the same `ts` fix is recorded as completed for daily.jsonl below).
  - **Depends on / blocked by:** P3 (backlog). Not in the spike's path.

- [ ] **Lane-polymorphic backlog data model** [P3b design gate]
  - **What:** Before the lane-agnostic core (P3b) + opportunities lane (P4), design how ONE backlog substrate holds heterogeneous lanes. Four specifics: (a) simplify the state machine — `new | accepted | deferred_until | dismissed` (drop redundant `triaged`, which is both a state and a transition); (b) split `candidate / verified / accepted` instead of one `confirmed` (means survived-refutation for security, subjective for design, ~nothing for opportunities); (c) lane-normalize scoring — RICE fits roadmap bets, not security defects; (d) dismissal expiry / content-or-version binding so a substantially-changed surface resurfaces instead of being suppressed forever by `dedupe_key`.
  - **Why:** D6 claims "adding a lane = agent + manifest + verify policy, never engine surgery." That holds only if the backlog record is generic enough for these differences up front. Designing it after security+design are wired risks the exact engine surgery D6 promises to avoid.
  - **Context:** Surfaced by Codex outside-voice (#8/#10/#11/#12) during /plan-eng-review. Touches D5/D6, `schemas/finding.yml`, the queue.jsonl record shape. The spike doesn't need it (security-only).
  - **Depends on / blocked by:** P3 (backlog substrate) done; informs P3b/P4.

- [ ] **Engine install/update/versioning contract** [P1 packaging → P4]
  - **What:** Define how the engine's parts version + update together — the compiled `bin/*.mjs` build artifact (per the Issue-3 decision to author TS, ship node-runnable JS), the per-repo `.nightshift/` pack, the workflow file, command wiring, hooks, and schemas. Specify where the build artifact lives, how a pack detects it's behind the engine (wire the existing-but-unread `pack_format` read-and-branch), and the update path for an onboarded repo.
  - **Why:** Without this, "one public engine" is just local convention — an adopter pulling a new engine version with an old pack (or stale compiled bin/) gets silent incompatibility. Closes the review's `scale-2` (pack_format unread) gap, now larger because compiled JS + a workflow file multiply the compatibility surface.
  - **Context:** Surfaced by /plan-eng-review (distribution check) + Codex outside-voice (#16). Builds on the Issue-3 build step; the build step is the natural place to also stamp the artifact version + compatibility check. Not needed for the spike.
  - **Escalated 2026-08-23** (Codex outside-voice #10, /plan-eng-review of `local-first-v3-plan.md`): nightshift v3 changes schemas (`cost-record.yml`, `Surface.dispatch`), bin surface (+6 commands), workflow behavior, and pack projections (retires committed `dashboard.md`) while `pack_format` stays `1` and is still never read. An onboarded pack predating v3 can therefore fail silently under the new engine. v3 ships anyway per the operator's 2026-08-23 decision (only one private pack + NovuDesk exist, both updated in-repo), but this TODO is now a release blocker for the FIRST external adopter, not just a P4 nicety.
  - **Depends on / blocked by:** Issue-3 build step decided; informs P1 packaging + P4.

- [ ] **Registry `status` enum conflates freshness with finding state** [P2 model]
  - **What:** `schemas/registry-entry.yml` carries `open-findings` inside a status enum whose other three values (`green | stale | overdue`) all describe *when the area was last reviewed*. Split it: `status` becomes freshness-only, and finding state is derived by joining the findings log on `dedupe_key.surface`.
  - **Why:** One field encodes two orthogonal axes, so an area that is both 57 days overdue **and** carrying an open critical can only be stamped as one of them — the operator loses whichever fact the engine happened to write last. Every consumer (`select`, `record`, `rollup`, the digest skill) has to know that one of the four values means something different in kind from the other three.
  - **Context:** Surfaced by `/plan-design-review` of `local-first-v3-plan.md` (§15.3), 2026-08-23. The operator-visible half is already fixed dashboard-side: WS6 renders two columns and derives freshness from `last_reviewed` + `interval_days`, so nothing is blocked. This TODO is the source-side cleanup. Deferred deliberately — it is a schema change rippling through 4 consumers plus the NovuDesk example pack, outside WS6's scope, and §13's worktree lanes were drawn assuming A1/A2/A6 touch disjoint files.
  - **Depends on / blocked by:** Nothing. Cleanest after nightshift 3.0.0 ships and the two-axis model has proven itself on the dashboard.

- [ ] **Multi-repo identity: config entries need a stable slug** [P2 scale]
  - **What:** `$OPS/config.yml` identifies repos by filesystem path only. `ns run <repo>`, `$OPS/digests/<repo>.md`, and `$OPS/evidence/<repo>/` all key off a name derived from that path, so two repos with the same basename collide. YAML `~` expansion is also unspecified. Fix: require an explicit unique `slug` per config entry plus a canonicalized absolute path, and key every generated artifact on the slug.
  - **Why:** WS6's dashboard is explicitly multi-repo ("covering **all** onboarded repos"), so identity collisions corrupt the one artifact the whole delivery revamp exists to produce. Silent, too: a colliding digest just overwrites.
  - **Context:** Codex outside-voice (#14) during /plan-eng-review, 2026-08-23. Harmless while only one repo is onboarded, which is why it is deferred. Becomes live the moment a second repo is added to `config.yml`.
  - **Update 2026-08-23 (v2.4.0):** `bin/dashboard` now derives a repo's display name from the path basename when `name` is absent, which fixes the "undefined" rendering but makes the collision this TODO describes MORE reachable, not less — two repos whose paths end in the same basename now share a name, a digest file, and an evidence directory. Still harmless with one onboarded repo; still must land before repo #2.
  - **Depends on / blocked by:** WS6/WS7 shipped. Do it before onboarding repo #2.

- [ ] **"No cloud anywhere" contradicts WS8's scheduler option** [P3 docs]
  - **What:** `local-first-v3-plan.md` §1 goal 1 states "No cloud sessions, no cloud routines, anywhere in the run path", but WS8 leaves the scheduler as "a local Claude Code routine (or a plain launchd/cron job — decided at implementation)". If local-only is locked, the decision is already made: launchd or cron. Delete the routine option.
  - **Why:** A stated non-negotiable and an open implementation choice that violates it cannot both be true. Whoever implements A9 will reasonably pick either one.
  - **Context:** Codex outside-voice (#15) during /plan-eng-review, 2026-08-23. One-line edit to WS8. Filed rather than fixed inline only because WS8 is the last workstream and gated on a two-week soak.
  - **Depends on / blocked by:** Nothing. Fix when A9 starts.

## Completed

- [x] **Refuters can mutate a candidate's severity/confidence/evidence** [P1 integrity]
  - Done: both refute stages now use the refuter's file only to decide which candidates survive, and emit the object it was given (`src/lib/refuter-output.ts`, called by `bin/merge-candidates` and `bin/tier2-gate --assemble`). Accepted edits are a lower `confidence` and `needs_human_verification` false to true. A malformed, unmatched or over-counted survivor exits 2.
  - Not covered: an agent that rewrites an earlier artifact file, such as `candidates.proposed.json`. See the known limitation in `CONTRACTS.md` E3.
  - **Completed:** v3.0.1

- [x] **`validateCandidateFinding` never type-checks `evidence`** [P1 correctness]
  - Done: a non-string `evidence` fails validation, and the dashboard and `bin/retain` skip one that is already stored instead of failing.
  - Different from the original proposal: no path-prefix, URL-scheme or `..` check. Only a non-string causes the crash, reviewers are told to write `.nightshift/.run/<id>/surfaces/<sid>/evidence/...`, and the sample pack stores a plain description. Validation gates the whole run, so rejecting a harmless string would abort a paid run. `bin/retain` already refuses to copy anything outside the run dir.
  - **Completed:** v3.0.1

- [x] **Change detection uses a date, not the reviewed SHA** [P1 correctness]
  - Done: registry entries now carry `last_reviewed_sha` (`schemas/registry-entry.yml`, `RegistryEntry.last_reviewed_sha`) alongside `last_reviewed`. `bin/record` stamps it from the reviewed repo's HEAD sha (`run.json.pack_sha`, itself `git rev-parse HEAD` against `--pack`, which lives inside the reviewed repo) for every actually-reviewed entry, leaving it untouched when git was unavailable (`pack_sha === "no-git"`) rather than stamping a bogus baseline. `src/lib/git.ts`'s `GitRunner.changedFilesSince` now takes `{ sha, date }`: it diffs `<sha>..HEAD` directly when a sha is present, and falls back to the old date-derived `--before=<date>T23:59:59` baseline only when no sha is recorded yet or the sha fails to resolve (shallow clone, rewritten history) — closing the same-day-commit blind spot the TODO described. Both selection call sites (`bin/select` / `src/lib/select-run.ts` and `bin/due` / `src/lib/due.ts`) pass both fields. A non-hex sha (a `--option` or a ref name planted in the reviewed repo's registry) is never handed to git: the runner treats it as unresolvable and `validate` rejects it. Covered by `src/lib/git.test.ts` (new) plus updated `src/lib/record-run.test.ts` and `src/lib/select-run.test.ts` assertions.
  - **Completed:** unreleased (2026-09-26)

- [x] **Delete nightshift planning artifacts from repo root** [P1]
  - Done: the seven root planning files were never committed, so there is no git history to rewrite. They were moved to a private archive outside the repo.
  - **Completed:** 2026-10-06

- [x] **Per-run artifact isolation + record run-id cross-check** [P2 concurrency]
  - Done (v3.0.0): BOTH halves of the either/or landed. A1 restored per-run isolation (each run gets its own `.nightshift/.run/<run-id>/` dir, self-cleaning on success and retained on failure), and `runRecord` now opens with a provenance assert — `src/lib/record-run.ts:118-132` refuses the run unless `decisions.run_id`, `decisions.lane` and `decisions.date` all match run-meta, so a stale or forged `decisions.json` can never be replayed into another run's durable appends. Backed by run_id uniqueness across every month shard and the per-repo lock around the append.
  - **Completed:** v3.0.0 (2026-08-23)

- [x] **reviewed_ids must reflect surfaces ACTUALLY reviewed, not all selected** [P1 correctness]
  - Done (v2.3.0): the reviewer now writes `reviewed.json` (ids actually covered); `bin/run-meta` takes a required `--reviewed` flag, gates the file (each id a unique member of the selected surfaces, abort exit 2 otherwise), and threads it into `run.json.reviewed_ids` — so `bin/record` stamps `last_reviewed`/`status` only for actually-reviewed entries. `selected` and `reviewed` are now independent counts. Cross-module test proves a K=3/reviewed=1 run stamps exactly one registry entry.

- [x] **run-meta: verify survivors ⊆ proposed by identity, not just length** [P1 integrity]
  - Done (v2.3.0): `buildRunMeta` matches every survivor to a proposed candidate by canonical `dedupe_key` string (reuses `dedupeKeyString` — the same canonicalization `bin/dedupe` uses; that settles the canonicalization decision) with multiset semantics, so duplicated survivor keys can't outnumber their proposed occurrences and substitution aborts the run before any durable write.

- [x] **P1 spike — deterministic core (nightshift-vision §12 T1–T7)**
  - Done: built the TypeScript core under `plugins/nightshift/src/` shipped as bundled, node-runnable, zero-install `bin/*.mjs` + `hooks/guard.mjs` (E5 build step via esbuild; `scripts/build.mjs`).
    - **T1/E7** `bin/select` with full-branch vitest (empty/malformed/missing registry, unset `last_reviewed`→max-stale, interval-from-weight, no-git, glob hit/miss, K=0, K>size, score ties→weight, atomic write); `today`/git injected for determinism.
    - **T3/E6** real `bin/dedupe` + `bin/record` + `bin/validate` (+ `bin/rollup`): atomic writes (temp+fsync+rename / whole-line jsonl), validate-gate aborts the run before durable state is touched.
    - **T2/E2/E3** files-not-text + judgment-artifact contracts in `CONTRACTS.md` + `schemas/candidate-finding.yml`; `bin/validate` enforces the machine validators (`src/lib/validate.ts`).
    - **T4/E5** plugin build step → committed compiled artifacts; CI (`nightshift-ci.yml` `nightshift-engine` job) runs typecheck+vitest+build and fails on stale artifacts.
    - **T5/E4** thin `nightshift.workflow.js` (zero decision logic; sequences plumbing + judgment).
    - **T7** `skills/security/reference/run-loop.md` split along the determinism boundary — deterministic formulas now point to the owning `bin/` script + schema; judgment protocol (two-tier refuter, anchor) stays prose.
  - Verified: 146 vitest tests green; full deterministic pipeline round-trips on a NovuDesk copy (select→validate→dedupe→record→rollup, registry state + metrics jsonl); guard blocks out-of-bounds writes + git mutation and allows `.nightshift/` writes + read-only git; malformed candidate → validate exit 1 → abort.
  - **Remaining spike go/no-go (runtime, your plan):** #1 billing (Workflow + `agent()` bill to subscription, not the non-interactive pool) and #7 full per-agent context cost — both require an actual `/nightshift:security` workflow run against a real repo on your plan; the deterministic core is independent of the outcome. Guard-in-workflow (#3) is proven against the hook directly; confirm it also fires *inside* a Workflow `agent()` during that run.

- [x] **Fix reconcile mode visibility (onboarding-4)**
  - Done: added reconcile-mode paragraph to README "Onboarding a codebase" section; added (auto)-field warning + reconcile-mode comment block to template `manifest.yml`.

- [x] **Add `ts` field to `daily-metrics.yml` for merge-safe last-line-wins semantics**
  - Done: added `ts` to `schemas/daily-metrics.yml`, `run-loop.md` daily rollup spec, NovuDesk `daily.jsonl` example records, and NovuDesk `runs/2026-06.jsonl`.

- [x] **Add design lane metrics to NovuDesk example pack**
  - Done: added 2 synthetic design run records to `examples/novudesk/.nightshift/metrics/runs/2026-06.jsonl` and 2 design lane daily records to `metrics/daily.jsonl`.
