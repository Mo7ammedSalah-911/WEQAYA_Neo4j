#!/usr/bin/env bash
# Runs the query library against a loaded graph and compares every row count with the recorded one.
# Why a runner and not a note: a query that silently starts returning zero rows after a schema change looks exactly
# like a query with no results, and only a recorded expectation tells them apart. A mismatch exits non-zero.
#
# Usage: NEO4J_PASSWORD=... [NEO4J_URI=bolt://localhost:7687] bash queries/tests/run_query_tests.sh
#        NEO4J_PASSWORD=... bash queries/tests/run_query_tests.sh --record     (re-measure and store the counts)
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
exec python3 "$HERE/run_query_tests.py" "$@"
