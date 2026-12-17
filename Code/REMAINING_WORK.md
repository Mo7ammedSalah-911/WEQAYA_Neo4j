# Remaining work on the R440 release

Kept visible on purpose: the technical packaging is nearly done, the clinical research backlog is not. Nothing here
is a release blocker for the code, and everything here is a release blocker for a claim of clinical completeness,
which this build does not make in any case.

## Phase 3 - clinical research, still open

| item | state |
|---|---|
| 3(a) IX-06131 sildenafil / isosorbide dinitrate | the row exists with its source; the exact label section still has to be opened and the grade decided under S2. Row stays unquoted until then. |
| 3(b) pairs with no row (sildenafil + nitroglycerin and the other five) | six pairs remeasured as absent in this revision, one row that exists. No promotion, no documented absence inferred. Needs a Tier 1 section per pair. |
| 3(c) >= 60 must-have high-severity pairs | **measured, research not started.** `scripts/must_have_pairs.csv` holds 74 pairs across 14 categories; `scripts/must_have_coverage.py` measures them and `audit/MUST_HAVE_COVERAGE.md` is the picture on this revision: 48 pairs have a row, 26 have none. A pair with no row is a gap in the data entirely (isosorbide mononitrate, hydroxychloroquine, methadone, pethidine). 6 of the uncovered pairs have a class rule that mentions their classes, which is the first research queue and is not evidence the pair was checked. Research and any addition still need a source read per pair. |
| 3(d) rows whose quotation does not name the ingredient | sampled 40 rows: 37 carry the claim, 2 do not, 1 is Tier-2 only. On the 39 eligible rows that is 2/39 = 5.1%, below the user's 10% trigger; even counting the unresolved row as a failure it is 3/40 = 7.5%, still below. The unsampled 273 rows have **not** been reviewed, and a sample this size does not rule out a higher true rate - the 2 failures are labelled challenge rows for the record, and the rest are labelled unsampled rather than cleared. |
| 3(e) 300-row contraindication evidence ledger | received as leads: 274 with a document used, 90 hand-read, 59 labelled pair-evidence. Every promotion needs its own eligible primary section checked under S2. |
| 3(f) | follows from 3(c) coverage reporting. |

## Phase 5-8 - packaging

- README with the five GIFs, GitHub files (CONTRIBUTING, SECURITY already written, .gitattributes done), GITHUB_READY.md with the licence recommendation, and the no-ZIP plain-folder upload to Drive once Phases 5 and 6 pass.
- F9's container run has to happen on a machine with Docker; only the static review exists here.

## What is done and proven

F1 (all 12 claim-row blocks, 13 tested modes), F2 (absence semantics, ABSENCE_FOR_PAIR 36 edges), F3 (generated
numbers and the drift gate), F4 (climazole, no active alias edge), F5 (five near-duplicate pairs, 0 unrecorded),
F6 (37 groups examined, 0 superseded, synthetic fixture proves the filter), F7 a/c/d, F8 (product flags and
check_products), F9 static, F10 (coverage, statuses, combination lane, current+add workflow), F11 (search safety,
Arabic message).
