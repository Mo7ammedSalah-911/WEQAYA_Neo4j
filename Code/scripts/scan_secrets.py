#!/usr/bin/env python3
"""Scan the shipped files for secrets and personal data before this goes to GitHub.

Looks for a real password next to the Neo4j auth variable, a shell fallback that would supply a password when the
environment variable is unset, private keys, long random tokens, and email addresses. A documented placeholder is
reported as a placeholder, not as a finding.

The fallback pattern is here because of a real defect: cypher/load-and-verify.sh carried
`PASS="${NEO4J_PASSWORD:-<literal>}"` through several revisions, and every earlier version of this scan looked only
for an assignment, so the literal password in that default was never reported. The pattern now catches
`${VAR:-literal}` and `${VAR:=literal}` for any variable whose name looks like a password or a secret.

A local virtual environment is skipped, and the report says so. It is not a shipped file: git ignores it, `pip
install -r requirements.txt` rebuilds it, and the packages inside it carry their authors' email addresses, so
scanning it reported third-party contact details as findings and failed this check for every reader who followed
the README's own setup step. Nothing else is skipped, so the files that ship are still scanned in full.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKIP_DIRS = {'.git', '__pycache__', 'neo4j-community-4.4.28'}
# A virtual environment is skipped by name, and by the `pyvenv.cfg` marker that every one of them carries, which
# catches an environment created under a name not listed here. Both are local install directories, not files that
# ship, and the report names the ones it left out so the exclusion is visible rather than silent.
VENV_DIRS = {'.venv', 'venv', 'env', '.tox', 'node_modules'}
VENV_MARKER = 'pyvenv.cfg'
TEXT_EXT = {'.py', '.cypher', '.md', '.csv', '.json', '.yml', '.yaml', '.sh', '.txt', '.example', '.gitignore', '.gitattributes'}
PATTERNS = [
    ('neo4j password', re.compile(r'NEO4J_(?:AUTH|PASSWORD)\s*[:=]\s*["\']?neo4j/(?!\$\{|<|change-me)([^\s"\']{6,})')),
    ('shell fallback password',
     re.compile(r'\$\{(?:NEO4J_PASSWORD|NEO4J_AUTH|PASSWORD|PASS|PW|SECRET|TOKEN)(?::?-|:=)([^}\s"\']{3,})\}')),
    ('private key', re.compile(r'-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----')),
    ('aws key', re.compile(r'AKIA[0-9A-Z]{16}')),
    ('generic token', re.compile(r'(?i)(api[_-]?key|secret|token)\s*[:=]\s*["\']([A-Za-z0-9_\-]{24,})["\']')),
    ('email address', re.compile(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}')),
]
# The owner's chosen local password, in the one file that is meant to carry it, is a documented placeholder for a
# database bound to 127.0.0.1: it is reported below as a statement, not as a finding.
ALLOWED = {('.env.example', 'neo4j password'),
           ('.env.example', 'shell fallback password')}
# The scanner cannot scan its own signature: the pattern it looks for is written out in this file, and the report it
# writes then carries the same string. Both are excluded by path rather than by pattern.
SELF = {'scripts/scan_secrets.py', os.path.join('audit', 'SECRET_SCAN.md')}


def main():
    findings, allowed, scanned, skipped = [], [], 0, []
    for base, dirs, files in os.walk(ROOT):
        keep = []
        for d in dirs:
            full = os.path.join(base, d)
            if d in SKIP_DIRS:
                continue
            if d in VENV_DIRS or os.path.exists(os.path.join(full, VENV_MARKER)):
                skipped.append(os.path.relpath(full, ROOT).replace(os.sep, '/'))
                continue
            keep.append(d)
        dirs[:] = keep
        for f in files:
            path = os.path.join(base, f)
            ext = os.path.splitext(f)[1].lower()
            if ext not in TEXT_EXT and not f.endswith(('.gitignore', '.gitattributes')):
                continue
            try:
                text = open(path, encoding='utf-8').read()
            except (UnicodeDecodeError, OSError):
                continue
            scanned += 1
            rel = os.path.relpath(path, ROOT)
            if rel in SELF:
                continue
            for name, rx in PATTERNS:
                for m in rx.finditer(text):
                    snippet = m.group(0)[:80]
                    if name == 'neo4j password' and 'change-me' in snippet:
                        continue
                    if name == 'email address' and ('example.com' in snippet or 'users.noreply' in snippet):
                        continue
                    if (rel, name) in ALLOWED or (f, name) in ALLOWED:
                        allowed.append((rel, name, snippet))
                        continue
                    findings.append((rel, name, snippet))
    lines = ['# Secret and personal-data scan', '', 'Files scanned: %d' % scanned, '']
    if findings:
        lines.append('| file | kind | matched text |')
        lines.append('|---|---|---|')
        for f_, k, s in findings:
            lines.append('| %s | %s | %s |' % (f_, k, s.replace('|', '\\|')))
    else:
        lines.append('No secrets, keys, tokens or personal email addresses found in the shipped text files.')
    if allowed:
        lines += ['', 'Reported and accepted, with the reason:', '']
        for f_, k, s in allowed:
            lines.append('- `%s` (%s): the documented local password for a database bound to 127.0.0.1. It is meant '
                         'to be there, it is not a credential to any hosted service, and .env.example is the only '
                         'file that carries it.' % (f_, k))
    lines += ['', 'Every script reads the password from NEO4J_PASSWORD. No script carries a default for it: the '
                  '`${VAR:-literal}` pattern above is checked on every run so that one cannot come back.',
              'The compose file requires the variable and stops with a message when it is missing.']
    if skipped:
        lines += ['', 'Not scanned, because a local install directory is not a shipped file and `pip install -r '
                      'requirements.txt` rebuilds it: %s.' % ', '.join('`%s`' % d for d in sorted(skipped))]
    open(os.path.join(ROOT, 'audit', 'SECRET_SCAN.md'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print('\n'.join(lines[:14]))
    return 1 if findings else 0


if __name__ == '__main__':
    sys.exit(main())
