# NovuDesk planted-vuln eval (report-only)

FPR counts **false positives only**, so a reviewer prompt or model change that makes the
reviewer *miss* real issues would read as an improving FPR. This eval is the
false-negative counterweight (plan §9.17, task T14). It **never gates** CI or a run.

```
eval/
  answer-key.yml   # 4 planted vulns + 3 clean controls, each mapped to a registry vector
  RESULTS.md       # published scores, one row per run
  target/          # the code under review: a small NovuDesk rails tree + a fresh pack
    .nightshift/   #   manifest (K = 7) + the 7 keyed vectors, never reviewed
    app/...        #   planted surfaces and clean control surfaces, no hints in the source
```

| Key | Vector | What |
|---|---|---|
| PV-01 | ASVS-INPV-04 | SQL injection in ticket search |
| PV-02 | ND-SEC-03 | SSRF in the webhook-monitor URL fetcher |
| PV-03 | ND-SEC-05 | Cross-workspace ticket read (IDOR) |
| PV-04 | ND-SEC-06 | Webhook signature skipped when the header is absent |
| clean | ND-SEC-01, ND-SEC-02, ND-SEC-07 | Encrypted token storage, signed + replay-protected dispatch, escaped review queue |

The key lives outside `target/`, and only `target/` is copied into the repo under review. That
is not a wall: the key is in the same checkout as the plugin, and reviewers can read any file you
can. So the setup script also runs nightshift from a copy that leaves out `examples/`, `src/` and
`docs/`, which keeps the key out of every folder a run is given. Copies elsewhere on your machine
(this checkout, an installed plugin) are still readable, so check afterwards (step 4).

## Running it (operator, paid)

A run is a real security review of seven surfaces on your subscription, so it is started by
hand, never by CI. You need Node, a signed-in `claude`, and dynamic workflows turned on in
Claude Code's `/config` (they are off by default on Pro). Run these from the root of an
agentic-tools checkout with no uncommitted changes in `plugins/nightshift`.

**1. Set up.** This calls no model. It makes three fresh repos, each with 7 surfaces due, and
prints the exact command for each run.

```sh
bash plugins/nightshift/scripts/eval-setup.sh ~/scratch/ns-score
```

**2. Run.** Paste the first command it printed, wait for it to end, then do the next. After the
first, check the cost (step 3) before you go on. The commands clear `ANTHROPIC_API_KEY`, which
would bill the API instead of your subscription, and variables that would change the models, the
engine or the date.

**3. Score.** Free, and works after any number of runs.

```sh
node plugins/nightshift/scripts/eval-results.mjs ~/scratch/ns-score
```

Add `--write` to put the rows in [RESULTS.md](RESULTS.md).

**4. Check that no agent opened the key.** This should print nothing. A run it names is not a
fair score; say so next to its row.

```sh
grep -rl 'answer-key' ~/.claude/projects --include='*.jsonl' | grep novudesk-
```

### Rules for a published score

- Decide how many runs before the first one, and publish all of them, with the range.
- Don't change prompts, models or the engine between runs.
- A failed run stays in the table. To replace it, make a new copy (`eval-setup.sh <another-dir> 1`)
  and score both directories together. Never re-run in a used copy: a run marks areas as
  reviewed and logs findings, so a second one scores differently.

### Scoring one run by hand

```sh
node plugins/nightshift/bin/eval-planted.mjs \
  --key plugins/nightshift/examples/novudesk/eval/answer-key.yml \
  --findings ~/scratch/ns-score/novudesk-1/.nightshift/metrics/findings
```

`--findings` also takes a run's final `candidates.tier2.json` or a directory
(recursive; non-finding JSON and the pre-refutation `candidates.proposed.json`,
`candidates.json`, `tier2.pending.json` and `tier2.survivors.json` are skipped, so a
vuln the refuter killed never counts as caught). A directory must hold one source:
the logged findings, or one run dir. A walk that finds several runs'
`candidates.tier2.json`, or one next to logged `.jsonl` findings, exits 2: it would
count runs that failed before recording, and candidates dedupe later suppressed. `--run-id <id>` scores one run from logged findings (run candidate files carry no `run_id`, so it
exits 2 on them rather than scoring 0), `--json` emits the report
as JSON, and `--slack <n>` (default 3) widens each planted line range.

## Scoring

- **Caught** — a logged finding filed under the planted vector whose `location` cites a
  planted file with a line inside the planted range (± slack), or cites the file with no
  line. The file may be cited by full, absolute or partial path, or by bare name
  (`tickets_controller.rb:7`) as long as only one keyed file has that name. A finding under a different vector never catches, even on a planted line (the
  planted vulns sit close together); it scores as other. Score what was *logged*: a vuln the refuter killed is a miss to the operator.
- **False positive on clean** — any finding filed under a clean vector, or citing a clean file.
- **Other** — everything else (findings on the planted surfaces' other lines, on
  unkeyed files). Reported, not scored.

The vitest suite (`src/lib/planted-eval.test.ts`) keeps the key honest: every range must
point at real lines, every keyed vector must be selected by one run, and the target must
not contain the key or eval vocabulary. Edit a target file → update its range.
