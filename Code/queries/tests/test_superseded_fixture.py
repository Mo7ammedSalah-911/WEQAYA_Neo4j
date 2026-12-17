#!/usr/bin/env python3
"""F6: prove the superseded mechanism works, using a synthetic nonclinical fixture.

There are zero superseded rows in the real data - every blank-versus-"all trimesters" group pairs two different
sources - so the filter that hides superseded rows has nothing to hide. A mechanism that is never exercised is not
proven, so this test creates two ConditionRow nodes with a clearly nonclinical ingredient and condition name, marks
one superseded by the other, runs the same filter the shipped queries use, and then deletes both nodes and asserts
the graph is back to where it started.

Nothing clinical is invented: the names are TEST-F6-*, and the test fails if any of them survives it.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))

FIXTURE = """
CREATE (a:ConditionRow {row_key: 'TEST-F6-A', level: 'Caution', review_code: 'quote_matched'})
CREATE (b:ConditionRow {row_key: 'TEST-F6-B', level: 'Caution', review_code: 'quote_matched'})
CREATE (c:Condition {name: 'TEST-F6-CONDITION'})
CREATE (a)-[:FOR_CONDITION]->(c)
CREATE (b)-[:FOR_CONDITION]->(c)
SET b.superseded_by = 'TEST-F6-A', b.superseded_reason = 'synthetic fixture for the F6 filter'
"""

FILTER = """
MATCH (cr:ConditionRow)-[:FOR_CONDITION]->(c:Condition {name: 'TEST-F6-CONDITION'})
WHERE cr.superseded_by IS NULL OR $include_superseded
RETURN collect(cr.row_key) AS visible
"""

CLEANUP = """
MATCH (cr:ConditionRow) WHERE cr.row_key STARTS WITH 'TEST-F6-' DETACH DELETE cr
WITH 1 AS x
MATCH (c:Condition) WHERE c.name = 'TEST-F6-CONDITION' DELETE c
"""


def main():
    from neo4j import GraphDatabase
    driver = GraphDatabase.driver(os.environ.get('NEO4J_URI', 'bolt://localhost:7687'),
                                  auth=(os.environ.get('NEO4J_USER', 'neo4j'), os.environ['NEO4J_PASSWORD']))
    checks, failures = [], 0

    def check(ok, text):
        nonlocal failures
        failures += 0 if ok else 1
        checks.append(('PASS' if ok else 'FAIL', text))

    try:
        with driver.session() as s:
            s.run(CLEANUP).consume()
            s.run(FIXTURE).consume()
            default = s.run(FILTER, include_superseded=False).single()['visible']
            widened = s.run(FILTER, include_superseded=True).single()['visible']
        check(sorted(default) == ['TEST-F6-A'], 'default run hides the superseded row (%s)' % sorted(default))
        check(sorted(widened) == ['TEST-F6-A', 'TEST-F6-B'], 'include_superseded shows both rows (%s)' % sorted(widened))
        with driver.session() as s:
            s.run(CLEANUP).consume()
            left = s.run("MATCH (n) WHERE (n:ConditionRow AND n.row_key STARTS WITH 'TEST-F6-') "
                         "OR (n:Condition AND n.name = 'TEST-F6-CONDITION') RETURN count(n) AS c").single()['c']
        check(left == 0, 'the fixture is removed afterwards (%d nodes left)' % left)
    finally:
        driver.close()

    lines = ['F6 superseded fixture (synthetic, nonclinical)', ''] + ['%s %s' % c for c in checks]
    lines.append('')
    lines.append('%d checks, %d failed' % (len(checks), failures))
    open(os.path.join(ROOT, 'audit', 'superseded_fixture.txt'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main())
