# WEQAYA: a drug interaction knowledge graph for Egyptian products

![status](https://img.shields.io/badge/status-experimental%20research-orange)
![not%20validated](https://img.shields.io/badge/clinical%20validation-none-red)
![neo4j](https://img.shields.io/badge/Neo4j-4.4.28-008CC1)

WEQAYA answers one question from a graph of Egyptian medicine labels, summaries of product characteristics and public
monographs: **what does the record say about these medicines together?**

It answers in three lanes, because three different things can be true of one list of medicines:

| Lane | What it reads | Answers the question |
| --- | --- | --- |
| Conflicting pairs | `INTERACTS_WITH` rows between the ingredients of the list | does this pair have a documented interaction? |
| Named combinations | interaction rows that name three or more ingredients, all of them present | does a document state something about this exact set? |
| Cumulative class rules | `Code/data/neo4j_import/class_rules.csv`: 228 rules, each with its required drug classes, a minimum count and its own source | do these medicines add up to a risk that no single pair shows? |

The third lane is the one that matters for a real prescription. Two QT-prolonging drugs can be documented as
acceptable together, while three of them are a risk no pair will ever reveal. The archive holds that knowledge in
`Code/data/neo4j_import/class_rules.csv` (for example `R18: Multiple QT-prolonging agents (class-based, any 3)`), and the evaluation reads it.

> ## Read this before you read any answer
>
> **`none_recorded` means the data has no row for this. It does not mean the medicines are safe.**
>
> The graph is a record of what the cited documents say. Where a document was never read, or a row was never built,
> the honest answer is that nothing is recorded. A blank result here is a gap in the dataset, never a clearance.
>
> This is not a medical device. It is not clinically validated. It is a university research artefact and it must not
> be used to decide whether a medicine is safe for anyone.

## See it run

These are real recordings of the commands below, run against the loaded graph. Nothing in them is drawn by hand: the
frames are the terminal output of the shipped code.

| | |
| --- | --- |
| ![a list evaluated and a cumulative rule appears](media/gif-01-list.gif) | A list of three is evaluated. The pair lane finds two rows, the named-combination lane finds none, and the cumulative lane returns `R08 Triple whammy` with all three classes satisfied and its sources. |
| ![a new medicine is added and marked NEW](media/gif-02-candidate.gif) | A fourth medicine is proposed. The rules that appear only because of it are marked `NEW`. |
| ![the graph and its coverage](media/gif-03-graph.gif) | The shape of the loaded graph and how much of the ingredient vocabulary it covers. |

## What an answer looks like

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

Note what happened: each pair is a moderate, well-documented interaction, and the list as a whole is a named renal
risk that none of those pairs states. That is the difference between checking pairs and evaluating a list.

Every answer carries the same fields: the names as typed and as resolved, the severity, the effect, the management,
the source with its section, and one line saying what the tool is.

### The three outcomes

| Outcome | Meaning |
| --- | --- |
| `found` | a row exists and is returned with its source |
| `none_recorded` | no row in the graph covers this. A gap in the dataset, **never a statement of safety** |
| `name_not_found` | a name is not in the graph. Up to three close names are offered as suggestions, never as a match |

There are no other states. A row that carries no quoted sentence is still returned, and the answer names the document
it came from so a reader can open it.

## Quick start

Requirements: Python 3.8 or newer, Neo4j 4.4 (Community is enough), and the CSVs in this folder.

```bash
# 1. start Neo4j 4.4 and set the password this archive expects
#    (docker compose up also works; see Code/docker-compose.yml)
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

The password is never accepted as a command line flag: it is read from `NEO4J_PASSWORD` only, so it does not end up
in shell history or in a process list. `Code/.env.example` carries the value the archive is tested with.

## What is in it

The full state table, with every figure counted from the files and the loaded graph, lives in
[`Code/README.md`](Code/README.md). It is written by `Code/scripts/make_docs.py`, so no number in it is typed by hand,
and `Code/COVERAGE.md` explains what each coverage value means.

Every row stays in the graph whether or not it carries a quotable sentence, and no query hides a row. `Code/COVERAGE.md`
says how many rows carry the sentence they rest on, and what each coverage value means.

## How the graph is built

```
products.csv ─┐
ingredients.csv ─┤
interactions.csv ─┤      ┌──────────────┐      ┌───────────────┐
contraindications.csv ─┼────> │  load_kg      │ ───> │  Neo4j 4.4    │ ───> kg_check.py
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

### The data behind the rows

| | |
| --- | --- |
| Source documents | 2,485, each with a tier, a URL and the section a row was read from |
| Claim rows | 10,080 (6,828 interaction rows and 3,252 condition rows) |
| Rows carrying the quoted sentence | 3,693 |
| Rows naming their document without the sentence | 6,387 |
| Documented absences | 1,096 searches recorded with their result |
| Class rules | 228, every one with a source: 4 Contraindicated, 75 Major, 138 Moderate, 11 Minor |
| Ingredient classifications | 912, each tied to the rule that derived it |

## Adding a class rule

The cumulative lane is data, not code. To add a rule:

1. Add the row to `Code/data/neo4j_import/class_rules.csv`: `id`, `name`, `rule_type`, `severity`, `mechanism`,
   `clinical_effect`, `management`, `evidence_level`, `source_ids`. **`source_ids` is not optional**: a rule with no
   document is not loaded as a rule.
2. Add one row per required class to `Code/data/neo4j_import/class_rule_requirements.csv`: `rule_id`, `class_id`, `min_count`. `min_count`
   is how many members of that class the list must contain. `R18` is one class with `min_count = 3`.
3. Make sure the ingredients are classified in `Code/data/neo4j_import/ingredient_class.csv`: `ingredient`, `class_id`, `derived_from`, where
   `derived_from` names the rule or source the classification came from.
4. Reload. The validation queries at the end of the loader fail loudly if a class rule has no source, or if a
   requirement points at a class that does not exist.

A rule is reported only when **every** class it requires is present at or above its minimum, and the answer names the
member of the list that satisfied each class, so a reader can see why it fired.

## Limits, stated plainly

- **The graph is not complete.** 1,034 of 2,784 ingredient names have a covered interaction or condition record; 996
  have only absence records; 754 have nothing either way. Nothing was invented to improve that number.
- **Two documented gaps stay open**, with their real figures, in `Code/OPEN_ISSUES.md`: sildenafil with nitroglycerin
  (OI-001) and lithium (OI-002). Together they account for 48 of the 74 pairs the specification names.
- **6,387 claim rows carry no quoted sentence.** They name the document, and they are returned, but the sentence was
  not readable when the row was built.
- **Docker was not executed** on the build machine; only the static compose review exists. The manual load path in
  this README is the one that was run and measured.
- **Not validated clinically, by anyone.** No pharmacist or physician reviewed the output.

## Repository layout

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
  OPEN_ISSUES.md           the gaps that are still open, with figures
Documents/                 SRS, design document, verification report, query pack
media/                     the three recordings used above
```

## Running the checks

```bash
cd Code
export NEO4J_PASSWORD=WEQAYA26
python3 scripts/verify_release.py            # 13 checks: data, documents, queries, CLI, secrets
python3 scripts/verify_stage.py --status     # what has been recorded in this run
python3 queries/tests/test_kg_check.py       # the end-user layer, one test per behaviour
python3 queries/tests/test_library_queries.py
```

## Authorship and licence

Built by Mohammed Salah as a university project. No licence file is included yet; treat the code as
all-rights-reserved until one is added.

The graph records what documents say. It does not say what to do. **Do not use it to decide whether a medicine is
safe for you or anyone else.**
