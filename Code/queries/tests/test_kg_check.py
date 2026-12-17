#!/usr/bin/env python3
"""Tests for the pair checker: the three outcomes, the shape of an answer, and the words it must never print.

Why these tests: the failure that matters is not a wrong severity on a pair we know about. It is an answer that
reads as reassurance when nothing was checked, or an answer that shows a reader an internal label instead of a
source. Each case below is one of those, and each must come back as something that cannot be read that way.

Run: NEO4J_PASSWORD=... python3 queries/tests/test_kg_check.py
"""
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
CLI = os.path.join(ROOT, 'scripts', 'kg_check.py')
BANNED = re.compile(r'withheld|unverified|verified|supported|class_evidence|evidence_state|include_withheld', re.I)

# (a, b, expected outcome, why)
CASES = [
    ('warfarin', 'ibuprofen', 'found', 'POSITIVE: a direct row, reported with its severity, effect, management and source'),
    ('ibuprofen', 'warfarin', 'found', 'POSITIVE: same pair, swapped order'),
    ('warfarin', 'clarithromycin', 'found', 'POSITIVE: a second pair with its own source'),
    ('sildenafil', 'nitroglycerin', 'none_recorded',
     'NEGATIVE: no row covers this pair in this graph. It must read as a gap, never as an empty list and never as safety'),
    ('sildenafil', 'glyceryl trinitrate', 'none_recorded',
     'NEGATIVE: the same pair under the canonical name, which is what the alias map resolves to'),
    ('levetiracetam', 'warfarin', 'none_recorded',
     'NEGATIVE: an absence record exists for levetiracetam alone; it must not become a statement about the pair'),
    ('warfarin', 'notadrug', 'name_not_found', 'NEGATIVE: one name is not in the graph'),
    ('notadrug', 'alsonotadrug', 'name_not_found', 'NEGATIVE: neither name is in the graph'),
    ('sildenafil', 'isosorbide dinitrate', 'found', 'POSITIVE: a row that reaches a salt through the alias map'),
]

ALLOWED_KEYS = {'asked_a', 'asked_b', 'name_a', 'name_b', 'resolved_through_a', 'resolved_through_b', 'product_a',
                'product_b', 'result_status', 'missing_names', 'severity', 'clinical_effect', 'management',
                'source_name', 'source_url', 'source_section', 'disclaimer', 'unresolved'}


def run(args, timeout=180):
    env = dict(os.environ, JAVA_TOOL_OPTIONS='-Dfile.encoding=UTF-8')
    p = subprocess.run([sys.executable, CLI] + args, capture_output=True, text=True, env=env, timeout=timeout)
    return p


def main():
    results = []

    def add(name, ok, detail=''):
        results.append(('PASS' if ok else 'FAIL', name, detail))

    for a, b, want, why in CASES:
        p = run(['--a', a, '--b', b, '--json'])
        if p.returncode != 0:
            add('%s + %s' % (a, b), False, 'exit %d: %s' % (p.returncode, (p.stderr or '')[-200:]))
            continue
        out = json.loads(p.stdout)
        add('%s + %s -> %s' % (a, b, want), out.get('result_status') == want, why)
        extra = set(out) - ALLOWED_KEYS
        add('%s + %s answer keys' % (a, b), not extra, 'unexpected keys: %s' % sorted(extra) if extra else 'only the documented fields')
        if want == 'found':
            add('%s + %s has a source' % (a, b), bool(out.get('source_name') and out.get('source_url')),
                'every found answer names its source')
            add('%s + %s has an effect and management' % (a, b),
                bool(out.get('clinical_effect') and out.get('management')), 'the cited document supplies both')
        if want == 'name_not_found':
            add('%s + %s lists the unresolved name' % (a, b), bool(out.get('unresolved')),
                'a name that is not in the graph is named back')

    # the text output must never carry an internal label
    for args in (['--a', 'warfarin', '--b', 'ibuprofen'], ['--a', 'sildenafil', '--b', 'nitroglycerin'],
                 ['--basket', 'warfarin', 'aspirin', 'ibuprofen'], ['--coverage', 'warfarin', 'caffeine'],
                 ['--product', 'conaz'], ['--a', 'warfarin', '--b', 'notadrug']):
        p = run(args)
        hit = BANNED.search(p.stdout or '')
        add('no internal label in the output of %s' % ' '.join(args[:2]), hit is None,
            'found %r' % hit.group(0) if hit else 'clean')

    # a basket reports both lanes and every pair on its own
    p = run(['--basket', 'warfarin', 'aspirin', 'ibuprofen', '--json'])
    ok = p.returncode == 0
    if ok:
        res = json.loads(p.stdout)
        ok = len(res['pairs']) == 3 and 'combinations' in res
    add('a basket returns one answer per pair and the combination lane', ok)

    # coverage vocabulary is exactly three values plus unknown
    p = run(['--coverage', 'warfarin', 'caffeine', 'notadrug', '--json'])
    ok = p.returncode == 0
    if ok:
        rows = json.loads(p.stdout)
        ok = {r['coverage_status'] for r in rows} <= {'covered', 'absence_only', 'not_covered', 'unknown'}
    add('coverage uses only its documented values', ok)

    failed = [r for r in results if r[0] == 'FAIL']
    lines = ['kg_check suite: %d cases, %d failed' % (len(results), len(failed)), '']
    for status, name, detail in results:
        lines.append('%-4s %-58s %s' % (status, name, detail))
    open(os.path.join(ROOT, 'audit', 'kg_check_tests.txt'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
