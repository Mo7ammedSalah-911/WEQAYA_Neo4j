// F2, R440: the Absence nodes no ingredient can reach.
// Why they exist: 62 records name composites (pseudoephedrine+fexofenadine, clindamycin+erythromycin) rather than a
// single active ingredient, so there is no ActiveIngredient node for the loader to attach ABSENCE_RECORD to. They are
// real records with a real source; they are simply unreachable by any query that starts from an ingredient. This
// query is how a reader finds them, instead of learning from a comment that they cannot be found.
// The count is printed by V126; this lists the rows.
MATCH (a:Absence)
WHERE NOT (a)<-[:ABSENCE_RECORD]-(:ActiveIngredient)
OPTIONAL MATCH (a)-[:ABSENCE_EVIDENCE]->(s:Source)
RETURN a.absence_id AS absence_id, a.ingredient AS composite_name, a.finding AS finding,
       a.is_documented_absence AS is_documented_absence, s.id AS source_id, s.url AS source_url
ORDER BY absence_id;
