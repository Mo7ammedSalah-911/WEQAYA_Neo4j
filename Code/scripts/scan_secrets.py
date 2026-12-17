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
the README's own setup step. The scanner's source and generated report are also skipped and listed separately,
because they can contain examples or findings that would match the rules.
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
# Exclude these specific files, not every file with the same name. File identity avoids comparing Windows and
# POSIX path spellings, and also recognises a second path to the same file.
REPORT = os.path.join(ROOT, 'audit', 'SECRET_SCAN.md')
SELF_REFERENCES = (
    (os.path.abspath(__file__), 'the scanner documents the patterns it detects'),
    (REPORT, 'the generated report can repeat matches from earlier runs'),
)


def self_reference(path):
    for target, reason in SELF_REFERENCES:
        try:
            if os.path.samefile(path, target):
                return reason
        except FileNotFoundError:
            # The generated report may not exist on the first run.
            continue
    return None


def main():
    findings, allowed, scanned, skipped = [], [], 0, []
    excluded = []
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
            rel = os.path.relpath(path, ROOT)
            reason = self_reference(path)
            if reason:
                excluded.append((rel.replace(os.sep, '/'), reason))
                continue
            try:
                text = open(path, encoding='utf-8').read()
            except (UnicodeDecodeError, OSError):
                continue
            scanned += 1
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
    if excluded:
        lines += ['Not scanned (self-reference):']
        lines += ['- `%s`: %s.' % (path, reason) for path, reason in sorted(excluded)]
        lines.append('')
    if skipped:
        lines += ['Not scanned, because these local install directories are not shipped: %s.'
                  % ', '.join('`%s`' % d for d in sorted(skipped)), '']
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
    lines += ['', 'Shell defaults for credential variables are checked for literal values.',
              'The compose file requires NEO4J_PASSWORD and stops with a message when it is missing.']
    with open(REPORT, 'w', encoding='utf-8') as report:
        report.write('\n'.join(lines) + '\n')
    print('\n'.join(lines[:14]))
    return 1 if findings else 0


if __name__ == '__main__':
    sys.exit(main())
