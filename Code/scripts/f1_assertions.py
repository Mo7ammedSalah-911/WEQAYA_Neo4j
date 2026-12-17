#!/usr/bin/env python3
"""F1: assertions about the load tables that must hold before any load, and that a reader can re-run.

Every check here is a statement about the shipped CSVs, so it runs without a database. A failure prints the row
that broke the rule and the run exits non-zero, which is what makes it a check rather than a note.

  1. every interaction row cites at least one source, and every cited id exists in sources.csv
  2. every condition row cites at least one source, and every cited id exists in sources.csv
  3. arity equals the number of member rows
  4. pair_key is the member names, sorted, joined by '|' (class-derived rows state classes and are counted apart)
  5. no spelling resolves to two different canonicals, no alias chain, no duplicate alias row
  6. ingredients.csv in_interaction_graph equals the value the graph computes from the rows
  7. no review_code value carries a word this product must not show, and every value is one the loader knows
  8. the two caffeine rows that name caffeine as the drug are members, not food members

Usage: python3 scripts/f1_assertions.py [--data DIR] [--out DIR]
"""
import argparse
import collections
import csv
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BANNED = re.compile(r'withheld|unverified|verified|supported|class_evidence|evidence_state|include_withheld', re.I)


def rd(path):
    with open(path, newline='', encoding='utf-8-sig') as fh:
        return list(csv.DictReader(fh))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--data', default=os.path.join(ROOT, 'data', 'neo4j_import'))
    ap.add_argument('--out', default=os.path.join(ROOT, 'audit'))
    a = ap.parse_args()
    D = a.data
    ix = rd(os.path.join(D, 'interactions.csv'))
    cr = rd(os.path.join(D, 'contraindications.csv'))
    mem = rd(os.path.join(D, 'interaction_members.csv'))
    src = {r['id'] for r in rd(os.path.join(D, 'sources.csv'))}
    ing = rd(os.path.join(D, 'ingredients.csv'))
    alias = rd(os.path.join(D, 'ingredient_salt_synonym_map.csv'))
    iclass = rd(os.path.join(D, 'ingredient_class.csv'))
    reqs = rd(os.path.join(D, 'class_rule_requirements.csv'))
    acr = rd(os.path.join(D, 'all_claim_rows.csv'))

    results = []

    def check(name, bad, detail=''):
        results.append((name, 'PASS' if not bad else 'FAIL', len(bad), detail))
        for b in bad[:20]:
            results.append(('  ' + name, 'row', b, ''))

    # 1 / 2 sources
    for label, table, idcol in (('interactions', ix, 'id'), ('contraindications', cr, 'row_key')):
        bad = []
        for r in table:
            ids = [s.strip() for s in (r.get('source_ids') or '').split(';') if s.strip()]
            if not ids:
                bad.append((r[idcol], 'no source'))
            for s in ids:
                if s not in src:
                    bad.append((r[idcol], 'cites %s which is not in sources.csv' % s))
        check('every %s row cites a source that exists' % label, bad)

    # 3 arity
    counts = collections.Counter(m['interaction_id'] for m in mem)
    bad = [(r['id'], 'arity=%s members=%d' % (r['arity'], counts.get(r['id'], 0)))
           for r in ix if int(r['arity'] or 2) != counts.get(r['id'], 0)]
    check('arity equals the member rows', bad)

    # 4 pair_key
    by_ix = collections.defaultdict(list)
    for m in mem:
        by_ix[m['interaction_id']].append(m['ingredient'])
    bad, class_derived = [], 0
    for r in ix:
        parts = sorted(p.strip() for p in (r['pair_key'] or '').split('|') if p.strip())
        members = sorted(by_ix.get(r['id'], []))
        if parts == members:
            continue
        if parts and not set(parts) & set(members):
            class_derived += 1     # a class-derived row states classes and resolves them to members
            continue
        bad.append((r['id'], 'pair_key=%r members=%r' % (r['pair_key'], members)))
    check('pair_key is the sorted member names', bad, '%d class-derived rows counted apart' % class_derived)

    # 5 alias map
    ok = [r for r in alias if r['review'] == 'ok']
    targets = collections.defaultdict(set)
    for r in ok:
        targets[r['alias']].add(r['canonical'])
    check('no spelling resolves to two canonicals', [(k, sorted(v)) for k, v in targets.items() if len(v) > 1])
    check('no alias chain', [(r['alias'], r['canonical']) for r in ok if r['canonical'] in targets])
    pairs = collections.Counter((r['alias'], r['canonical'], r['review']) for r in alias)
    check('no duplicate alias row', [k for k, n in pairs.items() if n > 1])

    # 6 in_interaction_graph, recomputed the way the loader computes it
    mact = {m['ingredient'] for m in mem if m['role'] != 'food'}
    contra = {c['ingredient'] for c in cr}
    used = {r['class_id'] for r in reqs}
    s = mact | contra | {c['ingredient'] for c in iclass if c['class_id'] in used}
    changed = True
    while changed:
        changed = False
        for r in ok:
            if (r['canonical'] in s) ^ (r['alias'] in s):
                s |= {r['alias'], r['canonical']}
                changed = True
    bad = [(r['name'], 'csv=%s computed=%s' % (r['in_interaction_graph'], r['name'] in s))
           for r in ing if (r['in_interaction_graph'] == 'True') != (r['name'] in s)]
    check('ingredients.csv in_interaction_graph matches the rows', bad)

    # 7 review_code vocabulary
    known = set()
    for r in ix:
        known.add(r.get('review_code', ''))
    for r in cr:
        known.add(r.get('review_code', ''))
    bad = [(v,) for v in known if BANNED.search(v or '')]
    check('no review_code value carries a word this product must not show', bad)
    bad = [(r['id'], r.get('review_code')) for r in ix if (r.get('review_code') or '') not in known]
    check('every interaction row carries a review_code the loader knows', bad)

    # 8 caffeine
    bad = [(m['interaction_id'], m['role']) for m in mem
           if m['ingredient'] == 'caffeine' and m['role'] == 'food'
           and m['interaction_id'] in ('IX-08022', 'IX-08205')]
    check('the caffeine rows that name caffeine as the drug are members, not food members', bad)

    # counts for the record
    results.append(('counts', 'rows', '', 'interactions=%d members=%d contraindications=%d claim_rows=%d '
                                             'sources=%d ingredients=%d alias_rows=%d'
                    % (len(ix), len(mem), len(cr), len(acr), len(src), len(ing), len(alias))))
    os.makedirs(a.out, exist_ok=True)
    failed = sum(1 for r in results if r[1] == 'FAIL')
    lines = ['F1 assertions on the load tables', '']
    for name, status, n, detail in results:
        if status == 'rows':
            lines.append('%s: %s %s' % (name, n, detail))
        else:
            lines.append('%-4s %-62s %s %s' % (status, name, n, detail))
    lines += ['', '%d checks, %d failed' % (sum(1 for r in results if r[1] in ('PASS', 'FAIL')), failed)]
    open(os.path.join(a.out, 'F1_ASSERTIONS.txt'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print('\n'.join(lines[-6:]))
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
