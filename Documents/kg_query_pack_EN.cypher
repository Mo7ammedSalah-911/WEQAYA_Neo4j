// =====================================================================================
// WEQAYA - Egyptian drug interaction knowledge graph: ready-made query pack, load R438
// =====================================================================================
// How to use: copy the query you need, paste it into Neo4j Browser, and run it on its own.
// The number in each query's comment (rows = ...) is the row count that query returned on
// the full R438 load. If your number is different, the problem is in the load, not in the query.
//
// Queries with parameters: run these lines once, first, in Neo4j Browser:
// :param drug => 'dextromethorphan'
// :param other => 'tranylcypromine'
// :param q => 'برد'
// =====================================================================================

// -------------------------------------------------------------------------------------
// 1) Everything in the graph: products, active ingredients, interactions, and conditions/cases
// rows = 1
// -------------------------------------------------------------------------------------
MATCH (p:Product)
WITH count(p) AS products
MATCH (i:ActiveIngredient)
WITH products, count(i) AS ingredients
MATCH (x:Interaction)
WITH products, ingredients, count(x) AS interactions
MATCH (c:Condition)
WITH products, ingredients, interactions, count(c) AS conditions
MATCH (cr:ConditionRow)
WITH products, ingredients, interactions, conditions, count(cr) AS condition_rows
MATCH (s:Source)
RETURN products AS products_in_graph,
       ingredients AS active_ingredients,
       interactions AS interaction_rows,
       conditions AS condition_nodes,
       condition_rows AS condition_rows,
       count(s) AS sources;


// -------------------------------------------------------------------------------------
// 2) Drugs (active ingredients) that have recorded interactions, most interactions first
// rows = 30
// -------------------------------------------------------------------------------------
MATCH (i:ActiveIngredient)<-[:INVOLVES]-(x:Interaction)
WITH i, count(DISTINCT x) AS interaction_rows,
     count(DISTINCT CASE WHEN x.severity = 'Contraindicated' THEN x END) AS contraindicated_rows
RETURN i.name AS active_ingredient,
       interaction_rows,
       contraindicated_rows
ORDER BY interaction_rows DESC, active_ingredient
LIMIT 30;


// -------------------------------------------------------------------------------------
// 3) How many active ingredients have recorded interactions, out of all the ingredients in the
//    graph (a single row)
// rows = 1
// -------------------------------------------------------------------------------------
MATCH (i:ActiveIngredient)
WITH count(i) AS all_ingredients
MATCH (i2:ActiveIngredient)<-[:INVOLVES]-(:Interaction)
WITH all_ingredients, count(DISTINCT i2) AS with_interactions
RETURN all_ingredients, with_interactions;


// -------------------------------------------------------------------------------------
// 4) Cold and flu drug interactions: every active ingredient that goes into a cold/flu product,
//    together with the other drug it interacts with, the interaction type and its severity.
//    A product counts as cold/flu if its English name contains cold or flu as a standalone word,
//    or its normalised Arabic name (ar_norm) contains برد / كولد / زكام / انفلونزا as a
//    standalone word rather than inside another name, and vaccines are excluded.
// rows = 50   // 248 matching rows in total; the query returns the first 50, ordered by severity
// -------------------------------------------------------------------------------------
MATCH (p:Product)-[:CONTAINS]->(i:ActiveIngredient)
WHERE (p.name_en =~ '(?i).*\\b(cold|flu)\\b.*'
       OR coalesce(p.ar_norm, '') =~ '(?i).*(?:^|[^\\p{L}])(?:و|ف|ب|ل|ال|وال|بال|لل)?(برد|كولد|زكام|انفلونزا)(?:[^\\p{L}].*)?')
  AND NOT coalesce(p.name_en, '') =~ '(?i).*vaccine.*'
  AND NOT coalesce(p.ar_norm, '') CONTAINS 'لقاح'
