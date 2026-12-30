// scripts/eval-setup.sh + scripts/eval-results.mjs: how a planted-bug eval run becomes
// a published row. No model: finished runs are written as the records a run leaves.
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const PLUGIN_ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const RESULTS_MD = join(PLUGIN_ROOT, "examples", "novudesk", "eval", "RESULTS.md");
const COMMIT = "abcdef0123456789abcdef0123456789abcdef01";

let root: string;
let dir: string;
let md: string;
beforeEach(() => {
  root = mkdtempSync(join(tmpdir(), "ns-evalscripts-"));
  dir = join(root, "score");
  md = join(root, "RESULTS.md");
  mkdirSync(join(dir, "engine"), { recursive: true });
  writeFileSync(join(dir, "engine", "COMMIT"), `${COMMIT}\n`);
  writeFileSync(md, readFileSync(RESULTS_MD, "utf8"));
});
afterEach(() => rmSync(root, { recursive: true, force: true }));

const finding = (surface: string, location: string, run_id: string) => ({
  dedupe_key: { surface, symptom: "s", root_cause: "r" }, location, run_id,
});

/** Leave the records of one run in novudesk-<n>. `findings: null` is a run that never recorded. */
function leaveRun(n: number, id: string, findings: [string, string][] | null, cost: object = {}): void {
  const m = join(dir, `novudesk-${n}`, ".nightshift", "metrics");
  mkdirSync(join(m, "runs", ".complete"), { recursive: true });
  mkdirSync(join(m, "findings"), { recursive: true });
  const line = (f: string, o: object) => writeFileSync(join(m, f), `${JSON.stringify(o)}\n`, { flag: "a" });
  line("costs.jsonl", { run_id: id, date: "2027-01-02", usd: 12.345, status: "ok", models: ["claude-a", "claude-b"], ...cost });
  if (findings === null) return;
  line("runs/2027-01.jsonl", { run_id: id, date: "2027-01-02", lane: "security", selected: 7, reviewed: 6 });
  writeFileSync(join(m, "runs", ".complete", id), "{}\n");
  writeFileSync(join(m, "findings", "2027-01.jsonl"), "");
  for (const [s, l] of findings) line("findings/2027-01.jsonl", finding(s, l, id));
}

function results(...args: string[]) {
  const r = spawnSync("node", [join(PLUGIN_ROOT, "scripts", "eval-results.mjs"), ...args], { encoding: "utf8" });
  return { code: r.status, out: r.stdout, err: r.stderr };
}

const SQLI: [string, string] = ["ASVS-INPV-04", "app/queries/ticket_search_query.rb:14"];
const IDOR: [string, string] = ["ND-SEC-05", "app/controllers/tickets_controller.rb:7"];
const FP: [string, string] = ["ND-SEC-07", "app/views/triage/index.html.erb:3"];

describe("scripts/eval-results", () => {
  it("prints a row per run from its own records, and the range", () => {
    leaveRun(1, "20270102T010000Z-security-aa", [SQLI, IDOR, FP]);
    leaveRun(2, "20270102T020000Z-security-bb", [SQLI]);
    const r = results(dir);
    expect(r.err).toBe("");
    expect(r.code).toBe(0);
    expect(r.out).toContain(
      "| 2027-01-02 | `20270102T010000Z-security-aa` | `abcdef0` | claude-a, claude-b | 2 of 4 (missed PV-02, PV-04) | 1 | 0 | 6 of 7 | $12.35 |",
    );
    expect(r.out).toContain("2 runs, 0 failed. Caught 1 to 2 of 4 planted bugs. False positives on the clean areas: 0 to 1.");
  });

  it("shows a failed run instead of dropping it, and does not call its $0 marker a cost", () => {
    leaveRun(1, "20270102T010000Z-security-aa", null, { usd: 0, status: "error", models: undefined });
    const r = results(dir);
    expect(r.out).toContain("| not recorded | run failed | n/a | n/a | n/a | unknown |");
    expect(r.out).toContain("1 run, 1 failed.");
    leaveRun(2, "20270102T020000Z-security-bb", null, { usd: 3 });
    expect(results(dir).out).toContain("| at least $3.00 |");
  });

  it("--write fills the table, is repeatable, and keeps rows from other directories", () => {
    leaveRun(1, "20270102T010000Z-security-aa", [SQLI]);
    expect(results(dir, "--write", "--out", md).code).toBe(0);
    const once = readFileSync(md, "utf8");
    expect(once).not.toContain("No runs yet");
    expect(once).toContain("## How to read it");
    results(dir, "--write", "--out", md);
    expect(readFileSync(md, "utf8")).toBe(once);

    rmSync(join(dir, "novudesk-1"), { recursive: true });
    leaveRun(1, "20270103T010000Z-security-cc", [IDOR]);
    results(dir, "--write", "--out", md);
    const rows = readFileSync(md, "utf8").split("\n").filter((l) => l.startsWith("| 2"));
    expect(rows.map((l) => /security-(\w+)/.exec(l)![1])).toEqual(["aa", "cc"]);
  });

  it("exits 2 when a copy was run twice, nothing was run, or the commit is unknown", () => {
    mkdirSync(join(dir, "novudesk-1"));
    expect(results(dir)).toMatchObject({ code: 2, err: expect.stringContaining("no finished runs") });
    leaveRun(1, "r1", [SQLI]);
    leaveRun(1, "r2", [SQLI]);
    expect(results(dir)).toMatchObject({ code: 2, err: expect.stringContaining("was run 2 times") });
    rmSync(join(dir, "engine"), { recursive: true });
    expect(results(dir)).toMatchObject({ code: 2, err: expect.stringContaining("eval-setup.sh") });
  });
});

