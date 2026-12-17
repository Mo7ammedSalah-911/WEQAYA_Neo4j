// check_list_classes: the cumulative lane of a whole-list evaluation.
//
// A class rule is a statement the archive holds about a combination of drug classes, not about one pair: the triple
// whammy (ACE inhibitor or ARB + diuretic + NSAID), the CNS depressant triple, three QT-prolonging agents, three
// serotonergic agents, and the rest of the 228 rules in class_rules.csv. Each rule carries its own source and its
// own required classes with a minimum count, so nothing here is inferred: a rule is reported only when every one of
// its required classes is present in the list at or above that minimum.
//
// class_status:
//   found          one or more class rules are satisfied by this list (see rules)
//   none_recorded  no class rule in this graph is satisfied. That is a gap in this dataset, never a statement that
//                  the list is safe.
//
// :param names => ['lisinopril','hydrochlorothiazide','ibuprofen']
WITH [n IN $names | toLower(trim(n))] AS asked
MATCH (i:ActiveIngredient) WHERE toLower(i.name) IN asked
// a salt reaches the class its base belongs to, and a base reaches the classes of its salts, so a list written with
// trade-level ingredient names is not silently short of a class.
OPTIONAL MATCH (i)-[:ALIAS_OF]-(x:ActiveIngredient)
WITH collect(DISTINCT i) + collect(DISTINCT x) AS raw
WITH [z IN raw WHERE z IS NOT NULL] AS fam
MATCH (k:ClassRule)-[q:REQUIRES_CLASS]->(c:DrugClass)
OPTIONAL MATCH (m:ActiveIngredient)-[:MEMBER_OF]->(c) WHERE m IN fam
WITH k, q, c, collect(DISTINCT m.name) AS hits
WITH k, collect({class: c.name, needed: toInteger(q.min_count), members: hits}) AS reqs
WHERE all(r IN reqs WHERE size(r.members) >= r.needed)
OPTIONAL MATCH (k)-[:CITES_SOURCE]->(s:Source)
WITH k, reqs, collect(DISTINCT {name: s.name, url: s.url, section: s.section_or_reference}) AS sources
RETURN collect({
         rule_id: k.id,
         name: k.name,
         severity: k.severity,
         mechanism: k.mechanism,
         effect: k.clinical_effect,
         management: k.management,
         evidence_level: k.evidence_level,
         required: reqs,
         sources: sources
       }) AS rules,
       size(collect(k)) AS rule_count,
       CASE WHEN size(collect(k)) = 0 THEN 'none_recorded' ELSE 'found' END AS class_status,
       'A class rule is reported only when every class it requires is present in the list at or above its minimum. No rule recorded here is a gap in this dataset, never a statement that the list is safe.' AS note;