WITH i, count(DISTINCT p) AS cold_flu_products
MATCH (i)<-[:INVOLVES]-(x:Interaction)-[:INVOLVES]->(o:ActiveIngredient)
WHERE o.name <> i.name
RETURN o.name AS other_drug,
       i.name AS cold_flu_ingredient,
       cold_flu_products AS cold_flu_products_carrying_it,
       x.severity AS severity,
       x.type AS interaction_type,
       x.id AS interaction_id
ORDER BY CASE x.severity WHEN 'Contraindicated' THEN 0 WHEN 'Major' THEN 1 WHEN 'Moderate' THEN 2 ELSE 3 END,
         other_drug
LIMIT 50;


// -------------------------------------------------------------------------------------
// 5) The Arabic letter-boundary test (the one that protects the cold and flu query above):
//    the first query searches with CONTAINS, so it finds برد inside any name, and that includes
//    موتيبرد (Motibird, a brand of cisapride, nothing to do with colds). The second query
//    searches for برد as a standalone word with an Arabic letter boundary, so it excludes it.
//    On the current data: CONTAINS gives 18, the Arabic letter boundary gives 15, and the three
//    that are excluded are موتيبرد, بيزلين لوشن مبرد للبشرة and رويال بردقوش.
// rows = 1
// -------------------------------------------------------------------------------------
MATCH (p:Product)
WHERE coalesce(p.ar_norm, '') CONTAINS 'برد'
WITH count(*) AS substring_matches
MATCH (p:Product)
WHERE coalesce(p.ar_norm, '') =~ '(?i).*(?:^|[^\\p{L}])(?:و|ف|ب|ل|ال|وال|بال|لل)?برد(?:[^\\p{L}].*)?'
RETURN substring_matches AS matches_inside_any_name,
       count(*) AS matches_as_a_standalone_word;


// -------------------------------------------------------------------------------------
// 6) Every recorded interaction for one drug (by the English name of the active ingredient).
//    The query follows salt names and synonyms too, so asking about a base returns its salt rows.
//    Change $drug at the top of the file.
// rows = 10
// -------------------------------------------------------------------------------------
MATCH (d0:ActiveIngredient {name: $drug})
OPTIONAL MATCH (d0)-[:ALIAS_OF]->(up:ActiveIngredient)
OPTIONAL MATCH (dn:ActiveIngredient)-[:ALIAS_OF]->(d0)
WITH collect(DISTINCT d0) + collect(DISTINCT up) + collect(DISTINCT dn) AS fam
UNWIND fam AS d
MATCH (d)<-[:INVOLVES]-(x:Interaction)-[:INVOLVES]->(o:ActiveIngredient)
WHERE NOT o IN fam
RETURN DISTINCT o.name AS other_drug,
       x.severity AS severity,
       x.type AS interaction_type,
       x.clinical_effect AS effect,
       x.management AS management,
       x.route_scope AS applies_to,
       x.id AS interaction_id
ORDER BY CASE severity WHEN 'Contraindicated' THEN 0 WHEN 'Major' THEN 1 WHEN 'Moderate' THEN 2 ELSE 3 END,
         other_drug
LIMIT 40;


// -------------------------------------------------------------------------------------
// 7) Why the row exists: the verbatim quotation from the document, the document name and link,
//    and the section inside it.
//    Change $drug and $other at the top of the file (one drug plus the other drug).
//    Every row this query returns is in the graph, and the quoted sentence is on the row:
//      quotation_present      = a quotation exists but nobody has compared it with the row yet
//      a class-level sentence = the sentence is about the whole drug class, not about this drug
//      reason_only            = the row rests on a written reason; there is no sentence from a document
//      quotation_source_suspect / quotation_not_in_cited_document = the quotation does not fit the document
//    A row whose sentence is about a class, or that names one drug only, needs review before it is relied on.
// rows = 1
// -------------------------------------------------------------------------------------
MATCH (x:Interaction)-[:INVOLVES]->(a:ActiveIngredient {name: $drug})
MATCH (x)-[:INVOLVES]->(b:ActiveIngredient {name: $other})
OPTIONAL MATCH (x)-[:CITES_SOURCE]->(s:Source)
RETURN x.id AS interaction_id,
       a.name + ' + ' + b.name AS pair,
       x.severity AS severity,
       x.quotation AS quotation_from_the_document,
       x.quotation_section AS section_in_the_document,
       collect(DISTINCT s.name) AS documents,
       collect(DISTINCT s.url) AS document_links,
       collect(DISTINCT s.section_or_reference) AS document_section,
       x.quotation_section AS quotation_section,
       x.quotation_status AS quotation_status;


