#!/usr/bin/env python3
"""Measure the loaded graph and write audit/load_verification.json from it.

Why: that artifact was written by the build machine, so a reload could not refresh it and MANIFEST.counts kept
stating the previous build's relationship count. The counts in the archive are a claim about the graph, so they are
measured here, from the live database, and written in the shape the rest of the archive reads.

  NEO4J_PASSWORD=... python3 scripts/graph_counts.py
"""
import datetime, json, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, 'audit', 'load_verification.json')
CS = os.environ.get('CYPHER_SHELL', '/tmp/neo4j-community-4.4.28/bin/cypher-shell')
URI = os.environ.get('NEO4J_URI', 'bolt://localhost:7687')
PASS = os.environ['NEO4J_PASSWORD']


def q(cypher):
    out = subprocess.run([CS, '-a', URI, '-u', 'neo4j', '-p', PASS, '--format', 'plain', cypher],
                         capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit('query failed: %s\n%s' % (cypher, out.stderr[-300:]))
    return out.stdout.strip().split('\n')[-1].strip().strip('"')


def n(cypher):
    return int(q(cypher))


counts = {
    'nodes': n('MATCH (n) RETURN count(n)'),
    'relationships': n('MATCH ()-[r]->() RETURN count(r)'),
    'interactions': n('MATCH (x:Interaction) RETURN count(x)'),
    'condition_rows': n('MATCH (cr:ConditionRow) RETURN count(cr)'),
    'sources': n('MATCH (s:Source) RETURN count(s)'),
    'products': n('MATCH (p:Product) RETURN count(p)'),
    'ingredients': n('MATCH (i:ActiveIngredient) RETURN count(i)'),
    'claim_rows': n('MATCH (n) WHERE n:Interaction OR n:ConditionRow RETURN count(n)'),
}

rel_types = {}
raw = subprocess.run([CS, '-a', URI, '-u', 'neo4j', '-p', PASS, '--format', 'plain',
                      'MATCH ()-[r]->() RETURN type(r) AS t, count(r) AS c ORDER BY t'],
                     capture_output=True, text=True).stdout.strip().split('\n')
for line in raw[1:]:
    if ',' in line:
        t, c = line.rsplit(',', 1)
        rel_types[t.strip().strip('"')] = int(c)

label_counts = {}
raw = subprocess.run([CS, '-a', URI, '-u', 'neo4j', '-p', PASS, '--format', 'plain',
                      'MATCH (n) UNWIND labels(n) AS l RETURN l AS label, count(*) AS c ORDER BY label'],
                     capture_output=True, text=True).stdout.strip().split('\n')
for line in raw[1:]:
    if ',' in line:
        l, c = line.rsplit(',', 1)
        label_counts[l.strip().strip('"')] = int(c)

old = {}
if os.path.exists(OUT):
    old = json.load(open(OUT, encoding='utf-8'))
doc = {'counts': counts, 'relationship_types': dict(sorted(rel_types.items())),
       'label_counts': dict(sorted(label_counts.items())),
       'loaded_at': datetime.datetime.now().astimezone().isoformat(timespec='seconds'),
       'engine': old.get('engine', 'Neo4j 4.4.28 Community, native install on this machine (Java 11)'),
       'checks': old.get('checks', []), 'caffeine_pairs': old.get('caffeine_pairs', {})}
json.dump(doc, open(OUT, 'w', encoding='utf-8'), indent=1)
open(OUT, 'a', encoding='utf-8').write('\n')
print('wrote audit/load_verification.json: nodes %d, relationships %d, ABSENCE_FOR_PAIR %s, ABSENCE_RECORD %s'
      % (counts['nodes'], counts['relationships'], rel_types.get('ABSENCE_FOR_PAIR'), rel_types.get('ABSENCE_RECORD')))
