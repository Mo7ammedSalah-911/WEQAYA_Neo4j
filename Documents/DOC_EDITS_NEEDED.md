# Edits needed in the academic documents

These are corrections to the SRS, the design document and the query pack that the R440 build makes necessary.
They are listed here rather than applied, because those documents are the author's academic originals and this
build does not edit them. Each entry names the statement, why it is wrong, and the replacement wording.

## 1. "Every source is cited by at least one row"

Wrong as stated. On the R440 candidate, 43 of 2,485 sources have no CITES_SOURCE, CITES_SOURCE or ABSENCE_EVIDENCE
edge: they are recorded and reachable, but no current row cites them. Suggested wording: "Every source is recorded
with its URL, section and access date, and each row cites the sources it rests on; 43 sources are held for future
batches and are cited by no current row."

## 2. Condition nodes

The document says 4 Condition nodes are used by no row. The measured number is 3: Potassium Sodium Hydrogen
Citrate Hypersensitivity, Pulmonary Hypertension, and Restless Leg Syndrome or Movement Disorder. A node reachable
only through SUBSUMES counts as used, because a query resolving a canonical name reaches it.

## 3. Pair keys with more than one row

The document describes pairs that carry two rows, with digoxin|omeprazole as the example. No pair_key carries more
than one row in this build: digoxin|omeprazole has exactly one, IX-03536. Either remove the paragraph or restate it
as "each pair_key carries one row; a query that counts pairs should group by pair_key".

## 4. Alias edge count

The document states 355 alias edges. After the F4 decision (two climazole rows no longer aliased) and the F5
spelling aliases, the count is 356. The generated table in README.md is the number of record.

## 5. Relationship totals

Any total relationship count in the documents predates ABSENCE_FOR_PAIR (36 edges). The current count is in
README.md and audit/load_verification.json.

## 6. Withheld rows

If a document describes rows as absent from results, note that every query now returns every row, and that a
default-empty result is never
presented as "no interaction".

## 7. Trimester

The documents should say that a blank trimester is reported as `unspecified`, not as "all trimesters". The data
distinguishes a row whose label names no trimester from one whose label says all trimesters, and the queries now
return the distinction explicitly.
