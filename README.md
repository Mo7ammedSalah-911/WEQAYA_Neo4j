# WEQAYA: Egyptian drug interaction knowledge graph

![status](https://img.shields.io/badge/status-experimental%20research-orange)
![not%20validated](https://img.shields.io/badge/clinical%20validation-none-red)
![neo4j](https://img.shields.io/badge/Neo4j-4.4.28-008CC1)

A knowledge graph of drug interactions, contraindications and documented absences for Egyptian products, built from
regulator labels and public monographs. Every claim carries the source it cites and the sentence it rests on, and
every answer names that source instead of returning an empty list.

**This is not a medical device and it is not clinically validated.** It is a research artefact from a university
module. It must not be used to decide whether a medicine is safe for anyone. Where the data is silent, the tool says
so; silence is never a statement of safety.

## See it run

## See it run

The recordings that used to sit here were captured against the previous build and showed the label this revision
removes, so they were taken out rather than left to describe a product that no longer exists. To see the same thing
live, run the two commands under "The end-user layer" below against your own copy.

## What is in it

<!-- BEGIN GENERATED STATE TABLE: written by scripts/make_docs.py, do not edit by hand -->
| | |
|---|---|
| Product rows in the delivered file | 25,061 |
| Product rows flagged as medicines | 15,101 |
| Product rows not confirmed as medicine | 9,960 (9,924 flagged no, 36 unclear) |
| Products with an ingredient mapping | 15,116 |
| Product-ingredient rows | 53,033 |
| Ingredient names | 2,789 (2,784 substances, 5 placeholders) |
| Names the graph holds interaction or condition rows for | 1,639 |
| Interaction rows | 6,828 |
| Interaction members | 13,671 |
| Condition (contraindication and caution) rows | 3,252 |
| Condition nodes | 956 |
| Sources | 2,485 |
| Absence records | 1,096 |
| Absence records that mean "nothing documented" | 475 of 1,096 |
| Absence records naming an exact two-ingredient combination | 18 of 52 two-part names are two real ingredient nodes; 36 ABSENCE_FOR_PAIR edges in the graph |
| Ingredient rows with an ATC code | 1,557 (1,173 high, 353 medium, 31 low confidence); 1,232 uncoded |
| Pair keys carrying more than one row | 0 (0 with two rows, 0 with three) |
| Alias edges | 355 from 1,267 map rows |
| Active ingredient names (the coverage denominator) | 2,784 |
| Names with coverage_status covered | 1,034 of 2,784 |
| Names with coverage_status absence_only | 996 of 2,784 - absence records, no interaction row |
| Names with coverage_status not_covered | 754 of 2,784 - no statement either way, not a statement of safety |
| Nodes in the loaded graph | 44,461 |
| Relationships in the loaded graph | 104,210 |
<!-- END GENERATED STATE TABLE -->

Every row stays in the graph whether or not it carries a quotable sentence, and no query hides a row. `Code/COVERAGE.md`
says how many rows carry the sentence they rest on, and what each coverage value means.
they are kept and labelled rather than deleted or quietly counted as findings. `Code/COVERAGE.md` explains what each
number does and does not mean.

## Architecture

```
 regulator labels, public monographs, registers
            |
            v
  cleaning + claim extraction  (per-row source, quotation, evidence state)
            |
            v
  CSV inputs (Code/data/neo4j_import)  -->  Neo4j 4.4 Community
            |                                   |
            |                                   +-- Interaction / ConditionRow / Absence / ClassRule
            |                                   +-- Source, with URL, section and access date
            v
  loader (Code/cypher/neo4j_schema_and_load.cypher)  -->  19 validation queries (V1-V127)
            |
            v
  end-user layer: queries/user/*.cypher  +  scripts/kg_check.py (Bolt, read-only, typed)
```

## Quick start with Docker

```bash
cp Code/.env.example Code/.env      # the local password is already in it
cd Code && docker compose up -d     # starts Neo4j, waits for health, runs the load, prints the counts
docker compose logs loader          # the counts the load measured against MANIFEST.counts
```

The compose file requires `NEO4J_PASSWORD`: there is no default, and compose stops with a message if it is missing.
Ports are bound to 127.0.0.1 only.

## Manual load (native Neo4j)

```bash
export NEO4J_PASSWORD='WEQAYA26'
neo4j start
cp Code/data/neo4j_import/*.csv "$NEO4J_HOME/import/"
cypher-shell -u neo4j -p "$NEO4J_PASSWORD" -f Code/cypher/neo4j_schema_and_load.cypher
```

The load file declares its own `:param` block, so it runs top to bottom as it stands. It is idempotent: a second
run creates nothing and changes nothing (`Code/audit/idempotency_proof.json`).

## Configuration

| variable | used by | meaning |
|---|---|---|
| `NEO4J_PASSWORD` | compose, CLI, scripts | the database password; never stored in this archive |
| `NEO4J_URI` | CLI, tests | default `bolt://localhost:7687` |
| `NEO4J_USER` | CLI, tests | default `neo4j` |
| `CYPHER_SHELL` | validation scripts | path to `cypher-shell` when it is not on `PATH` |

## The end-user layer

`python3 Code/scripts/kg_check.py --a warfarin --b ibuprofen`

Every answer is one record with a `result_status`:

| outcome | meaning |
|---|---|
| `found` | a row exists for the pair, and the answer carries its severity, its effect, its management and its source |
| `none_recorded` | no row in this graph covers the pair: a gap in the dataset, never a statement of safety |
| `name_not_found` | a name is not in the graph, with up to three close names offered |

Other paths: `--basket` (every pair, plus a separate named-combination lane), `--coverage`, `--products` (ids or
names, resolved or refused when ambiguous), `--current ... --add ...` (a read-only comparison of two baskets),
`--product` (product flags). `Code/SECURITY.md` states the credential and read-only limits exactly.

## The query library

| query | question | output shape |
|---|---|---|
| Q1 | everything that conflicts with one ingredient | one row per conflicting ingredient, with severity, evidence state and sources |
| Q2a-c | a basket, pairwise, by class, and as named combinations | one row per finding, with its type |
| Q7a | ingredients restricted for a condition | one row per ingredient, conditions and levels collected |
| Q7c | every condition restriction for one product | one row per condition, with the trimester (`unspecified` when the label names none) |
| Q10 | what the graph records that a name does NOT have | one row per absence record with the source that establishes it |

`Code/queries/` holds the full library; each file states its parameters at the top.

## Evidence states and severity

## Severity

Severity is `Contraindicated`, `Major`, `Moderate` or `Minor`, defined by the label wording each row rests on, which
is kept in the row's own `severity_note`. When several rows describe the same pair, the answer returns one of them:
the row whose quoted sentence names both drugs first, then the lowest source tier, then a direct pair row over a
class-level one, then a row whose route scope covers the routes in play, then the most recently accessed source, then
the higher severity. `Code/README.md` states the order in full.

## Search

English names, product names in English and Arabic, and a spelling-tolerant tier. The tolerant tier is labelled
`spelling_variant` on every row it returns and carries a warning that look-alike names one letter apart cannot be
separated; it never merges into the exact-match list. An Arabic ingredient query returns an explicit message rather
than an empty list, because ingredient names here are English only: no source in this archive grounds an Arabic
ingredient name, so nothing was transliterated.

## Reading an absence record

An absence means a search was made and its result recorded, with the source. It never means "no interaction exists".
The 621 records that are register-coverage statuses (not indexed, not in the register, record without a leaflet) are
marked `is_documented_absence = false` so a reader cannot mistake a coverage gap for a clinical finding.

## Coverage and limitations

- Most ingredient names have no interaction row at all: a gap, not a reassurance. `Code/COVERAGE.md` counts them.
- Some names have only absence records.
- Ingredient names are English only.
- Non-medicine products often carry partial ingredient lists: `ingredients_mapping_incomplete` says so per product.
- There is no dose, age, renal or hepatic logic. Route is recorded and reported, not interpreted.
- A class rule is a statement about classes, not about two named drugs; it is a lead for a pharmacist.
- 15 named combinations exist; no four-drug combination exists in the data.

## Verification

```bash
NEO4J_PASSWORD=... python3 Code/scripts/verify_release.py
```

runs every shipped check and writes `Code/audit/VERIFICATION_RECORD.md`; add `--with-proof` to replay the loader twice
and refresh the idempotency proof. `Documents/VERIFICATION_REPORT.md` has one row per fix with its before and after,
and names every path that is untested, including the Docker run, which was not executed because Docker is not
installed on the build machine.

## Sources policy

Tier 1 (regulator labels and official product information) is preferred; Tier 2 monographs and reviews are used
where a label is silent; a Tier 5 source is flagged. Every row records the tier it rests on and the URL and access
date of the document it quotes.

## Open issues

See `Documents/OPEN_ISSUES.md` for the open data issues and `Code/REMAINING_WORK.md` for the clinical research
backlog. `Documents/CHANGELOG_R442.md` lists what changed in this revision and why.

## Folder map

```
Code/       the load, the queries, the CLI, the scripts, the data and the audit trail
Documents/  the SRS and design document, the verification report, open issues, the font licences
```

## ملخص بالعربية

مشروع بحثي لبناء قاعدة معرفة للتفاعلات الدوائية من ملصقات الأدوية المصرية والمصادر الرسمية، وليس أداة طبية ولا
مُتحقَّق منه سريرياً، ولا يجوز استخدامه لتقرير سلامة دواء لأي شخص. كل صف يحمل مصدره واقتباسه وحالة أدلته، وكل إجابة
تحمل حالة واضحة: مدعومة، أو غير مؤكدة (دليل محجوز)، أو لا يوجد سجل مطابق (وهذه فجوة في البيانات وليست أماناً)، أو
لا يمكن الفحص. معظم الصفوف في هذه النسخة أدلتها محجوزة، والأداة تعرضها كإشارات لا كأحكام. طريقة التشغيل موجودة في
الأعلى، وملف `Code/README.md` يشرح التفاصيل. ملخص عربي أطول، بنفس الأرقام وبنفس الحدود، في
`Documents/README_AR.md`.

## Credits

Helwan National University; the module supervisor, the team and the module details are recorded in the signed-off
SRS at `Documents/WEQAYA_07_Neo4j_Knowledge_Graph_SRS.docx`, which is the authoritative source for them and is not
reproduced here.

## Version

R442 candidate, 2026-12-17. The row-level evidence label is gone from the product: no query, answer, document or
manifest carries it, every row is returned, and the answer layer picks one row per pair by a stated order. Data fixes:
the salt map no longer points one spelling at two canonicals, caffeine is a member (not a food) on the two rows that
name it as the drug, and `in_interaction_graph` is computed from the graph instead of typed into the CSV. Full list in
`Documents/CHANGELOG_R442.md`.
