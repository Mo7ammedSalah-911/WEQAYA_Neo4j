F9 static compose review

PASS the password is required, and compose stops with a message when it is missing
PASS no literal password in NEO4J_AUTH
PASS every published port is bound to 127.0.0.1
PASS the image is pinned to an exact version (4.4.28)
PASS a healthcheck exists and the loader waits for it
PASS resource ceilings are stated
PASS the mounts are read-only
PASS .env.example states the local password the delivery is built with
PASS no shell fallback supplies a password when the variable is unset

9 checks, 0 failed

NOT EXECUTED: docker is not installed on the build machine, so this is a static review. The container
run itself still has to happen on a machine with Docker; nothing here claims it passed.
