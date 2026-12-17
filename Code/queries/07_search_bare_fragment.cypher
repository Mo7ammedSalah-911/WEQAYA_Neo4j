// 07 - search a bare fragment, no wildcard, English or Arabic.
//
// Why this exists: the full-text index (product_search) is Lucene term-based, so `paracet` matches nothing and only
// `paracet*` does. A reader should not have to know that. At 25,061 products a CONTAINS scan over the three normalised
// text fields is instant, so this query does the fragment match directly and does not depend on the index at all.
//
// Run in cypher-shell:
//   :param q => 'paracet'
//   :source queries/07_search_bare_fragment.cypher
// or one shot:
//   cypher-shell -a bolt://localhost:7687 -u neo4j -p <password> --param "q => 'paracet'" -f queries/07_search_bare_fragment.cypher
//
// The fragment is folded the same way ar_norm is folded, so a query typed with alef variants, teh marbuta or the
// leading article still matches the stored normalised name.

WITH toLower(trim($q)) AS raw
WITH replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(raw,
       'أ','ا'),'إ','ا'),'آ','ا'),'ى','ي'),'ة','ه'),'ـ',''),'ً',''),'ٌ',''),'ٍ',''),'َ',''),'ُ','') AS q0
WITH replace(replace(q0, 'ِ',''), 'ّ','') AS q
WITH q, CASE WHEN q STARTS WITH 'ال' THEN substring(q, 2) ELSE q END AS qn
MATCH (p:Product)
WHERE toLower(p.product_name_en) CONTAINS q
   OR toLower(p.product_name_ar) CONTAINS q
   OR p.ar_norm CONTAINS q
   OR p.ar_norm_noal CONTAINS qn
   OR toLower(p.active_ingredients) CONTAINS q
RETURN p.medicine_id AS medicine_id,
       p.product_name_en AS name_en,
       p.product_name_ar AS name_ar,
       p.product_category AS category,
       p.is_medicine AS is_medicine
ORDER BY name_en
LIMIT 50;
