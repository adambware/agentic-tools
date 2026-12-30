// Read the append-only findings log and fold it to current state. The log is
// LWW-per-dedupe_key (a recurring finding is re-appended with a bumped last_seen,
// mirroring daily.jsonl); the reader takes the last line per key.
import { existsSync, readdirSync } from "node:fs";
import { join } from "node:path";
import type { Finding } from "./types.js";
import { readJsonl } from "./io.js";
import { dedupeKeyString, isOpen } from "./dedupekey.js";

/** All finding lines across monthly shards, in append order. */
export function readAllFindings(metricsDir: string): Finding[] {
  const dir = join(metricsDir, "findings");
  if (!existsSync(dir)) return [];
  const shards = readdirSync(dir)
    .filter((f) => f.endsWith(".jsonl"))
    .sort();
  const out: Finding[] = [];
  for (const shard of shards) out.push(...readJsonl<Finding>(join(dir, shard)));
  return out;
}

/** Fold to the latest line per dedupe_key (LWW). */
export function foldFindings(findings: Finding[]): Map<string, Finding> {
  const byKey = new Map<string, Finding>();
  for (const f of findings) byKey.set(dedupeKeyString(f.dedupe_key), f);
  return byKey;
}

/**
 * A stored finding's evidence, or undefined when there is none to use. Rows
 * logged before bin/validate checked the type can hold a non-string (`[]`, a
 * number). Readers go through here so such a row loses its evidence link instead
 * of crashing the dashboard or bin/retain.
 */
export function evidenceOf(f: Finding): string | undefined {
  const e: unknown = f.evidence;
  return typeof e === "string" && e !== "" ? e : undefined;
}

/** Current open findings (latest-per-key, not resolved). */
export function openFindings(metricsDir: string): Finding[] {
  return [...foldFindings(readAllFindings(metricsDir)).values()].filter(isOpen);
}
