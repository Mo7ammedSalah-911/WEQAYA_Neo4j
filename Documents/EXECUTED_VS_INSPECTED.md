# R440 candidate: what was executed here, and what was only inspected

Machine: Neo4j 4.4.28 Community, native install (Docker is not installed on this machine), heap 512M, import
directory the candidate's own CSV folder. Date: 2026-12-15.

## Executed, with the artifact that holds the output

| what | command | artifact | result |
|---|---|---|---|
| CSV audit (23 checks) | `python3 scripts/audit_csv.py` | `Code/audit/audit_csv_output.csv` | 23 checks, 0 failed |
| Full load, twice | `cypher-shell -f cypher/neo4j_schema_and_load.cypher` | `Code/audit/load_verification.json`, `Code/audit/idempotency_proof.json` | exit 0 both times; 0 nodes and 0 relationships created on replay; 0 differing lines on nodes or relationships |
| V-query block | inside the load file | `Code/audit/load_verification.json` | runs as part of the load, exit 0 |
| F1 inventory and behaviour | `scripts/f1_inventory.py`, `scripts/f1_assertions.py` | `audit/F1_INVENTORY.md`, `audit/F1_ASSERTIONS.txt` | 12 of 12 blocks done; 13 tested modes; default runs return only `carrying its sentence` rows |
| CLI suite | `queries/tests/test_kg_check.py` | `audit/kg_check_tests.txt` | 52 cases, 0 failed |
| Library queries | `queries/tests/test_library_queries.py` | `audit/library_queries.txt` | 11 queries, 0 failed |
| Search safety | `queries/tests/test_search_safety.py` | `audit/search_safety_tests.txt` | 7 checks, 0 failed |
| F6 superseded fixture | `queries/tests/test_superseded_fixture.py` | `audit/superseded_fixture.txt` | 3 checks, 0 failed |
| F5 near-duplicates | `scripts/check_near_duplicates.py` | `audit/near_duplicate_check.txt` | 5 pairs, 0 unrecorded |
| F3 document gate | `scripts/make_docs.py --check --check-paths --gate` | `README.md`, `COVERAGE.md` | 25 table lines 0 mismatches, 11 references 0 missing |
| F9 static compose review | `scripts/check_compose.py` | `audit/F9_COMPOSE_REVIEW.md` | 8 checks, 0 failed |
| Phase 3(c) coverage | `scripts/must_have_coverage.py` | `audit/MUST_HAVE_COVERAGE.md` | 74 pairs measured |
| Whole set | `scripts/verify_release.py` | `audit/VERIFICATION_RECORD.json` | 11 checks, 11 passed, 0 failed, 1 not executed |

## Inspected only, NOT executed

- `docker compose up` on an empty database: Docker is not installed here. The compose file is reviewed statically.
- The independent frozen-copy run: this is the verifier's job; nothing here claims it.
- The clean-room walkthrough: a copy of Code/ and Documents/ was made in a fresh folder and the non-database steps
  were re-run there successfully; the database steps were run against the same local instance, so it is a partial
  clean room, not a fresh machine.

## Count differences against MANIFEST.counts, and why

`MANIFEST.counts` ships: nodes=44461, relationships=114549, interactions=6828, condition_rows=3252, sources=2485,
products=25061, claim_rows=10080. The loaded graph matches every
one of those on this machine, with no difference to explain. Two counts changed during the release and both are
explained by a fix: relationships 114,512 -> 114,549 (36 `ABSENCE_FOR_PAIR` edges from F2, plus 3 `ALIAS_OF` edges
from F5; 114,512 + 36 + 3 = 114,551, and the 2 climazole aliases removed by F4 give 114,549), and nodes 44,460 ->
44,461 (the single `Meta` node F10 adds).
