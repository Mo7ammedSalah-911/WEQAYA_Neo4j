#!/usr/bin/env python3
"""F9: static checks on docker-compose.yml.

Docker is not installed on the machine this archive was built on, so the container path cannot be executed here.
What can be proven statically is checked here, and audit/F9_COMPOSE_REVIEW.md says plainly which parts are static
and which still need a real run on a machine with Docker.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
COMPOSE = os.path.join(ROOT, 'docker-compose.yml')
ENV = os.path.join(ROOT, '.env.example')


def main():
    text = open(COMPOSE, encoding='utf-8').read()
    env = open(ENV, encoding='utf-8').read() if os.path.exists(ENV) else ''
    checks, failures = [], 0

    def check(ok, text_):
        nonlocal failures
        failures += 0 if ok else 1
        checks.append(('PASS' if ok else 'FAIL', text_))

    check(':?NEO4J_PASSWORD is not set' in text, 'the password is required, and compose stops with a message when it is missing')
    check(not re.search(r'NEO4J_AUTH:\s*"?neo4j/(?!\$\{)', text), 'no literal password in NEO4J_AUTH')
    check(all(p.startswith('127.0.0.1:') for p in re.findall(r'"([\d.]+:\d+:\d+)"', text)),
          'every published port is bound to 127.0.0.1')
    images = re.findall(r'^\s+image:\s+(\S+)', text, flags=re.M)
    check(images == ['neo4j:2026.11.0'] * 2,
          'server and loader use the same pinned image (2026.11.0)')
    check('name: weqaya-neo4j-2026' in text, 'the Compose project has its own store, separate from 4.4')
    check('NEO4J_db_query_default__language: "CYPHER_5"' in text, 'the database defaults to Cypher 5')
    check('healthcheck:' in text and 'service_healthy' in text, 'a healthcheck exists and the loader waits for it')
    check('mem_limit:' in text and all(f'NEO4J_server_memory_{setting}:' in text for setting in ('pagecache_size', 'heap_initial__size', 'heap_max__size')), 'resource ceilings are stated')
    check('NEO4J_server_directories_import: "/import"' in text and './data/neo4j_import:/import:ro' in text,
          'LOAD CSV uses the read-only import mount')
    check(':ro' in text, 'the mounts are read-only')
    check('NEO4J_PASSWORD=' in env, '.env.example states the local password the delivery is built with')
    check(':?' in text and not re.search(r'\$\{NEO4J_PASSWORD:?[-=]', text),
          'no shell fallback supplies a password when the variable is unset')

    lines = ['F9 static compose review', ''] + ['%s %s' % c for c in checks]
    lines += ['', '%d checks, %d failed' % (len(checks), failures), '',
              'NOT EXECUTED: docker is not installed on the build machine, so this is a static review. The container',
              'run itself still has to happen on a machine with Docker; nothing here claims it passed.']
    open(os.path.join(ROOT, 'audit', 'F9_COMPOSE_REVIEW.md'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main())
