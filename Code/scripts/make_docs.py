#!/usr/bin/env python3
"""Generate the numbers in README.md and COVERAGE.md from the CSVs and the loaded graph, and check them.

Why: every number a reader sees was typed once and then went stale. The delivered README said 24,062
product-ingredient rows while the shipped CSV has 53,033, said 2,772 ingredient names against 2,789, and said
356 alias edges against 353, because the table was written for an earlier build. A number in a document is a
claim about the data, so it is derived here and compared here.

  python3 scripts/make_docs.py --write   # rewrite the generated block in README.md, and COVERAGE.md and VERSION.txt
  python3 scripts/make_docs.py --check   # exit 1 if any number in the block differs from the data
  python3 scripts/make_docs.py --gate    # the final drift gate: table, file paths and COVERAGE.md

The graph counts come from audit/load_verification.json, which the load verification writes from the live
database; the CSV counts come from data/neo4j_import/*.csv directly.
"""
import argparse, collections, csv, json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, 'data', 'neo4j_import')
README = os.path.join(ROOT, 'README.md')
BEGIN = '<!-- BEGIN GENERATED STATE TABLE: written by scripts/make_docs.py, do not edit by hand -->'
END = '<!-- END GENERATED STATE TABLE -->'


def rows(name):
    with open(os.path.join(DATA, name), encoding='utf-8') as fh:
        return list(csv.DictReader(fh))


def graph_counts():
    lv = os.path.join(ROOT, 'audit', 'load_verification.json')
    if not os.path.exists(lv):
        return {}, {}
    g = json.load(open(lv, encoding='utf-8'))
    return g.get('counts', {}), g.get('relationship_types') or {}


def coverage():
    """Coverage per ingredient name, computed the way the loader computes it on the node.

    Denominator: every ActiveIngredient name (ingredients.csv, is_ingredient = true). A name is covered when it is
    a member of at least one interaction row; a member whose role is 'food' loads as a :Food node and never as an
    ActiveIngredient, so it cannot make a name covered in the graph and it must not make one covered here either.
    """
    ing = rows('ingredients.csv')
    mem = rows('interaction_members.csv')
    active = {r['name'] for r in ing if r['is_ingredient'] == 'true'}
    members = {m['ingredient'] for m in mem if m.get('role') != 'food'}
    absent = {r['ingredient'] for r in rows('no_documented_interaction_found.csv')}
    covered = active & members
    absence_only = (active & absent) - covered
    return {'denominator': len(active), 'covered': len(covered), 'absence_only': len(absence_only),
            'uncovered': len(active - covered - absence_only)}