describe("scripts/eval-setup", () => {
  const git = (cwd: string, ...a: string[]) =>
    spawnSync("git", ["-c", "user.name=t", "-c", "user.email=t@t.test", "-c", "commit.gpgsign=false", ...a], { cwd, encoding: "utf8" });

  /** A throwaway checkout holding the working-tree plugin, so the test never depends on this repo's git state. */
  function checkout(): string {
    const repo = join(root, "checkout");
    const to = join(repo, "plugins", "nightshift");
    for (const p of [".claude-plugin", "agents", "bin", "hooks", "schemas", "scripts", "examples", "package.json", "nightshift.workflow.js"])
      cpSync(join(PLUGIN_ROOT, p), join(to, p), { recursive: true });
    git(repo, "init", "-q");
    git(repo, "add", "-A");
    git(repo, "commit", "-qm", "c");
    return repo;
  }
  const setup = (repo: string, ...a: string[]) =>
    spawnSync("bash", [join(repo, "plugins", "nightshift", "scripts", "eval-setup.sh"), ...a], { encoding: "utf8" });

  it("makes fresh repos with 7 surfaces due, and an engine that does not carry the answer key", () => {
    const repo = checkout();
    const to = join(root, "a b", "new");
    const r = setup(repo, to, "2");
    expect(r.status).toBe(0);
    expect(r.stderr).toContain("2 of 2 configured repo/lane pair(s) due");
    expect(r.stdout.match(/ns" run novudesk-\d security --no-open/g)).toHaveLength(2);
    expect(existsSync(join(to, "novudesk-2", ".nightshift", "manifest.yml"))).toBe(true);
    expect(spawnSync("grep", ["-rlwE", "PV-0[1-4]", to], { encoding: "utf8" }).stdout).toBe("");
    expect(readFileSync(join(to, "engine", "COMMIT"), "utf8")).toBe(git(repo, "rev-parse", "HEAD").stdout);
    const due = spawnSync(join(to, "engine", "bin", "ns"), ["status", "--ops", join(to, "ops")], { encoding: "utf8" });
    expect(due.stdout).toMatch(/novudesk-1/);
    // The copied engine is enough for a run: ns gets as far as calling claude.
    const run = spawnSync(join(to, "engine", "bin", "ns"), ["run", "novudesk-1", "security", "--no-open", "--ops", join(to, "ops")], {
      encoding: "utf8", env: { ...process.env, NIGHTSHIFT_CLAUDE: "false" },
    });
    expect(run.stderr).toMatch(/headless run exited 1/);
  });

  it("refuses an existing directory and uncommitted engine changes", () => {
    const repo = checkout();
    expect(setup(repo, root)).toMatchObject({ status: 2, stderr: expect.stringContaining("already exists") });
    writeFileSync(join(repo, "plugins", "nightshift", "agents", "x.md"), "x");
    expect(setup(repo, join(root, "n"))).toMatchObject({ status: 2, stderr: expect.stringContaining("uncommitted changes") });
  });
});
