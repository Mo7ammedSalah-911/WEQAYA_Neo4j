// F8/R443: products for a name fragment as typed, with the flags a reader needs before trusting an interaction count.
// This is the R442 behaviour unchanged: the fragment is folded the way the stored Arabic fields are folded and must
// appear in the English name, the Arabic name, the folded Arabic name, or the active-ingredient text - the same match
// rule as queries/07_search_bare_fragment.cypher, so the CLI and the documented query can never disagree.
// Two fallback tiers sit beside it and kg_check.py runs them only when this returns nothing, so an exact answer is
// never diluted:
//   product_check_phonetic.cypher  the consonant key of the query against the key words built for each product
//   product_check_fuzzy.cypher     terms within one edit, labelled, when nothing else matched
// total_matches is the number of rows found before the 50-row cap, so a capped answer never reads as the whole answer.
// :param fragment => 'conaz'
WITH toLower(trim($fragment)) AS raw
WHERE size(raw) > 0
WITH replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(raw,
       'أ','ا'),'إ','ا'),'آ','ا'),'ى','ي'),'ة','ه'),'ـ',''),'ً',''),'ٌ',''),'ٍ',''),'َ',''),'ُ','') AS q0
WITH replace(replace(q0, 'ِ',''), 'ّ','') AS q
WITH q, CASE WHEN q STARTS WITH 'ال' THEN substring(q, 2) ELSE q END AS qn
MATCH (p:Product)
WHERE toLower(coalesce(p.product_name_en, p.name_en, '')) CONTAINS q
   OR toLower(coalesce(p.product_name_ar, p.name_ar, '')) CONTAINS q
   OR coalesce(p.ar_norm, '') CONTAINS q
   OR coalesce(p.ar_norm_noal, '') CONTAINS qn
   OR toLower(coalesce(p.active_ingredients, '')) CONTAINS q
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
       'exact' AS match_tier,
       CASE WHEN p.actives_not_declared THEN 'not_declared' ELSE 'listed' END AS result_status,
       CASE WHEN p.actives_not_declared
            THEN 'The delivered file records the actives of this product as not declared in source, so there is nothing to check against. That is a gap, never a finding of no interactions.'
            WHEN p.ingredients_mapping_incomplete
            THEN 'Fewer ingredients are mapped than the delivered file lists, so any interaction count for this product is an underestimate.'
            ELSE '' END AS note
ORDER BY name;
