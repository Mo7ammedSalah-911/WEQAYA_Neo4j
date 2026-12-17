// F8/R442: products for a name fragment, with the flags a reader needs before trusting an interaction count.
// result_status is 'listed' when the product's actives are declared, and 'not_declared' when the delivered file says
// they are not declared in source, so there is nothing to check. Availability flags are separate: a cancelled or
// illegally imported product is still a real row, and the flag says not to read it as ordinary stock.
// :param fragment => 'conaz'
MATCH (p:Product)
WHERE toLower(coalesce(p.product_name_en, p.name_en, '')) CONTAINS toLower(trim($fragment))
   OR toLower(coalesce(p.name_en, '')) CONTAINS toLower(trim($fragment))
WITH p ORDER BY p.product_name_en
RETURN p.medicine_id AS medicine_id,
       coalesce(p.product_name_en, p.name_en) AS name,
       p.is_medicine AS is_medicine,
       p.availability_flag AS availability_flag,
       p.ingredients_count AS listed_ingredients,
       p.ingredients_mapped AS mapped_ingredients,
       p.ingredients_mapped_ratio AS mapped_ratio,
       p.ingredients_mapping_incomplete AS mapping_incomplete,
       p.recorded_interactions AS recorded_interactions,
       CASE WHEN p.actives_not_declared THEN 'not_declared' ELSE 'listed' END AS result_status,
       CASE WHEN p.actives_not_declared
            THEN 'The delivered file records the actives of this product as not declared in source, so there is nothing to check against. That is a gap, never a finding of no interactions.'
            WHEN p.ingredients_mapping_incomplete
            THEN 'Fewer ingredients are mapped than the delivered file lists, so any interaction count for this product is an underestimate.'
            ELSE '' END AS note
ORDER BY name
LIMIT 50;
