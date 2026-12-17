#!/usr/bin/env python3
"""Check names against the WEQAYA research graph.

Transport: the official Neo4j Python driver over Bolt, in READ_ONLY access mode. Every query is read from
queries/user/*.cypher so there is one definition of each question, and answers come back as typed records: lists
stay lists and maps stay maps. cypher-shell is kept as a validation tool (the query library and the V-checks), not
as the end-user transport - its plain output does not quote list cells, so a positional parse of it silently
shifts every column after the first multi-valued one.

Three outcomes, and no others:
  found          a row exists for the pair, and it is returned in full
  none_recorded  no row in this graph covers the pair: a gap in the data, never a statement of safety
  name_not_found a name is not in this graph, with up to three close names offered

An answer carries the names, the severity, what the cited document says happens, what it says to do, the source
(name, URL and section) and the one-line disclaimer. Nothing else: no count of other rows, no internal code, no
tier, no debug field.

Usage:
  NEO4J_PASSWORD=... python3 scripts/kg_check.py --a warfarin --b ibuprofen [--json]
  NEO4J_URI=bolt://localhost:7687  NEO4J_USER=neo4j
"""
import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
USER_Q = os.path.join(ROOT, 'queries', 'user')

DISCLAIMER = ('Experimental research tool. Not clinically validated. Not medical advice. '
              'Do not use to decide whether a medicine is safe for you or anyone else.')


def load_query(name):
    """The query text without cypher-shell's :param directives, which are comments for the driver."""
    path = os.path.join(USER_Q, name)
    lines = [l for l in open(path, encoding='utf-8').read().split('\n') if not l.lstrip().startswith(':')]
    return '\n'.join(lines)


def jsonable(value):
    """Neo4j temporal and spatial types are not JSON; render them as strings rather than dropping them."""
    if isinstance(value, (str, int, float, bool)) or value is None:
        return value
    if isinstance(value, dict):
        return {k: jsonable(v) for k, v in value.items()}
    if isinstance(value, (list, tuple)):
        return [jsonable(v) for v in value]
    return str(value)


def session(uri, user, password):
    from neo4j import GraphDatabase, READ_ACCESS
    driver = GraphDatabase.driver(uri, auth=(user, password))
    return driver, driver.session(default_access_mode=READ_ACCESS)


def one(records):
    """The query is written to always return one row; if it ever does not, that is a defect and must be loud."""
    if not records:
        raise SystemExit('a query returned no record; refusing to report an empty answer')
    return {k: jsonable(v) for k, v in records[0].items()}


def resolve(name, uri, user, password):
    """A typed name to the canonical ingredient name this graph holds, or a reason it cannot be resolved."""
    driver, sess = session(uri, user, password)
    try:
        rec = sess.execute_read(lambda tx: tx.run(load_query('resolve_name.cypher'), name=name).single())
    finally:
        driver.close()
    return {k: jsonable(v) for k, v in rec.items()}


def suggestions(name, uri, user, password):
    driver, sess = session(uri, user, password)
    try:
        rows = sess.execute_read(lambda tx: list(tx.run(load_query('suggest_names.cypher'), name=name)))
    finally:
        driver.close()
    return [r['name'] for r in rows]


def check_pair(a, b, uri, user, password, routes=None):
    """One record for one pair, chosen by the documented order in queries/user/check_pair.cypher."""
    driver, sess = session(uri, user, password)
    try:
        rec = sess.execute_read(lambda tx: tx.run(load_query('check_pair.cypher'), a=a, b=b,
                                                  routes=list(routes or [])).single())
    finally:
        driver.close()
    return {k: jsonable(v) for k, v in rec.items()}


def check_combination(names, uri, user, password, routes=None):
    """The named-combination lane: a record applies only when all of its distinct members are present."""
    driver, sess = session(uri, user, password)
    try:
        rec = sess.execute_read(lambda tx: tx.run(load_query('check_combination.cypher'),
                                                  names=list(names), routes=list(routes or [])).single())
    finally:
        driver.close()
    return {k: jsonable(v) for k, v in rec.items()}