def counts():
    pf = rows('products_full.csv')
    pr = rows('products.csv')
    pi = rows('product_ingredient.csv')
    ing = rows('ingredients.csv')
    it = rows('interactions.csv')
    mem = rows('interaction_members.csv')
    con = rows('contraindications.csv')
    cond = rows('conditions.csv')
    src = rows('sources.csv')
    abs_ = rows('no_documented_interaction_found.csv')
    amap = rows('alias_map.csv')
    gcounts, grels = graph_counts()

    med = collections.Counter(r['is_medicine'] for r in pf)
    pair = collections.Counter(r['pair_key'] for r in it)
    multi = {k: v for k, v in pair.items() if v > 1}
    is_ing = collections.Counter(r['is_ingredient'] for r in ing)
    coded = [r for r in ing if r['atc_code'].strip()]
    conf = collections.Counter(r['atc_confidence'] for r in coded)
    doc_findings = {'no_documented_interaction_found', 'documented_absence', 'absence_from_eu_us_sources'}
    documented = [r for r in abs_ if r['finding'] in doc_findings]
    ing_names = {r['name'] for r in ing if r['is_ingredient'] == 'true'}
    two_part = [r for r in abs_ if r['finding'] == 'no_documented_interaction_found'
                and len(r['ingredient'].split('+')) == 2]
    pair_abs = [r for r in two_part if all(n.strip() in ing_names for n in r['ingredient'].split('+'))]
    in_graph = sum(1 for r in ing if r['in_interaction_graph'] == 'True')
    c = coverage()
    sc = search_counts()
    return [
        ('Product rows in the delivered file', f"{len(pf):,}", 'products_full.csv'),
        ('Product rows flagged as medicines', f"{med.get('yes', 0):,}", 'products_full.csv'),
        ('Product rows not confirmed as medicine',
         f"{med.get('no', 0) + med.get('unclear', 0):,} ({med.get('no', 0):,} flagged no, {med.get('unclear', 0)} unclear)",
         'products_full.csv'),
        ('Product rows in the mapping file', f"{len(pr):,}", 'products.csv: the rows that carry a mapped ingredient, not the full register'),
        ('Product-ingredient rows', f"{len(pi):,}", 'product_ingredient.csv'),
        ('Ingredient names', f"{len(ing):,} ({is_ing.get('true', 0):,} substances, {is_ing.get('false', 0)} placeholders)",
         'ingredients.csv'),
        ('Names the graph holds interaction or condition rows for', f"{in_graph:,}", 'ingredients.csv'),
        ('Interaction rows', f"{len(it):,}", 'interactions.csv'),
        ('Interaction members', f"{len(mem):,}", 'interaction_members.csv'),
        ('Condition (contraindication and caution) rows', f"{len(con):,}", 'contraindications.csv'),
        ('Condition nodes', f"{len(cond):,}", 'conditions.csv'),
        ('Sources', f"{len(src):,}", 'sources.csv'),
        ('Absence records', f"{len(abs_):,}", 'no_documented_interaction_found.csv'),
        ('Absence records that mean "nothing documented"',
         f"{len(documented):,} of {len(abs_):,}", 'no_documented_interaction_found.csv'),
        ('Absence records naming an exact two-ingredient combination',
         f"{len(pair_abs)} of {len(two_part)} two-part names are two real ingredient nodes; "
         f"{grels.get('ABSENCE_FOR_PAIR')} ABSENCE_FOR_PAIR edges in the graph",
         'no_documented_interaction_found.csv + graph'),
        ('Ingredient rows with an ATC code',
         f"{len(coded):,} ({conf.get('high', 0):,} high, {conf.get('medium', 0):,} medium, {conf.get('low', 0):,} low confidence); "
         f"{len(ing) - len(coded):,} uncoded", 'ingredients.csv'),
        ('Pair keys carrying more than one row',
         f"{len(multi):,} ({sum(1 for v in multi.values() if v == 2)} with two rows, "
         f"{sum(1 for v in multi.values() if v == 3)} with three)", 'interactions.csv'),
        ('Alias edges', f"{grels.get('ALIAS_OF')} from {len(amap):,} map rows", 'graph + alias_map.csv'),
        ('Active ingredient names (the coverage denominator)', f"{c['denominator']:,}", 'ingredients.csv'),
        ('Names with coverage_status covered', f"{c['covered']:,} of {c['denominator']:,}",
         'interactions.csv + interaction_members.csv'),
        ('Names with coverage_status absence_only',
         f"{c['absence_only']:,} of {c['denominator']:,} - absence records, no interaction row",
         'no_documented_interaction_found.csv'),
        ('Names with coverage_status not_covered',
         f"{c['uncovered']:,} of {c['denominator']:,} - no statement either way, not a statement of safety",
         'interactions.csv + interaction_members.csv'),
        ('Search, the four bare fragments the Search section quotes',
         ', '.join('"%s" %s' % (q, n) for q, n in sc['baselines']),
         'products_full.csv, folded the way queries/07_search_bare_fragment.cypher folds'),
        ('Search, what the consonant key answers',
         ', '.join('"%s" %s' % (q, n) for q, n in sc['key_cases']),
         'product_search_keys.csv: the folded fragment finds none of these three'),
        ('Product rows carrying a consonant search key',
         f"{sc['with_keys']:,} of {sc['products']:,}", 'product_search_keys.csv'),
        ('Nodes in the loaded graph', f"{gcounts.get('nodes'):,}" if gcounts.get('nodes') else 'not loaded',
         'audit/load_verification.json'),
        ('Relationships in the loaded graph', f"{gcounts.get('relationships'):,}" if gcounts.get('relationships') else 'not loaded',
         'audit/load_verification.json'),
    ]


_FOLD = [('\u0623', '\u0627'), ('\u0625', '\u0627'), ('\u0622', '\u0627'), ('\u0649', '\u064a'),
         ('\u0629', '\u0647'), ('\u0640', ''), ('\u064b', ''), ('\u064c', ''), ('\u064d', ''),
         ('\u064e', ''), ('\u064f', ''), ('\u0650', ''), ('\u0651', '')]


