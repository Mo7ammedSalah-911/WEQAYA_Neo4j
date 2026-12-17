#!/usr/bin/env python3
"""F5: no two ingredient names that differ only by punctuation or spacing may stay unrecorded.

A pair is recorded when either an ALIAS_OF edge joins the two names in the graph, or a row in
near_duplicate_decisions.csv names the pair. A pair that is neither is a silent split: two nodes for one substance,
each with its own product count, and a search that finds only one of them.

Run: python3 scripts/check_near_duplicates.py   (exit 1 if any pair is unrecorded)
"""
import csv
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, 'data', 'neo4j_import')


def norm(s):
    return re.sub(r'[^a-z0-9]', '', s.lower())


def main():
    ing = [r['name'] for r in csv.DictReader(open(os.path.join(DATA, 'ingredients.csv'), encoding='utf-8'))
           if r['is_ingredient'] == 'true']
    groups = {}
    for n in ing:
        groups.setdefault(norm(n), []).append(n)
    pairs = [tuple(sorted(v)) for v in groups.values() if len(v) > 1]

    decisions = set()
    for r in csv.DictReader(open(os.path.join(DATA, 'near_duplicate_decisions.csv'), encoding='utf-8')):
        decisions.add(tuple(sorted((r['name_a'], r['name_b']))))

    aliased = set()
    for r in csv.DictReader(open(os.path.join(DATA, 'ingredient_salt_synonym_map.csv'), encoding='utf-8')):
        if r['review'] == 'ok':
            aliased.add(tuple(sorted((r['alias'], r['canonical']))))

    members = {r['ingredient'] for r in csv.DictReader(open(os.path.join(DATA, 'interaction_members.csv'), encoding='utf-8'))}

    lines = ['F5 near-duplicate check', '']
    failures = 0
    for p in sorted(pairs):
        recorded = p in decisions or p in aliased
        failures += 0 if recorded else 1
        where = 'alias' if p in aliased else ('decision' if p in decisions else 'UNRECORDED')
        in_rows = [n for n in p if n in members]
        lines.append('%-4s %-58s %-12s interaction rows: %s' % (
            'OK' if recorded else 'FAIL', ' | '.join(p), where, ', '.join(in_rows) if in_rows else 'none'))
    lines.append('')
    lines.append('%d pairs differing only by punctuation or spacing, %d unrecorded' % (len(pairs), failures))
    lines.append('A pair with no interaction row improves product search and ingredient lookup only; it does not '
                 'change interaction reach, and that is measured above rather than assumed.')
    out = os.path.join(ROOT, 'audit', 'near_duplicate_check.txt')
    open(out, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main())
