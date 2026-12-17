# Open issues

Open means: it is in this build and it is not finished. Every item says what it is, what it costs a reader, and what
would close it.

## OI-001: `sildenafil + nitroglycerin` has no row in this graph

The specification names this pair. The graph holds `sildenafil + isosorbide dinitrate` and
`tadalafil + isosorbide dinitrate`, and no row for the nitrate that is actually sold as nitroglycerin. A reader who
asks for the pair gets `none_recorded`, which is correct for this dataset and is exactly the answer that must not be
mistaken for safety.

What would close it: a row from a label that states the pair, with its quotation and section, added like any other
row.

## OI-002: most lithium pairs have no row

`lithium` is in the graph as `lithium carbonate`, and the graph holds no row for it with ibuprofen,
hydrochlorothiazide, ramipril or indomethacin. Four of the 74 must-have pairs are in that family.

What would close it: rows for those pairs, from the labels that state them.

## OI-003: 26 of the 74 must-have pairs have no row

`Code/scripts/must_have_pairs.csv` is the list the specification names; `Code/audit/MUST_HAVE_COVERAGE.md` shows which
pairs have a row and which do not. This is a data gap, not a defect in the loader: nothing was invented to fill it.

## OI-004: 6,385 claim rows do not carry the sentence they rest on

Those rows stay in the graph, are returned by every query, and are described in `Code/COVERAGE.md`. A reader who needs
the sentence has to open the cited document. Closing it means reading those rows against their documents, one at a
time, and recording the sentence where it exists.

The figure in the heading is the current one, from `Code/COVERAGE.md`. `Code/audit/GAP_FILL_STATE.md` and
`Documents/VERIFICATION_REPORT.md` still carry the earlier 6,387 of 10,080 because they record the pass and the run
that measured it; they are left as records, not rewritten.

## OI-005: the container path has been executed once, on Windows only

The compose stack was run on 17 December 2026 by the project owner, on Windows 10/11 with Docker Desktop and Compose v2,
from a checkout that carried CRLF line endings. The database came up healthy, the loader printed PASS and all seven
counts matched `MANIFEST.counts`. That run also found and fixed a Windows line-ending fault, described in the README
under "Windows: line endings".

What is still open: no run on Linux or macOS, and no run by anyone other than the project owner. The build machine has
no Docker, so `Code/audit/F9_COMPOSE_REVIEW.md` and the NOT EXECUTED row in `Code/audit/VERIFICATION_RECORD.md` stay as
static records of the earlier revision. The loader also ran natively on Neo4j 4.4.28 with Java 11, which is the path
under "Manual load". The delivery password is eight characters, the minimum Neo4j 4.4.28 accepts at first start, so no
server setting is needed for it and none is shipped.

## OI-006: the module documents have not been re-exported for this revision

`WEQAYA_07_Neo4j_Knowledge_Graph_SRS` and `..._Module_Design` (`.docx` and `.pdf`) still describe the previous
revision's row label. `Documents/DOC_EDITS_NEEDED.md` lists the edits. The code, the data and the README files in
this archive do not depend on them.

## OI-007: the clean-room test is not done

A reader who copies only the shipped files and follows the README has not been simulated in this revision. It is the
step before a push, and `GITHUB_READY.md` carries it as open.
