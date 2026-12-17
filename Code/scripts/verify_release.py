#!/usr/bin/env python3
"""Phase 5: run every shipped check in one command and write the verification record.

Each check is a script in this archive, run the way a reader would run it. The record says what ran, its exit
code, the tail of its output and the artifact it wrote. A check that cannot run on this machine (Docker is not
installed here) is recorded as NOT EXECUTED with the reason, never as a pass.

Run: NEO4J_PASSWORD=... python3 scripts/verify_release.py [--with-proof]
"""
import argparse
import datetime
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CS = os.environ.get('CYPHER_SHELL', 'cypher-shell')

CHECKS = [
    ('F3 data audit', [sys.executable, 'scripts/audit_csv.py'], 'audit/audit_csv_output.csv'),
    ('F3 document drift gate', [sys.executable, 'scripts/make_docs.py', '--check', '--check-paths', '--gate'], 'README.md'),
    ('F1 inventory', [sys.executable, 'scripts/f1_inventory.py'], 'audit/F1_INVENTORY.md'),
    ('F1 table assertions', [sys.executable, 'scripts/f1_assertions.py'], 'audit/F1_ASSERTIONS.txt'),
    ('F5 near-duplicate check', [sys.executable, 'scripts/check_near_duplicates.py'], 'audit/near_duplicate_check.txt'),
    ('F6 superseded fixture', [sys.executable, 'queries/tests/test_superseded_fixture.py'], 'audit/superseded_fixture.txt'),
    ('F9 static compose review', [sys.executable, 'scripts/check_compose.py'], 'audit/F9_COMPOSE_REVIEW.md'),
    ('Phase 6 secret scan', [sys.executable, 'scripts/scan_secrets.py'], 'audit/SECRET_SCAN.md'),
    # Called through this interpreter, not through the .sh wrapper beside it: that wrapper only execs this .py with
    # the same arguments, and going through `bash` made the check depend on a bash and a `python3` that a Windows
    # machine need not have - it stops there before the script is reached, and reports a query failure that is not
    # one. Same script, same assertions, one thing less that has to exist on PATH.
    ('Phase 4 query library counts', [sys.executable, 'queries/tests/run_query_tests.py'], 'queries/tests/expected_counts.json'),
    ('F10/F11 CLI and search tests', [sys.executable, 'queries/tests/test_kg_check.py'], 'audit/kg_check_tests.txt'),
    ('F11 search safety', [sys.executable, 'queries/tests/test_search_safety.py'], 'audit/search_safety_tests.txt'),
    ('Phase 4 library queries', [sys.executable, 'queries/tests/test_library_queries.py'], 'audit/library_queries.txt'),
    ('F3 delivered PDFs have no empty page', [sys.executable, 'scripts/check_pdf_pages.py'], 'audit/pdf_pages.txt'),
    ('Phase 3(c) coverage measurement', [sys.executable, 'scripts/must_have_coverage.py'], 'audit/MUST_HAVE_COVERAGE.md'),
]

NOT_EXECUTED = [
    ('docker compose up on an empty database',
     'this script does not start Docker. Use the quick start and loader logs to verify a fresh Compose run separately'),
]


def connected_engine():
    """Label the evidence with the server that answered, not a historical version."""
    try:
        from neo4j import GraphDatabase
        password = os.environ.get('NEO4J_PASSWORD')
        if password:
            with GraphDatabase.driver(os.environ.get('NEO4J_URI', 'bolt://localhost:7687'),
                                      auth=(os.environ.get('NEO4J_USER', 'neo4j'), password),
                                      connection_timeout=5) as driver:
                return driver.get_server_info().agent
    except Exception:
        # An offline check can still write its evidence. Bolt checks report connection errors themselves.
        pass
    return 'not established: no server version read over Bolt'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--with-proof', action='store_true', help='also replay the loader twice for the FR-02 proof (about 2 minutes)')
    args = ap.parse_args()
    env = dict(os.environ, JAVA_TOOL_OPTIONS='-Dfile.encoding=UTF-8', CYPHER_SHELL=CS)
    results = []
    for name, cmd, artifact in CHECKS:
        proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, env=env, timeout=900)
        tail = [l for l in (proc.stdout or proc.stderr or '').strip().split('\n') if l.strip()][-3:]
        results.append({'check': name, 'command': ' '.join(cmd[1:]), 'exit_code': proc.returncode,
                        'passed': proc.returncode == 0, 'artifact': artifact,
                        'last_lines': tail})
        print('%-34s %s' % (name, 'PASS' if proc.returncode == 0 else 'FAIL (exit %d)' % proc.returncode))
    if args.with_proof:
        proc = subprocess.run([sys.executable, 'scripts/prove_idempotent.py', '--loader', 'cypher/neo4j_schema_and_load.cypher',
                               '--cs', CS, '--out', 'audit/idempotency_proof.json', '--password', os.environ.get('NEO4J_PASSWORD', '')],
                              cwd=ROOT, capture_output=True, text=True, env=env, timeout=900)
        results.append({'check': 'FR-02 idempotency proof', 'command': 'scripts/prove_idempotent.py',
                        'exit_code': proc.returncode, 'passed': proc.returncode == 0,
                        'artifact': 'audit/idempotency_proof.json',
                        'last_lines': [l for l in proc.stdout.strip().split('\n') if l.strip()][-3:]})
        print('%-34s %s' % ('FR-02 idempotency proof', 'PASS' if proc.returncode == 0 else 'FAIL'))

    passed = sum(1 for r in results if r['passed'])
    record = {'checked_at': datetime.datetime.now().astimezone().isoformat(timespec='seconds'),
              'engine': connected_engine(),
              'checks': results,
              'not_executed': [{'check': n, 'reason': w} for n, w in NOT_EXECUTED],
              'summary': {'checks': len(results), 'passed': passed, 'failed': len(results) - passed,
                          'not_executed': len(NOT_EXECUTED)}}
    json.dump(record, open(os.path.join(ROOT, 'audit', 'VERIFICATION_RECORD.json'), 'w'), indent=1)

    lines = ['# Phase 5 verification record', '', 'Server: %s' % record['engine'], '',
             'Generated %s by `scripts/verify_release.py`. Every line is a shipped check run on the final candidate.'
             % record['checked_at'], '',
             '| check | result | artifact |', '|---|---|---|']
    for r in results:
        lines.append('| %s | %s | `%s` |' % (r['check'], 'PASS' if r['passed'] else 'FAIL (exit %d)' % r['exit_code'], r['artifact']))
    for n, w in NOT_EXECUTED:
        lines.append('| %s | NOT EXECUTED | %s |' % (n, w))
    lines += ['', '%d checks, %d passed, %d failed, %d not executed.'
              % (len(results), passed, len(results) - passed, len(NOT_EXECUTED))]
    open(os.path.join(ROOT, 'audit', 'VERIFICATION_RECORD.md'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print('\n%d checks, %d passed, %d failed, %d not executed' % (len(results), passed, len(results) - passed, len(NOT_EXECUTED)))
    return 1 if passed != len(results) else 0


if __name__ == '__main__':
    sys.exit(main())
