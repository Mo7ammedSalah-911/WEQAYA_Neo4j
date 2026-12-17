#!/usr/bin/env python3
"""Sweep every row of the delivered data and count what is wrong with it.

Why: the archive's checks so far ask whether the graph holds what the CSVs say. This asks the other question -
whether the CSVs themselves hold rows that are wrong, unreachable or unstated - and puts every finding in one of
three buckets, because "fix everything" needs a list that closes:

  fixable      the row is wrong and the data needed to correct it is in the archive
  source_lacks the row is incomplete because the source never said it (no quotation, no ATC code)
  not_a_problem the row looks odd and is correct as it stands

  python3 scripts/sweep_data.py            # count and print
  python3 scripts/sweep_data.py --write    # also write audit/SWEEP.json
"""
import argparse, collections, csv, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
DATA = os.path.join(ROOT, 'data', 'neo4j_import')

SEV = {'Contraindicated', 'Major', 'Moderate', 'Minor'}
LEVEL = {'Contraindicated', 'Caution'}
ROUTE_OK = re.compile(r'^(any|systemic|[a-z-]+(\+[a-z-]+)*)$')


def rows(name):
    with open(os.path.join(DATA, name), encoding='utf-8') as fh:
        return list(csv.DictReader(fh))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--write', action='store_true')
    a = ap.parse_args()

    it = rows('interactions.csv')
    mem = rows('interaction_members.csv')
    con = rows('contraindications.csv')
    src = rows('sources.csv')
    ing = rows('ingredients.csv')
    pi = rows('product_ingredient.csv')
    pr = rows('products_full.csv')
    cr = rows('class_rules.csv')
    crr = rows('class_rule_requirements.csv')
    ab = rows('no_documented_interaction_found.csv')
    food = rows('food_members.csv')

    ing_names = {r['name'] for r in ing}
    food_names = {r['name'] for r in food}
    src_ids = {r['id'] for r in src}
    it_ids = {r['id'] for r in it}
    cond_names = {r['name'] for r in rows('conditions.csv')}
    prod_ids = {r['medicine_id'] for r in pr}
    rule_ids = {r['id'] for r in cr}
    class_ids = {r['class_id'] for r in rows('drug_classes.csv')}

    members = collections.defaultdict(list)
    for m in mem:
        members[m['interaction_id']].append(m['ingredient'])

    findings = []

    def add(name, count, bucket, detail):
        findings.append({'check': name, 'count': count, 'bucket': bucket, 'detail': detail})

    # ---- referential integrity
    orphan_members = [m for m in mem if m['interaction_id'] not in it_ids]
    add('member rows pointing at an interaction id that is not in interactions.csv',
        len(orphan_members), 'fixable', 'the member row is the defect, not the interaction')
    unknown_ing = sorted({m['ingredient'] for m in mem
                          if m['ingredient'] not in ing_names and m['ingredient'] not in food_names})
    add('member rows naming an ingredient that is not in ingredients.csv and is not a food',
        len(unknown_ing), 'fixable', ', '.join(unknown_ing[:6]))
    bad_src = [r for r in it if not (r['source_ids'] or '').strip()
               or any(s.strip() and s.strip() not in src_ids for s in (r['source_ids'] or '').split(';'))]
    add('interaction rows whose source_ids is empty or names a source that is not in sources.csv',
        len(bad_src), 'fixable', ', '.join(r['id'] for r in bad_src[:6]))
    bad_src_c = [r for r in con if not (r['source_ids'] or '').strip()
                 or any(s.strip() and s.strip() not in src_ids for s in (r['source_ids'] or '').split(';'))]
    add('condition rows whose source_ids is empty or names a missing source', len(bad_src_c), 'fixable', '')
    bad_pi = [r for r in pi if r['medicine_id'] not in prod_ids]
    add('product-ingredient rows pointing at a medicine_id that is not in products_full.csv',
        len(bad_pi), 'fixable', '')
    bad_pi_ing = [r for r in pi if r['ingredient'] not in ing_names]
    add('product-ingredient rows naming an ingredient that is not in ingredients.csv',
        len(bad_pi_ing), 'fixable', ', '.join(sorted({r['ingredient'] for r in bad_pi_ing})[:6]))
    add('class-rule requirements pointing at a rule or a class that does not exist',
        len([r for r in crr if r['rule_id'] not in rule_ids or r['class_id'] not in class_ids]), 'fixable', '')
    single = [r for r in ab if not re.search(r'[+;,]', r['ingredient'])]
    # a qualified name is not a misspelling: 'zinc (other drugs)' and 'acetylcysteine (injection)' name a scope the
    # source set, and attaching them to the bare ingredient would widen the claim the source made, so they stay
    # unlinked and the loader states why.
    add('absence rows naming one ingredient under a qualifier the vocabulary does not carry',
        len([r for r in single if r['ingredient'] not in ing_names]), 'not_a_problem',
        ', '.join(r['ingredient'] for r in single if r['ingredient'] not in ing_names)[:90])
    add('absence rows naming a combination or a class phrase rather than one ingredient',
        len(ab) - len(single), 'not_a_problem',
        'a documented absence can be about a pair or a class, and those are recorded as the source phrased them')

    # ---- the rows the graph cannot hold twice
    pair = collections.Counter(r['pair_key'] for r in it)
    dupes = {k: v for k, v in pair.items() if v > 1}
    add('interaction rows sharing a pair_key with another row (the loader merges on pair_key)',
        len(it) - len(pair), 'fixable', '; '.join('%s x%d' % (k, v) for k, v in list(dupes.items())[:6]))

    # ---- closed sets and required values
    add('interaction rows with a severity outside the closed set',
        len([r for r in it if r['severity'] not in SEV]), 'fixable', '')
    add('interaction rows with an empty evidence_level',
        len([r for r in it if not (r['evidence_level'] or '').strip()]), 'source_lacks',
        'the row was graded from a label that states no study type')
    add('interaction rows with an empty quotation',
        len([r for r in it if not (r['quotation'] or '').strip()]), 'source_lacks',
        'the fetched text is not in the archive, so a quotation cannot be recovered without re-fetching')
    add('condition rows with a level outside the closed set',
        len([r for r in con if r['level'] not in LEVEL]), 'fixable', '')
    add('condition rows with an empty quotation',
        len([r for r in con if not (r['quotation'] or '').strip()]), 'source_lacks', '')
    add('rows with a route_scope that is empty or not a route list',
        len([r for r in it + con if not ROUTE_OK.match((r['route_scope'] or '').strip())]), 'fixable', '')

    # ---- pair_key, arity, self-pairs
    def key_of(row):
        # the file writes the drug first and a food or drink second, so the key is compared as a set, not a string
        return sorted((row['pair_key'] or '').split('|'))
    key_mismatch = [r for r in it if key_of(r) != sorted(set(members.get(r['id'], [])))]
    add('interaction rows whose pair_key does not match their own members', len(key_mismatch), 'not_a_problem',
        'the row keys on the classes it was written about, not on the members: '
        + ', '.join('%s key=%r members=%s' % (r['id'], r['pair_key'], sorted(set(members.get(r['id'], []))))
                    for r in key_mismatch[:3]))
    arity_bad = [r for r in it if str(r['arity']) != str(len(set(members.get(r['id'], []))))]
    add('interaction rows whose arity does not match their member count', len(arity_bad), 'fixable',
        ', '.join(r['id'] for r in arity_bad[:6]))
    selfpair = [r for r in it if len(set(members.get(r['id'], []))) == 1]
    add('interaction rows whose two members are the same ingredient', len(selfpair), 'fixable',
        ', '.join(r['id'] for r in selfpair[:6]))

    # ---- product and ingredient level
    add('product rows with no English name',
        len([r for r in pr if not (r['product_name_en'] or '').strip()]), 'source_lacks', '')
    add('product rows with no Arabic name',
        len([r for r in pr if not (r['product_name_ar'] or '').strip()]), 'source_lacks', '')
    add('ingredient names that appear twice in ingredients.csv',
        len(ing) - len(ing_names), 'fixable', '')
    add('ingredient rows with an ATC code that is not a level-5 code',
        len([r for r in ing if (r['atc_code'] or '').strip() and not re.match(r'^[A-Z]\d{2}[A-Z]{2}\d{2}$',
                                                                              r['atc_code'].strip())]),
        'fixable', '')
    add('ingredient rows with no ATC code', len([r for r in ing if not (r['atc_code'] or '').strip()]),
        'source_lacks', 'WHO publishes no level-5 code for herbals, elements, excipients and non-substances')

    # ---- sources
    add('source rows with no url or no section reference',
        len([r for r in src if not (r['url'] or '').strip() or not (r['section_or_reference'] or '').strip()]),
        'source_lacks', 'a monograph with no numbered section is cited by its title')

    out = collections.Counter()
    for f in findings:
        out[f['bucket']] += 1
    width = max(len(f['check']) for f in findings)
    for f in findings:
        if f['count']:
            print('%-*s %6d  %-14s %s' % (width, f['check'], f['count'], f['bucket'], f['detail'][:60]))
    print('\n%d checks, %d with a non-zero count' % (len(findings), sum(1 for f in findings if f['count'])))
    print('buckets: fixable %d, source_lacks %d, not_a_problem %d'
          % (out['fixable'], out['source_lacks'], out['not_a_problem']))
    if a.write:
        json.dump({'checks': findings, 'rows': {'interactions': len(it), 'members': len(mem),
                                                'conditions': len(con), 'sources': len(src),
                                                'ingredients': len(ing), 'products': len(pr),
                                                'product_ingredient': len(pi), 'absences': len(ab)}},
                  open(os.path.join(ROOT, 'audit', 'SWEEP.json'), 'w', encoding='utf-8'), indent=1)
        print('wrote audit/SWEEP.json')
    return 0


if __name__ == '__main__':
    sys.exit(main())