def coverage(names, uri, user, password):
    driver, sess = session(uri, user, password)
    try:
        rows = sess.execute_read(lambda tx: list(tx.run(load_query('coverage.cypher'), names=list(names))))
    finally:
        driver.close()
    return [{k: jsonable(v) for k, v in r.items()} for r in rows]


def products_for(fragment, uri, user, password, force_phonetic=False):
    """Exact first; the phonetic tier only when nothing matched exactly (or when the reader asks for it); the
    one-edit tier only when neither found anything. An exact answer is never widened, so its count cannot move."""
    driver, sess = session(uri, user, password)
    from search_keys import key_of
    try:
        rows = []
        if not force_phonetic:
            rows = sess.execute_read(lambda tx: list(tx.run(load_query('product_check.cypher'),
                                                            fragment=fragment)))
        if force_phonetic or not rows:
            rows = sess.execute_read(lambda tx: list(tx.run(load_query('product_check_phonetic.cypher'),
                                                            key=key_of(fragment))))
        if not rows and not force_phonetic:
            rows = sess.execute_read(lambda tx: list(tx.run(load_query('product_check_fuzzy.cypher'),
                                                            fragment=fragment)))
    finally:
        driver.close()
    return [{k: jsonable(v) for k, v in r.items()} for r in rows]


def phonetic_total(fragment, uri, user, password):
    """How many products the consonant key of this fragment reaches. Read only, and never part of an answer: it tells
    the reader that a spelling the file does not use is still one consonant key away, so nothing is hidden from them."""
    from search_keys import key_of
    driver, sess = session(uri, user, password)
    try:
        rows = sess.execute_read(lambda tx: list(tx.run(load_query('product_check_phonetic.cypher'),
                                                        key=key_of(fragment))))
    finally:
        driver.close()
    return int(rows[0]['total_matches']) if rows else 0


def resolve_products(inputs, uri, user, password):
    driver, sess = session(uri, user, password)
    try:
        rows = sess.execute_read(lambda tx: list(tx.run(load_query('resolve_products.cypher'), inputs=inputs)))
    finally:
        driver.close()
    return [{k: jsonable(v) for k, v in r.items()} for r in rows]


# ---------------------------------------------------------------------------- answer assembly

def ask_pair(typed_a, typed_b, uri, user, password, routes=None):
    """Resolve both names, then answer the pair. The resolution is what makes a trade name or a salt work."""
    ra, rb = resolve(typed_a, uri, user, password), resolve(typed_b, uri, user, password)
    out = {'asked_a': typed_a.strip(), 'asked_b': typed_b.strip(),
           'name_a': ra.get('canonical_name'), 'name_b': rb.get('canonical_name'),
           'resolved_through_a': ra.get('resolution'), 'resolved_through_b': rb.get('resolution'),
           'product_a': (ra.get('matched_products') or [None])[0],
           'product_b': (rb.get('matched_products') or [None])[0]}
    unresolved = []
    for typed, r in ((typed_a, ra), (typed_b, rb)):
        if not r.get('canonical_name'):
            cand = (r.get('product_ingredients') or []) + (r.get('matched_ingredients') or [])
            unresolved.append({'name': typed.strip(), 'candidates': cand[:3] or suggestions(typed, uri, user, password)})
    if unresolved:
        out.update({'result_status': 'name_not_found', 'unresolved': unresolved,
                    'disclaimer': DISCLAIMER})
        return out
    rec = check_pair(out['name_a'], out['name_b'], uri, user, password, routes=routes)
    out.update({k: v for k, v in rec.items() if k not in ('asked_a', 'asked_b', 'name_a', 'name_b')})
    return out


def list_classes(names, uri, user, password):
    """The cumulative lane: every class rule whose required classes this list satisfies, with its source."""
    driver, sess = session(uri, user, password)
    try:
        rec = sess.execute_read(lambda tx: tx.run(load_query('check_list_classes.cypher'), names=list(names)).single())
    finally:
        driver.close()
    if rec is None:
        return {'rules': [], 'rule_count': 0, 'class_status': 'none_recorded'}
    return {k: jsonable(v) for k, v in rec.items()}


