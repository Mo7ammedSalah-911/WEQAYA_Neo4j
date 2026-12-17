// Q1 from the archive's query library. Change the parameter to ask about another ingredient.
:param drug => 'warfarin';

// Every row that names this ingredient is returned: nothing is filtered out of this library.
// Resolves through ALIAS_OF in both directions, so a query on a salt returns the canonical's rows and a query
// on the canonical returns the rows of its mineral salts too.
MATCH (d0:ActiveIngredient {name: $drug})
OPTIONAL MATCH (d0)-[:ALIAS_OF]->(up:ActiveIngredient)
OPTIONAL MATCH (dn:ActiveIngredient)-[:ALIAS_OF]->(d0)
WITH collect(DISTINCT d0) + collect(DISTINCT up) + collect(DISTINCT dn) AS fam
UNWIND fam AS d
MATCH (d)<-[:INVOLVES]-(x:Interaction)-[:INVOLVES]->(o:ActiveIngredient)
WHERE NOT o IN fam
OPTIONAL MATCH (x)-[:CITES_SOURCE]->(s:Source)
OPTIONAL MATCH (x)-[e:ESCALATES_IN]->(c:Condition)
RETURN DISTINCT o.name AS other_ingredient, x.id AS interaction_id, x.severity AS severity,
       x.type AS type, x.mechanism AS mechanism, x.clinical_effect AS effect,
       x.management AS management, x.evidence_level AS evidence_level, x.route_scope AS route_scope,
       x.pair_key AS pair_key,
       collect(DISTINCT c.name + ' -> ' + e.severity) AS escalations,
       collect(DISTINCT s.url) AS sources
ORDER BY CASE severity WHEN 'Contraindicated' THEN 0 WHEN 'Major' THEN 1 WHEN 'Moderate' THEN 2 ELSE 3 END,
         other_ingredient;
