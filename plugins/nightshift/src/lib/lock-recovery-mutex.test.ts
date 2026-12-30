// Regression: a recoverer must never delete a rival's live recovery mutex.
//
// The interleaving, for recoverer A:
//   1. A's link(2) on the mutex fails: someone holds it.
//   2. That holder finishes and releases it.
//   3. A reads the mutex and finds no file.
//   4. Rival B links a mutex of its own.
//   5. A used to unlink the path as "abandoned", deleting B's mutex.
// A and B could then both replace the stale lock, the second one overwriting the
// first one's live record. lock.stress.test.ts hit this about every other run
// (26 substitutions for 25 stale locks). This file forces the order through a
// wrapped node:fs, so it fails every time without the fix.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const race = vi.hoisted(() => ({ linkFailed: false, rivalLinked: false, rival: "" }));

vi.mock("node:fs", async (importOriginal) => {
  const real = await importOriginal<typeof import("node:fs")>();
  return {
    ...real,
    linkSync: (from: string, to: string) => {
      if (to.endsWith(".recovery") && !race.linkFailed) {
        race.linkFailed = true; // step 1 (and step 2: the file is already gone)
        throw Object.assign(new Error("EEXIST"), { code: "EEXIST" });
      }
      return real.linkSync(from, to);
    },
    readFileSync: (path: string, enc: "utf8") => {
      if (path.endsWith(".recovery") && race.linkFailed && !race.rivalLinked) {
        race.rivalLinked = true;
        real.writeFileSync(path, race.rival); // step 4, right after A's failed read
        throw Object.assign(new Error("ENOENT"), { code: "ENOENT" }); // step 3
      }
      return real.readFileSync(path, enc);
    },
  };
});

const { acquireLock } = await import("./lock.js");
const fs = await vi.importActual<typeof import("node:fs")>("node:fs");

let dir: string;
beforeEach(() => {
  dir = mkdtempSync(join(tmpdir(), "ns-lock-mutex-"));
});
afterEach(() => {
  rmSync(dir, { recursive: true, force: true });
});

describe("recovery mutex", () => {
  it("leaves a rival's mutex alone when the one it lost to has just been released", () => {
    const lockPath = join(dir, ".lock");
    fs.writeFileSync(lockPath, "{ stale junk");
    race.rival = JSON.stringify({ pid: process.pid, nonce: "rival", acquired_at_ms: 1_000 });
    const onRecoverySubstitute = vi.fn();

    // The rival is mid-recovery, so this acquirer has to wait, and times out.
    expect(() =>
      acquireLock(lockPath, { timeoutMs: 0, now: () => 1_000, sleep: () => {}, onRecoverySubstitute }),
    ).toThrow(/timed out waiting for lock/);

    expect(race.rivalLinked).toBe(true);
    expect(onRecoverySubstitute).not.toHaveBeenCalled();
    expect(fs.readFileSync(`${lockPath}.recovery`, "utf8")).toBe(race.rival);
  });
});
