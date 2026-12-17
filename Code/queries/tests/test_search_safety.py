#!/usr/bin/env python3
"""F11 search-safety tests, over the Bolt driver in READ_ONLY mode.

Three things must hold, and each is a way a search can mislead:
  1. an exact search returns only exact rows, and a spelling-variant search returns only variant rows - the two
     tiers are never merged into one list that reads as if every row matched;
  2. every variant row carries the look-alike warning, because one-edit distance cannot separate drugs one letter
     apart;
  3. an Arabic ingredient query returns an explicit message, never an empty list, because an empty list reads as
     "no such drug" when the truth is "this archive has no Arabic ingredient names".

Run: NEO4J_PASSWORD=... python3 queries/tests/test_search_safety.py
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(ROOT, 'scripts'))
import kg_check  # reuse the one read-only loader/connection policy


def run_file(name, **params):
    from neo4j import GraphDatabase, READ_ACCESS
    query = kg_check.load_query(os.path.join(ROOT, 'queries', name))
    driver = GraphDatabase.driver(os.environ.get('NEO4J_URI', 'bolt://localhost:7687'),
                                  auth=(os.environ.get('NEO4J_USER', 'neo4j'), os.environ['NEO4J_PASSWORD']))
    try:
        with driver.session(default_access_mode=READ_ACCESS) as session:
            return [dict(r) for r in session.execute_read(lambda tx: list(tx.run(query, **params)))]
    finally:
        driver.close()


def main():
    if not os.environ.get('NEO4J_PASSWORD'):
        raise SystemExit('set NEO4J_PASSWORD')
    checks, failures = [], 0

    def check(ok, text):
        nonlocal failures
        failures += 0 if ok else 1
        checks.append(('PASS' if ok else 'FAIL', text))

    exact = run_file('10_search_tolerant.cypher', q='paracetamol')
    kinds = {r['match_kind'] for r in exact}
    check(bool(exact) and kinds == {'exact'}, 'exact search returns only exact rows (%d rows, kinds %s)' % (len(exact), sorted(kinds)))
    check(all(not (r.get('match_warning') or '') for r in exact), 'exact rows carry no look-alike warning')

    variant = run_file('10_search_tolerant.cypher', q='paracetmol')
    kinds = {r['match_kind'] for r in variant}
    check(bool(variant) and kinds == {'spelling_variant'},
          'misspelling returns only spelling_variant rows (%d rows, kinds %s)' % (len(variant), sorted(kinds)))
    check(all((r.get('match_warning') or '').startswith('Spelling-variant match') for r in variant),
          'every spelling_variant row carries the look-alike warning')

    arabic = run_file('09_ingredient_arabic.cypher', q='باراسيتامول')
    check(len(arabic) == 1, 'Arabic ingredient query returns exactly one message row, not an empty list')
    if arabic:
        row = arabic[0]
        check(row.get('lookup_status') == 'no_arabic_ingredient_names_loaded',
              'Arabic lookup status says why there is no match (%r)' % row.get('lookup_status'))
        check('transliterat' in (row.get('message') or ''),
              'Arabic message says nothing was transliterated and that this is not an absence')

    out = os.path.join(ROOT, 'audit', 'search_safety_tests.txt')
    lines = ['F11 search-safety tests (Bolt, read-only)', '']
    lines += ['%s %s' % c for c in checks]
    lines.append('')
    lines.append('%d checks, %d failed' % (len(checks), failures))
    open(out, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main())
