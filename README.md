# WEQAYA: a drug interaction knowledge graph for Egyptian products

![status](https://img.shields.io/badge/status-experimental%20research-orange)
![not%20validated](https://img.shields.io/badge/clinical%20validation-none-red)
![neo4j](https://img.shields.io/badge/Neo4j-2026.11.0-008CC1)

WEQAYA answers one question from a graph of Egyptian medicine labels, summaries of product characteristics and public
monographs: **what does the record say about these medicines together?**

> ## Read this before you read any answer
>
> **`none_recorded` means the data has no row for this. It does not mean the medicines are safe.**
>
> The graph is a record of what the cited documents say. Where a document was never read, or a row was never built,
> the honest answer is that nothing is recorded. A blank result here is a gap in the dataset, never a clearance.
>
> This is not a medical device. It is not clinically validated. It is a university research artefact and it must not
> be used to decide whether a medicine is safe for anyone.

## Contents

| Section | What is in it |
| --- | --- |
| [What it answers](#what-it-answers) | the three lanes, one real answer, and the only three outcomes |
| [See it run](#see-it-run) | three recordings of the shipped code |
| [Quick start on Docker](#quick-start-on-docker) | clone, configure, bring it up, confirm the load |
| [Querying the graph](#querying-the-graph) | Neo4j Browser first, then the checker, then `cypher-shell` |
| [Windows notes](#windows-notes) | line endings, and which commands differ in PowerShell |
| [Shut down, restart, reset](#shut-down-restart-reset) | the four `docker compose` commands, and what each keeps |
| [When it does not work](#when-it-does-not-work) | the failures you can hit, what each means, and the fix |
| [What is in the repository](#what-is-in-the-repository) | layout, and the numbers behind the rows |
| [How the graph is built](#how-the-graph-is-built) | one Cypher file, one manifest |
| [Adding a class rule](#adding-a-class-rule) | the cumulative lane is data, not code |
| [What has been run, and what has not](#what-has-been-run-and-what-has-not) | the one real run, and what it does not clear |
| [Known gaps and limits](#known-gaps-and-limits) | coverage, open issues, and the absence of clinical review |
| [Manual load without Docker](#manual-load-without-docker) | the path that was measured in detail |
| [Running the checks](#running-the-checks) | every shipped check in one command |
| [Authorship and licence](#authorship-and-licence) | |

## What it answers

A list of medicines is not a set of pairs, so the graph is asked in three lanes, because three different things can
be true of one list:

| Lane | What it reads | Answers the question |
| --- | --- | --- |
| Conflicting pairs | `INTERACTS_WITH` rows between the ingredients of the list | does this pair have a documented interaction? |
| Named combinations | interaction rows that name three or more ingredients, all of them present | does a document state something about this exact set? |
| Cumulative class rules | `Code/data/neo4j_import/class_rules.csv`: 228 rules, each with its required drug classes, a minimum count and its own source | do these medicines add up to a risk that no single pair shows? |

The third lane is the one that matters for a real prescription. Two QT-prolonging drugs can be documented as
acceptable together, while three of them are a risk no pair will ever reveal. The archive holds that knowledge in
`Code/data/neo4j_import/class_rules.csv` (for example `R18: Multiple QT-prolonging agents (class-based, any 3)`), and
the evaluation reads it.

### What one answer looks like

`python3 Code/scripts/kg_check.py --list lisinopril hydrochlorothiazide ibuprofen`

```
list of 3: 3 pairs checked

1) conflicting pairs: 2 found
  lisinopril + hydrochlorothiazide: found
      severity: Moderate
      effect: Excessive blood pressure drop, particularly at initiation
      management: Reduce starting ACE inhibitor dose or hold diuretic; monitor BP and renal function in first weeks
      source: DrugCentral - Lisinopril label view (Drug Interactions section) https://drugcentral.org/label/... (section: Section 7 Drug Interactions)
  lisinopril + ibuprofen: found
      severity: Moderate
      effect: Deterioration of renal function incl. possible acute renal failure (usually reversible); reduced antihypertensive effect.
      source: DailyMed - Lisinopril tablet label https://dailymed.nlm.nih.gov/... (section: 7.4 Dual blockade of RAS)

2) named combinations: none_recorded
  (no named combination covers this set; a gap in the data, not safety)

3) cumulative class rules: found, 1 rule(s)
  R08  Triple whammy: ACE inhibitor or ARB + diuretic + NSAID (documented, named)  [Major]
      ACE inhibitor or ARB (needs 1): lisinopril
      diuretic (any class) (needs 1): hydrochlorothiazide
      NSAID (aspirin excluded: dose-dependent) (needs 1): ibuprofen
      source: https://pmc.ncbi.nlm.nih.gov/articles/PMC8799554
      source: https://www.pharmacytimes.com/view/diuretics-aceis-arbs-and-nsaids-a-nephrotoxic-combination
```

Each pair above is a moderate, well-documented interaction, and the list as a whole is a named renal risk that none of
those pairs states. That is the difference between checking pairs and evaluating a list.

Every answer carries the same fields: the names as typed and as resolved, the severity, the effect, the management,
the source with its section, and one line saying what the tool is.

### The three outcomes, and no others

| Outcome | Meaning |
| --- | --- |
| `found` | a row exists and is returned with its source |
| `none_recorded` | no row in the graph covers this. A gap in the dataset, **never a statement of safety** |
| `name_not_found` | a name is not in the graph. Up to three close names are offered as suggestions, never as a match |

A row that carries no quoted sentence is still returned, and the answer names the document it came from so a reader can
open it.

## See it run

These are real recordings of the commands below, run against the loaded graph. Nothing in them is drawn by hand: the
frames are the terminal output of the shipped code.

| | |
| --- | --- |
| ![a list evaluated and a cumulative rule appears](media/gif-01-list.gif) | A list of three is evaluated. The pair lane finds two rows, the named-combination lane finds none, and the cumulative lane returns `R08 Triple whammy` with all three classes satisfied and its sources. |
| ![a new medicine is added and marked NEW](media/gif-02-candidate.gif) | A fourth medicine is proposed. The rules that appear only because of it are marked `NEW`. |
| ![the graph and its coverage](media/gif-03-graph.gif) | The shape of the loaded graph and how much of the ingredient vocabulary it covers. |

## Quick start on Docker

### Upgrading an existing 4.4 checkout

The 2026.11.0 image serves the redesigned Browser. The graph is rebuilt from the committed CSVs into a separate volume. Edits made directly to an old database are not copied over.

From your existing checkout’s `Code/` directory on `main`, check that the current Compose file still lists `neo4j:4.4.28`:

```powershell
docker compose config --images
```

If it does, the following stops and deletes the old 4.4 database, updates the checkout, pulls the new image and reloads the graph. **Use `down -v` only if you do not need anything in the old database.** To keep it, use `docker compose down` without `-v` instead. If the checkout already shows `neo4j:2026.11.0`, skip `down -v` and start from `docker compose pull`.

```powershell
docker compose down -v
git pull --ff-only origin main
docker compose pull
docker compose up -d
docker compose logs -f loader
```

Wait for `[loader] PASS` before using the graph. Open <http://localhost:7474/browser/> and connect to `bolt://localhost:7687` as `neo4j`, using your existing `Code/.env` password. A fresh install of 2026.11.0 cannot use the 4.4 volume as-is. If you need to retain that store, see Neo4j’s [migration guide](https://neo4j.com/docs/upgrade-migration-guide/current/version-2025-2026/) instead of deleting it.

`Code/docker-compose.yml` starts the project: two containers on the same `neo4j:2026.11.0` image, and no Dockerfile in
this repository. `neo4j` serves the database; `loader` waits until the database reports healthy, then runs
`Code/cypher/load-and-verify.sh`, which creates the schema, loads every CSV and checks seven counts against
`Code/MANIFEST.counts`. `docker compose up -d` is the whole procedure. Nothing is copied or loaded by hand, and there
is no separate schema, constraint or index step, because the load file creates them itself.

The Compose file is reviewed statically in [the Compose review](Code/audit/F9_COMPOSE_REVIEW.md). The Windows Docker run recorded for 4.4 is historical; it does not verify this new image on Docker Desktop.

### What the compose file does

The compose file sits in `Code/`, so every command below is run from `Code/`, and every path in it is relative to that
directory:

| Mount in the compose file | Container path | Who reads it |
| --- | --- | --- |
| `./data/neo4j_import` | `/import`, read-only | the database, through the `LOAD CSV ... 'file:///...'` statements |
| `./cypher` | `/cypher`, read-only | the loader service, which copies it to `/tmp/cypher` with the carriage returns removed and runs the copy |
| `./queries` | `/queries`, read-only | you, through `cypher-shell -f` |
| `./MANIFEST.counts` | `/MANIFEST.counts`, read-only | the loader, which reads the expected counts |
| `./MANIFEST.json` | `/MANIFEST.json`, read-only | mounted; the loader script reads the counts file only |
| volume `kgdata` | `/data` | the database's own store |

Both published ports are bound to loopback, so the database is not reachable from another machine: `127.0.0.1:7474`
for HTTP and Neo4j Browser, `127.0.0.1:7687` for Bolt. Compose uses the project name `weqaya-neo4j-2026`; the new project gets its own `kgdata` volume.

### What you need

- Docker Engine or Docker Desktop with **Compose v2**, the `docker compose` command. The file has no `version:` key and
  uses `depends_on: condition: service_healthy` and `mem_limit`, so the old `docker-compose` v1 binary will not run it.
- 2 GB of memory free for the database container. The compose file states the ceilings rather than leaving them to the
  defaults: `mem_limit: 2g`, a 1 GB heap ceiling and a 512 MB page cache.
- Ports 7474 and 7687 free on 127.0.0.1.
- Python 3.10 or newer with pip, for the command-line checker only. `requirements.txt` pins `neo4j==6.4.1`, which
  requires Python 3.10 or newer. The load needs no Python: the loader image is a JRE image with no Python interpreter,
  which is why `load-and-verify.sh` reads the manifest with `awk`.
- Git.

The image is pinned to `neo4j:2026.11.0`, a published tag with linux/amd64 and linux/arm64 builds.

### Environment variables

| Variable | Read by | Default | What a safe value looks like |
| --- | --- | --- | --- |
| `NEO4J_PASSWORD` | both services in the compose file, every script and test | none: compose refuses to start | the password of the `neo4j` user; at least 8 characters, which is the minimum accepted at first start |
| `NEO4J_URI` | `load-and-verify.sh` inside the loader container, and every host-side script | `bolt://neo4j:7687` in the container, `bolt://localhost:7687` on the host | leave both as they are; the compose file sets the first, the host default matches the published port |
| `NEO4J_USER` | the host-side scripts and tests | `neo4j` | leave it |
| `KG_BASE`, `KG_COUNTS`, `CYPHER_SHELL` | `load-and-verify.sh` only | `/cypher`, `/cypher/../MANIFEST.counts`, `cypher-shell` | not used under compose; they exist for the manual load below |

There is no default password anywhere. `docker-compose.yml` interpolates
`${NEO4J_PASSWORD:?NEO4J_PASSWORD is not set: copy .env.example to .env and set a password, or export NEO4J_PASSWORD}`
into both services, so compose stops with that message instead of starting a database with a password anyone can read
in the file; `load-and-verify.sh` stops on the same condition. `Code/.env.example` ships `WEQAYA26`, the eight-character
value this build was tested with, and `Code/.gitignore` excludes `.env`, so the value does not reach the repository.

### 1. Get the code and set the password

```bash
git clone https://github.com/Mo7ammedSalah-911/WEQAYA_Neo4j.git
cd WEQAYA_Neo4j/Code
cp .env.example .env
```

`Code/.env` holds one variable. Open it and set `NEO4J_PASSWORD`. If you leave `WEQAYA26`, the stack runs with the value
the build was tested with; the database listens on loopback only, so that is a local research password rather than a
deployed one.

### 2. Bring the stack up

```bash
docker compose config      # optional: resolves the file, and fails here if NEO4J_PASSWORD is unset
docker compose up -d
```

What happens in that order:

1. Compose pulls `neo4j:2026.11.0` and starts the `neo4j` service with the import directory, the heap and the page cache
   set.
2. Its healthcheck runs `cypher-shell ... 'RETURN 1'` every 10 seconds, up to 30 times, after a 20 second start period.
3. The `loader` container starts once that healthcheck passes (`condition: service_healthy`). Its entrypoint copies
   `/cypher/*` and `/MANIFEST.counts` into `/tmp` with any carriage returns removed, and runs the copy. The
   [Windows notes](#windows-notes) say why.
4. The copy waits up to 60 attempts of 3 seconds for Bolt to answer, and prints `[loader] Neo4j answered after N
   attempts`.
5. It runs `cypher/neo4j_schema_and_load.cypher` in one `cypher-shell -f` pass. Section 0 of that file creates seven
   uniqueness constraints and the property indexes; the product load in section 8b drops and rebuilds the fulltext
   index `product_search`; the CSV loads follow, and the validation queries close the file.
6. It then measures seven counts in the running database and compares each with `MANIFEST.counts`.

The loader is a one-shot container (`restart: "no"`). When it finishes, the database keeps running.

### 3. Confirm the load

```bash
docker compose ps -a
docker compose logs loader
```

`docker compose ps -a` should show `neo4j` as running and healthy and `loader` as exited with code 0.
The loader log ends with:

```
[loader] PASS: the graph loaded and every count matches what this archive's MANIFEST.counts states
```

Each count above it reads like `[loader] nodes=44497 (manifest states 44497)`. The seven counts, from
`Code/MANIFEST.counts`:

| Key | Expected |
| --- | --- |
| `nodes` | 44,497 |
| `relationships` | 104,319 |
| `interactions` | 6,854 |
| `condition_rows` | 3,252 |
| `sources` | 2,491 |
| `products` | 25,061 |
| `claim_rows` | 10,106 |

A `MISMATCH` line or a non-zero exit means the database does not hold what this manifest describes. The fix is in
[When it does not work](#when-it-does-not-work).

## Querying the graph

The query library is 12 files in `Code/queries/`, and `Code/queries/user/` holds the 10 queries the checker runs, so
one definition answers each question whether you open it in the browser or call it from a script.

### In Neo4j Browser, which is the shortest route

The database is already serving Neo4j Browser on <http://localhost:7474>. Open it and connect:

| Field | Value |
| --- | --- |
| Connect URL | `bolt://localhost:7687` |
| Username | `neo4j` |
| Password | the value in `Code/.env` |

Then paste a query into the editor and press the play button. Nothing else is needed: no Python, no virtual
environment, no `cypher-shell`, no command line. `MATCH (n) RETURN count(n)` returns 44,497. The files in
`Code/queries/` are the shipped query library, each one a query you can open, paste and run, and the `:param` lines at
the top of them work in the browser as they are.

The browser and the scripts below talk to the same database over the same port. The command line is the second route,
for when a query has to run without a person at a screen.

### From the host, with the shipped checker

The shipped checker is the end-user path and it reads the graph over Bolt. On Linux, on macOS, or in Git Bash and WSL:

```bash
python3 -m venv .venv
. .venv/bin/activate
pip install -r requirements.txt
export NEO4J_PASSWORD=WEQAYA26        # the same value as Code/.env
python3 scripts/kg_check.py --a warfarin --b ibuprofen
python3 scripts/kg_check.py --list lisinopril hydrochlorothiazide ibuprofen
python3 scripts/kg_check.py --coverage warfarin
```

The same thing in PowerShell, where the interpreter is `python` rather than `python3`, the virtual environment
activates from `.venv\Scripts\Activate.ps1`, and an environment variable is set with `$env:NAME="value"` instead of
`export NAME=value`:

```powershell
python -m venv .venv
.venv\Scripts\Activate.ps1
pip install -r requirements.txt
$env:NEO4J_PASSWORD = "WEQAYA26"
python scripts/kg_check.py --a warfarin --b ibuprofen
python scripts/kg_check.py --list lisinopril hydrochlorothiazide ibuprofen
python scripts/kg_check.py --coverage warfarin
```

If PowerShell refuses `Activate.ps1` with an execution-policy error, run
`Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass` in that window first; it applies to that window only.

The checker takes the password from the environment only, with no `--password` flag, so it never reaches the process
list or the shell history. It reads `NEO4J_URI` (default `bolt://localhost:7687`, the published port) and `NEO4J_USER`
(default `neo4j`).

### With `cypher-shell` inside the database container

Without Python, the query library is already mounted inside the database container. The shell and the binary are both
named by absolute path, so nothing here depends on what `PATH` happens to hold:

```bash
docker compose exec neo4j /bin/bash -c '/var/lib/neo4j/bin/cypher-shell -u neo4j -p "${NEO4J_AUTH#neo4j/}" -f /queries/01_counts.cypher'
```

In PowerShell, single quotes pass the whole bash command through untouched, so the expansion happens inside the
container. PowerShell 5.1 drops the inner double quotes when it hands an argument to `docker.exe`, so the password is
left unquoted there; that is safe for a password with no spaces or shell metacharacters, `WEQAYA26` has none, and a
password that has them needs Git Bash or WSL for this one command:

```powershell
docker compose exec neo4j /bin/bash -c '/var/lib/neo4j/bin/cypher-shell -u neo4j -p ${NEO4J_AUTH#neo4j/} -f /queries/01_counts.cypher'
```

The password stays off the command line in both forms: the container was started with `NEO4J_AUTH`, and the healthcheck
in the compose file reads it the same way.

Do not add `-l` to that `bash`. `bash -lc` starts a login shell, which sources `/etc/profile`. The image is built on
`debian:bullseye-slim`, and Debian's `/etc/profile` sets `PATH` to a fixed list and exports it, so `/var/lib/neo4j/bin`,
where the image puts `cypher-shell`, is gone by the time the command runs, and it fails with
`bash: line 1: cypher-shell: command not found`. The image sets that directory on `PATH` with an `ENV` line in its own
Dockerfile, which a non-login shell inherits and a login shell does not. The absolute path above is not affected
either way.

### What healthy looks like

- Neo4j Browser at <http://localhost:7474>, connect to `bolt://localhost:7687` with user `neo4j` and the password from
  `Code/.env`.
- `MATCH (n) RETURN count(n)` returns 44,497, through the browser or through
  `docker compose exec neo4j /bin/bash -c '/var/lib/neo4j/bin/cypher-shell -u neo4j -p "${NEO4J_AUTH#neo4j/}" "MATCH (n) RETURN count(n)"'`.
- `python3 scripts/kg_check.py --a warfarin --b ibuprofen` returns a row with its severity, effect, management and
  source, not `name_not_found`.
- `docker compose ps` shows the database healthy and the loader exited 0.

## Windows notes

### Line endings

The loader runs inside a Linux container, and bash rejects a script whose lines end in CRLF: it reads `set -u` as
`set -u\r` and stops at line 11 with `set: -: invalid option`, before any line of the script has run. Git for Windows
sets `core.autocrlf=true` by default, which rewrites text files to CRLF on checkout, so a Windows clone is the usual
way this happens. The same conversion reached `MANIFEST.counts`, where every expected value would have carried a
trailing CR and every comparison would have read `MISMATCH` on a correct load.

`.gitattributes` at the root of this repository states `eol=lf` for every text file, so a fresh clone on Windows has LF
already and needs no git configuration. If you cloned before that file existed, or your global git config still
rewrites the files, there are two ways out and the first one asks nothing of you:

- Do nothing. The loader entrypoint strips the CRs itself (step 3 of [Bring the stack up](#2-bring-the-stack-up)), so
  `docker compose up -d --force-recreate` loads from a CRLF checkout as it is.
- Or restore the working copy to LF and keep it there. This discards uncommitted changes, so commit anything you want
  to keep first:

```bash
git config core.autocrlf false
git rm --cached -r .
git reset --hard HEAD
```

To check a file instead of guessing, in Git Bash: `grep -c $'\r' Code/cypher/load-and-verify.sh` prints `0` for a
clean file and a line count for a converted one.

### Which commands differ in PowerShell

Every command in this README is given for bash and for PowerShell. Blocks that use only `git` and `docker compose` are
identical in both, so they are given once: `cd` accepts forward slashes, and `cp` is a built-in alias for `Copy-Item`.
Blocks that set an environment variable or call `python3` differ, and both forms are given. The PowerShell forms of the
virtual-environment setup, the `$env:` assignment and the `python <script>` commands were run on Windows 10/11 on
17 December 2026, by the project owner, against the loaded graph. The PowerShell form of the `docker compose exec` line
above has not been run as written.

## Shut down, restart, reset

```bash
docker compose stop        # stop both containers, keep the graph
docker compose down        # remove the containers, keep the kgdata volume and the graph in it
docker compose up -d       # start again; the loader runs again against the loaded volume
docker compose down -v     # remove the containers and the kgdata volume: the graph is gone
```

Running the loader again is safe: the load uses `MERGE` throughout, so a second pass produces the same graph, and the
counts are checked again. To re-run only the load, without touching the database container:

```bash
docker compose run --rm loader
```

`down -v` is the only command that gives you a graph built from scratch; the next `up -d` loads from the CSVs again.

## When it does not work

| What you see | What it means | Fix |
| --- | --- | --- |
| `NEO4J_PASSWORD is not set: copy .env.example to .env and set a password, or export NEO4J_PASSWORD`, and nothing starts | compose substitutes the variable before it starts anything, and it looks for `.env` beside the compose file | run from `Code/`, where `.env` sits, or pass `--env-file Code/.env` |
| `[loader] FAIL: no MANIFEST.counts at /MANIFEST.counts` | the loader is reading a path that is not mounted, which happens when the compose file is resolved from a different project directory | run from `Code/` and let the relative mounts resolve there |
| `[loader] FAIL: Neo4j never answered` | Bolt did not answer within 60 attempts of 3 seconds | `docker compose logs neo4j`; on a small or slow machine raise `mem_limit` and `NEO4J_server_memory_heap_max__size`, then `docker compose up -d` again |
| `MISMATCH nodes: expected 44497, got N`, or a load that stopped halfway | the volume holds a database from an earlier release, or a load that did not finish | `docker compose down -v` then `docker compose up -d` |
| `up` stops with a bind error naming 7474 or 7687 | another Neo4j, or a second copy of this stack, holds the port | stop the other one, or change only the host side of the mapping in `docker-compose.yml` (for example `"127.0.0.1:7475:7474"`) and open 7475 |
| `[loader] ... set: -: invalid option`, `$'\r': command not found`, `syntax error near unexpected token` | the script reached the container with CRLF line endings, so bash read `set -u` as `set -u\r` | the loader entrypoint strips the CRs, so this should not happen now; if it does, the checkout is older than `.gitattributes`: from the repository root run `git config core.autocrlf false`, `git rm --cached -r .`, `git reset --hard HEAD`, then `docker compose up -d --force-recreate` |
| `bash: line 1: cypher-shell: command not found` from a `docker compose exec` line | the shell inside the container was started as a login shell (`bash -lc`), which sources `/etc/profile`; Debian's profile resets and exports `PATH`, so `/var/lib/neo4j/bin` is no longer on it | use the command in [With `cypher-shell`](#with-cypher-shell-inside-the-database-container), which calls `/var/lib/neo4j/bin/cypher-shell` by absolute path. Dropping `-l` also works, but the absolute path does not depend on `PATH` at all |
| `docker compose` not found, or the file is rejected as having no `version` | Compose v1 | install Compose v2 and use `docker compose` |
| `NEO4J_PASSWORD is not set. Set it in the environment; it is not accepted as a flag.` from the checker | the variable is exported in a shell that does not have it | `export NEO4J_PASSWORD=...` in the shell that runs the command; `.env` is compose's file, not the shell's |
| `ModuleNotFoundError: No module named 'neo4j'` | the driver is not installed in the active interpreter | `pip install -r requirements.txt` in the active virtual environment |
| every name comes back `name_not_found` | the checker is talking to a database that has nothing in it, or to another server | check `MATCH (n) RETURN count(n)` against 44,497, and check `NEO4J_URI` |
| the database container restarts at start-up | the password is shorter than the 8 characters Neo4j requires at first start | `docker compose logs neo4j`, then set a longer `NEO4J_PASSWORD` in `.env` and `docker compose down -v` before starting again |

## What is in the repository

```
README.md                  this file
GITHUB_READY.md            what is verified and what is not, item by item
Code/
  cypher/                  the schema and load script, the load runner, docker-compose
  data/neo4j_import/       every CSV the loader reads
  queries/                 the query library, the end-user queries, and their tests
  scripts/                 kg_check.py, the checks, the manifest and document generators
  audit/                   load verification, idempotency proof, verification record
  MANIFEST.json/.counts    every shipped file with its hash, and every expected count
  README.md                the technical README for the code folder
  COVERAGE.md              what the coverage numbers mean
Documents/                 SRS, design document, verification report, query pack
  OPEN_ISSUES.md           the gaps that are still open, with figures
media/                     the three recordings used above
```

The full state table, with every figure counted from the files and the loaded graph, lives in
[`Code/README.md`](Code/README.md). It is written by `Code/scripts/make_docs.py`, so no number in it is typed by hand,
and `Code/COVERAGE.md` explains what each coverage value means. `Documents/README_AR.md` is an Arabic summary of the
project.

### The numbers behind the rows

| | |
| --- | --- |
| Source documents | 2,491, each with a tier, a URL and the section a row was read from |
| Claim rows | 10,106 (6,854 interaction rows and 3,252 condition rows) |
| Rows carrying the quoted sentence | 3,721 |
| Rows naming their document without the sentence | 6,385 |
| Absence records | 1,096, of which 475 mean "searched, nothing documented" |
| Class rules | 228, every one with a source: 4 Contraindicated, 75 Major, 138 Moderate, 11 Minor |
| Ingredient classifications | 912, each tied to the rule that derived it |
| Products | 25,061 rows, of which 15,116 carry an ingredient mapping |
| Ingredient names | 2,793 (2,788 substances, 5 placeholders) |

Every row stays in the graph whether or not it carries a quotable sentence, and no query hides a row.
`Code/COVERAGE.md` says how many rows carry the sentence they rest on, and what each coverage value means.

## How the graph is built

```
products.csv ─┐
ingredients.csv ─┤
interactions.csv ─┤      ┌──────────────┐      ┌───────────────┐
contraindications.csv ─┼────> │  load_kg      │ ───> │  Neo4j 2026   │ ───> kg_check.py
class_rules.csv ─┤      │  (one Cypher  │      │  property     │      queries/user/*.cypher
class_rule_requirements.csv ─┤      │   file, MERGE │      │  graph        │
ingredient_class.csv ─┤      │   throughout) │      └───────────────┘
sources.csv ─┘      └──────────────┘              ^
                                                   |
                                    MANIFEST.counts (every expected count)
```

- One Cypher file (`Code/cypher/neo4j_schema_and_load.cypher`) creates the schema, loads every file and then runs the
  validation queries, top to bottom. It is idempotent: every statement merges, so a second run leaves the same graph.
- Every expected count lives in `Code/MANIFEST.counts`, generated from the CSVs and from the last measured load, so a
  wrong load shows up as a number rather than as a surprise in a query.
- `Code/audit/` holds the load verification, the idempotency proof and the record of the last full check run.

## Adding a class rule

The cumulative lane is data, not code. To add a rule:

1. Add the row to `Code/data/neo4j_import/class_rules.csv`: `id`, `name`, `rule_type`, `severity`, `mechanism`,
   `clinical_effect`, `management`, `evidence_level`, `source_ids`. **`source_ids` is not optional**: a rule with no
   document is not loaded as a rule.
2. Add one row per required class to `Code/data/neo4j_import/class_rule_requirements.csv`: `rule_id`, `class_id`,
   `min_count`. `min_count` is how many members of that class the list must contain. `R18` is one class with
   `min_count = 3`.
3. Make sure the ingredients are classified in `Code/data/neo4j_import/ingredient_class.csv`: `ingredient`, `class_id`,
   `derived_from`, where `derived_from` names the rule or source the classification came from.
4. Reload. The validation queries at the end of the loader fail loudly if a class rule has no source, or if a
   requirement points at a class that does not exist.

A rule is reported only when **every** class it requires is present at or above its minimum, and the answer names the
member of the list that satisfied each class, so a reader can see why it fired.

## What has been run, and what has not

### Checks on 2026.11.0

A fresh native Neo4j Community 2026.11.0 store running Cypher 5 accepted every statement from the shipped load file. All seven manifest counts matched, the `product_search` index was ONLINE, the query library passed 12/12 and the CLI check passed 40/40. `docker compose config --quiet` passed. That establishes the new engine and configuration, not an end-to-end Docker Desktop run.

### Historical evidence from 4.4

The 4.4 stack was run once, end to end, on Windows 10/11 with Docker Desktop and Compose v2, from a checkout that carried
CRLF line endings. The database came up healthy, the loader printed `[loader] PASS: ...`, and all seven counts matched
`MANIFEST.counts`. On the same machine and day, the query library was run from the host against that loaded graph:
12 query files, 0 failed. That run is the evidence for three things this section used to list as assumed:

- `neo4j:4.4.28` carries `/bin/bash`, `cypher-shell` and `tr` on `PATH`, which the loader entrypoint and the healthcheck
  assume. All three come from the image, not from this repository. The loader runs `/bin/bash -c` and the healthcheck
  runs `/bin/sh -c`, neither of them a login shell, so the image's `PATH` reaches them and both worked in that run. A
  login shell does not keep that `PATH` ([With `cypher-shell`](#with-cypher-shell-inside-the-database-container) says
  why), so every command in this README that starts a shell inside the container names the binary by absolute path.
- The CRLF strip in the entrypoint runs inside the container and produces a script bash accepts. The checkout it ran
  from still had CRLF line endings, so the strip is the layer that made that load work.
- The compose file as committed resolves and starts: the `NEO4J_PASSWORD` interpolation, the relative mounts, the
  healthcheck condition and the loopback port bindings all worked on that machine.

The manual load below was run and measured earlier, on a native Neo4j 4.4.28 Community with Java 11.

### What has not been verified

The 2026.11.0 Docker Desktop run still needs to be confirmed. The details below describe the limits of the original 4.4 evidence.

- How long a full load takes on a given machine. The run above completed, but no duration was recorded, and the load
  is the same 44,497 nodes and 104,319 relationships built from the CSVs wherever it runs.
- That `docker compose run --rm loader` behaves exactly like the first load on an already loaded volume. The load's
  idempotency was proved against a native Neo4j 4.4.28, not through compose.
- That the fulltext index `product_search` is ONLINE when the loader prints PASS. The load creates it and the count
  checks do not query it, so a product search run immediately after a load can return fewer rows than the search
  counts in `Code/README.md` until the index finishes populating.
- That the `docker compose exec` command runs as written. The earlier `bash -lc` form was run on that Windows machine
  and failed with `cypher-shell: command not found`; the corrected form is read from the image's own Dockerfile (the
  tarball is extracted to `/var/lib/neo4j`, and an `ENV PATH` line puts `/var/lib/neo4j/bin` on it) and from the
  login-shell behaviour that failure showed, not from a run of that exact line.
- That this works on Linux, on macOS, or with another Compose version. One Windows machine with Docker Desktop has run
  it, and nothing else.

## Known gaps and limits

- **The graph is not complete.** 1,039 of 2,788 active ingredient names are `covered` (a member of at least one
  interaction row); 997 are `absence_only` (only the absence layer has a record); 752 are `not_covered` (no statement
  either way). `not_covered` is a gap, not a statement that the drug is safe. Nothing was invented to improve those
  numbers.
- **26 of the 74 pairs the specification names have no row** (OI-003 in `Documents/OPEN_ISSUES.md`). Two of the gaps
  behind that figure are named there: sildenafil with nitroglycerin (OI-001) and most lithium pairs (OI-002). This is
  a data gap, not a defect in the loader.
- **6,385 claim rows carry no quoted sentence.** They name the document, and they are returned, but the sentence was
  not readable when the row was built.
- **Docker has run once, on one Windows machine, not on the machine that wrote this README.** The build machine has no
  Docker, so the compose review here is static; the stack was then run by the project owner on 17 December 2026 and
  printed PASS with all seven counts matching `MANIFEST.counts`. The manual load path is still the one that was
  measured in detail.
- **The delivered SRS and design document have not been re-exported for this revision** (OI-006): they still
  describe the previous revision's row label. The code, the data and the READMEs do not depend on them.
- **The clean-room test is not done** (OI-007): nobody has yet copied only the shipped files into an empty folder and
  followed this README from the top.
- **Not validated clinically, by anyone.** No pharmacist or physician reviewed the output.

## Manual load without Docker

Use Neo4j 2026.11.0 Community with Java 21 for a native run on this branch. In `neo4j.conf`, set `db.query.default_language=CYPHER_5` and set `server.directories.import` to the absolute path to `Code/data/neo4j_import`. Start with a fresh store, not the 4.4 store.

Requirements: Python 3.10 or newer (`requirements.txt` pins the driver at `neo4j==6.4.1`, which needs 3.10), Neo4j 2026.11.0
(Community is enough), and the CSVs in this folder.

```bash
# 1. start Neo4j 2026.11.0 on 127.0.0.1:7474 and 127.0.0.1:7687, and set the password this archive expects
#    (Quick start above is the same load, with the database in a container)
export NEO4J_PASSWORD=WEQAYA26
export NEO4J_URI=bolt://127.0.0.1:7687

# 2. load the graph and verify every count against MANIFEST.counts
cd Code
KG_BASE="$PWD/cypher" KG_COUNTS="$PWD/MANIFEST.counts" \
CYPHER_SHELL="$(which cypher-shell)" bash cypher/load-and-verify.sh
# -> PASS: the graph loaded and every count matches what this archive's MANIFEST.counts states

# 3. ask it something
export NEO4J_PASSWORD=WEQAYA26
python3 scripts/kg_check.py --a warfarin --b ibuprofen
python3 scripts/kg_check.py --list lisinopril hydrochlorothiazide ibuprofen
python3 scripts/kg_check.py --current lisinopril hydrochlorothiazide --add ibuprofen
python3 scripts/kg_check.py --coverage warfarin
python3 scripts/kg_check.py --json --list ondansetron amiodarone sotalol
```

In PowerShell the same three steps, without `load-and-verify.sh`, which is a bash script:

```powershell
cd Code
$env:NEO4J_PASSWORD = "WEQAYA26"
$env:NEO4J_URI = "bolt://127.0.0.1:7687"

# step 2: the load file on its own, in one pass
cypher-shell -a $env:NEO4J_URI -u neo4j -p $env:NEO4J_PASSWORD -f cypher\neo4j_schema_and_load.cypher

# then the seven counts in MANIFEST.counts, one query each, for example
cypher-shell -a $env:NEO4J_URI -u neo4j -p $env:NEO4J_PASSWORD "MATCH (n) RETURN count(n)"

# step 3
python scripts/kg_check.py --a warfarin --b ibuprofen
python scripts/kg_check.py --list lisinopril hydrochlorothiazide ibuprofen
python scripts/kg_check.py --current lisinopril hydrochlorothiazide --add ibuprofen
python scripts/kg_check.py --coverage warfarin
python scripts/kg_check.py --json --list ondansetron amiodarone sotalol
```

`cypher-shell` comes with the native Neo4j install and has to be on `PATH`, which is the same requirement the bash
block meets with `which cypher-shell`.

The password is never accepted as a command line flag: it is read from `NEO4J_PASSWORD` only, so it does not end up
in shell history or in a process list. `Code/.env.example` carries the value the archive is tested with.

## Running the checks

`scripts/verify_release.py` runs 14 checks in one command: the data audit, the document drift gate, the inventories and
assertions, the near-duplicate and superseded-row checks, the static compose review, the secret scan, the query library
counts, the CLI and search tests, the search-safety tests, the library-query tests, the PDF page check and the
must-have coverage measurement.

```bash
cd Code
export NEO4J_PASSWORD=WEQAYA26
python3 scripts/verify_release.py            # 14 checks: data, documents, queries, CLI, secrets
python3 scripts/verify_stage.py --status     # what has been recorded in this run
python3 queries/tests/test_kg_check.py       # the end-user layer, one test per behaviour
python3 queries/tests/test_library_queries.py
```

In PowerShell, the `export` line becomes an assignment and `python3` becomes `python`; nothing else changes:

```powershell
cd Code
$env:NEO4J_PASSWORD = "WEQAYA26"
python scripts/verify_release.py            # 14 checks: data, documents, queries, CLI, secrets
python scripts/verify_stage.py --status     # what has been recorded in this run
python queries/tests/test_kg_check.py       # the end-user layer, one test per behaviour
python queries/tests/test_library_queries.py
```

Five of the fourteen checks read the running graph over Bolt (the query library counts, the CLI tests, the search-safety
tests, the library-query tests and the superseded-row fixture), so run this with the stack up and the driver installed.
The others read the files alone. None of the fourteen needs `cypher-shell`; only `--with-proof`, which replays the
loader twice, does. The compose run itself is recorded as NOT EXECUTED rather than as a pass, because the machine the
checks were recorded on has no Docker.

Every check is also runnable on its own, and each one writes the artifact it is named for.

## Authorship and licence

Built by Mohammed Salah as a university project. No licence file is included yet; treat the code as
all-rights-reserved until one is added.

The graph records what documents say. It does not say what to do. **Do not use it to decide whether a medicine is
safe for you or anyone else.**
