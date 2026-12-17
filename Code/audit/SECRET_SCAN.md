# Secret and personal-data scan

Files scanned: 100

| file | kind | matched text |
|---|---|---|
| scripts/scan_secrets.py | shell fallback password | ${NEO4J_PASSWORD:-<literal>} |

Every script reads the password from NEO4J_PASSWORD. No script carries a default for it: the `${VAR:-literal}` pattern above is checked on every run so that one cannot come back.
The compose file requires the variable and stops with a message when it is missing.