def evaluate_list(names, uri, user, password, routes=None):
    """One whole list, evaluated in the three lanes the archive can support.

    Each lane answers with the product's own three outcomes: found, none_recorded, name_not_found.
    No lane is derived from another, and a lane that finds nothing says so instead of concluding safety.
    """
    names = [n.strip() for n in names if n and n.strip()]
    basket = ask_basket(names, uri, user, password)
    pairs = basket['pairs']
    found_pairs = [p for p in pairs if p.get('result_status') == 'found']
    unresolved = [p for p in pairs if p.get('result_status') == 'name_not_found']
    canonical = sorted({p['name_a'] for p in pairs if p.get('name_a')} | {p['name_b'] for p in pairs if p.get('name_b')})
    cumulative = list_classes(canonical, uri, user, password)
    combo = basket['combinations']
    return {
        'list': names,
        'size': len(names),
        'pairs_checked': len(pairs),
        'conflicting_pairs': found_pairs,
        'named_combinations': combo,
        'named_combination_status': combo.get('combination_status'),
        'cumulative': cumulative,
        'unresolved': unresolved,
        'disclaimer': DISCLAIMER,
    }


def ask_basket(names, uri, user, password):
    pairs = []
    for i in range(len(names)):
        for j in range(i + 1, len(names)):
            pairs.append(ask_pair(names[i], names[j], uri, user, password))
    canonical = [p['name_a'] for p in pairs] + [p['name_b'] for p in pairs]
    canonical = [c for c in canonical if c]
    combo = check_combination(sorted(set(canonical)), uri, user, password, routes=[])
    return {'basket': [n.strip() for n in names], 'pairs': pairs, 'combinations': combo, 'disclaimer': DISCLAIMER}


# ---------------------------------------------------------------------------- rendering

def name_line(answer):
    """The two names: as typed, and the canonical names when they differ from what was typed."""
    a, b = answer['asked_a'], answer['asked_b']
    ca, cb = answer.get('name_a'), answer.get('name_b')
    parts = []
    for typed, canon, product, res in ((a, ca, answer.get('product_a'), answer.get('resolved_through_a')),
                                       (b, cb, answer.get('product_b'), answer.get('resolved_through_b'))):
        if res == 'product' and product:
            parts.append('%s (%s, which contains %s)' % (typed, product, canon))
        elif canon and canon.lower() != typed.lower():
            parts.append('%s (%s)' % (typed, canon))
        else:
            parts.append(typed)
    return ' + '.join(parts)


def render_pair(answer, indent=''):
    lines = []
    status = answer['result_status']
    if status == 'name_not_found':
        lines.append('%s: name_not_found' % name_line(answer))
        for u in answer.get('unresolved') or []:
            hint = ', '.join(u['candidates']) if u['candidates'] else 'no close name in this graph'
            lines.append('%s%s is not in this graph. Did you mean: %s' % (indent + '  ', u['name'], hint))
        lines.append(indent + DISCLAIMER)
        return lines
    if status == 'none_recorded':
        lines.append('%s: none_recorded' % name_line(answer))
        lines.append(indent + '  No row in this graph covers this pair. That is a gap in the data, '
                              'not a statement that the combination is safe.')
        lines.append(indent + DISCLAIMER)
        return lines
    lines.append('%s: found' % name_line(answer))
    lines.append('%s  severity: %s' % (indent, answer.get('severity')))
    if answer.get('clinical_effect'):
        lines.append('%s  effect: %s' % (indent, answer['clinical_effect']))
    if answer.get('management'):
        lines.append('%s  management: %s' % (indent, answer['management']))
    src = answer.get('source_name') or ''
    url = answer.get('source_url') or ''
    sec = answer.get('source_section') or ''
    line = '%s  source: %s' % (indent, src)
    if url:
        line += ' %s' % url
    if sec:
        line += ' (section: %s)' % sec
    lines.append(line)
    lines.append(indent + DISCLAIMER)
    return lines


