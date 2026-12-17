// F8/R443: the last-resort tier for a product fragment - terms within one edit of what was typed.
// kg_check.py runs this only when product_check.cypher returned nothing, so an exact or phonetic answer is never
// diluted by look-alikes. Two real drugs one letter apart cannot be separated by edit distance (inulin/insulin), so
// every row is labelled and the CLI prints the warning with it.
// :param fragment => 'conaz'
WITH toLower(trim($fragment)) AS frag
WHERE size(frag) >= 4
CALL db.index.fulltext.queryNodes('product_search', frag + '~1') YIELD node AS p, score
WHERE score > 0
WITH DISTINCT p, score
WITH collect({p: p, s: score}) AS found
WITH found, size(found) AS total_matches
UNWIND (CASE WHEN total_matches <= 50 THEN found ELSE found[0..50] END) AS row
WITH row.p AS p, total_matches
RETURN p.medicine_id AS medicine_id,
       coalesce(p.product_name_en, p.name_en) AS name,
       p.is_medicine AS is_medicine,
       p.availability_flag AS availability_flag,
       p.ingredients_count AS listed_ingredients,
       p.ingredients_mapped AS mapped_ingredients,
       p.ingredients_mapped_ratio AS mapped_ratio,
       p.ingredients_mapping_incomplete AS mapping_incomplete,
       p.recorded_interactions AS recorded_interactions,
       total_matches,
       'spelling_variant' AS match_tier,
       CASE WHEN p.actives_not_declared THEN 'not_declared' ELSE 'listed' END AS result_status,
       CASE WHEN p.actives_not_declared
            THEN 'The delivered file records the actives of this product as not declared in source, so there is nothing to check against. That is a gap, never a finding of no interactions.'
            ELSE 'Spelling-variant match: no exact or phonetic match existed, so these rows come from a one-edit full-text search. Read every name before acting on it.' END AS note
ORDER BY name;
