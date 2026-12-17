#!/usr/bin/env python3
"""Run every library query against the loaded graph and compare its row count with the recorded one.

A query that silently starts returning zero rows after a schema change looks exactly like a query with no results,
and only a recorded expectation tells the two apart. This is that record, and it fails the run when a count moves.

  NEO4J_PASSWORD=... python3 queries/tests/run_query_tests.py            # compare, exit 1 on a mismatch
  NEO4J_PASSWORD=... python3 queries/tests/run_query_tests.py --record   # measure and store the counts

The parameters are the ones each query file declares with `:param` directives, which is how a reader runs it; an
entry in expected_counts.json may override them. A file may hold more than one statement (01_counts does); the
count for the file is the sum of the rows its statements return.
"""
import argparse
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
QDIR = os.path.dirname(HERE)
EXPECTED = os.path.join(HERE, 'expected_counts.json')


def split_statements(text):
    """Statements of one .cypher file, with :param lines and comments kept out of the statements."""
    params = {}
    body = []
    for line in text.split('\n'):
        # a file may show its parameters as a runnable directive or inside a comment block; both are the file's own
        m = re.search(r':param\s+(\w+)\s*=>\s*(.+?);?\s*$', line) or \
            re.search(r"--param\s+\"?(\w+)\s*=>\s*'([^']*)'\"?", line)
        if m:
            raw = m.group(2).strip().rstrip(';')
            low = raw.lower()
            if low in ('true', 'false'):
                params[m.group(1)] = low == 'true'
            elif low == 'null':
                params[m.group(1)] = None
            else:
                try:
                    params[m.group(1)] = eval(raw, {'__builtins__': {}}, {})  # the file's own literal
                except Exception:
                    params[m.group(1)] = raw.strip("'\"")   # a documented invocation, e.g. --param "q => 'x'"

            continue
        if line.lstrip().startswith('//'):
            continue
        body.append(line)
    out, buf, quote = [], [], None
    for c in '\n'.join(body):
        if quote:
            buf.append(c)
            if c == quote:
                quote = None
            continue
        if c in ('"', "'"):
            quote = c
            buf.append(c)
        elif c == ';':
            st = ''.join(buf).strip()
            if st:
                out.append(st)
            buf = []
        else:
            buf.append(c)
    st = ''.join(buf).strip()
    if st:
        out.append(st)
    return params, out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--record', action='store_true')
    ap.add_argument('--uri', default=os.environ.get('NEO4J_URI', 'bolt://localhost:7687'))
    ap.add_argument('--user', default=os.environ.get('NEO4J_USER', 'neo4j'))
    a = ap.parse_args()
    password = os.environ.get('NEO4J_PASSWORD', '')
    if not password:
        raise SystemExit('NEO4J_PASSWORD is not set')
    from neo4j import GraphDatabase, READ_ACCESS
    driver = GraphDatabase.driver(a.uri, auth=(a.user, password))
    expected = {}
    if os.path.exists(EXPECTED):
        expected = json.load(open(EXPECTED, encoding='utf-8')).get('queries', {})
    measured, bad = {}, 0
    try:
        with driver.session(default_access_mode=READ_ACCESS) as sess:
            for name in sorted(f for f in os.listdir(QDIR) if f.endswith('.cypher')):
                params, statements = split_statements(open(os.path.join(QDIR, name), encoding='utf-8').read())
                params.update((expected.get(name) or {}).get('params') or {})
                rows, error = 0, None
                for st in statements:
                    try:
                        rows += len(sess.run(st, **params).data())
                    except Exception as exc:                     # a broken query is a failure, not a zero
                        error = str(exc).split('\n')[0][:120]
                        break
                measured[name] = {'params': params, 'rows': rows}
                want = (expected.get(name) or {}).get('rows')
                if error:
                    print('%-34s ERROR %s' % (name, error))
                    bad += 1
                elif want is None:
                    print('%-34s rows=%-6d (no recorded count)' % (name, rows))
                elif want != rows:
                    print('%-34s rows=%-6d recorded=%d  MISMATCH' % (name, rows, want))
                    bad += 1
                else:
                    print('%-34s rows=%-6d ok' % (name, rows))
    finally:
        driver.close()
    if a.record:
        json.dump({'_note': ('Expected row counts for the query library, measured on the R442 load. The runner '
                             'compares a query\'s row count with its entry here; a mismatch is a failure, not a '
                             'warning. Recorded by queries/tests/run_query_tests.py --record.'),
                   'queries': measured},
                  open(EXPECTED, 'w', encoding='utf-8'), indent=1, ensure_ascii=False)
        open(EXPECTED, 'a', encoding='utf-8').write('\n')
        print('recorded %d query counts in expected_counts.json' % len(measured))
        return 0
    print('%d queries, %d failed' % (len(measured), bad))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
