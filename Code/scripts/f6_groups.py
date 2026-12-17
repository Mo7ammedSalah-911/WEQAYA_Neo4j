#!/usr/bin/env python3
"""F6: decide, group by group, whether a contraindication row is superseded by a more specific one.

A group is rows sharing ingredient + condition + level + route_scope. A row is marked superseded only when a more
specific row in the same group states the same claim at the same level, from the same source, with the same source
wording, and evidence at least as strong. Anything else keeps both rows visible, because two rows that look alike
can say different things about when a drug is contraindicated.

Writes audit/F6_GROUPS.csv (one row per group, with the decision and the reason) and
data/neo4j_import/contraindication_superseded.csv (only the rows that are actually superseded).
"""
import collections
import csv
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, 'data', 'neo4j_import')
OUT_CSV = os.path.join(ROOT, 'audit', 'F6_GROUPS.csv')
SUP_CSV = os.path.join(DATA, 'contraindication_superseded.csv')

STRENGTH = {'quote_matched': 3, 'no_claim_sentence_found': 2, 'quotation_missing': 1, 'reason_only': 1}


def main():
    rows = list(csv.DictReader(open(os.path.join(DATA, 'contraindications.csv'), encoding='utf-8')))
    groups = collections.OrderedDict()
    for r in rows:
        groups.setdefault((r['ingredient'], r['condition'], r['level'], r['route_scope']), []).append(r)

    out, superseded = [], []
    for key, members in groups.items():
        if len(members) < 2:
            continue
        trimesters = sorted((m.get('trimester') or '').strip() for m in members)
        blank = [m for m in members if not (m.get('trimester') or '').strip()]
        specific = [m for m in members if (m.get('trimester') or '').strip()]
        decision, reason, sup_by = 'keep_both', '', ''

        if len(specific) == len(members):
            decision = 'keep_both'
            reason = 'every row carries its own trimester (%s): they are different claims, not duplicates' % '; '.join(trimesters)
        elif not blank:
            decision, reason = 'keep_both', 'no blank row to consider'
        elif len(specific) != 1:
            decision = 'keep_both'
            reason = ('%d specific rows and %d blank; which one the blank row would be superseded by is ambiguous, '
                      'so both stay visible' % (len(specific), len(blank)))
        else:
            target = specific[0]
            same_source = all((b.get('source_ids') or '') == (target.get('source_ids') or '') for b in blank)
            same_wording = all((b.get('source_wording') or '') == (target.get('source_wording') or '') for b in blank)
            stronger = all(STRENGTH.get(b.get('review_code', ''), 0) <= STRENGTH.get(target.get('review_code', ''), 0)
                           for b in blank)
            if same_source and same_wording and stronger:
                decision = 'supersede_blank'
                sup_by = target['row_key']
                reason = ('the blank row and the %s row state the same wording at the same level from the same source, '
                          'and the specific row is at least as strong, so the blank row is superseded' % target.get('trimester'))
                for b in blank:
                    superseded.append({'row_key': b['row_key'], 'superseded_by': sup_by,
                                       'reason': reason})
            else:
                why = []
                if not same_source:
                    why.append('the sources differ')
                if not same_wording:
                    why.append('the wording differs')
                if not stronger:
                    why.append('the specific row is not at least as strong')
                decision = 'keep_both'
                reason = ('the blank row is not superseded because %s; the difference may carry meaning, so both '
                          'rows stay visible' % ', '.join(why))

        out.append({'ingredient': key[0], 'condition': key[1], 'level': key[2], 'route_scope': key[3],
                    'rows': len(members), 'row_keys': ';'.join(m['row_key'] for m in members),
                    'trimesters': ';'.join(t or 'blank' for t in trimesters),
                    'decision': decision, 'superseded_by': sup_by, 'reason': reason})

    with open(OUT_CSV, 'w', newline='', encoding='utf-8') as fh:
        w = csv.DictWriter(fh, fieldnames=list(out[0].keys()))
        w.writeheader()
        w.writerows(out)
    with open(SUP_CSV, 'w', newline='', encoding='utf-8') as fh:
        w = csv.DictWriter(fh, fieldnames=['row_key', 'superseded_by', 'reason'])
        w.writeheader()
        w.writerows(superseded)

    counts = collections.Counter(o['decision'] for o in out)
    print('groups examined: %d, rows in them: %d' % (len(out), sum(o['rows'] for o in out)))
    for k, v in counts.items():
        print('  %-16s %d groups' % (k, v))
    print('rows marked superseded: %d' % len(superseded))
    print('written: %s and %s' % (os.path.relpath(OUT_CSV, ROOT), os.path.relpath(SUP_CSV, ROOT)))


if __name__ == '__main__':
    main()
