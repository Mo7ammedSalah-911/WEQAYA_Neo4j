// F10/R442: resolve one typed name to the ingredient this graph holds rows for.
//
// A reader types what they know: an ingredient name, a salt, or the trade name printed on the box, in English or
// Arabic. This query answers with the canonical ingredient name to check, and says how it got there.
//
// resolution:
//   ingredient  the name is an active ingredient (a salt or variant resolves to its canonical name)
//   product     the name is a product in this graph and it declares exactly one active ingredient
//   ambiguous   the name is a product that declares more than one active ingredient, or a name that matches
//               several things. The candidates are returned so a caller can ask, never narrowed by guessing
//   unknown     nothing in this graph carries the name
// :param name => 'Concor'
WITH trim($name) AS asked, toLower(trim($name)) AS q
OPTIONAL MATCH (i:ActiveIngredient) WHERE toLower(i.name) = q
WITH asked, q, collect(DISTINCT i) AS ing
OPTIONAL MATCH (s:ActiveIngredient)-[:ALIAS_OF]->(c:ActiveIngredient) WHERE s IN ing
WITH asked, q, ing, collect(DISTINCT c) AS canon
OPTIONAL MATCH (p:Product)-[:CONTAINS]->(pi:ActiveIngredient)
WHERE toLower(coalesce(p.product_name_en, '')) = q
   OR toLower(coalesce(p.product_name_ar, '')) = q
   OR coalesce(p.ar_norm, '') = q
   OR coalesce(p.ar_norm_noal, '') = q
WITH asked, ing, canon, collect(DISTINCT p.product_name_en) AS product_names, collect(DISTINCT pi) AS product_actives
WITH asked,
     [n IN ing WHERE n IS NOT NULL] AS exact,
     [n IN canon WHERE n IS NOT NULL] AS canonical_of_alias,
     [n IN product_names WHERE n IS NOT NULL] AS products,
     [n IN product_actives WHERE n IS NOT NULL] AS actives
RETURN asked,
       CASE WHEN size(exact) > 0 THEN 'ingredient'
            WHEN size(products) > 0 AND size(actives) = 1 THEN 'product'
            WHEN size(products) > 0 THEN 'ambiguous'
            ELSE 'unknown' END AS resolution,
       CASE WHEN size(exact) > 0 AND size(canonical_of_alias) > 0 THEN canonical_of_alias[0].name
            WHEN size(exact) > 0 THEN exact[0].name
            WHEN size(products) > 0 AND size(actives) = 1 THEN actives[0].name
            ELSE null END AS canonical_name,
       [n IN exact | n.name] AS matched_ingredients,
       [n IN actives | n.name] AS product_ingredients,
       products AS matched_products;
