# Gap-fill state

Working file for the data-gap pass. Every number below is written by a run, not by hand.

## Scope

| | |
|---|---|
| Must-have pairs named by the specification | 74 |
| Pairs with no row in the graph | 26 (48 counting each category entry) |
| Claim rows that carry no quoted sentence | 6,387 of 10,080 |

## Method

1. A pair gets a row only when a trusted document states it in words that can be quoted verbatim, with the URL and
   the access date recorded on the row. A pair with no such sentence stays without a row, and the reason is written
   in `Documents/OPEN_ISSUES.md`.
2. A row without a sentence keeps it only if the sentence can be found in the document the row already cites. The
   search is textual and the match is checked against the fetched text; a sentence that is not in the document is
   never attached.
3. Nothing is classified, graded or invented by the pass.

## Stage log

| stage | what | state |
|---|---|---|
| 1 | enumerate the 26 missing pairs | done, list below |
| 2 | fetch a trusted document per pair and search it for a quotable sentence | not started |
| 2a | first real batch: two rows found their sentence in a fetched DailyMed label | done, see below |
| 3 | sentence search, scoped by the 14:00 decision to Major interactions only | in progress, numbers below |
| 4 | regenerate tables, documents, PDFs, manifest, one push | not started |

## The 26 pairs, by category

nitrate_pde5: sildenafil + nitroglycerin; sildenafil + isosorbide mononitrate; tadalafil + nitroglycerin;
vardenafil + nitroglycerin.
anticoagulant: warfarin + levofloxacin.
serotonergic: amitriptyline + tranylcypromine.
qt_prolongation: ondansetron + amiodarone; domperidone + clarithromycin; hydroxychloroquine + azithromycin;
methadone + ondansetron.
methotrexate: methotrexate + trimethoprim; methotrexate + sulfamethoxazole; methotrexate + ibuprofen;
methotrexate + aspirin; methotrexate + ketoprofen.
potassium: valsartan + spironolactone; ramipril + trimethoprim; losartan + potassium chloride.
lithium: lithium + ibuprofen; lithium + hydrochlorothiazide; lithium + ramipril; lithium + indomethacin.
maoi: tranylcypromine + pethidine.
digoxin: digoxin + furosemide.
nsaid_ace: ketorolac + ibuprofen; ketorolac + methotrexate.

## Batch 1 (14:00 EET)

Two rows citing the DailyMed lisinopril label (S007) found the sentence they rest on. Each quote was verified as a
literal substring of the fetched text before it was written.

| row | pair | section in the document | quote |
|---|---|---|---|
| IX-00226 | indomethacin + lisinopril | 12.2 Pharmacodynamics | In a study in 36 patients with mild to moderate hypertension where the antihypertensive effects of lisinopril alone were compared to lisinopril given concomitantly with indomethacin |
| IX-06375 | lisinopril + sacubitril | 4 CONTRAINDICATIONS | Do not administer Lisinopril tablet USP within 36 hours of switching to or from sacubitril/valsartan, a neprilysin inhibitor |

Ten candidates were reviewed by eye before these two were accepted. Eight were rejected: seven because the sentence
mentions both names without stating anything about the pair (a monitoring instruction, a trial description, a
therapeutic instruction to add a diuretic), and one because the sentence says "these agents" and names nothing.

Rows carrying a quoted sentence: 3,693 -> 3,695 of 10,080. Publishable set: `publishable_interactions.csv` created,
128 rows on the same rule as `publishable_contraindications.csv` (quote_matched only).

## Scope change (14:00 EET)

The pass is limited to interactions whose severity is Major and which carry no quotation, plus the 26 missing pairs.
The figures below are read from the tables.

| | |
|---|---|
| Interaction rows | 6,828 |
| Major | 1,081 |
| Major with a quoted sentence | 51 |
| Major without one | 1,030 |
| Distinct sources behind those 1,030 rows | 326 |
| Sources that cover all 1,030 rows | the top 25 by row count |
