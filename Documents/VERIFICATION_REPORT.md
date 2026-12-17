# Verification report — R442

Every line here is something that was run on this build, or something that was not and why. Numbers come from the
load itself (`Code/audit/load_verification.json`) or from the tables, never typed.

Engine: Neo4j 4.4.28 Community, native install, Java 11.0.30, on a 2 GB single-core machine. Docker is not installed
on the build machine, so the compose path is a static review only.

## What ran

| check | result |
|---|---|
| Load of `Code/cypher/neo4j_schema_and_load.cypher` | exit 0, three times (first load, a repeat, and a third after the alias-flag fix) |
| Graph counts after the load | 44,461 nodes, 104,210 relationships, 6,828 interactions, 3,252 condition rows, 2,485 sources, 25,061 products, 10,080 claim rows, 15 named combinations |
| V-checks that are queries (V5, V111, V117, V130, V131, V34, V116 and the rest) | the ones asserted in the CLI suite and the table assertions pass; V130 = 0, V117 = 0, V131 = 0, V5 = 0, V111 = 0 |
| `queries/tests/run_query_tests.sh` | 12 query files, 0 failed, counts recorded in `expected_counts.json` |
| `queries/tests/test_library_queries.py` | 11 library queries, 0 failed |
| `queries/tests/test_kg_check.py` | the CLI suite: `found`, `none_recorded` and `name_not_found` cases, the answer shape, and a check that no answer prints an internal label — 0 failed |
| `scripts/f1_assertions.py` | 11 table assertions, 0 failed (sources, arity, pair_key, alias map, the computed flag, the review-code vocabulary, the caffeine rows) |
| `scripts/audit_csv.py` | static audit of the tables, including the claim-row agreement |
| `scripts/make_docs.py --check --check-paths --gate` | README table 26 lines, 0 mismatches; 11 file references, 0 missing; `COVERAGE.md` matches the data |
| `scripts/must_have_coverage.py` | 74 must-have pairs: 48 have a row, 26 do not (`Code/audit/MUST_HAVE_COVERAGE.md`) |
| `scripts/scan_secrets.py` | no secret in the shipped text; the one documented local password in `.env.example` is reported and accepted |

The counts above are what that run measured, on the revision this report was written for. Later revisions added rows,
so the current figures are the ones in `Code/MANIFEST.counts`: 44,497 nodes, 104,319 relationships, 6,854 interaction
rows, 3,252 condition rows, 2,491 sources, 25,061 products and 10,106 claim rows. The table is left as the record of
the run it describes rather than rewritten.

## What did not run, and why

| not run | why |
|---|---|
| `docker compose up` on an empty database | Docker is not installed on the build machine. The same loader ran natively on 4.4.28 with Java 11, which is the path the README documents. `Code/audit/F9_COMPOSE_REVIEW.md` is a static review of the compose file, not a container run |
| The clean-room test (fresh folder, README only) | not done in this revision; it is the last step before a push and is listed in `GITHUB_READY.md` |
| The five recordings | the old ones showed the label this revision removes. They were deleted and their embeds taken out of the README rather than left describing a build that no longer exists |

## The 32 rows that are never chosen for an answer

32 interaction rows carry a cited sentence that does not support the row as written: the label contradicts the row,
or does not address the pair, or names one drug only, or denies the class claim. They stay in the graph and are
returned by the library queries; the answer layer never picks one while another row exists for the same pair. The IDs
are listed in the report to the owner.

## The three data cells that still carry a word this product must not show

`Code/data/neo4j_import/contraindications.csv` row `ezetimibe|Epilepsy||Caution` carries the label's own sentence
about temporarily stopping the tablet, and `all_claim_rows.csv` and `contraindications.csv` carry the reason text that
quotes the label's own wording for two kinds of eardrum perforation. These are verbatim quotations from the cited
documents, in three cells. Rewriting them would falsify the quotation, so they stay, and they are the only
occurrences left in the shipped tree outside the two scan patterns in the test files.

## What changed in the numbers

The relationship count fell from 114,553 to 104,210 because a row's source link used to be stored twice, under two
different names. It is one edge per citing row now; no source link was lost (V5 = 0, V111 = 0). The name count in
the interaction graph rose from 1,605 to 1,639 because the flag is computed from the rows instead of typed into the
CSV: four names carried it with nothing behind them and 38 names with a row did not.
