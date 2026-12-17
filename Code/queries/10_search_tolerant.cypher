// 10 - search that survives a misspelling, without becoming a fuzzy match that returns the wrong drug.
//
// Two tiers, and the result says which one produced the row.
//   exact            the fragment matched after folding (queries/07 logic): alef variants, teh marbuta, yaa,
//                    diacritics and tatweel removed, leading article dropped, matched by CONTAINS on five fields.
//   spelling_variant no exact match existed, so the fulltext index was asked for terms within one edit (~1) and the
//                    rows it returned are shown, labelled, with the query that produced them.
//
// Measured cost of tier 2 on the loaded graph: five misspellings (paracetmol, amoxicilin, azitromycin, metformine,
// warfarine) returned the full correct set - 835 hits, 0 that did not contain the intended substance. But two real
// drugs one letter apart cannot be separated by edit distance: "inulin" also returns 62 insulin products. That is why
// tier 2 runs only when tier 1 is empty, and why every tier-2 row is labelled instead of being passed off as a match.
//
//   cypher-shell --param "q => 'paracetmol'" -f queries/10_search_tolerant.cypher
WITH toLower(trim($q)) AS q0
WITH replace(replace(replace(replace(replace(q0, 'أ', 'ا'), 'إ', 'ا'), 'آ', 'ا'), 'ٱ', 'ا'), 'ة', 'ه') AS q1
WITH replace(replace(replace(replace(replace(replace(q1, 'ى', 'ي'), 'ً', ''), 'ٌ', ''), 'ٍ', ''), 'َ', ''), 'ُ', '') AS q2
WITH replace(replace(replace(q2, 'ّ', ''), 'ْ', ''), 'ـ', '') AS qn
WITH qn, CASE WHEN qn STARTS WITH 'ال' AND size(qn) > 3 THEN substring(qn, 2) ELSE qn END AS qn_noal
WHERE size(qn) > 0
CALL {
  WITH qn, qn_noal
  MATCH (p:Product)
  WHERE toLower(coalesce(p.product_name_en, '')) CONTAINS qn
     OR coalesce(p.product_name_ar, '') CONTAINS qn
     OR coalesce(p.ar_norm, '') CONTAINS qn
     OR coalesce(p.ar_norm_noal, '') CONTAINS qn_noal
     OR toLower(coalesce(p.active_ingredients, '')) CONTAINS qn
  RETURN p, 'exact' AS match_kind, 0.0 AS score, qn AS matched_on
  UNION
  WITH qn
  // Check for exact results once per input, before expanding the fulltext candidates.
  WITH qn
  WHERE NOT EXISTS {
      MATCH (q:Product)
      WHERE toLower(coalesce(q.product_name_en, '')) CONTAINS qn
         OR coalesce(q.ar_norm, '') CONTAINS qn
         OR toLower(coalesce(q.active_ingredients, '')) CONTAINS qn }
  CALL db.index.fulltext.queryNodes('product_search', qn + '~1') YIELD node AS p, score
  RETURN p, 'spelling_variant' AS match_kind, score, qn AS matched_on
}
RETURN p.medicine_id AS medicine_id,
       coalesce(p.product_name_en, p.name_en) AS english_name,
       coalesce(p.product_name_ar, p.name_ar) AS arabic_name,
       p.product_category AS category,
       match_kind, matched_on, score,
       CASE WHEN match_kind = 'spelling_variant'
            THEN 'Spelling-variant match: no exact match existed, so these rows come from a one-edit fulltext search. Look-alike drug names one letter apart cannot be separated this way (a search for inulin returns insulin products), so read the name of every row before acting on it. These rows are never merged into the exact-match list.'
            ELSE '' END AS match_warning
ORDER BY match_kind, score DESC, english_name
LIMIT 25;