// -------------------------------------------------------------------------------------
// 8) Alternatives for a drug that has an interaction: other active ingredients in the same
//    therapeutic group (ATC level 4), with a different code from it, and with no interaction
//    recorded in the graph between them and the other drug.
//    The label column prints 'لا يوجد تفاعل مسجل' (no recorded interaction), which means the graph
//    holds no row for that pair. It does not mean the drug is safe: absence is not proof of
//    safety, and a pharmacist's review is what decides.
//    Change $drug (the drug you want an alternative for) and $other (the drug it interacts with)
// rows = 3
// -------------------------------------------------------------------------------------
MATCH (d:ActiveIngredient {name: $drug})-[:IN_ATC_GROUP]->(g:AtcGroup)
MATCH (alt:ActiveIngredient)-[:IN_ATC_GROUP]->(g2:AtcGroup)
WHERE g2.parent_code = g.parent_code
  AND g2.parent_code IS NOT NULL AND g2.parent_code <> ''
  AND g2.code <> g.code
  AND alt.name <> d.name
  AND NOT EXISTS { MATCH (alt)-[:ALIAS_OF]-(:ActiveIngredient {name: $drug}) }
MATCH (o0:ActiveIngredient {name: $other})
OPTIONAL MATCH (o0)-[:ALIAS_OF]->(ou:ActiveIngredient)
OPTIONAL MATCH (ov:ActiveIngredient)-[:ALIAS_OF]->(o0)
WITH d, alt, g, [z IN collect(DISTINCT o0) + collect(DISTINCT ou) + collect(DISTINCT ov) WHERE z IS NOT NULL] AS other_family
WHERE NOT (alt IN other_family)
  AND NOT EXISTS {
        MATCH (alt)<-[:INVOLVES]-(:Interaction)-[:INVOLVES]->(o:ActiveIngredient)
        WHERE o IN other_family }
OPTIONAL MATCH (alt)<-[:CONTAINS]-(p:Product)
WHERE p.status_group = 'active'
WITH alt, g, count(DISTINCT p) AS active_products, collect(DISTINCT coalesce(p.name_en, p.product_name_en))[0..2] AS example_products
RETURN alt.name AS alternative_ingredient,
       g.name AS same_therapeutic_subgroup,
       active_products,
       example_products,
       'لا يوجد تفاعل مسجل' AS label,
       'غياب الصف مش دليل إن الدوا آمن' AS note
ORDER BY active_products DESC, alternative_ingredient
LIMIT 25;


