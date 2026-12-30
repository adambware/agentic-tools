> **About this sample.** Claude ran `/test-review:plan` on `internal/blocker` in [fairbearlab/rolodex](https://github.com/fairbearlab/rolodex).
>
> - Commit: `e5adddb`
> - Date: 2026-12-30. Model: Claude Opus 5.6. Skill: test-review 2.0.0.
> - The code under review was itself co-written with Claude.
> - The skill normally stops after the triage for a person to confirm it. Nobody did here, and the plan says so.
> - This is the second run. The first turned up gaps in the skill's instructions, which were fixed before this one. Nothing below this box was edited.

# Test Plan: internal/blocker

## 1. Scope & Mode
- In scope: `internal/blocker/blocker.go` (118 lines, one public function, `Block`) and `blocker_test.go` (5 tests), at `main` e5adddb.
- Out of scope:
  - Cluster-size cap (`merger.Merge`) and stderr warnings (`cmd/rolodex`). They are the other half of the same TODO, but belong to those packages.
  - Whether a shared value is real evidence (`0000000000`, `unknown@`). `scorer` decides that and tests it.
- Mode summary: 0 targets to characterize, 3 to specify. `ARCHITECTURE.md` ("blocker") and the P0 in `TODOS.md` state the intent.
- Triage was not confirmed: nobody was available to answer. Check section 2 before writing code.
- Starting point: the existing tests pass and cover 56.4% of statements, but none of the oversized-surname filter (0%). Six planted bugs survived both this suite and `cmd/rolodex`'s: cap `<=` changed to `<`, cap 50 changed to 51, filter drops everything, filter keeps everything, blank surnames paired, output unsorted.
- **Open PR #22** (`fix/cap-blocking-buckets`) rewrites this file: it caps all three buckets and makes `Block` return `(pairs, truncated)`. This plan is written to work with it.

## 2. Risk Triage
| Target | Blast radius | Fragility (cx×churn) | Tier | Mode | Notes |
|--------|-------------|----------------------|------|------|-------|
| Oversized surname filter (over 50 contacts) | High: a dropped pair is never scored, so the duplicate never reaches review, and `main` gives no warning | High: branchiest code here, untested, rewritten by PR #22 | P0 | spec | PR #22 changes the documented rule; see Open Questions |
| Bound on email and phone buckets | High: memory exhaustion, and one huge review cluster | High: known open P0 bug, fix pending | P0 | spec | 2,000 contacts on one phone gave 1,999,000 pairs, against 0 on PR #22 |
| Basic pairing and output order | High: a missed pair is a missed duplicate; unsorted pairs reorder the merged output | Low: one commit, simple code | P1 | spec | With sorting removed, 200 runs on the same 24 contacts gave 70 different merged orders; with it, 1 |
| Self-pair when one contact repeats a phone or email | Low | Low | P2 | char | `Block` returns `[0 0]`, but `normalize` removes repeats first |
| Loose assertions in existing tests | Low | Low | P2 | spec | Phone and within-source tests only check for more than 0 pairs; the property test below covers the gap |

### Won't-cover (deliberate)
- `addPairs`, `firstInitial`, `shareOrg` and similar called directly — private, and PR #22 deletes or rewrites several. Test through `Block`.
- Empty and single-contact input — returns no pairs; the property test generates both.
- Empty-string phone or email — two contacts with `""` do pair, but `normalize` never emits it.
- Whitespace around a given name — the trim is redundant because `normalize.Name` already trims.
- Bucket of 49 — takes the same path as 50.
- Time or memory assertions — flaky. Pair count is the deterministic stand-in.

## 3. Seam Survey
- **Oversized surname filter** — Reachable: as-is.
  Seam: `Block` is a pure function over a slice of structs. Refactor needed: none.
- **Bound on email and phone buckets** — Reachable: as-is.
  Seam: same. Refactor needed: none for reach, but the behavior exists only on PR #22.
- **Basic pairing and output order** — Reachable: as-is.
  Seam: same. Refactor needed: none.

## 4. Planned Tests
"Unrelated" contacts have a different given-name initial each, no organization, and share nothing except the bucket key. Build them with a small helper in the test file. Use literal expected values.

The tests without a PR #22 note were tried as throwaway versions on both `main` and PR #22. Results are the same on both unless noted.

### Oversized surname filter
| Test name (scenario → outcome) | Layer | Asserts (single outcome) | Mode | Fixtures / control |
|--------------------------------|-------|--------------------------|------|--------------------|
| `surname_shared_by_50_pairs_everyone` | unit | 1,225 pairs | spec | 50 unrelated Smiths |
| `surname_shared_by_51_pairs_no_unrelated_contacts` | unit | No pairs | spec | 51 unrelated Smiths |
| `oversized_surname_keeps_pair_with_same_first_initial` | unit | Pairs are exactly `[[3 9]]` | spec | 51 unrelated Smiths; #3 "zoe", #9 "zed" |
| `oversized_surname_keeps_pair_at_same_org_ignoring_case_and_spaces` | unit | Pairs are exactly `[[3 9]]` | spec | As above, but orgs "Acme" and " ACME " instead |
| `oversized_surname_does_not_match_two_missing_given_names` | unit | No pairs | spec | 51 unrelated Smiths; #3 and #9 have no given name |
| `oversized_surname_still_pairs_contacts_sharing_a_phone` | unit | Pairs are exactly `[[3 9]]` | spec | 51 unrelated Smiths; #3 and #9 share a phone |
| `oversized_surname_with_one_crowded_initial_still_pairs_identical_names` | unit | `[3 9]` is among the pairs | spec | 51 Smiths, all starting with "j"; #3 and #9 both "john". **Passes on `main`, fails on PR #22.** Settle the first Open Question before landing |

### Bound on email and phone buckets
The first four are already written on PR #22 in `blocker_cap_test.go`. Review and land them with the fix; do not rewrite them.

| Test name (scenario → outcome) | Layer | Asserts (single outcome) | Mode | Fixtures / control |
|--------------------------------|-------|--------------------------|------|--------------------|
| `phone_shared_by_4000_contacts_produces_no_pairs` (PR: `TestBlockCapsSharedPhoneBucket`) | unit | No pairs; split its truncation-report check into its own test | spec | Same first initial. **Fails on `main`: known bug, lands with the fix** |
| `email_shared_by_51_contacts_produces_no_pairs` (PR: `TestBlockCapsSharedEmailBucket`) | unit | No pairs; split as above | spec | Same first initial. **Fails on `main`, lands with the fix** |
| `oversized_phone_bucket_keeps_only_initial_or_org_matches` (PR: `TestBlockOversizedPhoneBucketKeepsFilteredPairs`) | unit | Exactly the initial-matched and org-matched pairs | spec | 60 contacts on one phone. **Fails on `main`, lands with the fix** |
| `phone_shared_by_50_pairs_everyone` (PR: `TestBlockBucketAtCapIsNotTruncated`) | unit | 1,225 pairs | spec | 50 contacts on one phone |
| `duplicate_on_a_crowded_phone_is_still_paired_by_surname` | unit | `[3 9]` is among the pairs | spec | New. 51 contacts on one phone, same initial; only #3 and #9 share a surname. Guards against the cap discarding pairs found by another key |

### Basic pairing and output order
| Test name (scenario → outcome) | Layer | Asserts (single outcome) | Mode | Fixtures / control |
|--------------------------------|-------|--------------------------|------|--------------------|
| `contacts_without_a_surname_are_not_paired_with_each_other` | unit | No pairs | spec | Two contacts, different given names, nothing else |
| `pairs_come_back_in_ascending_index_order` | unit | The literal list of 10 pairs, `[0 1]` to `[3 4]` | spec | Five contacts on one phone. Do not shrink it: Go randomizes map order, and a short list can be in order by luck |
| `small_buckets_pair_exactly_the_contacts_that_share_a_key` | unit (property) | Result equals a brute-force "shares an email, phone or non-blank surname" list | spec | `testing/quick` with a fixed seed, 300 cases, 0–50 contacts so no bucket passes the cap |

## 5. Testability Recommendations
### Do first (blocks P0 tests)
- Nothing blocks the surname tests.
- Land the PR #22 fix together with the email and phone tests, which fail on `main` without it. Write the other tests on top of that PR, or expect to change `pairs := Block(...)` to `pairs, _ := Block(...)` when it merges.
### Nice to have
- When PR #22 lands, change the existing phone and within-source tests to compare against `[[0 1]]`, so a failure shows the wrong pair.

## 6. Open Questions
- **May PR #22 stop pairing identical names under a common surname?** On `main`, two contacts both named John Smith, with no shared phone or email, go to review however many Smiths there are. On PR #22, if more than 50 Smiths start with "J", they are not paired, so they never reach review; the user gets only a general warning. The PR updates `ARCHITECTURE.md` to match, so it may be intended. Recommendation: keep the test and have the PR also sub-group by full given name. If the loss is accepted, drop the test.
- **Is losing nickname pairs under a common surname acceptable?** Bob Smith and Robert Smith go to review among 50 Smiths but are not paired among 51, on both `main` and PR #22. No test is planned, because pinning it would make a likely gap look intended.
