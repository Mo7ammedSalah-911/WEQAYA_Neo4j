#!/usr/bin/env python3
"""Run the release checks one at a time and record each result as it finishes.

Why this exists next to verify_release.py: one continuous run of every check takes longer than a single session
gets, and a run that is cut off leaves nothing behind. This runner writes each check's result into
audit/VERIFICATION_RECORD.json the moment it finishes and keeps the ones already recorded, so a second run carries
on from where the first stopped instead of starting again. Every line in the record is the output of a real run,
never a rewrite from memory: a check that has not run yet is simply absent, and --status lists what is missing.

  python3 scripts/verify_stage.py --status          # what has run, what has not
  python3 scripts/verify_stage.py --next 3          # run the next three unrun checks and record them
  python3 scripts/verify_stage.py --finalise        # write the markdown record and the summary line
  python3 scripts/verify_stage.py --reset           # forget everything and start over

The check list is the one verify_release.py uses, imported from it, so the two cannot drift apart.
"""
import argparse
import datetime
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RECORD = os.path.join(ROOT, 'audit', 'VERIFICATION_RECORD.json')
sys.path.insert(0, HERE)
from verify_release import CHECKS, NOT_EXECUTED  # noqa: E402  (same list, one definition)


def load():
    if os.path.exists(RECORD):
        try:
            return json.load(open(RECORD, encoding='utf-8'))
        except json.JSONDecodeError:
            pass
    return {'revision': 'R442', 'engine': 'Neo4j 4.4.28 Community, native install, Java 11.0.30', 'checks': []}


def save(rec):
    json.dump(rec, open(RECORD, 'w', encoding='utf-8'), indent=1)
    open(RECORD, 'a', encoding='utf-8').write('\n')


def git_head():
    try:
        return subprocess.run(['git', 'rev-parse', '--short', 'HEAD'], cwd=ROOT, capture_output=True,
                              text=True).stdout.strip()
    except Exception:
        return ''


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--status', action='store_true')
    ap.add_argument('--next', type=int, default=0)
    ap.add_argument('--finalise', action='store_true')
    ap.add_argument('--reset', action='store_true')
    a = ap.parse_args()
    if a.reset and os.path.exists(RECORD):
        os.remove(RECORD)
        print('record removed')
        return 0
    rec = load()
    done = {c['check'] for c in rec['checks']}
    todo = [c for c in CHECKS if c[0] not in done]
    if a.status:
        for name, _, artifact in CHECKS:
            hit = next((c for c in rec['checks'] if c['check'] == name), None)
            state = ('PASS' if hit['passed'] else 'FAIL (exit %s)' % hit['exit_code']) if hit else 'not run'
            print('%-34s %-14s %s' % (name, state, (hit.get('finished_at') or '') if hit else ''))
        print('\n%d of %d recorded' % (len(done), len(CHECKS)))
        return 0
    if a.next:
        env = dict(os.environ, JAVA_TOOL_OPTIONS='-Dfile.encoding=UTF-8')
        for name, cmd, artifact in todo[:a.next]:
            started = datetime.datetime.now().astimezone().isoformat(timespec='seconds')
            proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, env=env, timeout=900)
            tail = [l for l in (proc.stdout or proc.stderr or '').strip().split('\n') if l.strip()][-3:]
            rec['checks'].append({'check': name, 'command': ' '.join(cmd[1:]), 'exit_code': proc.returncode,
                                  'passed': proc.returncode == 0, 'artifact': artifact,
                                  'started_at': started,
                                  'finished_at': datetime.datetime.now().astimezone().isoformat(timespec='seconds'),
                                  'last_lines': tail})
            save(rec)
            print('%-34s %s' % (name, 'PASS' if proc.returncode == 0 else 'FAIL (exit %d)' % proc.returncode))
        left = len([c for c in CHECKS if c[0] not in {x['check'] for x in rec['checks']}])
        print('%d still to run' % left)
        return 0
    if a.finalise:
        missing = [c[0] for c in CHECKS if c[0] not in {x['check'] for x in rec['checks']}]
        if missing:
            print('REFUSING to finalise: these checks have not run: %s' % ', '.join(missing))
            return 1
        rec['finalised_at'] = datetime.datetime.now().astimezone().isoformat(timespec='seconds')
        rec['commit'] = git_head()
        passed = sum(1 for c in rec['checks'] if c['passed'])
        rec['summary'] = {'checks': len(rec['checks']), 'passed': passed,
                          'failed': len(rec['checks']) - passed, 'not_executed': len(NOT_EXECUTED)}
        rec['not_executed'] = [{'check': n, 'reason': w} for n, w in NOT_EXECUTED]
        save(rec)
        lines = ['# Verification record', '',
                 'Every line below is a shipped check that was run on this revision, with the time it finished and the',
                 'artifact it wrote. Generated by `scripts/verify_stage.py --finalise` from the recorded results, and',
                 'by `scripts/verify_release.py` when the whole suite fits in one run. Revision %s, commit `%s`.'
                 % (rec['revision'], rec['commit']), '',
                 '| check | result | finished | artifact |', '|---|---|---|---|']
        for c in rec['checks']:
            lines.append('| %s | %s | %s | `%s` |' % (c['check'], 'PASS' if c['passed'] else 'FAIL (exit %d)' % c['exit_code'],
                                                      c['finished_at'], c['artifact']))
        for n, w in NOT_EXECUTED:
            lines.append('| %s | NOT EXECUTED | | %s |' % (n, w))
        lines += ['', '%d checks, %d passed, %d failed, %d not executed.'
                  % (len(rec['checks']), passed, len(rec['checks']) - passed, len(NOT_EXECUTED))]
        open(os.path.join(ROOT, 'audit', 'VERIFICATION_RECORD.md'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
        print('\n'.join(lines[-2:]))
        return 0
    ap.print_help()
    return 0


if __name__ == '__main__':
    sys.exit(main())
