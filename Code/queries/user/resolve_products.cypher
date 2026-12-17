// F8: resolve one or more product inputs - a medicine_id or a name fragment - without silently picking one.
// Each input returns exactly one row with a resolution:
//   resolved   exactly one product matched (by id, or by an exact case-insensitive name)
//   ambiguous  more than one product matched, and the candidates are listed so a caller can choose
//   unknown    nothing matched
// A name that matches several products is never narrowed by guesswork: an ambiguous input is cannot_check.
// :param inputs => ['EGM-004928', 'conaz']
UNWIND $inputs AS raw
WITH trim(raw) AS input
OPTIONAL MATCH (p:Product)
  WHERE p.medicine_id = input
     OR (toLower(coalesce(p.product_name_en, p.name_en, '')) = toLower(input))
WITH input, collect(DISTINCT p) AS exact
// a name fragment is only searched when nothing matched exactly, and only from four characters, so a short string
// cannot drag in half the catalogue and call it an ambiguity
OPTIONAL MATCH (q:Product)
  WHERE size(exact) = 0 AND size(input) >= 4
    AND (toLower(coalesce(q.product_name_en, q.name_en, '')) CONTAINS toLower(input))
WITH input, exact, collect(DISTINCT q) AS fuzzy
WITH input, CASE WHEN size(exact) > 0 THEN exact ELSE fuzzy END AS matches
WITH input, matches, size(matches) AS n
OPTIONAL MATCH (m:Product)-[:CONTAINS]->(i:ActiveIngredient)
  WHERE m IN matches
WITH input, matches, n, collect(DISTINCT {product: m.medicine_id, ingredient: i.name}) AS pairs
RETURN input,
       CASE WHEN n = 0 THEN 'unknown' WHEN n = 1 THEN 'resolved' ELSE 'ambiguous' END AS resolution,
       n AS matched_products,
       [m IN matches | {medicine_id: m.medicine_id,
                        name: coalesce(m.product_name_en, m.name_en),
                        is_medicine: m.is_medicine,
                        route: coalesce(m.route, m.administration_route),
                        availability_flag: m.availability_flag,
                        actives_not_declared: m.actives_not_declared,
                        listed_ingredients: m.ingredients_count,
                        mapped_ingredients: m.ingredients_mapped,
                        mapped_ratio: m.ingredients_mapped_ratio,
                        mapping_incomplete: m.ingredients_mapping_incomplete,
                        ingredients: [x IN pairs WHERE x.product = m.medicine_id AND x.ingredient IS NOT NULL | x.ingredient]}] AS candidates;