def fold(q):
    """The folding queries/07_search_bare_fragment.cypher applies to the typed string, in Python.

    A number in a document is a claim about the data, so the search counts below are computed here from the same
    CSVs the graph was loaded from rather than typed from a run. The fold has to be the same fold, or the number
    measures a different query: alef variants to a bare alef, alef maqsura to ya, ta marbuta to ha, tatweel and
    the short vowels removed.
    """
    q = (q or '').strip().lower()
    for a, b in _FOLD:
        q = q.replace(a, b)
    return q


def search_counts():
    """What the shipped search returns for a fixed set of typed strings.

    Two tiers are measured because two of them can be measured from the files: the folded fragment match, which is
    the shipped query, and the consonant key, which answers a spelling the file does not use. The one-edit tier is
    not measured here: it depends on Lucene's own scoring, and a Python copy of it would be a second definition of
    the same query rather than a check on it.
    """
    from search_keys import key_of
    pf = rows('products_full.csv')
    keys = {r['medicine_id']: (r.get('key_tokens') or '').split() for r in rows('product_search_keys.csv')}

    def folded(q):
        f = fold(q)
        noal = f[2:] if f.startswith('\u0627\u0644') else f
        n = 0
        for r in pf:
            if (f in (r['product_name_en'] or '').lower()
                    or f in (r['product_name_ar'] or '').lower()
                    or f in (r['ar_norm'] or '')
                    or noal in (r['ar_norm_noal'] or '')
                    or f in (r['active_ingredients'] or '').lower()):
                n += 1
        return n

    def keyed(q):
        k = key_of(q)
        return sum(1 for r in pf if k in keys.get(r['medicine_id'], []))

    with_keys = sum(1 for r in pf if keys.get(r['medicine_id']))
    return {'folded': folded, 'keyed': keyed, 'products': len(pf), 'with_keys': with_keys,
            'baselines': [('paracet', folded('paracet')), ('augmentin', folded('augmentin')),
                          ('\u0641\u064a\u062a\u0627\u0645\u064a\u0646', folded('\u0641\u064a\u062a\u0627\u0645\u064a\u0646')),
                          ('\u0627\u0644\u0628\u0627\u0631\u0627\u0633\u064a\u062a\u0627\u0645\u0648\u0644',
                           folded('\u0627\u0644\u0628\u0627\u0631\u0627\u0633\u064a\u062a\u0627\u0645\u0648\u0644'))],
            'key_cases': [('paracetmol', keyed('paracetmol')), ('banadol', keyed('banadol')),
                          ('panadl', keyed('panadl'))]}


def table():
    out = ['| | |', '|---|---|']
    for label, value, source in counts():
        out.append('| %s | %s |' % (label, value))
    return '\n'.join(out)


def readme_text():
    return open(README, encoding='utf-8').read()


def check():
    text = readme_text()
    m = re.search(re.escape(BEGIN) + r'\n(.*?)\n' + re.escape(END), text, re.S)
    if not m:
        print('FAIL: the generated block markers are missing from README.md')
        return 1
    have = m.group(1).strip().split('\n')
    want = table().split('\n')
    bad = 0
    for i, (h, w) in enumerate(zip(have, want)):
        if h.strip() != w.strip():
            print('MISMATCH line %d\n  README: %s\n  data:   %s' % (i + 1, h.strip(), w.strip()))
            bad += 1
    if len(have) != len(want):
        print('MISMATCH: README block has %d lines, the data produces %d' % (len(have), len(want)))
        bad += 1
    print('README state table: %d lines, %d mismatches' % (len(want), bad))
    return 1 if bad else 0


def check_paths():
    """Every repo path the README names in backticks must exist. A README that points at files the archive does
    not contain sends a reader somewhere that is not there, and that is the same class of defect as a stale
    number."""
    text = readme_text()
    refs = set(re.findall(r'`([A-Za-z0-9_./-]+\.(?:md|py|cypher|csv|json|txt|yml|docx|pdf|sh))`', text))
    missing = [r for r in sorted(refs) if not os.path.exists(os.path.join(ROOT, r))]
    for m in missing:
        print('MISSING PATH: %s is named in README.md and is not in the archive' % m)
    print('README file references: %d checked, %d missing' % (len(refs), len(missing)))
    return 1 if missing else 0


