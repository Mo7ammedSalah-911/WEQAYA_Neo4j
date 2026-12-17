// F8/R443: the phonetic tier - the consonant key of what was typed against the key words built for each product
// (scripts/search_keys.py, loaded as p.key_tokens). This is what lets a Latin typing reach an Arabic-only product
// (banadol -> بنادول, both BNDL) and what makes an Arabic name with the article reach the same rows as without it.
// kg_check.py runs this only when the exact tier found nothing.
// :param key => 'BNDL'   // scripts/search_keys.key_of(fragment)
WITH toUpper(trim(coalesce($key, ''))) AS k
WHERE size(k) >= 3
CALL db.index.fulltext.queryNodes('product_search', 'key_tokens:' + k) YIELD node AS p, score
WHERE score > 0
WITH DISTINCT p
WITH collect(p) AS found
WITH found, size(found) AS total_matches
UNWIND (CASE WHEN total_matches <= 50 THEN found ELSE found[0..50] END) AS p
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
       'phonetic' AS match_tier,
       CASE WHEN p.actives_not_declared THEN 'not_declared' ELSE 'listed' END AS result_status,
       CASE WHEN p.actives_not_declared
            THEN 'The delivered file records the actives of this product as not declared in source, so there is nothing to check against. That is a gap, never a finding of no interactions.'
            ELSE 'Phonetic match: no exact match existed, so these rows come from the consonant key of the name. The key ignores vowels and folds letters that sound alike in Arabic and Latin, so read every name before acting on it.' END AS note
ORDER BY name;
