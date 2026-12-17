#!/bin/bash
# Loads the graph into Neo4j and prints the counts it measured.
#
# Runs as the `loader` service in docker compose, after Neo4j reports healthy, and can also be run by hand against a
# native Neo4j (set KG_BASE to this cypher/ directory and NEO4J_URI to that server). It is idempotent: the load
# script uses MERGE throughout, so running it twice on the same database produces the same graph, not duplicates.
#
# Every expected count is read from MANIFEST.counts in this archive, which scripts/make_manifest.py generates from
# the archive's own tables and from audit/load_verification.json. A count the manifest does not state is reported as
# unchecked, never silently skipped and never guessed.
set -u

# There is no default password anywhere in this archive: the load stops here rather than opening a database that
# anyone who reads this file could open. Copy .env.example to .env and set it, or export it.
PASS="${NEO4J_PASSWORD:?NEO4J_PASSWORD is not set: copy .env.example to .env and set it, or export NEO4J_PASSWORD}"
URI="${NEO4J_URI:-bolt://neo4j:7687}"
# In the container this directory is the mount point /cypher; KG_BASE exists so the same script can be run
# outside a container against a local Neo4j, which is how the packaged loader is tested.
BASE="${KG_BASE:-/cypher}"
LOADER="$BASE/neo4j_schema_and_load.cypher"
COUNTS="${KG_COUNTS:-$BASE/../MANIFEST.counts}"

CS="${CYPHER_SHELL:-cypher-shell}"   # in the container the binary is on PATH, because this runs under a non-login bash; a local run can point at one
q() { "$CS" -a "$URI" -u neo4j -p "$PASS" --format plain "$1" 2>/dev/null | tail -1 | tr -d '"'; }

expect() {
  # $1 = key in MANIFEST.counts (one key=value per line). Read with awk, because the Neo4j image is a JRE image and
  # carries no Python interpreter: reading the counts with one reported every count as unchecked - and still
  # printed PASS - on an image without it. Prints the value, or nothing when the key is absent.
  awk -F= -v k="$1" '$1 == k { print $2; exit }' "$COUNTS" 2>/dev/null
}

echo "[loader] waiting for Neo4j at $URI"
for i in $(seq 1 60); do
  if [ "$(q 'RETURN 1')" = "1" ]; then echo "[loader] Neo4j answered after ${i} attempts"; break; fi
  sleep 3
  if [ "$i" = "60" ]; then echo "[loader] FAIL: Neo4j never answered"; exit 1; fi
done

echo "[loader] running the schema and load script ($LOADER)"
"$CS" -a "$URI" -u neo4j -p "$PASS" -f "$LOADER" > /tmp/load.log 2>&1
rc=$?
echo "[loader] load exit code: $rc"
if [ "$rc" != "0" ]; then echo "[loader] FAIL: load did not complete"; tail -20 /tmp/load.log; exit 1; fi

if [ ! -f "$COUNTS" ]; then
  echo "[loader] FAIL: no MANIFEST.counts at $COUNTS, so there is nothing to check the load against"
  exit 1
fi

status=0
check_count() {  # $1 label, $2 returned value
  want=$(expect "$1")
  if [ -z "$want" ]; then
    echo "[loader] unchecked $1: MANIFEST.counts states no expected value (returned $2)"
    return
  fi
  echo "[loader] $1=$2 (manifest states $want)"
  [ "$2" = "$want" ] || { echo "[loader] MISMATCH $1: expected $want, got $2"; status=1; }
}

check_count nodes "$(q 'MATCH (n) RETURN count(n)')"
check_count relationships "$(q 'MATCH ()-[r]->() RETURN count(r)')"
check_count interactions "$(q 'MATCH (x:Interaction) RETURN count(x)')"
check_count condition_rows "$(q 'MATCH (cr:ConditionRow) RETURN count(cr)')"
check_count sources "$(q 'MATCH (s:Source) RETURN count(s)')"
check_count products "$(q 'MATCH (p:Product) RETURN count(p)')"
check_count claim_rows "$(q 'MATCH (n) WHERE n:Interaction OR n:ConditionRow RETURN count(n)')"

if [ "$status" = "0" ]; then
  echo "[loader] PASS: the graph loaded and every count matches what this archive's MANIFEST.counts states"
else
  echo "[loader] FAIL: counts do not match this archive's MANIFEST.counts; see the lines above"
fi
echo "[loader] the database stays running; query it with: cypher-shell -u neo4j -p <password>"
exit $status
