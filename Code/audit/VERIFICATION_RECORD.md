# Phase 5 verification record

Generated 2026-12-17T13:38:59+02:00 by `scripts/verify_release.py`. Every line is a shipped check run on the final candidate.

| check | result | artifact |
|---|---|---|
| F3 data audit | PASS | `audit/audit_csv_output.csv` |
| F3 document drift gate | PASS | `README.md` |
| F1 inventory | PASS | `audit/F1_INVENTORY.md` |
| F1 table assertions | PASS | `audit/F1_ASSERTIONS.txt` |
| F5 near-duplicate check | PASS | `audit/near_duplicate_check.txt` |
| F6 superseded fixture | PASS | `audit/superseded_fixture.txt` |
| F9 static compose review | PASS | `audit/F9_COMPOSE_REVIEW.md` |
| Phase 6 secret scan | PASS | `audit/SECRET_SCAN.md` |
| Phase 4 query library counts | PASS | `queries/tests/expected_counts.json` |
| F10/F11 CLI and search tests | PASS | `audit/kg_check_tests.txt` |
| F11 search safety | PASS | `audit/search_safety_tests.txt` |
| Phase 4 library queries | PASS | `audit/library_queries.txt` |
| Phase 3(c) coverage measurement | PASS | `audit/MUST_HAVE_COVERAGE.md` |
| docker compose up on an empty database | NOT EXECUTED | docker is not installed on the machine this archive was built on, so the compose path is reviewed statically in audit/F9_COMPOSE_REVIEW.md. The same loader was run for real on a native Neo4j 4.4.28 Community with Java 11, which is the path README.md documents under "Manual load" |

13 checks, 13 passed, 0 failed, 1 not executed.
