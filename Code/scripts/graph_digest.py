#!/usr/bin/env python3
"""A SHA-256 over every node and relationship property value in the graph.

Why: matching counts cannot show that a second load changed nothing - something could be deleted and
something else created in the same amount. This digest reads every property value of every node and
relationship through cypher-shell's own rendering of the node/relationship, sorts the lines, and hashes
them, so it is sensitive to any value change and independent of storage order.

Usage:
  python3 scripts/graph_digest.py [--out FILE] [--password PW] [--cs PATH]
"""
import argparse, hashlib, json, os, subprocess, sys, datetime

ap = argparse.ArgumentParser()
ap.add_argument("--out", default="")
ap.add_argument("--password", required=True)
ap.add_argument("--cs", default="cypher-shell")
ap.add_argument("--uri", default="bolt://localhost:7687")
args = ap.parse_args()
env = dict(os.environ, JAVA_TOOL_OPTIONS="-Dfile.encoding=UTF-8")


def dump(query):
    r = subprocess.run([args.cs, "-a", args.uri, "-u", "neo4j", "-p", args.password, "--format", "plain", query],
                       capture_output=True, text=True, env=env)
    if r.returncode != 0:
        print("query failed:", r.stderr[-300:], file=sys.stderr)
        sys.exit(2)
    return r.stdout.splitlines()[1:]


nodes = dump("MATCH (n) RETURN labels(n)[0] AS l, coalesce(n.id,n.name,n.row_key,n.medicine_id,'') AS k, n AS node "
             "ORDER BY l, k")
rels = dump("MATCH (a)-[r]->(b) RETURN type(r) AS t, "
            "coalesce(a.id,a.name,a.row_key,a.medicine_id,'') AS ak, "
            "coalesce(b.id,b.name,b.row_key,b.medicine_id,'') AS bk, r AS rel ORDER BY t, ak, bk")
nh = hashlib.sha256("\n".join(sorted(nodes)).encode("utf-8")).hexdigest()
rh = hashlib.sha256("\n".join(sorted(rels)).encode("utf-8")).hexdigest()
out = {"generated": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
       "nodes": {"rows": len(nodes), "sha256": nh},
       "relationships": {"rows": len(rels), "sha256": rh},
       "covers": "every property value of every node and every relationship, as cypher-shell renders them; sorted before hashing"}
print(json.dumps(out, indent=1))
if args.out:
    json.dump(out, open(args.out, "w", encoding="utf-8"), indent=1)
