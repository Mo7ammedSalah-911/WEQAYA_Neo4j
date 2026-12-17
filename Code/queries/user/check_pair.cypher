// F10/R442: check two ingredients and return one record.
//
// The answer is one row and it carries only: the two names as they were typed, the canonical names, the severity,
// what the cited document says happens, what it says to do, the source (name, URL and section) and the disclaimer.
// No count of other rows, no internal code, no tier, no debug field.
//
// Several rows can exist for one pair, because two labels can describe the same pair differently. One is chosen,
// in this order, and the order is applied to every pair the same way:
//   1. a row whose quoted sentence names both drugs, before a row that does not
//   2. the lowest source tier number (tier 1 is the regulator label)
//   3. a direct pair row before a class-level row
//   4. a row whose route scope covers the routes in play
//   5. the most recently accessed source
//   6. the higher severity
// A row whose own cited label says the opposite of the row (or does not address the pair, or names one drug only,
// or denies the class claim) is held back while any other row exists for the same pair. Those rows stay in the
// graph; they are simply not the row an answer should lead with.
//
// result_status is one of: found / none_recorded / name_not_found. none_recorded means no row in this graph: a gap
// in the data, never a statement that the pair is safe.
// :param a => 'warfarin'
// :param b => 'ibuprofen'
// :param routes => []
WITH toLower(trim($a)) AS qa, toLower(trim($b)) AS qb
OPTIONAL MATCH (ia0:ActiveIngredient) WHERE toLower(ia0.name) = qa
WITH qa, qb, collect(DISTINCT ia0) AS A0
OPTIONAL MATCH (ib0:ActiveIngredient) WHERE toLower(ib0.name) = qb
WITH qa, qb, A0, collect(DISTINCT ib0) AS B0
WITH qa, qb, [n IN A0 WHERE n IS NOT NULL] AS A1, [n IN B0 WHERE n IS NOT NULL] AS B1
OPTIONAL MATCH (a1:ActiveIngredient)-[:ALIAS_OF]-(ax:ActiveIngredient) WHERE a1 IN A1
WITH qa, qb, A1, B1, collect(DISTINCT ax) AS AX
OPTIONAL MATCH (b1:ActiveIngredient)-[:ALIAS_OF]-(bx:ActiveIngredient) WHERE b1 IN B1
WITH qa, qb, A1, B1, AX, collect(DISTINCT bx) AS BX
WITH qa, qb, A1 + [n IN AX WHERE n IS NOT NULL] AS A, B1 + [n IN BX WHERE n IS NOT NULL] AS B
// the edge is stored once per pair, in whichever direction the source row was written
OPTIONAL MATCH (ca:ActiveIngredient)-[rel:INTERACTS_WITH]-(cb:ActiveIngredient)
  WHERE ca IN A AND cb IN B
OPTIONAL MATCH (x:Interaction {id: rel.interaction_id})
WITH qa, qb, A, B, [r IN collect(DISTINCT x) WHERE r IS NOT NULL] AS rows
WITH qa, qb, A, B, rows,
     [r IN rows WHERE NOT coalesce(r.review_code, '') IN ['contradicted_by_label', 'label_does_not_address_pair', 'label_states_one_drug_only', 'class_denial']] AS clean
WITH qa, qb, A, B, CASE WHEN size(clean) > 0 THEN clean ELSE rows END AS pool
UNWIND (CASE WHEN size(pool) = 0 THEN [null] ELSE pool END) AS r
// the row names the source it quotes; when that id is blank the row still reaches a source through its own
// CITES_SOURCE edge, and an answer without a source would be worse than the row itself
OPTIONAL MATCH (s:Source) WHERE r IS NOT NULL AND s.id = r.quotation_source_id
OPTIONAL MATCH (r)-[:CITES_SOURCE]->(s2:Source)
WITH qa, qb, A, B, r, coalesce(s, s2) AS src
ORDER BY CASE WHEN r IS NULL THEN 1 ELSE 0 END,
         CASE WHEN r.review_code = 'quote_matched' THEN 0 ELSE 1 END,
         coalesce(r.tier_number, 99),
         CASE WHEN coalesce(r.match_type, '') = 'direct' THEN 0 ELSE 1 END,
         CASE WHEN r IS NULL OR size($routes) = 0 THEN 0
              WHEN r.route_scope = 'any' THEN 0
              WHEN r.route_scope = 'systemic' AND any(rt IN $routes WHERE rt IN ['oral', 'parenteral', 'rectal']) THEN 0
              WHEN any(rt IN $routes WHERE rt IN split(r.route_scope, '+')) THEN 0
              ELSE 1 END,
         coalesce(src.date_accessed, date('0001-01-01')) DESC,
         CASE r.severity WHEN 'Contraindicated' THEN 0 WHEN 'Major' THEN 1 WHEN 'Moderate' THEN 2 WHEN 'Minor' THEN 3 ELSE 4 END
LIMIT 1
RETURN trim($a) AS asked_a, trim($b) AS asked_b,
       CASE WHEN size(A) = 0 THEN null ELSE A[0].name END AS name_a,
       CASE WHEN size(B) = 0 THEN null ELSE B[0].name END AS name_b,
       CASE WHEN size(A) = 0 OR size(B) = 0 THEN 'name_not_found'
            WHEN r IS NULL THEN 'none_recorded'
            ELSE 'found' END AS result_status,
       [n IN [CASE WHEN size(A) = 0 THEN trim($a) END, CASE WHEN size(B) = 0 THEN trim($b) END] WHERE n IS NOT NULL] AS missing_names,
       r.severity AS severity,
       r.clinical_effect AS clinical_effect,
       r.management AS management,
       src.name AS source_name,
       src.url AS source_url,
       src.section_or_reference AS source_section,
       'Experimental research tool. Not clinically validated. Not medical advice. Do not use to decide whether a medicine is safe for you or anyone else.' AS disclaimer;