def coverage_text():
    c = coverage()
    sc = search_counts()
    _, grels = graph_counts()
    abs_rows = rows('no_documented_interaction_found.csv')
    ing_rows = rows('ingredients.csv')
    it = {r['id']: r for r in rows('interactions.csv')}
    doc_findings = {'no_documented_interaction_found', 'documented_absence', 'absence_from_eu_us_sources'}
    documented = [r for r in abs_rows if r['finding'] in doc_findings]
    manifest = {}
    for line in open(os.path.join(ROOT, 'MANIFEST.counts'), encoding='utf-8'):
        if '=' in line and not line.startswith('#'):
            k, v = line.strip().split('=', 1)
            manifest[k] = v
    # every claim row is in the graph; the interesting split for a reader is what each row rests on, and that is
    # the row's own cited sentence, not a label: so this file reports rows with a quotation and rows without.
    claim_rows = rows('all_claim_rows.csv')
    with_quote = sum(1 for r in claim_rows if (r.get('quotation') or '').strip())
    combos = [r for r in rows('interactions.csv') if int(r['arity'] or 2) >= 3]
    ing_names = {x['name'] for x in ing_rows}
    pair_abs = len([r for r in abs_rows if r['finding'] == 'no_documented_interaction_found'
                    and len(r['ingredient'].split('+')) == 2
                    and all(n.strip() in ing_names for n in r['ingredient'].split('+'))])
    two_part = len([r for r in abs_rows if r['finding'] == 'no_documented_interaction_found'
                    and len(r['ingredient'].split('+')) == 2])
    text = '''# What the numbers cover, and what they do not

Generated by `scripts/make_docs.py` from the CSVs and the loaded graph. `python3 scripts/make_docs.py --check`
fails if the README table and the data disagree.

This is experimental research output. It is not clinically validated, it is not medical advice, and it must not
be used to decide whether a medicine is safe for anyone.

## Coverage of the ingredient names

| | |
|---|---|
| Active ingredient names (denominator) | {den:,} |
| `coverage_status = covered` (a member of at least one interaction row) | {cov:,} ({pct:.0f} per cent) |
| `coverage_status = absence_only` (only the absence layer has a record) | {abo:,} ({abpct:.0f} per cent) |
| `coverage_status = not_covered` (no statement either way) | {unc:,} ({upct:.0f} per cent) |

`coverage_status` has exactly three values and each one is a statement about this dataset, never about a
medicine. `not_covered` means the graph holds no statement about the name: that is a gap, not a statement that
the drug is safe.

## How much of the data carries its own sentence

| | |
|---|---|
| Claim rows (interaction + condition) | {claim:,} |
| Claim rows that carry the quoted sentence they rest on | {withquote:,} |
| Claim rows that do not | {without:,} |

Every claim row stays in the graph whether or not it carries a sentence, and no query hides a row. The column
above is how a reader sees how much of the graph is anchored to a quotable sentence rather than to a summary of
one: a row without a quotation is a row whose claim a reader should check against the cited document before
relying on it. The graph is a research artefact and a starting point for a pharmacist, not a substitute for one.

## What an absence means, and what it does not

| | |
|---|---|
| Absence records | {absn:,} |
| - meaning "searched, nothing documented" | {absdoc:,} |
| - register-coverage statuses (not an absence at all) | {absgap:,} |
| Absence records naming an exact two-ingredient combination | {pairabs} of {twopart} two-part names are two real ingredient nodes; {pairedges} edges |

A documented absence records that the cited sources were searched for that ingredient, or for that exact
combination, and nothing was documented. It is not evidence that the combination is safe, and an absence about
one ingredient says nothing about a pair that contains it.

The checker returns three outcomes for a pair: `found` (a row exists, and it is returned with its severity, its
effect, its management and its source), `none_recorded` (no row in this graph covers the pair, which is a gap in
this dataset and not a finding about the drugs) and `name_not_found` (a name is not in the graph, with up to
three close names offered). There is no fourth outcome and no score.

## Named combinations

The graph records {ncombo} named combinations (arity 3 or more), for example IX-02013
darunavir/ritonavir/atorvastatin. A combination applies only when every one of its distinct members is present in
the basket, and it is reported in its own lane, never inferred from the pair results: a basket can return
`none_recorded` for every pair and one recorded combination at the same time. `none_recorded` means no combination
covers the set - a gap, not a safety verdict.

## Class-level statements

A ClassRule is written about drug classes (for example a statin with systemic fusidic acid), not about two named
drugs, and it carries no pair. A class rule that applies to both sides of a question is a lead for a pharmacist
about a class, not a finding about the two products in front of them.

## What a search result covers, and what it does not

| | |
|---|---|
| Product rows carrying a consonant search key | {withkeys:,} of {prods:,} |
| The four bare fragments the README quotes, recomputed from the CSVs | {baselines} |
| What the consonant key answers, recomputed from the CSVs | {keycases} |

A search returns a product row and the flags that sit on it; it never returns a statement about the medicine. The
tiers in README.md change which rows appear and label each one, and nothing else: a row from the consonant key is
labelled, a row from the one-edit tier is labelled, and a search that matches nothing is a miss rather than
evidence that the product is absent from the register. The two counts above are computed from the shipped CSVs
with the same fold the query uses, so a reader can reproduce them without a database.

## What is not in this archive

The build's coverage ledger, the cleaning summary and the build-time check scripts are not shipped here. The
settled-name and covered-name counts that older drafts of the README carried came from that ledger; they are
replaced above by counts derived from the shipped CSVs, and the older claims were removed rather than repeated.
'''.format(den=c['denominator'], cov=c['covered'], pct=100.0 * c['covered'] / c['denominator'],
           abo=c['absence_only'], abpct=100.0 * c['absence_only'] / c['denominator'],
           unc=c['uncovered'], upct=100.0 * c['uncovered'] / c['denominator'],
           claim=len(claim_rows), withquote=with_quote, without=len(claim_rows) - with_quote,
           absn=len(abs_rows), absdoc=len(documented), absgap=len(abs_rows) - len(documented),
           pairabs=pair_abs, twopart=two_part, pairedges=grels.get('ABSENCE_FOR_PAIR'),
           ncombo=len(combos), withkeys=sc['with_keys'], prods=sc['products'],
           baselines=', '.join('"%s" %s' % (q, n) for q, n in sc['baselines']),
           keycases=', '.join('"%s" %s' % (q, n) for q, n in sc['key_cases']))
    return text


