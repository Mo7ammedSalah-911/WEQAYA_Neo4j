// 09 - an ingredient looked up by its Arabic name, and the products that carry it.
// The ingredient side uses the same two normalised fields the products use (ar_norm, ar_norm_noal), so a query typed
// with alef variants, teh marbuta or the leading article matches without a second mechanism. In R439 every
// ingredient's name_ar is null, because no source in this archive grounds one - this query returns 0 rows until a
// grounded mapping is loaded, and that is the honest state, not a defect in the query.
//
//   cypher-shell --param "q => 'باراسيتامول'" -f queries/09_ingredient_arabic.cypher
WITH toLower(trim($q)) AS q0
WITH replace(replace(replace(replace(replace(q0, 'أ', 'ا'), 'إ', 'ا'), 'آ', 'ا'), 'ٱ', 'ا'), 'ة', 'ه') AS q1
WITH replace(replace(replace(replace(replace(replace(q1, 'ى', 'ي'), 'ً', ''), 'ٌ', ''), 'ٍ', ''), 'َ', ''), 'ُ', '') AS q2
WITH replace(replace(replace(q2, 'ّ', ''), 'ْ', ''), 'ـ', '') AS qn
WITH qn, CASE WHEN qn STARTS WITH 'ال' AND size(qn) > 3 THEN substring(qn, 2) ELSE qn END AS qn_noal
// F11: an Arabic ingredient query must never come back as an empty list, because an empty list reads as "no such
// drug" when the real answer is "this archive has no Arabic ingredient names at all". The query returns one row
// that says which of the two it is.
OPTIONAL MATCH (i:ActiveIngredient)
WHERE i.name_ar IS NOT NULL
  AND (coalesce(i.ar_norm, '') CONTAINS qn OR coalesce(i.ar_norm_noal, '') CONTAINS qn_noal)
WITH i, qn ORDER BY i.name
WITH collect({ingredient: i.name, name_ar: i.name_ar}) AS hits, qn
RETURN size(hits) AS matches,
       [h IN hits WHERE h.ingredient IS NOT NULL] AS ingredients,
       CASE WHEN size([h IN hits WHERE h.ingredient IS NOT NULL]) = 0
            THEN 'no_arabic_ingredient_names_loaded'
            ELSE 'matched_arabic_name' END AS lookup_status,
       CASE WHEN size([h IN hits WHERE h.ingredient IS NOT NULL]) = 0
            THEN 'Ingredient names in this archive are English only: no source in it grounds an Arabic ingredient name, so nothing was transliterated. This is not a statement that the drug is absent from the dataset. Search the English name, or the product name in Arabic, which does have names.'
            ELSE 'Matched on an Arabic ingredient name that a source in this archive grounds.' END AS message;