def render_combination(combo, indent=''):
    if combo['combination_status'] == 'none_recorded':
        return [indent + 'named combinations: none_recorded (no named combination covers this set; a gap in the '
                         'data, not safety)']
    lines = [indent + 'named combinations: matched']
    for c in combo['combinations']:
        lines.append('%s  %s  %s  severity %s' % (indent, '/'.join(c['members']), c['interaction_id'], c['severity']))
        if c.get('clinical_effect'):
            lines.append('%s    effect: %s' % (indent, c['clinical_effect']))
        if c.get('management'):
            lines.append('%s    management: %s' % (indent, c['management']))
        if c.get('source_urls'):
            lines.append('%s    source: %s %s' % (indent, (c.get('source_names') or [''])[0], c['source_urls'][0]))
    lines.append(indent + DISCLAIMER)
    return lines


def main():
    ap = argparse.ArgumentParser(description='Check names against the WEQAYA research graph (read-only).')
    ap.add_argument('--a', help='first name (with --b): an ingredient, a salt, or a product name')
    ap.add_argument('--b', help='second name (with --a)')
    ap.add_argument('--basket', nargs='+', help='two or more names; every pair is checked and combinations are listed')
    ap.add_argument('--list', nargs='+', help='a whole medication list: pairs, named combinations and cumulative class rules')
    ap.add_argument('--coverage', nargs='+', help='what the graph records about one or more names')
    ap.add_argument('--product', help='products matching a name fragment, with availability and mapping flags')
    ap.add_argument('--phonetic', action='store_true',
                    help='with --product: read the name by its consonant key instead of exactly, for a spelling the file does not use')
    ap.add_argument('--products', nargs='+', help='medicine ids or names; each is resolved, then every ingredient pair is checked')
    ap.add_argument('--current', nargs='+', help='the medicines already in use; with --add, compares before and after')
    ap.add_argument('--add', help='the medicine to add to the current list')
    ap.add_argument('--uri', default=os.environ.get('NEO4J_URI', 'bolt://localhost:7687'))
    ap.add_argument('--user', default=os.environ.get('NEO4J_USER', 'neo4j'))
    # no --password flag: a password on the command line is visible in the process list and in shell history.
    # It is read from the environment only, and nothing about it is ever printed or put in the output.
    ap.add_argument('--json', action='store_true', help='print the record as JSON')
    args = ap.parse_args()
    password = os.environ.get('NEO4J_PASSWORD', '')
    if not password:
        raise SystemExit('NEO4J_PASSWORD is not set. Set it in the environment; it is not accepted as a flag.')

    if args.coverage:
        rows = coverage(args.coverage, args.uri, args.user, password)
        if args.json:
            print(json.dumps(rows, indent=1, ensure_ascii=False))
            return 0
        for r in rows:
            print('%-26s %-14s rows %s  absence records %s' % (
                r['name'], r['coverage_status'], r['interaction_rows'], r['absence_records']))
        print(rows[0]['note'] if rows else '')
        return 0

    if args.product:
        rows = products_for(args.product, args.uri, args.user, password, force_phonetic=args.phonetic)
        if args.json:
            print(json.dumps(rows, indent=1, ensure_ascii=False))
            return 0
        for r in rows:
            print('%-12s %-40s %-16s %-13s avail=%-15s actives mapped %s/%s' % (
                r['medicine_id'], (r['name'] or '')[:40], r['match_tier'], r['result_status'],
                r['availability_flag'], r['mapped_ingredients'], r['listed_ingredients']))
            if r.get('note'):
                print('    ' + r['note'])
        if rows:
            total = rows[0]['total_matches']
            print('%s match: %s product(s).' % (rows[0]['match_tier'], total))
            if not args.phonetic:
                wider = phonetic_total(args.product, args.uri, args.user, password)
                if wider > total:
                    print('The consonant key of this name also reaches %s product(s); add --phonetic to read those rows.'
                          % wider)
        else:
            print('No product in this graph matches %r.' % args.product)
        print('not_declared means the delivered file does not declare the actives, so there is nothing to check.')
        return 0

    if args.current or args.add:
        if not (args.current and args.add):
            raise SystemExit('give --current with the existing medicines and --add with the proposed one')
        empty = {'conflicting_pairs': [], 'named_combinations': {}, 'cumulative': {'rules': []}}
        before = evaluate_list(args.current, args.uri, args.user, password) if len(args.current) > 1 else empty
        after = evaluate_list(list(args.current) + [args.add], args.uri, args.user, password)

        def pair_key(p):
            return tuple(sorted(((p.get('name_a') or p['asked_a']).lower(), (p.get('name_b') or p['asked_b']).lower())))

        seen = {pair_key(p) for p in before['conflicting_pairs']}
        added, already = [], []
        for p in after['conflicting_pairs']:
            (already if pair_key(p) in seen else added).append(p)
        before_rules = {r['rule_id'] for r in (before.get('cumulative') or {}).get('rules') or []}
        new_rules = [r for r in (after.get('cumulative') or {}).get('rules') or [] if r['rule_id'] not in before_rules]
        before_combos = {c.get('interaction_id') for c in (before.get('named_combinations') or {}).get('combinations') or []}
        new_combos = [c for c in (after.get('named_combinations') or {}).get('combinations') or []
                      if c.get('interaction_id') not in before_combos]
        if args.json:
            print(json.dumps({'current_list': args.current, 'proposed_addition': args.add,
                              'existing_pairs': already, 'new_pairs': added,
                              'named_combinations': after['named_combinations'],
                              'new_named_combinations': new_combos,
                              'cumulative': after['cumulative'], 'new_class_rules': new_rules,
                              'disclaimer': DISCLAIMER},
                             indent=1, ensure_ascii=False))
            return 0
        print('current list: %s' % ', '.join(args.current))
        print('proposed addition: %s' % args.add)
        print('')
        print('pairs that already existed:')
        for p in already:
            print('  %s: %s' % (name_line(p), p['result_status']))
        print('pairs that appear only with the addition:')
        if not added:
            print('  none recorded. That is not a statement that the addition is safe.')
        for p in added:
            print('  %s: %s' % (name_line(p), p['result_status']))
            if p['result_status'] == 'found':
                for line in render_pair(p, indent='    ')[1:]:
                    print(line)
        print('')
        print('named combinations: %s' % after.get('named_combination_status'))
        for c in new_combos:
            print('  appears only with the addition: %s %s' % (c.get('interaction_id'), ', '.join(c.get('members') or [])))
        for line in render_combination(after['named_combinations']):
            print('  ' + line)
        print('')
        print('cumulative class rules: %d satisfied, %d only with the addition' % (
            len((after.get('cumulative') or {}).get('rules') or []), len(new_rules)))
        for r in new_rules:
            print('  NEW  %s  %s  [%s]' % (r['rule_id'], r['name'], r['severity']))
            for req in r['required']:
                print('      %s (needs %s): %s' % (req['class'], req['needed'], ', '.join(req['members'])))
            for src in (r['sources'] or [])[:2]:
                print('      source: %s' % (src.get('url') or src.get('name')))
        print('Read-only comparison of two lists. Nothing is stored and nothing is recommended.')
        return 0

    if args.products:
        rows = resolve_products(args.products, args.uri, args.user, password)
        out = []
        for r in rows:
            entry = {'input': r['input'], 'resolution': r['resolution'], 'matched_products': r['matched_products'],
                     'candidates': r['candidates'], 'pairs': []}
            if r['resolution'] != 'resolved':
                entry.update({'result_status': 'name_not_found',
                              'note': 'The input did not resolve to exactly one product, so nothing is checked. '
                                      'An ambiguous name is never narrowed by guessing.'})
                out.append(entry)
                continue
            cand = r['candidates'][0]
            entry['product'] = {k: cand.get(k) for k in ('medicine_id', 'name', 'is_medicine', 'availability_flag',
                                                         'actives_not_declared', 'listed_ingredients',
                                                         'mapped_ingredients', 'mapped_ratio', 'mapping_incomplete',
                                                         'route', 'ingredients')}
            ing = [n for n in (cand.get('ingredients') or [])]
            found = []
            for i in range(len(ing)):
                for j in range(i + 1, len(ing)):
                    found.append(ask_pair(ing[i], ing[j], args.uri, args.user, password,
                                          routes=[cand.get('route')] if cand.get('route') else []))
            entry['pairs'] = found
            entry['result_status'] = 'found' if any(p['result_status'] == 'found' for p in found) else 'none_recorded'
            if not ing:
                entry['note'] = ('The delivered file declares no active ingredients for this product, so there is '
                                 'nothing to check. That is a gap, never a finding of no interactions.')
            elif cand.get('mapping_incomplete'):
                entry['note'] = ('Fewer ingredients are mapped than the delivered file lists, so the pairs cover the '
                                 'known members only.')
            out.append(entry)
        if args.json:
            print(json.dumps(out, indent=1, ensure_ascii=False))
            return 0
        for e in out:
            head = e['input'] if e['resolution'] != 'resolved' else '%s (%s)' % (e['product']['name'], e['product']['medicine_id'])
            print('%-44s %s' % (head[:44], e['result_status']))
            for p in e.get('pairs') or []:
                for line in render_pair(p, indent='  '):
                    print('  ' + line)
            if e.get('note'):
                print('    ' + e['note'])
        return 0

    if args.list:
        if len(args.list) < 2:
            raise SystemExit('--list needs at least two names')
        res = evaluate_list(args.list, args.uri, args.user, password)
        if args.json:
            print(json.dumps(res, indent=1, ensure_ascii=False))
            return 0
        print('list of %d: %d pairs checked' % (res['size'], res['pairs_checked']))
        print('')
        print('1) conflicting pairs: %d found' % len(res['conflicting_pairs']))
        for p in res['conflicting_pairs']:
            for line in render_pair(p, indent='  '):
                print('  ' + line)
        print('')
        print('2) named combinations: %s' % res['named_combination_status'])
        for line in render_combination(res['named_combinations']):
            print('  ' + line)
        print('')
        cum = res['cumulative']
        print('3) cumulative class rules: %s, %d rule(s)' % (cum.get('class_status'), cum.get('rule_count') or 0))
        for r in cum.get('rules') or []:
            print('  %s  %s  [%s]' % (r['rule_id'], r['name'], r['severity']))
            for req in r['required']:
                print('      %s (needs %s): %s' % (req['class'], req['needed'], ', '.join(req['members'])))
            for src in (r['sources'] or [])[:2]:
                print('      source: %s' % (src.get('url') or src.get('name')))
        missing = sorted({n for p in res['unresolved'] for n in (p.get('missing_names') or [])})
        if missing:
            print('')
            print('names not found: %s' % ', '.join(missing))
        print('')
        print(DISCLAIMER)
        return 0

    if args.basket:
        if len(args.basket) < 2:
            raise SystemExit('--basket needs at least two names')
        res = ask_basket(args.basket, args.uri, args.user, password)
        if args.json:
            print(json.dumps(res, indent=1, ensure_ascii=False))
            return 0
        for line in render_combination(res['combinations']):
            print(line)
        print('')
        print('pairs (each pair is checked on its own; a combination is never inferred from pairs):')
        for p in res['pairs']:
            for line in render_pair(p, indent='  '):
                print(line)
        return 0

    if not (args.a and args.b):
        raise SystemExit('give --a and --b, or --basket, or --coverage, or --product, or --products')
    out = ask_pair(args.a, args.b, args.uri, args.user, password)
    if args.json:
        print(json.dumps(out, indent=1, ensure_ascii=False))
        return 0
    for line in render_pair(out):
        print(line)
    return 0


if __name__ == '__main__':
    sys.exit(main())
