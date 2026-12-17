F9 static compose review

PASS the password is required, and compose stops with a message when it is missing
PASS no literal password in NEO4J_AUTH
PASS every published port is bound to 127.0.0.1
PASS server and loader use the same pinned image (2026.11.0)
PASS the Compose project has its own store, separate from 4.4
PASS the database defaults to Cypher 5
PASS a healthcheck exists and the loader waits for it
PASS resource ceilings are stated
PASS LOAD CSV uses the read-only import mount
PASS the mounts are read-only
PASS .env.example states the local password the delivery is built with
PASS no shell fallback supplies a password when the variable is unset

12 checks, 0 failed

NOT EXECUTED: docker is not installed on the build machine, so this is a static review. The container
run itself still has to happen on a machine with Docker; nothing here claims it passed.
