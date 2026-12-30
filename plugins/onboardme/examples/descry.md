# Sample run: descry

This is what `/onboardme` produced for [fairbearlab/descry](https://github.com/fairbearlab/descry),
a public HTTP uptime checker written in Go.

- **Commit:** [`9dde499118f774ae587400e00b7d912d51cd9a67`](https://github.com/fairbearlab/descry/tree/9dde499118f774ae587400e00b7d912d51cd9a67)
- **Date:** 2026-12-30
- **Model:** Claude Opus 5.6 (`claude-opus-5-6`), inherited from the session that started the run
- **Who ran it:** Claude, not a person. A fresh subagent was given the skill's files and a clean
  checkout, because the plugin was not installed in that session.
- **Checked:** Claude, in a separate session context, compared each statement with the source at that
  commit, and ran the program to confirm the event format, the retry and the metrics timing.
- **Edited:** one phrase. Under "In-memory schedule", "which targets are still running" became
  "which targets have an unfinished run", because the schedule also counts runs that are queued and
  not yet started. The rest is the skill's output as written.

---

# Descry — Onboarding One-Pager

## In one sentence
A single Go program that requests a configured list of web addresses on a schedule and writes one structured "up" or "down" record per completed check to standard output or a file.

## The request's journey
Follow one scheduled check of `https://example.com`, from `descry --config example.yaml` with the file sink selected.

**Startup.** `run` in `cmd/descry` loads the YAML config, applies flag overrides, opens the sink and builds the targets. Each target gets a `url` label with credentials, query and fragment stripped, unless the config sets that label itself. `run` then starts `runner.Run`.

**Scheduling.** One scheduler goroutine keeps the targets ordered by next fire time. Each target's slot is a hash of its URL within its interval, so a restart keeps the same timing, and the first check can come up to one interval after startup. When the target is due, it goes onto an in-memory work channel. If its previous run hasn't finished, the slot is skipped and reported instead.

**Checking.** A worker picks up the target and calls the HTTP check. The check validates the scheme, port and host, then sends a `GET` on a new connection, testing the resolved IP address just before connecting. A final 2xx or 3xx response is `up`. Other statuses, timeouts, refused connections and blocked addresses are `down`, and each is still a successful check. If the prober itself runs out of sockets or memory, the check returns `ErrNotRun` and no event is written.

**Recording.** The final URL is stripped the same way as the default label. `event.Encoder` wraps the result in a CloudEvents 1.0 envelope (a standard event format) with type `dev.descry.observation.v1` and the `url` label as its subject. `FileSink.Publish` appends it as one JSON line and flushes it to the operating system, without forcing it to disk. A failed publish is tried up to three times in total, then reported on stderr and not kept for later.

**Shutdown.** On the first interrupt or terminate signal, scheduling stops and Descry waits for running checks to return. Checks cut off this way produce no event. The file closes last.

## The major components
- **Command (`cmd/descry`)** — wires everything together, prints failures and skips to stderr, and owns shutdown and exit codes.
- **Runner (`runner`)** — decides when each target runs, limits concurrency with a worker pool, and drives check → encode → publish.
- **HTTP check (`checks/http`)** — makes the request, blocks private and reserved addresses, and decides up, down or not run.
- **Event encoder and sinks (`event`, `sink`)** — turn an observation into a CloudEvent and write it as a JSON line.
- **Metrics and admin server (`metrics`, `cmd/descry/admin.go`)** — exist only with `--listen`; count check outcomes and serve `/metrics`, `/healthz` and `/readyz`.

## Where the truth lives
- **YAML config file** — targets, intervals, timeout, concurrency and sink choice; written by the operator and read once at startup, with flags able to override the sink and file path.
- **Event output (JSON lines file or stdout)** — the only record of observations Descry writes; written only by the selected sink. Descry never reads past events back.
- **In-memory schedule** — next fire times and which targets have an unfinished run; changed only by the scheduler goroutine and rebuilt at startup.
- **In-memory metrics registry** — current values and counters; updated by the metrics collector and lost on exit. It records a check before the event is published, so it can include a result whose event was never written.

There is no database or external queue.

## The seams
- **Cut here:** the `check.Check` interface (`Name`, `Run`) — a new kind of probe goes in its own package under `checks/`. A repository test requires each one to have a `TestVerdictMatrix` fault table. `run` currently builds only the HTTP check, so a new probe also needs wiring there.
- **Cut here:** the `sink.EventSink` interface (`Publish`) — a new destination goes here and must be safe for concurrent use. The accepted sink names live in `config.ValidateSink`, and the choice is made in `run`.
- **Cut here:** wrapping a `Check` — metrics and URL cleaning are both added this way, without changes to the runner or the HTTP check.
- **Not here:** the runner's scheduling and shutdown — skip detection, clean closing of the results channel and safe file closing all depend on one goroutine owning the schedule and on workers finishing first.
- **Not here:** `Observation`, its status and error values, and the event's JSON fields — checks, metrics, the encoder and outside event readers all share them.
- **Not here:** the HTTP connection setup — address blocking and the meaning of "up" (a new connection works) both depend on its exact settings.