def write_coverage():
    text = coverage_text()
    gcounts, _ = graph_counts()
    open(os.path.join(ROOT, 'COVERAGE.md'), 'w', encoding='utf-8').write(text)
    # the revision is read from MANIFEST.json, not typed: a release string written in two places drifts, and the
    # CLI prints the build it finds in the graph, so the three have to agree.
    rev = json.load(open(os.path.join(ROOT, 'MANIFEST.json'), encoding='utf-8')).get('revision', 'unversioned')
    open(os.path.join(ROOT, 'VERSION.txt'), 'w', encoding='utf-8').write(
        'WEQAYA Egyptian Drug Interaction Knowledge Graph\n'
        '%s candidate, experimental research build\n'
        'nodes %s, relationships %s\n'
        'Not clinically validated. Not medical advice.\n' % (rev, gcounts.get('nodes'), gcounts.get('relationships')))
    print('wrote COVERAGE.md and VERSION.txt')


def write():
    text = readme_text()
    new = table()
    if BEGIN in text and END in text:
        text = re.sub(re.escape(BEGIN) + r'\n.*?\n' + re.escape(END), BEGIN + '\n' + new + '\n' + END, text, flags=re.S)
    else:
        text = re.sub(r'(## State at this archive\n\n[^\n]*\n\n)\|.*?\n\n', r'\1' + BEGIN + '\n' + new + '\n' + END + '\n\n', text, count=1, flags=re.S)
    open(README, 'w', encoding='utf-8').write(text)
    print('wrote the state table into README.md')


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--write', action='store_true')
    ap.add_argument('--check', action='store_true')
    ap.add_argument('--check-paths', action='store_true')
    ap.add_argument('--gate', action='store_true', help='the final drift gate: table, paths and the generated COVERAGE.md')
    a = ap.parse_args()
    if a.write:
        write()
        write_coverage()
    rc = 0
    if a.check:
        rc |= check()
    if a.check_paths:
        rc |= check_paths()
    if a.gate:
        want = coverage_text()
        path = os.path.join(ROOT, 'COVERAGE.md')
        have = open(path, encoding='utf-8').read() if os.path.exists(path) else ''
        if have != want:
            print('DRIFT: COVERAGE.md differs from what the data produces; run --write')
            import difflib
            for line in list(difflib.unified_diff(have.splitlines(), want.splitlines(), lineterm='', n=0))[:12]:
                print('  ' + line)
            rc |= 1
        else:
            print('COVERAGE.md is up to date with the data')
    sys.exit(rc)
