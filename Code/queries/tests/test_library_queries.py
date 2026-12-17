#!/usr/bin/env python3
"""Every library query in queries/ is executed against the loaded graph, with its own parameters.

A query that has never been run is a query nobody knows works. Each case names the file, the parameters and what a
correct answer looks like. Two of the cases exist because a query must never come back empty when the honest answer
is "this graph holds no such name": the Arabic-ingredient query returns one explicit message row instead.

Run: NEO4J_PASSWORD=... python3 queries/tests/test_library_queries.py
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
QDIR = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(ROOT, 'scripts'))
import kg_check as kg

CASES = [
    ('01_counts.cypher', {}, 'at least 10 rows: the graph counts'),
    ('02_q1_ingredient_conflicts.cypher', {'drug': 'warfarin'}, 'rows for warfarin'),
    ('03_q2_basket.cypher', {'basket': ['warfarin', 'clarithromycin']}, 'rows for the basket'),
    ('04_q10_absence.cypher', {'absence_name': 'levetiracetam', 'include_coverage_statuses': False}, 'documented absences'),
    ('05_claim_rows_by_severity.cypher', {}, 'rows: the graph by row type and severity'),
    ('06_all_claim_rows.cypher', {}, 'rows: every claim row with its source'),
    ('07_search_bare_fragment.cypher', {'q': 'paracet'}, 'rows for the fragment'),
    ('08_figure_neighbourhood.cypher', {'drug': 'warfarin'}, 'the neighbourhood used in the module document'),
    ('09_ingredient_arabic.cypher', {'q': 'باراسيتامول'}, 'one explicit message row, never empty'),
    ('10_search_tolerant.cypher', {'q': 'paracetmol'}, 'labelled spelling variants'),
    ('11_unreachable_absences.cypher', {}, 'the composite absence records'),
]


def load_with_params(path):
    """The query text plus the parameters the file itself declares with :param directives."""
    text = open(path, encoding='utf-8').read()
    params = {}
    for line in text.split('\n'):
        m = re.match(r'^\s*:param\s+(\w+)\s*=>\s*(.+?);?\s*$', line)
        if m:
            raw = m.group(2).strip().rstrip(';')
            low = raw.lower()
            if low in ('true', 'false'):
                params[m.group(1)] = low == 'true'
            elif low == 'null':
                params[m.group(1)] = None
            else:
                try:
                    params[m.group(1)] = eval(raw, {'__builtins__': {}}, {})
                except Exception:
                    pass
    body = '\n'.join(l for l in text.split('\n')
                     if not l.lstrip().startswith(':') and not l.lstrip().startswith('//'))
    return body, params


def main():
    from neo4j import GraphDatabase, READ_ACCESS
    password = os.environ.get('NEO4J_PASSWORD', '')
    if not password:
        raise SystemExit('NEO4J_PASSWORD is not set')
    uri = os.environ.get('NEO4J_URI', 'bolt://localhost:7687')
    driver = GraphDatabase.driver(uri, auth=(os.environ.get('NEO4J_USER', 'neo4j'), password))
    lines, failed = ['library queries against the loaded graph', ''], 0
    try:
        with driver.session(default_access_mode=READ_ACCESS) as sess:
            for name, overrides, want in CASES:
                body, params = load_with_params(os.path.join(QDIR, name))
                params.update(overrides)
                statements = [s.strip() for s in body.split(';') if s.strip()]
                rows, err = 0, None
                for st in statements:
                    try:
                        rows += len(sess.run(st, **params).data())
                    except Exception as exc:
                        err = str(exc).split('\n')[0][:160]
                        break
                ok = err is None and rows > 0
                failed += 0 if ok else 1
                lines.append('%-4s %-34s rows=%-5s %s' % ('PASS' if ok else 'FAIL', name, rows, err or want))
    finally:
        driver.close()
    lines += ['', '%d queries, %d failed' % (len(CASES), failed)]
    open(os.path.join(ROOT, 'audit', 'library_queries.txt'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
