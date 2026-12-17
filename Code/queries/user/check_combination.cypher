// F10/R442: the named-combination lane. A combination record applies only when EVERY one of its distinct members is
// present in the basket. Pairs are not combined into a triple, nothing is inferred, and no fuzzy matching is used.
//
// Why it is a separate lane: a three-drug record can exist while every pair inside it has no row, so a pair-by-pair
// check can be silent about a combination that a label actually states. The reverse is also true, so the two lanes
// are reported side by side and neither is derived from the other.
//
// combination_status:
//   matched        one or more named combinations are fully present (see combinations)
//   none_recorded  no named combination in this graph is fully present in the basket. That is NOT a safety verdict
//                  and NOT a documented absence: no combination record covers this set.
// :param names => ['darunavir','ritonavir','atorvastatin']
// :param routes => []
WITH [n IN $names | toLower(trim(n))] AS asked
MATCH (i:ActiveIngredient) WHERE toLower(i.name) IN asked
// only identity-equivalent aliases may stand in for a named member: a spelling variant marked review=ok. A salt or
// a related substance is a different molecule, so it must not silently satisfy a member of a named combination.
OPTIONAL MATCH (i)-[al:ALIAS_OF]-(x:ActiveIngredient)
WHERE al.kind = 'spelling' AND al.review = 'ok'
WITH asked, collect(DISTINCT i) + collect(DISTINCT x) AS fam0
WITH asked, [n IN fam0 WHERE n IS NOT NULL] AS fam
MATCH (k:Interaction) WHERE k.arity >= 3
MATCH (k)-[:INVOLVES]->(m)
WITH asked, fam, k, collect(DISTINCT m) AS members
WHERE size([m IN members WHERE m:ActiveIngredient]) = size(members)
  AND all(m IN members WHERE m IN fam)
OPTIONAL MATCH (k)-[:CITES_SOURCE]->(s:Source)
WITH k, members, collect(DISTINCT s.url) AS source_urls, collect(DISTINCT s.name) AS source_names,
     collect(DISTINCT s.section_or_reference) AS source_sections
WITH collect({
        interaction_id: k.id,
        members: [m IN members | m.name],
        severity: k.severity,
        clinical_effect: k.clinical_effect,
        management: k.management,
        route_scope: k.route_scope,
        route_applicability: CASE WHEN k.route_scope = 'any' THEN 'applicable'
                                  WHEN size($routes) = 0 THEN 'unknown'
                                  WHEN k.route_scope = 'systemic'
                                       AND any(r IN $routes WHERE r IN ['oral','parenteral','rectal']) THEN 'applicable'
                                  WHEN any(r IN $routes WHERE r IN split(k.route_scope, '+')) THEN 'applicable'
                                  ELSE 'inapplicable' END,
        source_names: source_names,
        source_urls: source_urls,
        source_sections: source_sections
     }) AS combinations
RETURN size(combinations) AS matched_count,
       CASE WHEN size(combinations) = 0 THEN 'none_recorded' ELSE 'matched' END AS combination_status,
       combinations,
       'A named combination applies only when all of its distinct members are present. A matched combination is its own record, not a conclusion drawn from pairs. No combination recorded here is a gap in this dataset, never a statement that the set is safe.' AS note;