// -------------------------------------------------------------------------------------
// 9) Search by part of a drug name: Arabic or English, without any wildcard. This is the same
//    logic as queries/07_search_bare_fragment.cypher in the bundle: it folds what you type the
//    way ar_norm is folded (أ إ آ ٱ become ا, ة becomes ه, ى becomes ي, and diacritics and tatweel
//    are removed), and it drops a leading ال so it can match ar_norm_noal, then it searches five
//    fields: product_name_en, product_name_ar, ar_norm, ar_norm_noal and active_ingredients.
//    So paracet finds paracetamol, باراسيتامول and الباراسيتامول find the same 11 products,
//    ون تو finds 3, and فيتامين finds 176.
//    The Arabic name exists on the product only, so the active ingredient comes back in English
//    under the Arabic name. Change $q at the top of the file.
// rows = 18
// -------------------------------------------------------------------------------------
WITH toLower(trim($q)) AS q0
WITH replace(replace(replace(replace(replace(q0, 'أ', 'ا'), 'إ', 'ا'), 'آ', 'ا'), 'ٱ', 'ا'), 'ة', 'ه') AS q1
WITH replace(replace(replace(replace(replace(replace(replace(q1, 'ى', 'ي'), 'ً', ''), 'ٌ', ''), 'ٍ', ''), 'َ', ''), 'ُ', ''), 'ِ', '') AS q2
WITH replace(replace(replace(q2, 'ّ', ''), 'ْ', ''), 'ـ', '') AS qn
WITH qn, CASE WHEN qn STARTS WITH 'ال' AND size(qn) > 3 THEN substring(qn, 2) ELSE qn END AS qn_noal
WHERE size(qn) > 0
MATCH (p:Product)
WHERE toLower(coalesce(p.product_name_en, '')) CONTAINS qn
   OR coalesce(p.product_name_ar, '') CONTAINS qn
   OR coalesce(p.ar_norm, '') CONTAINS qn
   OR coalesce(p.ar_norm_noal, '') CONTAINS qn_noal
   OR toLower(coalesce(p.active_ingredients, '')) CONTAINS qn
OPTIONAL MATCH (p)-[:CONTAINS]->(i:ActiveIngredient)
WITH p, qn, collect(DISTINCT i.name) AS ingredients
RETURN p.medicine_id AS medicine_id,
       coalesce(p.name_ar, p.product_name_ar) AS arabic_name,
       coalesce(p.name_en, p.product_name_en) AS english_name,
       coalesce(p.status_group, p.status_group_source) AS status,
       coalesce(p.dosage_form, p.dosage_form_source) AS dosage_form,
       coalesce(p.recorded_interactions, 0) AS recorded_interactions,
       ingredients
ORDER BY CASE WHEN toLower(coalesce(p.product_name_en, '')) STARTS WITH qn
                OR coalesce(p.ar_norm, '') STARTS WITH qn THEN 0 ELSE 1 END,
         coalesce(p.recorded_interactions, 0) DESC,
         english_name
LIMIT 25;


// -------------------------------------------------------------------------------------
// 10) The same search, from the product_search full-text index, which is faster on a large graph.
//    The index works on whole terms, so the query adds a * after every word itself, and you
//    should not type one. A + before each word makes the index require all of them; without it,
//    it treats them as OR.
//    On the current data: paracet = 0 in the index on its own with no wildcard, and 292 with the
//    wildcard, the same number as query 9, and ون تو gives 3 exactly like query 9. The remaining
//    difference is that this one searches by term prefix, not by a fragment inside the name, so
//    for example فيتامين is 166 here and 176 in query 9. So if you want exactly the website's
//    result, use 9; if you want speed on a large graph, use 10.
//    Change $q at the top of the file.
// rows = 2   // query 9 returns 18 for the same search because it matches a fragment inside the name, not just the term
// -------------------------------------------------------------------------------------
WITH [t IN split(toLower(trim($q)), ' ') WHERE t <> ''] AS toks
WITH reduce(s = '', t IN toks | s + '+' + t + '* ') AS fulltext_query
CALL db.index.fulltext.queryNodes('product_search', fulltext_query) YIELD node AS p, score
OPTIONAL MATCH (p)-[:CONTAINS]->(i:ActiveIngredient)
WITH p, score, collect(DISTINCT i.name) AS ingredients
RETURN p.medicine_id AS medicine_id,
       coalesce(p.name_en, p.product_name_en) AS english_name,
       coalesce(p.name_ar, p.product_name_ar) AS arabic_name,
       coalesce(p.status_group, p.status_group_source) AS status,
       coalesce(p.dosage_form, p.dosage_form_source) AS dosage_form,
       coalesce(p.recorded_interactions, 0) AS recorded_interactions,
       ingredients
ORDER BY score DESC
LIMIT 25;
