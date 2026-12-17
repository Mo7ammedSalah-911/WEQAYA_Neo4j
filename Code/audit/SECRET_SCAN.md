# Secret and personal-data scan

Files scanned: 110

No secrets, keys, tokens or personal email addresses found in the shipped text files.

Every script reads the password from NEO4J_PASSWORD. No script carries a default for it: the `${VAR:-literal}` pattern above is checked on every run so that one cannot come back.
The compose file requires the variable and stops with a message when it is missing.
