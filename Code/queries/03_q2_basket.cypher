// Q2a from the archive's query library: pairwise conflicts inside a list of drugs. Every row is returned.
:param basket => ['warfarin', 'aspirin', 'ibuprofen'];

// R221: every name in the basket resolves through ALIAS_OF, so a salt in the basket finds the base's rows.
MATCH (d0:ActiveIngredient) WHERE d0.name IN $basket
OPTIONAL MATCH (d0)-[:ALIAS_OF]->(u:ActiveIngredient)
OPTIONAL MATCH (v:ActiveIngredient)-[:ALIAS_OF]->(d0)
WITH [z IN collect(DISTINCT d0) + collect(DISTINCT u) + collect(DISTINCT v) WHERE z IS NOT NULL] AS fam
UNWIND fam AS a
MATCH (a)-[r:INTERACTS_WITH]->(b:ActiveIngredient)
WHERE b IN fam
MATCH (x:Interaction {id: r.interaction_id})
OPTIONAL MATCH (x)-[:CITES_SOURCE]->(s:Source)
RETURN a.name AS ingredient_a, b.name AS ingredient_b, x.severity AS severity,
       x.type AS type, x.clinical_effect AS effect, x.management AS management,
       collect(DISTINCT s.url) AS sources
ORDER BY CASE severity WHEN 'Contraindicated' THEN 0 WHEN 'Major' THEN 1 WHEN 'Moderate' THEN 2 ELSE 3 END;
