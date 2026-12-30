// Folding a refuter's output back into the candidate set it was given.
//
// A refuter answers one question: which candidates survive? It answers by
// rewriting them to a file, so everything else in that file is a model's copy
// and may differ from what was proposed. A critical finding returned as medium
// would skip the Tier-2 gate and be logged as medium. So both refute stages
// (bin/merge-candidates for Tier-1, bin/tier2-gate --assemble for Tier-2) use
// the output only to decide WHICH candidates survive, then emit the object the
// refuter was given, not the one it returned.
//
// Two edits are accepted, because both only add caution:
//   - a LOWER confidence (low confidence is itself a Tier-2 trigger)
//   - needs_human_verification going from false to true
// Every other difference is ignored.
import { dedupeKeyString } from "./dedupekey.js";

// Index = rank. Both run from most to least cautious.
const SEVERITY_ORDER = ["critical", "high", "medium", "low"];
const CONFIDENCE_ORDER = ["low", "medium", "high"];

type Obj = Record<string, unknown>;

/**
 * Canonical dedupe_key string for a candidate, or null when it lacks a
 * well-formed `dedupe_key {surface, symptom, root_cause}` (all strings).
 * Identity is the SAME canonicalization run-meta-build's `candidateKey` and
 * bin/dedupe use: a second notion of "the same finding" would make the
 * accountings disagree.
 */
export function candidateKey(x: unknown): string | null {
  if (typeof x !== "object" || x === null || Array.isArray(x)) return null;
  const dk = (x as Obj).dedupe_key;
  if (typeof dk !== "object" || dk === null || Array.isArray(dk)) return null;
  const { surface, symptom, root_cause } = dk as Obj;
  if (typeof surface !== "string" || typeof symptom !== "string" || typeof root_cause !== "string")
    return null;
  return dedupeKeyString({ surface, symptom, root_cause });
}

/** Position in `order`; anything unrecognized sorts last. */
function rank(order: string[], value: unknown): number {
  const i = order.indexOf(value as string);
  return i === -1 ? order.length : i;
}

/** Highest severity first, then lowest confidence first. */
function byCaution(a: Obj, b: Obj): number {
  return (
    rank(SEVERITY_ORDER, a.severity) - rank(SEVERITY_ORDER, b.severity) ||
    rank(CONFIDENCE_ORDER, a.confidence) - rank(CONFIDENCE_ORDER, b.confidence)
  );
}

/** `given`, plus the two edits a refuter is allowed to make. */
function acceptEdits(given: Obj, returned: Obj): Obj {
  const out = { ...given };
  const before = CONFIDENCE_ORDER.indexOf(given.confidence as string);
  const after = CONFIDENCE_ORDER.indexOf(returned.confidence as string);
  if (after !== -1 && after < before) out.confidence = returned.confidence;
  if (given.needs_human_verification === false && returned.needs_human_verification === true)
    out.needs_human_verification = true;
  return out;
}

export interface ReconcileLabels {
  /** Names one returned element in an error, e.g. `tier2 survivor [0] of surface s1`. */
  survivor: (index: number) => string;
  /** What the refuter was given, e.g. "pending candidate". */
  given: string;
  /** Which refuter broke the rule, e.g. "Tier-2 refuter". */
  refuter: string;
}

/**
 * Match each returned survivor to a candidate the refuter was given, by
 * dedupe_key counted as a multiset, and return the GIVEN objects in survivor
 * order. Throws on a survivor that is malformed, matches nothing, or appears
 * more often than it was given: dropping it silently could lose a real finding.
 *
 * Two given candidates can share a dedupe_key. Which of them a survivor refers
 * to is then ambiguous, so the most cautious reading wins: the highest severity
 * is kept, then the lowest confidence. Within a shared key the highest severity
 * is emitted LAST, because the findings log folds last-write-wins per key. That
 * last one also carries needs_human_verification if any survivor of the key does.
 */
export function reconcileSurvivors(
  given: unknown[],
  survivors: unknown[],
  labels: ReconcileLabels,
): Obj[] {
  // A malformed given entry contributes no key. bin/validate rejects it on its
  // own file, so being lenient here cannot let it through.
  const givenByKey = new Map<string, Obj[]>();
  for (const g of given) {
    const k = candidateKey(g);
    if (k === null) continue;
    const group = givenByKey.get(k);
    if (group === undefined) givenByKey.set(k, [g as Obj]);
    else group.push(g as Obj);
  }

  const indexesByKey = new Map<string, number[]>();
  survivors.forEach((s, i) => {
    const k = candidateKey(s);
    if (k === null) {
      throw new Error(
        `${labels.survivor(i)} has no well-formed dedupe_key {surface, symptom, root_cause}`,
      );
    }
    const indexes = indexesByKey.get(k) ?? [];
    if (indexes.length >= (givenByKey.get(k)?.length ?? 0)) {
      throw new Error(
        `${labels.survivor(i)} dedupe_key ${k} does not match any ${labels.given}: ` +
          `the ${labels.refuter} must only remove candidates, never substitute them`,
      );
    }
    indexes.push(i);
    indexesByKey.set(k, indexes);
  });

  const out = new Array<Obj>(survivors.length);
  for (const [k, indexes] of indexesByKey) {
    const kept = [...givenByKey.get(k)!].sort(byCaution);
    const returned = indexes.map((i) => survivors[i] as Obj).sort(byCaution);
    returned.forEach((r, n) => {
      out[indexes[indexes.length - 1 - n]!] = acceptEdits(kept[n]!, r);
    });
    // The last one emitted is the one the log ends up showing, so a request for
    // human verification on any survivor of this key has to be on it.
    const flagged = returned.find((r) => r.needs_human_verification === true);
    const last = indexes[indexes.length - 1]!;
    if (flagged !== undefined) out[last] = acceptEdits(out[last]!, { needs_human_verification: true });
  }
  return out;
}
