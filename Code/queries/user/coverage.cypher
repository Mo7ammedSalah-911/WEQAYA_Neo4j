// F10(a)/R442: what this graph records about one or more names.
// coverage_status: covered (an interaction row names it), absence_only (only the absence layer has a record),
// not_covered (neither), unknown (the name is not in the graph at all). Every one of them is a statement about this
// dataset, never about the medicine.
// :param names => ['caffeine','metformin','sildenafil']
UNWIND $names AS asked
OPTIONAL MATCH (i:ActiveIngredient) WHERE toLower(i.name) = toLower(trim(asked))
RETURN trim(asked) AS name,
       CASE WHEN i IS NULL THEN 'unknown' ELSE i.coverage_status END AS coverage_status,
       coalesce(i.coverage_rows, 0) AS interaction_rows,
       coalesce(i.absence_records, 0) AS absence_records,
       'not_covered and absence_only are gaps in this dataset, never a statement that a drug is safe' AS note;
