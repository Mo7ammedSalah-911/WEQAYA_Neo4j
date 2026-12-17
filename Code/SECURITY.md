# Security notes for the shipped CLI

`scripts/kg_check.py` is the end-user path. This file states exactly what it guarantees, and what it does not.

## Credentials

- The Neo4j password is read from the `NEO4J_PASSWORD` environment variable only. There is no `--password` flag,
  so the value cannot appear in a process list or in shell history through this tool.
- The tool never prints the password, and never includes it in the JSON output.
- The environment variable is a local convenience, not a secret store. An environment variable is visible to
  processes that can read this process's environment, and to anyone who can read the shell profile or unit file
  that sets it. Keep it in a protected local file or a service manager's secret mechanism, not in a committed
  file. `.env.example` in this archive carries a placeholder only; no real password is committed anywhere.

## Read-only behaviour

- Every query the CLI runs is a fixed file in `queries/` - `queries/user/check_pair.cypher`,
  `queries/user/coverage.cypher` - so the tool cannot be talked into running arbitrary Cypher by its arguments.
- The session is opened with the driver's `READ_ACCESS` mode and every read goes through `execute_read`.
- **That is a routing and intent signal, not a database-enforced permission boundary.** The driver asks the server
  for a read session; it does not remove the credentials' write privileges. A user who can run this tool can also
  run `cypher-shell` with the same account and write. Enforcing read-only at the database level means a Neo4j user
  with only `MATCH`/`READ` privileges, and that is a server-side configuration step this archive documents but
  does not perform.
- The shipped queries are reads only: they contain no `CREATE`, `MERGE`, `SET`, `DELETE`, `REMOVE`, `LOAD CSV` or
  procedure call.

## What this archive is not

This is experimental research output. It is not clinically validated, it is not medical advice, and it must not
be used to decide whether a medicine is safe for anyone. `not_covered` and `absence_only` are gaps in this
dataset, never statements of safety.
