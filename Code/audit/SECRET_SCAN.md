# Secret and personal-data scan

Files scanned: 110

Not scanned (self-reference):
- `audit/SECRET_SCAN.md`: the generated report can repeat matches from earlier runs.
- `scripts/scan_secrets.py`: the scanner documents the patterns it detects.

Not scanned, because these local install directories are not shipped: `.venv`.

No secrets, keys, tokens or personal email addresses found in the shipped text files.

Shell defaults for credential variables are checked for literal values.
The compose file requires NEO4J_PASSWORD and stops with a message when it is missing.
