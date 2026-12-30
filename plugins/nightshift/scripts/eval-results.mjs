#!/usr/bin/env node
// eval-results: turn finished planted-bug eval runs into RESULTS.md rows. No model.
//
//   node plugins/nightshift/scripts/eval-results.mjs <eval-dir>... [--write] [--out <file>]
//
// <eval-dir> is a directory scripts/eval-setup.sh made. Prints one row per run, and a
// summary; --write also puts the rows in examples/novudesk/eval/RESULTS.md, replacing
// a row with the same run id and keeping the others. A run that failed gets a row too:
// leaving it out would hide it. Exits 2 on anything it can't trace to one run.
import { spawnSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const PLUGIN = dirname(dirname(fileURLToPath(import.meta.url)));
const EVAL = join(PLUGIN, "examples", "novudesk", "eval");
const START = "<!-- results:start -->";
const END = "<!-- results:end -->";
const HEADER = [
  "| Date | Run id | Commit | Models | Caught | False positives | Other findings | Surfaces reviewed | Cost |",
  "|---|---|---|---|---|---|---|---|---|",
];

function readJsonl(file) {
  if (!existsSync(file)) return [];
  return readFileSync(file, "utf8").split("\n").filter((l) => l.trim() !== "").map((l) => JSON.parse(l));
}

function bin(name, args) {
  const r = spawnSync(process.execPath, [join(PLUGIN, "bin", `${name}.mjs`), ...args], { encoding: "utf8" });
  if (r.error) throw r.error;
  return r;
}

/** The one run a scratch repo holds, or undefined if it hasn't been run. */
function readRun(repo, commit) {
  const metrics = join(repo, ".nightshift", "metrics");
  const costs = readJsonl(join(metrics, "costs.jsonl"));
  const runsDir = join(metrics, "runs");
  const runs = existsSync(runsDir)
    ? readdirSync(runsDir).filter((f) => f.endsWith(".jsonl")).flatMap((f) => readJsonl(join(runsDir, f)))
    : [];
  const ids = [...new Set([...costs, ...runs].map((r) => r.run_id))];
  if (ids.length === 0) return undefined;
  if (ids.length > 1)
    throw new Error(`${repo} was run ${ids.length} times (${ids.join(", ")}). Only a first run in a fresh copy can be scored.`);

  const id = ids[0];
  const cost = costs.find((c) => c.run_id === id);
  const run = runs.find((r) => r.run_id === id);
  const outcome = bin("run-outcome", ["--metrics-dir", metrics, "--run-id", id]);
  if (outcome.status !== 0 && outcome.status !== 1) throw new Error(outcome.stderr.trim());

  const out = {
    date: (run ?? cost).date,
    id,
    commit: commit.slice(0, 7),
    models: cost?.models?.length ? cost.models.join(", ") : "not recorded",
    // A crashed session leaves a $0 marker row, which is not a measurement.
    cost: !cost || (cost.status === "error" && cost.usd === 0) ? "unknown" : `$${cost.usd.toFixed(2)}`,
  };
  // A session cut off mid-review can report less than it spent.
  if (outcome.status === 1)
    return { ...out, failed: true, cost: out.cost === "unknown" ? "unknown" : `at least ${out.cost}` };

  const args = ["--key", join(EVAL, "answer-key.yml"), "--findings", join(metrics, "findings"), "--run-id", id, "--json"];
  const scored = bin("eval-planted", args);
  if (scored.status !== 0) throw new Error(scored.stderr.trim());
  const report = JSON.parse(scored.stdout);
  return { ...out, failed: false, report, reviewed: run.reviewed, surfaces: report.planted_total + report.clean_controls };
}

function row(r) {
  const cells = [r.date, `\`${r.id}\``, `\`${r.commit}\``, r.models];
  if (r.failed) cells.push("run failed", "n/a", "n/a", "n/a");
  else {
    const missed = r.report.planted.filter((p) => !p.caught).map((p) => p.id);
    cells.push(
      `${r.report.caught} of ${r.report.planted_total}${missed.length ? ` (missed ${missed.join(", ")})` : ""}`,
      String(r.report.false_positives_on_clean),
      String(r.report.other_findings),
      `${r.reviewed} of ${r.surfaces}`,
    );
  }
  return `| ${[...cells, r.cost].join(" | ")} |`;
}

function range(values) {
  const [lo, hi] = [Math.min(...values), Math.max(...values)];
  return lo === hi ? String(lo) : `${lo} to ${hi}`;
}

function summary(results) {
  const ok = results.filter((r) => !r.failed);
  const failed = results.length - ok.length;
  const head = `${results.length} run${results.length === 1 ? "" : "s"}, ${failed} failed.`;
  if (ok.length === 0) return head;
  return (
    `${head} Caught ${range(ok.map((r) => r.report.caught))} of ${ok[0].report.planted_total} planted bugs. ` +
    `False positives on the clean areas: ${range(ok.map((r) => r.report.false_positives_on_clean))}.`
  );
}

function write(file, results) {
  const text = readFileSync(file, "utf8");
  const [from, to] = [text.indexOf(START), text.indexOf(END)];
  if (from < 0 || to < from) throw new Error(`${file} has no ${START} ... ${END} block`);
  const existing = text.slice(from + START.length, to).split("\n").filter((l) => l.startsWith("| 2"));
  const kept = existing.filter((l) => !results.some((r) => l.includes(`\`${r.id}\``)));
  // Run ids start with a timestamp, so sorting on them is sorting by start time.
  const idOf = (l) => l.split("|")[2].trim();
  const rows = [...kept, ...results.map(row)].sort((a, b) => (idOf(a) < idOf(b) ? -1 : 1));
  writeFileSync(file, `${text.slice(0, from)}${START}\n${[...HEADER, ...rows].join("\n")}\n${text.slice(to)}`);
}

function main(argv) {
  const dirs = [];
  let save = false;
  let out = join(EVAL, "RESULTS.md");
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === "--write") save = true;
    else if (argv[i] === "--out" && argv[i + 1]) out = resolve(argv[++i]);
    else if (argv[i].startsWith("--")) throw new Error(`unknown or incomplete option: ${argv[i]}`);
    else dirs.push(resolve(argv[i]));
  }
  if (dirs.length === 0) throw new Error("usage: eval-results.mjs <eval-dir>... [--write] [--out <file>]");

  const results = [];
  for (const dir of dirs) {
    const stamp = join(dir, "engine", "COMMIT");
    if (!existsSync(stamp)) throw new Error(`${dir} was not made by scripts/eval-setup.sh (no engine/COMMIT)`);
    const commit = readFileSync(stamp, "utf8").trim();
    const repos = readdirSync(dir).filter((n) => /^novudesk-\d+$/.test(n)).sort((a, b) => a.length - b.length || (a < b ? -1 : 1));
    for (const name of repos) {
      const r = readRun(join(dir, name), commit);
      if (r) results.push(r);
      else process.stderr.write(`eval-results: ${name} has not been run yet\n`);
    }
  }
  if (results.length === 0) throw new Error("no finished runs to score");
  process.stdout.write(`${[...HEADER, ...results.map(row)].join("\n")}\n\n${summary(results)}\n`);
  if (save) {
    write(out, results);
    process.stderr.write(`eval-results: wrote ${out}\n`);
  }
}

try {
  main(process.argv.slice(2));
} catch (err) {
  process.stderr.write(`eval-results: ${err.message}\n`);
  process.exitCode = 2;
}
