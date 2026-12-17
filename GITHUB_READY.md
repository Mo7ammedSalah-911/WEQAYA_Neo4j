# GitHub readiness checklist

Each line is pass or fail with the evidence beside it. Nothing here is a claim about clinical validity; see the
disclaimer at the end.

| item | state | evidence |
|---|---|---|
| `Code/`, `Documents/` and `media/` at top level | PASS | folder layout; `Code/` 103 files (101 shipped files plus `MANIFEST.json` and `MANIFEST.counts`), `Documents/` 13 files, `media/` 3 recordings built from the current build |
| README.md present at the repository root | PASS | `README.md` beside `Code/` is the GitHub landing page, the one a visitor reads first; `Code/README.md` is the detailed reference behind it. Three recordings sit in `media/`, built from the current build's own output and from real graph rows; `Documents/README_AR.md` is the Arabic summary |
| LICENSE | **not added, deliberately** | the owner has not confirmed rights. Recommendation: MIT for the code and CC BY 4.0 for the data and documents, to be confirmed by the author and the university before any licence file is added. No licence file is present, so the default is all rights reserved |
| .gitignore | PASS | `Code/.gitignore` excludes `.env`, local Neo4j state and caches, and keeps `.env.example`. Checked the way it matters: in a throwaway repository, `git add -A` stages `.env.example` and never `.env` |
| .gitattributes forces LF for code and data | PASS | `*.csv`, `*.cypher`, `*.py`, `*.md`, `*.json` all `text eol=lf`; fonts and delivered documents marked binary |
| CONTRIBUTING.md | PASS | `Code/CONTRIBUTING.md` |
| SECURITY.md | PASS | `Code/SECURITY.md`, including the honest limit that driver read-only mode is a routing signal, not a database permission boundary |
| Medical disclaimer present | PASS | `Code/README.md` opening, `Code/COVERAGE.md`, every CLI answer, and the Phase 5 report |
| No secrets, passwords or personal data | PASS | `Code/audit/SECRET_SCAN.md`: 113 text files scanned, nothing found; only the `.env.example` placeholder and the compose requirement expression are password-shaped. No script carries a password: every one reads `NEO4J_PASSWORD`, and `scripts/f1_assertions.py` fails loudly if it is unset |
| File sizes under GitHub limits | PASS | largest file 8.49 MB (`products_full.csv`); nothing above 50 MB; no Git LFS needed |
| Signed-off academic documents not rewritten | PASS | SRS and design document untouched; needed corrections listed in `Documents/DOC_EDITS_NEEDED.md` |
| `load-and-verify.sh` executable with LF endings | PASS | `chmod +x` applied; the file has no CRLF and starts with `#!/bin/bash`. Note: a git clone preserves the executable bit only if the index records it, which happens on the first commit |
| Clean-room test: fresh folder, README only | **not done in R442** | Phase 6 requires following the README step by step in a clean folder; not executed yet |
| One-command verification green | PASS | `scripts/verify_release.py`: 13 checks, 13 passed, 0 failed, 1 not executed (Docker) |
| `MANIFEST.json` describes what ships | PASS, with its scope stated | 102 entries, one per file under `Code/`, each with sha256 and size; `MANIFEST.counts` beside it. It covers `Code/` only: `Documents/`, `media/`, the landing `README.md` and this file sit outside it and are not hashed there |
| Shipped audit artifacts are reproducible | **known limit, stated** | `audit/F1_INVENTORY.md`, `audit/VERIFICATION_RECORD.md` and `audit/VERIFICATION_RECORD.json` are rewritten inside the shipped tree by the checks that produce them, and `F1_INVENTORY.md` embeds its generation date, so a later run cannot reproduce the shipped bytes. The manifest hashes them as they stand after the last run. The graph evidence is reproducible; these files are records of a run, not inputs |
| Independent frozen-copy verification | **not done** | a verifier that did not write the fixes must run it; not this build's to claim |
| Real Docker run on an empty database | **executed once, not on the build machine** | the project owner ran `docker compose up -d` on Windows 10/11 with Docker Desktop and Compose v2 on 17 December 2026, from a checkout with CRLF line endings: the database came up healthy and the loader printed PASS with all seven counts matching `MANIFEST.counts` (README, "Run the whole thing on Docker"). The build machine still has no Docker, so no check in this repository reproduces that run |
| Phase 3 clinical backlog visible | PASS | `Code/REMAINING_WORK.md` leads with it, and `Documents/VERIFICATION_REPORT.md` names every open item |

## What must happen before this is pushed anywhere

1. Run the clean-room test and fix the README where it fails. Done for the CLI path: the repo contents alone, in an
   empty folder, answer a query with its source.
3. Decide the licence with the author; add no licence file until then.
4. Run the independent verification on a frozen copy. The Docker run on a machine that has Docker was made once, on
   Windows, on 17 December 2026; a run on Linux or macOS is still open.

This archive is experimental research output. It is not a medical device, it is not clinically validated, and it
must not be used to decide whether a medicine is safe for anyone.
