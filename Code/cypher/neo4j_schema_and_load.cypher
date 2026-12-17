// EGYPTIAN DRUG INTERACTION KNOWLEDGE GRAPH - schema, load and validation
//
// R229r: the parameterized queries below carry default :param values at the top of this file, so a plain
// `cypher-shell -f neo4j_schema_and_load.cypher` runs the whole file to completion instead of stopping on the
// first query that wants a parameter. To ask a different question, rebind the parameter and run that statement.
:param condition => 'G6PD Deficiency';
:param id => 'EGM-014162';
:param ids => ['EGM-014162'];
:param drug => 'dipyrone';
// F6: superseded rows stay in the graph but a user-facing query excludes them unless this is true. A superseded row
// is not a state label: it marks a row that a more specific row in the same group replaced, and every row stays in
// the graph.
:param include_superseded => false;
// R269: dipyrone is the ingredient name and products carry brand names, so the shipped default returned 0; analgex
// is a brand of dipyrone and returns rows. R272: the annotation sits on its own line above the parameter because
// cypher-shell reads everything after `:param name => 'analgex';` as part of the value and aborts the whole file
// before the first schema statement. Nothing else about this line changed.
:param name => 'analgex';
// R269: condition nodes carry patient_population, drug_specific and label_specific, never a route, so a route
// default made Q7a and Q7d return zero at their own default. R272: own line, same reason as the line above.
:param scope => 'all';
:param basket => ['dipyrone', 'metamizole'];
// R272: Q10 (the absence query) takes its own parameter. It matches ActiveIngredient names, and it shared $name with
// Q6, whose default is the brand analgex, so it returned zero at the shipped default.
:param absence_name => 'levetiracetam';

// ============================================================
// NEO4J SCHEMA, LOAD AND QUERY LIBRARY (Neo4j 4.4 Community, idempotent: MERGE everywhere). Covers pairwise and n-ary interactions, condition contraindications, drug classes and class-based multi-drug rules, with a source on every record.
// Copy every CSV in neo4j_import/ into the Neo4j import/ directory. Every researched pair is loadable.
// Run each statement separately (cypher-shell: one file, or Browser: one block at a time).
//
// R120 (2026-12-10) added four axes to the model and they are used throughout:
//   route_scope   on Interaction, on the contraindication relationships and on ClassRule. 'any' means the row
//                 applies whatever the route; 'systemic' means oral, parenteral or rectal exposure; otherwise a
//                 '+'-separated list of product routes. A row fires only when the product's route is covered.
//                 Q6 checks BOTH products against the same list, so a pair whose two drugs sit on different routes
//                 (vaginal clotrimazole with oral tacrolimus, topical povidone-iodine with oral lithium) lists both
//                 routes in the value: 'vaginal+oral', 'topical+oromucosal+oral'. R134 introduced that reading and
//                 the decision record of 2026-12-10 states it. R141 applied it to the 126 older rows that broke it: 86
//                 lidocaine rows (R95) and 40 timolol rows (R114, two of them triples) listed only the index
//                 drug's route, so Q6 could never fire them. They now list the index route plus the systemic
//                 routes (oral, parenteral, rectal) the partner actually has: 'parenteral+oral',
//                 'ophthalmic+oral', 'ophthalmic+oral+parenteral'. V43 checks the invariant.
//   ALIAS_OF      from a salt, ester, hydrate, vitamer or spelling variant to the canonical ingredient that holds
//                 the rows, so one ingredient is the home for every row and a name query resolves through it.
//   pair_key      on Interaction: the sorted member names joined by '|'. Two rows for one pair (different
//                 mechanisms from different labels) share a pair_key and are grouped, not merged.
//   scope         on Condition: patient_population, drug_specific or label_specific, so the narrow
//                 label-wording nodes can be filtered out of a condition report.
// ============================================================

// ---- 0. Constraints and indexes
CREATE CONSTRAINT product_id IF NOT EXISTS FOR (p:Product) REQUIRE p.medicine_id IS UNIQUE;
CREATE CONSTRAINT ingredient_name IF NOT EXISTS FOR (i:ActiveIngredient) REQUIRE i.name IS UNIQUE;
CREATE CONSTRAINT condition_name IF NOT EXISTS FOR (c:Condition) REQUIRE c.name IS UNIQUE;
CREATE CONSTRAINT interaction_id IF NOT EXISTS FOR (x:Interaction) REQUIRE x.id IS UNIQUE;
CREATE CONSTRAINT source_id IF NOT EXISTS FOR (s:Source) REQUIRE s.id IS UNIQUE;
CREATE CONSTRAINT class_id IF NOT EXISTS FOR (c:DrugClass) REQUIRE c.id IS UNIQUE;
CREATE CONSTRAINT class_rule_id IF NOT EXISTS FOR (r:ClassRule) REQUIRE r.id IS UNIQUE;

CREATE INDEX product_name_en IF NOT EXISTS FOR (p:Product) ON (p.name_en);
CREATE INDEX product_status IF NOT EXISTS FOR (p:Product) ON (p.availability_status);
CREATE INDEX product_route IF NOT EXISTS FOR (p:Product) ON (p.route);
CREATE INDEX interaction_severity IF NOT EXISTS FOR (x:Interaction) ON (x.severity);
CREATE INDEX interaction_type IF NOT EXISTS FOR (x:Interaction) ON (x.type);
CREATE INDEX interaction_arity IF NOT EXISTS FOR (x:Interaction) ON (x.arity);
CREATE INDEX interaction_rule IF NOT EXISTS FOR (x:Interaction) ON (x.rule_id);
CREATE INDEX interaction_route IF NOT EXISTS FOR (x:Interaction) ON (x.route_scope);
CREATE INDEX interaction_pair IF NOT EXISTS FOR (x:Interaction) ON (x.pair_key);
CREATE INDEX condition_scope IF NOT EXISTS FOR (c:Condition) ON (c.scope);
CREATE INDEX condition_category IF NOT EXISTS FOR (c:Condition) ON (c.category);
CREATE INDEX interaction_type_family IF NOT EXISTS FOR (x:Interaction) ON (x.type_family);
CREATE INDEX interaction_evidence_family IF NOT EXISTS FOR (x:Interaction) ON (x.evidence_family);
CREATE INDEX condition_row_key IF NOT EXISTS FOR (cr:ConditionRow) ON (cr.row_key);
CREATE INDEX placeholder_name IF NOT EXISTS FOR (n:Placeholder) ON (n.name);
// The two family properties are also held to a closed set by V116. A property existence constraint on them
// (REQUIRE x.type_family IS NOT NULL) is an Enterprise-only statement; it is written out at the end of this
// file, commented, with the reason, so a Community load never stops on it.

// ---- 1. Sources (sources.csv; ids run S001 upward with gaps where rows were retired or renumbered, and S016, S017 and S031 are retired with no row citing them). No row count is typed in this comment: V24 reports it from the loaded store.
// provenance = 'original', 'reassigned_...' (original record lost, replaced by a later document read) or 'new_...'
LOAD CSV WITH HEADERS FROM 'file:///sources.csv' AS r
MERGE (s:Source {id: r.id})
SET s.name = r.name,
    s.url = r.url,
    s.section_or_reference = r.section_or_reference,
    s.provenance = r.provenance,
    s.reference_class = r.reference_class,
    s.date_accessed = CASE WHEN r.date_accessed IS NULL THEN null ELSE date(r.date_accessed) END;

// ---- 2a. Interaction nodes (interactions.csv: pairwise rows plus named triples; R297 added four
// documented named triples, IX-08000 to IX-08003, each carrying its quotation from a tier-1 FDA label)
// route_scope and pair_key were added in R120; every older row carries 'any' unless the batch read a
// route-specific label (see the route_scope map, decision record of 2026-12-10).
// R141 rewrote route_scope on 126 R95 and R114 rows so that both sides of the pair are covered; V43 checks
// that invariant on every load rather than relying on a per-row record of that rewrite.
LOAD CSV WITH HEADERS FROM 'file:///interactions.csv' AS r
MERGE (x:Interaction {id: r.id})
SET x.type = r.type, x.severity = r.severity, x.mechanism = r.mechanism,
    x.clinical_effect = r.clinical_effect, x.management = r.management,
    x.evidence_level = r.evidence_level, x.arity = toInteger(r.arity),
    x.rule_id = r.rule_id, x.verification = r.verification,
    x.provenance = r.provenance,
    x.severity_note = r.severity_note, x.source_status = r.source_status,
    x.route_scope = r.route_scope, x.pair_key = r.pair_key,
    x.type_family = r.type_family, x.evidence_family = r.evidence_family,
    x.quotation = r.quotation,
    x.secondary_only = (r.secondary_only = 'true'),
    x.secondary_only_reason = r.secondary_only_reason,
    x.match_type = r.match_type, x.match_class = r.match_class, x.resourcing_state = r.resourcing_state,
    x.derivation = r.derivation, x.derivation_basis = r.derivation_basis, x.quotation_section = r.quotation_section,
    x.label_polarity = r.label_polarity,
    x.quotation_status = r.quotation_status, x.quotation_form = r.quotation_form, x.quotation_check = r.quotation_check, x.food_rule = r.food_rule,
    x.review_code = r.review_code, x.citation_status = r.citation_status, x.quotation_source_id = r.quotation_source_id,
    x.grade_basis = r.grade_basis, x.second_citation_source = r.second_citation_source,
    x.second_citation_words = r.second_citation_words, x.merge_note = r.merge_note,
    // R359: the section claim as a measurement. section_offset and cell_offset are offsets into the same normalized
    // document text, so the two are comparable, and the line numbers are raw lines a reader can sed. (No semicolon in
    // this comment: the loader-read check matches a statement up to its first semicolon, so a semicolon in prose here
    // would cut the statement short and the four columns below would read as never loaded. That is how this check
    // failed once, and it was right.)
    x.section_offset = toInteger(r.section_offset), x.section_line = toInteger(r.section_line),
    x.cell_offset = toInteger(r.cell_offset), x.cell_line = toInteger(r.cell_line);

// ---- 2b. CITES_SOURCE in its own pass so a missing Source cannot silently skip anything above
LOAD CSV WITH HEADERS FROM 'file:///interactions.csv' AS r
MATCH (x:Interaction {id: r.id})
UNWIND split(r.source_ids, ';') AS sid
MATCH (s:Source {id: trim(sid)})
MERGE (x)-[:CITES_SOURCE]->(s);

// ---- 3. Members (n-ary model)
LOAD CSV WITH HEADERS FROM 'file:///interaction_members.csv' AS r
MATCH (x:Interaction {id: r.interaction_id})
FOREACH (_ IN CASE WHEN r.role = 'food' THEN [1] ELSE [] END |
  MERGE (f:Food {name: r.ingredient})
  MERGE (x)-[:INVOLVES {role: 'food'}]->(f))
FOREACH (_ IN CASE WHEN r.role <> 'food' THEN [1] ELSE [] END |
  MERGE (i:ActiveIngredient {name: r.ingredient})
  MERGE (x)-[:INVOLVES {role: r.role}]->(i));

// ---- 3b. Food members are their own label: a food is not an active substance, and a reader must be able to tell them apart
LOAD CSV WITH HEADERS FROM 'file:///food_members.csv' AS r
MERGE (f:Food {name: r.name})
SET f.kind = r.kind, f.rows = toInteger(r.rows), f.sources = toInteger(r.sources),
    f.named_food_rows = toInteger(r.named_food_rows), f.meal_effect_rows = toInteger(r.meal_effect_rows);

// ---- 4. Pairwise shortcut edge, deterministic direction (a.name < b.name) so reruns never create a reverse duplicate
MATCH (x:Interaction {arity: 2})-[:INVOLVES]->(a:ActiveIngredient),
      (x)-[:INVOLVES]->(b:ActiveIngredient)
WHERE a.name < b.name
MERGE (a)-[r:INTERACTS_WITH {interaction_id: x.id}]->(b)
SET r.severity = x.severity, r.type = x.type, r.route_scope = x.route_scope, r.pair_key = x.pair_key;

// ---- 5. Conditional severity escalations
LOAD CSV WITH HEADERS FROM 'file:///interaction_escalations.csv' AS r
MATCH (x:Interaction {id: r.interaction_id})
MERGE (c:Condition {name: r.condition_name})
MERGE (x)-[e:ESCALATES_IN]->(c)
SET e.severity = r.escalated_severity, e.basis = r.basis, e.category = r.category;

// ---- 6. Drug classes and class-based (n>=3) rules
LOAD CSV WITH HEADERS FROM 'file:///drug_classes.csv' AS r
MERGE (c:DrugClass {id: r.class_id})
SET c.name = r.name;

// ingredient_class.csv moved to section 7c by the 2026-12-10 execution validation. It MATCHes the ingredient
// node, and section 7 is what creates all 2,787 of them; run here it silently dropped the 30 membership rows whose
// ingredient is not an interaction member, leaving DrugClass systemic_fusidic_acid empty: myelosuppressive_drug 17,
// antihistamine 4, sedating_antihistamine 3, bromelain_containing 1, anticoagulant_or_antiplatelet 1 (phenindione),
// cyp3a4_substrate 1, coumarin_anticoagulant 1, systemic_fusidic_acid 1, hyponatraemia_risk_drug 1. On the R139 snapshot
// it was 28; R142's two classes are the two that came after. V23 and V42 expose it, and V101 is the audit.
// cyp3a4_substrate 1, coumarin_anticoagulant 1, systemic_fusidic_acid 1, hyponatraemia_risk_drug 1).

LOAD CSV WITH HEADERS FROM 'file:///class_rules.csv' AS r
MERGE (k:ClassRule {id: r.id})
SET k.name = r.name, k.type = r.rule_type, k.severity = r.severity,
    k.mechanism = r.mechanism, k.clinical_effect = r.clinical_effect,
    k.management = r.management, k.evidence_level = r.evidence_level,
    k.finding_type = r.finding_type, k.status = r.status,
    k.route_scope = r.route_scope, k.subject_ingredient = r.subject_ingredient
WITH k, r
UNWIND split(r.source_ids, ';') AS sid
MATCH (s:Source {id: trim(sid)})
MERGE (k)-[:CITES_SOURCE]->(s);

LOAD CSV WITH HEADERS FROM 'file:///class_rule_requirements.csv' AS r
MATCH (k:ClassRule {id: r.rule_id})
MATCH (c:DrugClass {id: r.class_id})
MERGE (k)-[q:REQUIRES_CLASS]->(c)
SET q.min_count = toInteger(r.min_count);

// ---- 7. Ingredients (active ingredients). in_interaction_graph is computed from the loaded graph in section 21,
// not read from this file: a hand-typed flag drifts from the rows it is meant to describe. R220 split five filler strings out of this file with
// is_ingredient='false': 'not declared in source', 'perfume', 'perfume rose', 'herbal mixture' and 'color' are
// what the Egyptian product list says instead of a substance, so they load as :Placeholder (7d), never as an
// ingredient, and their CONTAINS edges load in 9b so the product still shows what its label said.
LOAD CSV WITH HEADERS FROM 'file:///ingredients.csv' AS r
WITH r WHERE r.is_ingredient <> 'false'
MERGE (i:ActiveIngredient {name: r.name})
SET i.product_count = toInteger(r.product_count),
    i.atc_code = r.atc_code, i.atc_name = r.atc_name, i.atc_confidence = r.atc_confidence,
    i.referenced_only = toBoolean(r.referenced_only),
    i.needs_review = toBoolean(r.needs_review), i.review_reason = r.review_reason;
// needs_review is the Phase 1 flag the brief asks for, now carried into the graph (R228d): 343 names are flagged,
// 266 from the Phase 1 canonical mapping pass, 44 from the Phase 1 synonym pass, 20 alias merges held uncertain and
// 13 alias merges reverted as wrong. Q5 lists them.
// atc_code is the WHO ATC level-5 code (R221, mapped from the published ATC index). A blank means WHO
// publishes no level-5 code for that substance: herbals, elements, excipients, enzymes, amino acids and strings
// that are not one substance. A blank is not unfinished work. No count is typed in this comment: V4 and V12 report
// the ingredient totals from the loaded store.

// ---- 7e. ATC level-5 groups (R221): one node per published code, so an interaction can be grouped by ATC class
// without reading the ingredient property. parent_code is the immediate level-4 parent (the first five characters
// of the level-5 code); the level-4 and higher names are not in the ATC file this came from, so a hierarchy query
// groups by prefix: MATCH (g:AtcGroup) WHERE g.parent_code = 'A02BC'.
LOAD CSV WITH HEADERS FROM 'file:///atc_groups.csv' AS r
MERGE (g:AtcGroup {code: r.code})
SET g.name = r.name, g.level = toInteger(r.level), g.parent_code = r.parent_code,
    g.n_ingredients = toInteger(r.n_ingredients);
LOAD CSV WITH HEADERS FROM 'file:///ingredients.csv' AS r
WITH r WHERE r.atc_code IS NOT NULL AND r.atc_code <> ''
MATCH (i:ActiveIngredient {name: r.name})
MATCH (g:AtcGroup {code: r.atc_code})
MERGE (i)-[:IN_ATC_GROUP]->(g);

// ---- 7d. Placeholder names (R220). Not substances: they keep the product's own wording without pretending to
// be an ingredient. V114 counts them, V115 proves none of them reached ActiveIngredient.
LOAD CSV WITH HEADERS FROM 'file:///ingredients.csv' AS r
WITH r WHERE r.is_ingredient = 'false'
MERGE (n:Placeholder {name: r.name})
SET n.product_count = toInteger(r.product_count), n.reason = 'filler string in the Egyptian product list, not a substance';

// ---- 7b. Salt, ester, hydrate, vitamer and synonym resolution (ingredient_salt_synonym_map.csv; V30 reports how
// many edges it produces)
// One canonical ingredient is the home for every row. A salt, ester, hydrate, vitamer or spelling variant keeps
// its own node, because Egyptian products point at it, and resolves to the canonical through ALIAS_OF.
// resolve_rows = 'move'        the canonical holds the rows and the alias node holds none (R120 merged them)
// resolve_rows = 'product_only' the salt is a different pharmaceutical substance (a mineral salt, an IV calcium),
//                              so its own rows stay on it and a name query unions the family instead
// resolve_rows = 'keep_rows'    the salt or spelling keeps the rows the batch recorded against it and a name query
//                              unions the family, which is what R221 did for every salt that already held rows
// R221 grew the map from 310 to 349 rows and collapsed six rows that pointed at another alias instead of at the
// terminal canonical, so no alias chain exists (V117), and no spelling resolves to two different canonicals
// (V131). The map itself is the record of every merge made and every one refused.
// Only review = 'ok' rows become edges (R228d). A merge that is uncertain or wrong stays in the map as the review
// record but never resolves in the graph, so no query unions a family the map does not confirm. V30 reports the
// edge count from the loaded store (R229g withdrew three more: cyanocobalamin to vitamin b12, pyridoxine to
// vitamin b6, benfotiamine to vitamin b1).
LOAD CSV WITH HEADERS FROM 'file:///ingredient_salt_synonym_map.csv' AS r
WITH r WHERE r.review = 'ok'
MATCH (a:ActiveIngredient {name: r.alias})
MATCH (c:ActiveIngredient {name: r.canonical})
MERGE (a)-[x:ALIAS_OF]->(c)
SET x.kind = r.kind, x.resolve_rows = r.resolve_rows, x.basis = r.basis,
    x.alias_product_count = toInteger(r.alias_product_count),
    x.canonical_product_count = toInteger(r.canonical_product_count), x.review = r.review;

// ---- 7c. Class membership (ingredient_class.csv). Must run AFTER section 7: this block MATCHes the
// ingredient node, so before section 7 only the ingredients that section 3 created as interaction members exist
// and every other membership row vanishes with no error. Moved here from section 6 on 2026-12-10, after a run
// against a live Neo4j showed it losing 28 rows and leaving DrugClass systemic_fusidic_acid empty, which made
// class rules R120-R123 unreachable. V23 and V42 are the queries that expose it.
LOAD CSV WITH HEADERS FROM 'file:///ingredient_class.csv' AS r
MATCH (c:DrugClass {id: r.class_id})
MATCH (i:ActiveIngredient {name: r.ingredient})
MERGE (i)-[m:MEMBER_OF]->(c)
SET m.derived_from = r.derived_from;

// ---- 7g. Arabic ingredient names (R439). Arabic exists on products only in this archive, so this file is the one
// place an ingredient's Arabic name can arrive from. It ships with name_ar empty on every row because no bilingual
// source in this archive grounds a single one: the only Arabic text here is inside brand names, and a token-frequency
// test over single-ingredient products returned form words (كبسولة, ممتد, 10مجم), not substances. The fields and the
// indexes exist so that the day a grounded mapping arrives it loads through this section and the search reads it with
// no second mechanism. ar_norm and ar_norm_noal are folded exactly as the product fields are.
LOAD CSV WITH HEADERS FROM 'file:///ingredient_arabic.csv' AS r
MATCH (i:ActiveIngredient {name: r.name})
SET i.name_ar = CASE WHEN r.name_ar IS NULL OR trim(r.name_ar) = '' THEN null ELSE trim(r.name_ar) END,
    i.ar_norm = CASE WHEN r.ar_norm IS NULL OR trim(r.ar_norm) = '' THEN null ELSE trim(r.ar_norm) END,
    i.ar_norm_noal = CASE WHEN r.ar_norm_noal IS NULL OR trim(r.ar_norm_noal) = '' THEN null ELSE trim(r.ar_norm_noal) END,
    i.ar_name_grounding = r.grounding_note;
CREATE INDEX ingredient_name_ar IF NOT EXISTS FOR (i:ActiveIngredient) ON (i.name_ar);
CREATE INDEX ingredient_ar_norm IF NOT EXISTS FOR (i:ActiveIngredient) ON (i.ar_norm);
CREATE INDEX ingredient_ar_norm_noal IF NOT EXISTS FOR (i:ActiveIngredient) ON (i.ar_norm_noal);

// ---- 8. Products (15,116). In Neo4j Browser prefix with :auto ; in cypher-shell run as is.
LOAD CSV WITH HEADERS FROM 'file:///products.csv' AS r
CALL {
  WITH r
  MERGE (p:Product {medicine_id: r.medicine_id})
  SET p.name_en = r.name_en, p.name_ar = r.name_ar, p.manufacturer = r.manufacturer,
      p.dosage_form = r.dosage_form, p.route = r.route,
      p.price_egp = toFloat(r.price_egp), p.availability_status = r.availability_status,
      p.status_group = r.status_group, p.scope = r.scope,
      p.drug_class = r.drug_class, p.product_category = r.product_category
} IN TRANSACTIONS OF 2000 ROWS;

// ---- 8b. The full delivered product file (25,061 rows, 17 columns), R436.
// The graph held the 15,116 products the interaction work needed; the user uploaded 25,061 and asked for all of them,
// every column under its source name, with the non-medicine rows flagged rather than dropped. MERGE on medicine_id
// means the 15,116 keep their identity and their properties and gain these; the other 9,945 arrive new.
LOAD CSV WITH HEADERS FROM 'file:///products_full.csv' AS r
CALL {
  WITH r
  MERGE (p:Product {medicine_id: r.medicine_id})
  SET p.product_name_en = r.product_name_en, p.product_name_ar = r.product_name_ar,
      p.active_ingredients = r.active_ingredients, p.ingredients_count = r.ingredients_count,
      p.is_medicine = r.is_medicine, p.administration_route = r.administration_route,
      p.n_ingredients_clean = r.n_ingredients_clean, p.ingredient_count_mismatch = r.ingredient_count_mismatch,
      p.price_egp_source = r.price_egp, p.availability_status_source = r.availability_status,
      p.status_group_source = r.status_group, p.scope_source = r.scope,
      p.drug_class_source = r.drug_class, p.product_category_source = r.product_category,
      p.dosage_form_source = r.dosage_form, p.manufacturer_source = r.manufacturer,
      p.ar_norm = r.ar_norm, p.ar_norm_noal = r.ar_norm_noal,
      p.from_delivered_file = true
} IN TRANSACTIONS OF 2000 ROWS;

CREATE INDEX product_name_ar IF NOT EXISTS FOR (p:Product) ON (p.product_name_ar);
CREATE INDEX product_ar_norm IF NOT EXISTS FOR (p:Product) ON (p.ar_norm);
CREATE INDEX product_ar_norm_noal IF NOT EXISTS FOR (p:Product) ON (p.ar_norm_noal);
CREATE INDEX product_is_medicine IF NOT EXISTS FOR (p:Product) ON (p.is_medicine);
// A search that matches part of a name, not only the whole string, over the three fields a reader would type into.
// R443: key_tokens carries one consonant key per word of the name, so a short query key (BNDL) matches a long
// Arabic name (بنادول اكسترا ...). A fulltext index cannot be altered in 4.4, so it is dropped and rebuilt.
DROP INDEX product_search IF EXISTS;
CREATE FULLTEXT INDEX product_search IF NOT EXISTS
FOR (p:Product) ON EACH [p.name_en, p.product_name_en, p.name_ar, p.product_name_ar, p.active_ingredients, p.key_tokens];

// ---- 9. CONTAINS (24,062)
LOAD CSV WITH HEADERS FROM 'file:///product_ingredient.csv' AS r
CALL {
  WITH r
  MATCH (p:Product {medicine_id: r.medicine_id})
  MATCH (i:ActiveIngredient {name: r.ingredient})
  MERGE (p)-[c:CONTAINS]->(i)
  SET c.position = toInteger(r.position), c.raw_name = r.raw_name
} IN TRANSACTIONS OF 5000 ROWS;

// ---- 9b. CONTAINS for the placeholder names (R220): 20 edges, so no product loses the row its label gave
LOAD CSV WITH HEADERS FROM 'file:///product_ingredient.csv' AS r
CALL {
  WITH r
  MATCH (p:Product {medicine_id: r.medicine_id})
  MATCH (n:Placeholder {name: r.ingredient})
  MERGE (p)-[c:CONTAINS]->(n)
  SET c.position = toInteger(r.position), c.raw_name = r.raw_name
} IN TRANSACTIONS OF 5000 ROWS;

// ---- 10. Conditions (one node per condition, each with a category and a scope). No count is typed here: V32 reports
// the condition count by scope from the loaded store.
LOAD CSV WITH HEADERS FROM 'file:///conditions.csv' AS r
MERGE (c:Condition {name: r.name})
// R370: a condition that names two states is flagged as composite in the node itself, so anything that later counts
// conditions or maps them to a coding system can see it and handle it rather than treating it as one disease.
SET c.category = r.category, c.scope = r.scope, c.is_composite = coalesce(r.is_composite, 'no');

// ---- 10a. Contraindicated rows. The relationship keeps source_ids as a list (a relationship cannot point to several Source nodes).
LOAD CSV WITH HEADERS FROM 'file:///contraindications.csv' AS r
WITH r WHERE r.level = 'Contraindicated'
MATCH (i:ActiveIngredient {name: r.ingredient})
MATCH (c:Condition {name: r.condition})
MERGE (i)-[x:CONTRAINDICATED_IN {row_key: r.row_key}]->(c)
SET x.severity = r.level, x.reason = r.reason, x.trimester = r.trimester, x.trimester_note = r.trimester_note,
    x.level_source = r.level_source, x.quotation = r.quotation, x.quotation_section = r.quotation_section,
    x.quotation_status = r.quotation_status, x.quotation_form = r.quotation_form, x.quotation_raw = r.quotation_raw, x.quotation_check = r.quotation_check, x.source_tier = r.source_tier,
    x.tier_number = r.tier_number, x.tier_search = r.tier_search,
    x.label_basis = r.label_basis, x.evidence_basis = r.evidence_basis,
    x.verification = r.verification, x.source_ids = split(r.source_ids, ';'),
    // R359: the section claim as a measurement, in the same normalized text as the quotation (see interactions).
    x.section_offset = toInteger(r.section_offset), x.section_line = toInteger(r.section_line),
    x.cell_offset = toInteger(r.cell_offset), x.cell_line = toInteger(r.cell_line),
    x.route_scope = r.route_scope, x.origin = r.origin;

// ---- 10b. Avoid and Caution rows go on CAUTION_IN with a level property
LOAD CSV WITH HEADERS FROM 'file:///contraindications.csv' AS r
WITH r WHERE r.level <> 'Contraindicated'
MATCH (i:ActiveIngredient {name: r.ingredient})
MATCH (c:Condition {name: r.condition})
MERGE (i)-[x:CAUTION_IN {row_key: r.row_key}]->(c)
SET x.level = r.level, x.severity = r.level, x.reason = r.reason, x.trimester = r.trimester, x.trimester_note = r.trimester_note,
    x.level_source = r.level_source, x.quotation = r.quotation, x.quotation_section = r.quotation_section,
    x.quotation_status = r.quotation_status, x.quotation_form = r.quotation_form, x.quotation_raw = r.quotation_raw, x.quotation_check = r.quotation_check, x.source_tier = r.source_tier,
    x.tier_number = r.tier_number, x.tier_search = r.tier_search,
    x.label_basis = r.label_basis, x.evidence_basis = r.evidence_basis,
    x.verification = r.verification, x.source_ids = split(r.source_ids, ';'),
    x.route_scope = r.route_scope, x.origin = r.origin;

// ---- 10c. Reified condition row (R220). A relationship cannot point at a Source node, so a contraindication
// sat two hops from its evidence at best. Every row now also exists as a (:ConditionRow) node that carries the
// properties and points at its ingredient, its condition and each Source (one edge per cited source). The
// CONTRAINDICATED_IN / CAUTION_IN edges stay, because every query above them is written against them.
LOAD CSV WITH HEADERS FROM 'file:///contraindications.csv' AS r
MERGE (cr:ConditionRow {row_key: r.row_key})
SET cr.level = r.level, cr.reason = r.reason, cr.trimester = r.trimester, cr.trimester_note = r.trimester_note,
    cr.level_source = r.level_source, cr.quotation = r.quotation, cr.quotation_section = r.quotation_section,
    cr.quotation_status = r.quotation_status, cr.quotation_check = r.quotation_check, cr.source_tier = r.source_tier,
    cr.tier_number = r.tier_number, cr.tier_search = r.tier_search,
    cr.label_basis = r.label_basis, cr.evidence_basis = r.evidence_basis,
    cr.verification = r.verification, cr.route_scope = r.route_scope, cr.origin = r.origin,
    cr.provenance = r.provenance,
    cr.source_wording = r.source_wording, cr.review_code = r.review_code, cr.citation_status = r.citation_status,
    cr.quotation_source_id = r.quotation_source_id,
    cr.second_citation_source = r.second_citation_source, cr.second_citation_words = r.second_citation_words,
    cr.quotation = r.quotation, cr.quotation_section = r.quotation_section,
    cr.source_tier = r.source_tier, cr.tier_number = toInteger(r.tier_number), cr.tier_search = r.tier_search,
    cr.source_ids = split(r.source_ids, ';')
WITH r, cr
MATCH (i:ActiveIngredient {name: r.ingredient})
MERGE (cr)-[:FOR_INGREDIENT]->(i);

// R369: the condition edge and the source edges are their own passes. They used to be chained after the ingredient MATCH
// in one statement, so a row whose condition name has no Condition node lost EVERY edge after the failed MATCH - the
// rosuvastatin|Acute liver failure row loaded with no source edge and no condition edge while its Source was present and
// its row key unique. This is the same defect the CITES_SOURCE pass above was split to avoid, and it had never been
// applied here.
LOAD CSV WITH HEADERS FROM 'file:///contraindications.csv' AS r
MATCH (cr:ConditionRow {row_key: r.row_key})
MATCH (c:Condition {name: r.condition})
MERGE (cr)-[:FOR_CONDITION]->(c);

LOAD CSV WITH HEADERS FROM 'file:///contraindications.csv' AS r
MATCH (cr:ConditionRow {row_key: r.row_key})
UNWIND split(r.source_ids, ';') AS sid
WITH cr, trim(sid) AS sid WHERE sid <> ''
MATCH (s:Source {id: sid})
MERGE (cr)-[:CITES_SOURCE]->(s);

// V128 MATCH (cr:ConditionRow) WHERE cr.quotation IS NOT NULL AND cr.quotation <> '' AND NOT (cr)-[:CITES_SOURCE]->(:Source) RETURN count(cr);  // 0 [measured on the R442 load]

// ---- 10c-bis (R440, F6). Rows that a group decision marked superseded by a more specific row.
// The rule is deliberately narrow: a row is superseded only when a more specific row in the same group states the
// same claim at the same level, from the same source, with the same wording, at equal or stronger evidence. On this
// data that is 0 of the 76 rows in the 37 look-alike groups - every one of the nine blank-versus-"all trimesters"
// groups pairs two DIFFERENT sources - so nothing is marked, and the mechanism exists so that a future decision has
// somewhere to go. Superseded rows are never deleted: they stay in the CSV and in the graph, carry superseded_by,
// and user-facing queries exclude them unless $include_superseded is true.
LOAD CSV WITH HEADERS FROM 'file:///contraindication_superseded.csv' AS r
MATCH (cr:ConditionRow {row_key: r.row_key})
SET cr.superseded_by = r.superseded_by, cr.superseded_reason = r.reason;

// ---- 10d. Condition canonicalisation (R220). condition_canonical_map.csv points every narrower condition node
// at one of the brief's fourteen names: Heart disease, Hypertension, Pregnancy, Breastfeeding, Renal Impairment,
// Hepatic Impairment, Asthma, Diabetes, Peptic ulcer, Glaucoma, G6PD Deficiency, Epilepsy, Elderly, Pediatric.
// A label's own wording stays its own node; SUBSUMES is what makes 'asthma' answer with all four asthma nodes.
LOAD CSV WITH HEADERS FROM 'file:///condition_canonical_map.csv' AS r
MATCH (canon:Condition {name: r.canonical})
MATCH (sub:Condition {name: r.condition})
MERGE (canon)-[s:SUBSUMES]->(sub)
SET s.relation = r.relation, s.basis = r.basis;

// ---- 11. Silent-drop audit (2026-12-10). A LOAD CSV whose MATCH finds no node drops the row and reports nothing.
// That is how the 28 class-membership rows disappeared: no statement failed, no count was off by enough to notice,
// and the only queries that showed it were two that had never been executed. Each statement below re-reads a CSV
// that is loaded with MATCH and counts the rows whose key has no node. Every one must return 0.
// Numbered V101-V105 so they cannot collide with the build's own V43 and later.

// ---- 11a. V101 ingredient_class.csv
LOAD CSV WITH HEADERS FROM 'file:///ingredient_class.csv' AS r
WITH r WHERE NOT EXISTS { MATCH (:ActiveIngredient {name: r.ingredient}) }
       OR NOT EXISTS { MATCH (:DrugClass {id: r.class_id}) }
RETURN count(r) AS unmatched_ingredient_class_rows;

// ---- 11b. V102 interaction_members.csv
LOAD CSV WITH HEADERS FROM 'file:///interaction_members.csv' AS r
WITH r WHERE (NOT EXISTS { MATCH (:Interaction {id: r.interaction_id}) }
       OR NOT EXISTS { MATCH (:ActiveIngredient {name: r.ingredient}) })
       AND NOT EXISTS { MATCH (:Food {name: r.ingredient}) }
RETURN count(r) AS unmatched_member_rows;

// ---- 11c. V103 product_ingredient.csv
LOAD CSV WITH HEADERS FROM 'file:///product_ingredient.csv' AS r
WITH r WHERE NOT EXISTS { MATCH (:Product {medicine_id: r.medicine_id}) }
       OR (NOT EXISTS { MATCH (:ActiveIngredient {name: r.ingredient}) }
           AND NOT EXISTS { MATCH (:Placeholder {name: r.ingredient}) })
RETURN count(r) AS unmatched_contains_rows;

// ---- 11d. V104 contraindications.csv, both levels
LOAD CSV WITH HEADERS FROM 'file:///contraindications.csv' AS r
WITH r WHERE NOT EXISTS { MATCH (:ActiveIngredient {name: r.ingredient}) }
       OR NOT EXISTS { MATCH (:Condition {name: r.condition}) }
RETURN count(r) AS unmatched_condition_rows;

// ---- 11e. V105 source citations on interactions.csv: a cited id with no Source node means CITES_SOURCE lost an edge
LOAD CSV WITH HEADERS FROM 'file:///interactions.csv' AS r
UNWIND split(r.source_ids, ';') AS sid
WITH trim(sid) AS sid WHERE sid <> ''
WITH sid WHERE NOT EXISTS { MATCH (:Source {id: sid}) }
RETURN count(*) AS unmatched_citation_rows, collect(DISTINCT sid)[0..5] AS examples;

// ============================================================
// VALIDATION (run after load; expected values in comments)
// ============================================================
// V1 MATCH (x:Interaction) RETURN count(x) AS n;  // 6,828 [measured on the R442 load]
// V2 MATCH ()-[m:INVOLVES]->() RETURN count(m);  // 13,671 [measured on the R442 load]
// V3 MATCH (a:ActiveIngredient)<-[:INVOLVES]-(x:Interaction {arity:2})-[:INVOLVES]->(b:ActiveIngredient) WHERE a.name < b.name RETURN count(*);  // 6,654 [measured on the R442 load]
// V4 MATCH (i:ActiveIngredient) RETURN count(i);  // 2,784 [measured on the R442 load]
// V5 MATCH (x:Interaction) WHERE NOT (x)-[:CITES_SOURCE]->(:Source) RETURN x.id;  // 0 rows [measured on the R442 load]
// V6 MATCH (a)-[r:INTERACTS_WITH]->(b) WITH r.interaction_id AS id, count(*) AS c WHERE c > 1 RETURN id;  // 0 rows [measured on the R442 load]
// V7 MATCH (x:Interaction {severity:'Contraindicated'}) RETURN count(x);  // 165 [measured on the R442 load]
// V8 MATCH (x:Interaction)-[:ESCALATES_IN {severity:'Contraindicated'}]->(:Condition {name:'Diabetes'}) RETURN count(x);  // 19 [measured on the R442 load]
// V9 MATCH (x:Interaction) WITH x.arity AS a, count(*) AS n RETURN a, n;  // 2 rows: 2 6813; 3 15 [measured on the R442 load]
// V10 MATCH (p:Product) RETURN count(p);  // 25,061 [measured on the R442 load]
// V11 MATCH ()-[c:CONTAINS]->() RETURN count(c);  // 53,033 [measured on the R442 load]
// V12 MATCH (i:ActiveIngredient) RETURN count(i), sum(CASE WHEN i.in_interaction_graph THEN 1 ELSE 0 END);  // 1 rows: 2784 1639 [measured on the R442 load]
// V13 MATCH (p:Product)-[:CONTAINS]->(a)-[:INTERACTS_WITH]-(b)<-[:CONTAINS]-(p) WHERE a.name < b.name WITH DISTINCT p, a, b RETURN count(*);  // 672 [measured on the R442 load]
// V14 MATCH (p:Product) WHERE NOT (p)-[:CONTAINS]->() RETURN count(p);  // 3,120 [measured on the R442 load]
// V15 MATCH ()-[x:CONTRAINDICATED_IN]->() RETURN count(x);  // 1,621 [measured on the R442 load]
// V16 MATCH ()-[x:CAUTION_IN]->() RETURN count(x);  // 1,631 [measured on the R442 load]
// V17 MATCH ()-[x:CONTRAINDICATED_IN|CAUTION_IN]->() WHERE x.source_ids IS NULL OR size(x.source_ids) = 0 RETURN count(x);  // 0 [measured on the R442 load]
// V18 MATCH ()-[x:CONTRAINDICATED_IN|CAUTION_IN]->() UNWIND x.source_ids AS sid OPTIONAL MATCH (s:Source {id: sid}) WITH sid, s WHERE s IS NULL RETURN DISTINCT sid;  // 0 rows [measured on the R442 load]

// V19 MATCH (k:ClassRule) WHERE NOT (k)-[:CITES_SOURCE]->(:Source) RETURN k.id;  // 0 rows [measured on the R442 load]
// V20 MATCH (k:ClassRule) RETURN count(k);  // 228 [measured on the R442 load]
// V21 MATCH (x:Interaction) WHERE x.source_status = 'partial' RETURN count(x);  // 0 [measured on the R442 load]
// V22 MATCH (s:Source) WHERE s.provenance STARTS WITH 'reassigned' RETURN s.id ORDER BY s.id;  // 12 rows: S013; S014; S015; S018; S019; S020; S021; S022; S025; S027 (+2 more rows) [measured on the R442 load]
// V24 MATCH (s:Source) RETURN count(s);  // 2,485 [measured on the R442 load]
// V25 MATCH (x:Interaction {rule_id:'R17'})-[:CITES_SOURCE]->(s:Source) WHERE s.id IN ['S016','S017','S031'] RETURN count(x);  // 0 [measured on the R442 load]
// V26 MATCH (x:Interaction {arity: 3})-[:INVOLVES]->(i) WITH x, count(i) AS n WHERE n <> 3 RETURN x.id;  // 0 rows [measured on the R442 load]
// V27 MATCH (x:Interaction {arity: 3}) RETURN x.rule_id, count(*) ORDER BY x.rule_id;  // 5 rows: R114 2; R37 3; R38 4; R43 1; None 5 [measured on the R442 load]
// V23 MATCH (i:ActiveIngredient)-[:MEMBER_OF]->(c:DrugClass) RETURN c.id, count(i) ORDER BY c.id;  // 214 rows: acalabrutinib_containing 1; acid_suppressant 10; ado-trastuzumab_emtansine_containing 1; afatinib_containing 1; alectinib_containing 1; alendronate_containing 1; alirocumab_containing 1; alizapride_containing 1; alpelisib_containing 1; ambroxol_containing 1 (+204 more rows) [measured on the R442 load]

// ---- R120 additions
// V28 MATCH (x:Interaction) WHERE x.route_scope IS NULL OR x.route_scope = '' RETURN count(x);  // 0 [measured on the R442 load]
// V29 MATCH (x:Interaction) WHERE x.pair_key IS NULL OR x.pair_key = '' RETURN count(x);  // 0 [measured on the R442 load]
// V30 MATCH ()-[a:ALIAS_OF]->() RETURN count(a);  // 355 [measured on the R442 load]
// V31 MATCH (i:ActiveIngredient)-[:ALIAS_OF {resolve_rows:'move'}]->(:ActiveIngredient), (i)<-[:INVOLVES]-(x:Interaction) RETURN count(DISTINCT x);  // 0 [measured on the R442 load]
// V32 MATCH (c:Condition) RETURN c.scope, count(c) ORDER BY c.scope;  // 3 rows: drug_specific 449; label_specific 33; patient_population 474 [measured on the R442 load]
// V33 MATCH (c:Condition) RETURN c.category, count(c) ORDER BY c.category;  // 30 rows: Age group 24; Allergic 17; Cardiovascular 75; Dermatological 27; Drug-specific 435; Ear 1; Endocrine 16; Gastrointestinal 50; Genetic 6; Genitourinary 6 (+20 more rows) [measured on the R442 load]
// V34 MATCH (x:Interaction) WITH x.pair_key AS pk, count(*) AS n WHERE n > 1 RETURN count(pk);  // 0 [measured on the R442 load]
// V35 MATCH ()-[x:CONTRAINDICATED_IN|CAUTION_IN]->() WHERE x.route_scope IS NULL RETURN count(x);  // 0 [measured on the R442 load]
// V36 MATCH ()-[x:CONTRAINDICATED_IN|CAUTION_IN]->() WHERE x.origin = 'excipient' RETURN count(x);  // 30 [measured on the R442 load]
// V37 MATCH (k:ClassRule)-[q:REQUIRES_CLASS]->(c) WHERE k.id IN ['R120','R121','R122','R123'] RETURN k.id, collect(c.id + '>=' + q.min_count) ORDER BY k.id;  // 4 rows: R120 ['statin>=1', 'systemic_fusidic_acid>=1']; R121 ['systemic_fusidic_acid>=1', 'cyp3a4_substrate>=1']; R122 ['protease_inhibitor>=1', 'systemic_fusidic_acid>=1']; R123 ['systemic_fusidic_acid>=1', 'coumarin_anticoagulant>=1'] [measured on the R442 load]
// V38 MATCH (x:Interaction {rule_id:'R124'}) RETURN count(x);  // 2 [measured on the R442 load]
// V39 MATCH (x:Interaction) RETURN x.route_scope, count(x) ORDER BY x.route_scope;  // 51 rows: any 5013; inhalation+oral 11; inhalation+parenteral 4; inhalation-nasal+ophthalmic+oral+parenteral+topical+vaginal 1; inhalation-nasal+ophthalmic+oral+topical 1; inhalation-nasal+oral 8; inhalation-nasal+oral+parenteral 1; inhalation-nasal+oral+parenteral+rectal 3; inhalation-nasal+oral+parenteral+topical 1; ophthalmic 8 (+41 more rows) [measured on the R442 load]
// V40 MATCH (x:Interaction)-[:INVOLVES]->(:ActiveIngredient {name:'alcohol'}) RETURN count(x);  // 29 [measured on the R442 load]
// V41 MATCH (k:ClassRule)-[q:REQUIRES_CLASS]->(c) RETURN k.id, collect(c.id + ">=" + q.min_count) ORDER BY k.id;  // 228 rows: R08 ['nsaid>=1', 'raas_inhibitor>=1', 'diuretic>=1']; R10 ['opioid>=1', 'benzodiazepine>=1', 'other_cns_depressant>=1']; R120 ['statin>=1', 'systemic_fusidic_acid>=1']; R121 ['systemic_fusidic_acid>=1', 'cyp3a4_substrate>=1']; R122 ['protease_inhibitor>=1', 'systemic_fusidic_acid>=1']; R123 ['systemic_fusidic_acid>=1', 'coumarin_anticoagulant>=1']; R126 ['vitamin_b12_supplement>=1', 'acid_suppressant>=1']; R127 ['antihistamine>=2']; R129 ['loratadine_containing>=1', 'cyp3a4_or_2d6_inhibitor>=1']; R130 ['sedating_antihistamine>=1', 'other_cns_depressant>=1'] (+218 more rows) [measured on the R442 load]
// V42 MATCH (i:ActiveIngredient)-[:MEMBER_OF]->(:DrugClass {id:'myelosuppressive_drug'}) RETURN count(i);  // 35 [measured on the R442 load]
// V43 MATCH (x:Interaction)-[:INVOLVES]->(i:ActiveIngredient) OPTIONAL MATCH (p:Product)-[:CONTAINS]->(i) WITH x, i, collect(DISTINCT p.route) AS routes WITH x, collect({name: i.name, routes: routes}) AS ms WITH x, [m IN ms WHERE NOT (x.route_scope = 'any' OR (x.route_scope = 'systemic' AND any(r IN m.routes WHERE r IN ['oral','parenteral','rectal'])) OR any(r IN m.routes WHERE r IN split(x.route_scope, '+')))] AS miss WITH x, miss WHERE size(miss) > 0 AND NOT coalesce(x.severity_note,'') CONTAINS 'presentation the dataset does not carry' RETURN x.id, x.route_scope, miss;  // 0 rows [measured on the R442 load]

// V110 MATCH (cr:ConditionRow) RETURN count(cr);  // 3,252 [measured on the R442 load]
// V111 MATCH (cr:ConditionRow) WHERE NOT (cr)-[:CITES_SOURCE]->(:Source) RETURN count(cr);  // 0 [measured on the R442 load]
// V112 MATCH (c:Condition {name:'Asthma'})-[:SUBSUMES]->(s) RETURN count(s);  // 4 [measured on the R442 load]
// V113 MATCH (x:Interaction) RETURN x.type_family, x.evidence_family, count(x) ORDER BY x.type_family, x.evidence_family;  // 10 rows: food_and_alcohol label_guideline 153; food_and_alcohol none_documented 8; mixed label_guideline 32; pharmaceutical_incompatibility label_guideline 29; pharmacodynamic case_report 4; pharmacodynamic clinical_study 3; pharmacodynamic label_guideline 4679; pharmacokinetic label_guideline 1863; pharmacokinetic theoretical 1; therapeutic_duplication label_guideline 56 [measured on the R442 load]
// V114 MATCH (n:Placeholder) RETURN count(n);  // 5 [measured on the R442 load]
// V115 MATCH (i:ActiveIngredient) WHERE i.name IN ['not declared in source','perfume','perfume rose','herbal mixture','color'] RETURN count(i);  // 0 [measured on the R442 load]
// V116 MATCH (x:Interaction) WHERE x.type_family IS NULL OR x.evidence_family IS NULL OR NOT x.type_family IN ['pharmacodynamic','pharmacokinetic','mixed','therapeutic_duplication','pharmaceutical_incompatibility','food_and_alcohol'] OR NOT x.evidence_family IN ['label_guideline','clinical_study','case_report','theoretical','none_documented'] RETURN count(x);  // 0 [measured on the R442 load]

// V117 MATCH (a:ActiveIngredient)-[:ALIAS_OF]->(b:ActiveIngredient)-[:ALIAS_OF]->(:ActiveIngredient) RETURN count(a);  // 0 [measured on the R442 load]
// V118 MATCH (i:ActiveIngredient) WHERE i.atc_code IS NOT NULL AND i.atc_code <> '' RETURN count(i);  // 1,557 [measured on the R442 load]
// V119 MATCH (g:AtcGroup) RETURN count(g);  // 1,370 [measured on the R442 load]
// V120 MATCH (i:ActiveIngredient) WHERE i.atc_code IS NOT NULL AND i.atc_code <> '' AND NOT (i)-[:IN_ATC_GROUP]->(:AtcGroup) RETURN count(i);  // 0 [measured on the R442 load]
// V121 MATCH (i:ActiveIngredient) WHERE i.referenced_only RETURN count(i);  // 17 [measured on the R442 load]
// V122 MATCH (i:ActiveIngredient) WHERE i.referenced_only MATCH (p:Product)-[:CONTAINS]->(i) RETURN count(DISTINCT p);  // 0 [measured on the R442 load]
// V123 MATCH (i:ActiveIngredient) WHERE i.needs_review RETURN count(i);  // 338 [measured on the R442 load]
// V124 MATCH (cr:ConditionRow) WHERE cr.trimester IS NOT NULL AND cr.trimester <> '' RETURN count(cr);  // 160 [measured on the R442 load]

// ============================================================
// QUERY LIBRARY
// ============================================================

// Q0a. Resolve any name to the canonical ingredient that holds the rows, and list the salts it carries
// :param drug => 'sodium valproate'
MATCH (d:ActiveIngredient {name: $drug})
OPTIONAL MATCH (d)-[a:ALIAS_OF]->(up:ActiveIngredient)
OPTIONAL MATCH (down:ActiveIngredient)-[b:ALIAS_OF]->(d)
RETURN d.name AS queried_name, coalesce(up.name, d.name) AS canonical_home,
       a.kind AS this_is_a, collect(DISTINCT down.name) AS salts_and_synonyms,
       d.in_interaction_graph AS has_rows_here;

// Q0b. Which products carry a salt whose rows live on the canonical ingredient
// :param drug => 'fusidic acid'
MATCH (canon:ActiveIngredient {name: $drug})<-[:ALIAS_OF]-(salt:ActiveIngredient)<-[:CONTAINS]-(p:Product)
RETURN salt.name AS salt_on_the_label, p.route AS route, count(*) AS products
ORDER BY products DESC;

// Q1. Everything that conflicts with one ingredient, worst first, with sources and condition escalations.
// Resolves through ALIAS_OF in both directions, so a query on a salt returns the canonical's rows and a query
// on the canonical returns the rows of its mineral salts too.
// :param drug => 'warfarin'
MATCH (d0:ActiveIngredient {name: $drug})
OPTIONAL MATCH (d0)-[:ALIAS_OF]->(up:ActiveIngredient)
OPTIONAL MATCH (dn:ActiveIngredient)-[:ALIAS_OF]->(d0)
WITH collect(DISTINCT d0) + collect(DISTINCT up) + collect(DISTINCT dn) AS fam
UNWIND fam AS d
MATCH (d)<-[:INVOLVES]-(x:Interaction)-[:INVOLVES]->(o:ActiveIngredient)
WHERE NOT o IN fam
OPTIONAL MATCH (x)-[:CITES_SOURCE]->(s:Source)
OPTIONAL MATCH (x)-[e:ESCALATES_IN]->(c:Condition)
RETURN DISTINCT o.name AS other_ingredient, x.id AS interaction_id, x.severity AS severity,
       x.type AS type, x.mechanism AS mechanism, x.clinical_effect AS effect,
       x.management AS management, x.evidence_level AS evidence_level, x.route_scope AS route_scope,
       x.pair_key AS pair_key,
       collect(DISTINCT c.name + ' -> ' + e.severity) AS escalations,
       collect(DISTINCT s.url) AS sources
ORDER BY CASE severity WHEN 'Contraindicated' THEN 0 WHEN 'Major' THEN 1 WHEN 'Moderate' THEN 2 ELSE 3 END,
         other_ingredient;

// Q1b. Class-rule conflicts for one ingredient: the sentences a label writes about a class rather than about
// :param drug => 'simvastatin'
// R221: the name resolves through ALIAS_OF in both directions, so asking about a salt returns the base's rules.
MATCH (d0:ActiveIngredient {name: $drug})
OPTIONAL MATCH (d0)-[:ALIAS_OF]->(u:ActiveIngredient)
OPTIONAL MATCH (v:ActiveIngredient)-[:ALIAS_OF]->(d0)
WITH [z IN collect(DISTINCT d0) + collect(DISTINCT u) + collect(DISTINCT v) WHERE z IS NOT NULL] AS fam
UNWIND fam AS d
MATCH (d)-[:MEMBER_OF]->(own:DrugClass)<-[q1:REQUIRES_CLASS]-(k:ClassRule)
MATCH (k)-[q2:REQUIRES_CLASS]->(other:DrugClass)
WHERE other <> own
MATCH (m:ActiveIngredient)-[:MEMBER_OF]->(other)
WHERE NOT (m IN fam)
OPTIONAL MATCH (k)-[:CITES_SOURCE]->(s:Source)
RETURN k.id AS rule, k.name AS rule_name, k.severity AS severity, k.route_scope AS route_scope,
       other.id AS required_class, q2.min_count AS min_needed,
       collect(DISTINCT m.name) AS partners_in_that_class,
       k.clinical_effect AS effect, k.management AS management,
       collect(DISTINCT s.url) AS sources
ORDER BY CASE severity WHEN 'Contraindicated' THEN 0 WHEN 'Major' THEN 1 WHEN 'Moderate' THEN 2 ELSE 3 END;
// Q2a. Basket check, pairwise
// :param basket => ['warfarin','ibuprofen','lisinopril','furosemide']
// R221: every name in the basket resolves through ALIAS_OF, so a salt in the basket finds the base's rows.
MATCH (d0:ActiveIngredient) WHERE d0.name IN $basket
OPTIONAL MATCH (d0)-[:ALIAS_OF]->(u:ActiveIngredient)
OPTIONAL MATCH (v:ActiveIngredient)-[:ALIAS_OF]->(d0)
WITH [z IN collect(DISTINCT d0) + collect(DISTINCT u) + collect(DISTINCT v) WHERE z IS NOT NULL] AS fam
UNWIND fam AS a
MATCH (a)-[r:INTERACTS_WITH]->(b:ActiveIngredient)
WHERE b IN fam
MATCH (x:Interaction {id: r.interaction_id})
OPTIONAL MATCH (x)-[:CITES_SOURCE]->(s:Source)
RETURN a.name AS ingredient_a, b.name AS ingredient_b, x.severity AS severity,
       x.type AS type, x.clinical_effect AS effect, x.management AS management,
       collect(DISTINCT s.url) AS sources
ORDER BY CASE severity WHEN 'Contraindicated' THEN 0 WHEN 'Major' THEN 1 WHEN 'Moderate' THEN 2 ELSE 3 END;
// Q2b. Basket check, class-based multi-drug rules (R08, R10, R18, R19). Evaluated at query time, nothing is pre-expanded.
MATCH (d0:ActiveIngredient) WHERE d0.name IN $basket
OPTIONAL MATCH (d0)-[:ALIAS_OF]->(u:ActiveIngredient)
OPTIONAL MATCH (v:ActiveIngredient)-[:ALIAS_OF]->(d0)
WITH [z IN collect(DISTINCT d0) + collect(DISTINCT u) + collect(DISTINCT v) WHERE z IS NOT NULL] AS fam
MATCH (k:ClassRule)-[q:REQUIRES_CLASS]->(c:DrugClass)
OPTIONAL MATCH (i:ActiveIngredient)-[:MEMBER_OF]->(c) WHERE i IN fam
WITH k, q, c, collect(DISTINCT i.name) AS hits
WITH k, collect({class: c.name, needed: q.min_count, hits: hits}) AS reqs
WHERE all(r IN reqs WHERE size(r.hits) >= r.needed)
RETURN k.id AS rule, k.name AS name, k.severity AS severity, k.finding_type AS finding_type,
       k.clinical_effect AS effect, k.management AS management, reqs AS matched_classes;
// Q2c. Basket check, named n-ary interactions (arity >= 3). Fires only when EVERY member is in the basket.
// :param basket => ['atorvastatin','darunavir','ritonavir']
MATCH (d0:ActiveIngredient) WHERE d0.name IN $basket
OPTIONAL MATCH (d0)-[:ALIAS_OF]->(u:ActiveIngredient)
OPTIONAL MATCH (v:ActiveIngredient)-[:ALIAS_OF]->(d0)
WITH [z IN collect(DISTINCT d0) + collect(DISTINCT u) + collect(DISTINCT v) WHERE z IS NOT NULL | z.name] AS fam
MATCH (x:Interaction) WHERE x.arity >= 3
MATCH (x)-[:INVOLVES]->(m:ActiveIngredient)
WITH x, collect(m.name) AS members, fam
WHERE all(n IN members WHERE n IN fam)
OPTIONAL MATCH (x)-[:CITES_SOURCE]->(s:Source)
RETURN x.id AS interaction_id, members, x.severity AS severity,
       x.type AS type, x.clinical_effect AS effect, x.management AS management, x.severity_note AS note,
       collect(DISTINCT s.url) AS sources
ORDER BY CASE severity WHEN 'Contraindicated' THEN 0 WHEN 'Major' THEN 1 WHEN 'Moderate' THEN 2 ELSE 3 END;
// Q3. Named-drug count per severity for a basket (quick triage)
MATCH (d0:ActiveIngredient) WHERE d0.name IN $basket
OPTIONAL MATCH (d0)-[:ALIAS_OF]->(u:ActiveIngredient)
OPTIONAL MATCH (v:ActiveIngredient)-[:ALIAS_OF]->(d0)
WITH [z IN collect(DISTINCT d0) + collect(DISTINCT u) + collect(DISTINCT v) WHERE z IS NOT NULL] AS fam
UNWIND fam AS a
MATCH (a)-[r:INTERACTS_WITH]->(b:ActiveIngredient)
WHERE b IN fam
MATCH (x:Interaction {id: r.interaction_id})
RETURN r.severity AS severity, count(*) AS pairs
ORDER BY CASE severity WHEN 'Contraindicated' THEN 0 WHEN 'Major' THEN 1 WHEN 'Moderate' THEN 2 ELSE 3 END, pairs DESC;
// Q4a. Therapeutic duplication: active products sharing one ingredient
// :param drug => 'diclofenac'
// R221: the name resolves through ALIAS_OF, so asking about the base lists the products that carry its salts.
MATCH (d0:ActiveIngredient {name: $drug})
OPTIONAL MATCH (d0)-[:ALIAS_OF]->(u:ActiveIngredient)
OPTIONAL MATCH (v:ActiveIngredient)-[:ALIAS_OF]->(d0)
WITH [z IN collect(DISTINCT d0) + collect(DISTINCT u) + collect(DISTINCT v) WHERE z IS NOT NULL] AS fam
UNWIND fam AS d
MATCH (d)<-[:CONTAINS]-(p:Product)
WHERE p.status_group = 'active'
RETURN DISTINCT p.medicine_id, p.name_en, p.manufacturer, p.dosage_form, p.route, p.price_egp
ORDER BY p.name_en;
// Q4b. Therapeutic duplication inside a patient's product list
// :param ids => ['EGM-000595','EGM-000874']
// R221: products are grouped by the substance's canonical home, so a base and its salt count as one duplication.
MATCH (p:Product)-[:CONTAINS]->(i:ActiveIngredient)
WHERE p.medicine_id IN $ids
OPTIONAL MATCH (i)-[:ALIAS_OF]->(u:ActiveIngredient)
WITH coalesce(u, i) AS home, collect(DISTINCT p.name_en) AS products
WHERE size(products) > 1
RETURN home.name AS duplicated_substance, products;
// Q5a. Product-level conflicts between different products in a list, route-aware since R120.
// :param ids => ['EGM-000202','EGM-009909']
// R221: both products' ingredients expand through ALIAS_OF, so a salt on one label meets the base's row.
MATCH (p1:Product)-[:CONTAINS]->(s1:ActiveIngredient)
WHERE p1.medicine_id IN $ids
OPTIONAL MATCH (s1)-[:ALIAS_OF]->(u1:ActiveIngredient)
OPTIONAL MATCH (v1:ActiveIngredient)-[:ALIAS_OF]->(s1)
WITH p1, s1, [z IN collect(DISTINCT u1) + collect(DISTINCT v1) WHERE z IS NOT NULL] AS ex1
WITH p1, [s1] + ex1 AS fam1
MATCH (p2:Product)-[:CONTAINS]->(s2:ActiveIngredient)
WHERE p2.medicine_id IN $ids AND p1.medicine_id < p2.medicine_id
OPTIONAL MATCH (s2)-[:ALIAS_OF]->(u2:ActiveIngredient)
OPTIONAL MATCH (v2:ActiveIngredient)-[:ALIAS_OF]->(s2)
WITH p1, fam1, p2, s2, [z IN collect(DISTINCT u2) + collect(DISTINCT v2) WHERE z IS NOT NULL] AS ex2
WITH p1, fam1, p2, [s2] + ex2 AS fam2
MATCH (a:ActiveIngredient)-[r:INTERACTS_WITH]-(b:ActiveIngredient)
WHERE (a IN fam1 AND b IN fam2) OR (a IN fam2 AND b IN fam1)
MATCH (x:Interaction {id: r.interaction_id})
WHERE (x.route_scope = 'any'
   OR (x.route_scope = 'systemic' AND p1.route IN ['oral','parenteral','rectal'] AND p2.route IN ['oral','parenteral','rectal'])
   OR (p1.route IN split(x.route_scope, '+') AND p2.route IN split(x.route_scope, '+')))
RETURN p1.name_en AS product_1, p1.route AS route_1, a.name AS ingredient_1,
       p2.name_en AS product_2, p2.route AS route_2, b.name AS ingredient_2,
       x.severity AS severity,
       x.route_scope AS row_applies_to, x.clinical_effect AS effect, x.management AS management
ORDER BY CASE severity WHEN 'Contraindicated' THEN 0 WHEN 'Major' THEN 1 WHEN 'Moderate' THEN 2 ELSE 3 END;
// Q5b. Class-based multi-drug rules over the ingredients of a product list (run Q2b with this basket)
// :param ids => ['EGM-005663','EGM-000683']
// R221: the basket is built from the products' ingredients expanded through ALIAS_OF, so a salt reaches the class
// its base belongs to (sodium fusidate on the label, systemic_fusidic_acid on the base).
MATCH (p:Product)-[:CONTAINS]->(s:ActiveIngredient)
WHERE p.medicine_id IN $ids
OPTIONAL MATCH (s)-[:ALIAS_OF]->(u:ActiveIngredient)
OPTIONAL MATCH (v:ActiveIngredient)-[:ALIAS_OF]->(s)
WITH collect(DISTINCT s) + collect(DISTINCT u) + collect(DISTINCT v) AS raw
WITH [z IN raw WHERE z IS NOT NULL] AS fam
MATCH (k:ClassRule)-[q:REQUIRES_CLASS]->(c:DrugClass)
OPTIONAL MATCH (m:ActiveIngredient)-[:MEMBER_OF]->(c) WHERE m IN fam
WITH k, q, c, collect(DISTINCT m.name) AS hits
WITH k, collect({class: c.name, needed: q.min_count, hits: hits}) AS reqs
WHERE all(r IN reqs WHERE size(r.hits) >= r.needed)
RETURN k.id AS rule, k.name AS name, k.severity AS severity, reqs AS matched_classes;
// Q6. Active products that conflict with a named product (by name prefix), worst first.
// :param name => 'coumadin'
// R221: both sides expand through ALIAS_OF, so a product carrying a salt meets a row recorded on its base.
MATCH (p:Product)-[:CONTAINS]->(s1:ActiveIngredient)
WHERE toLower(p.name_en) STARTS WITH toLower($name)
OPTIONAL MATCH (s1)-[:ALIAS_OF]->(u1:ActiveIngredient)
OPTIONAL MATCH (v1:ActiveIngredient)-[:ALIAS_OF]->(s1)
WITH p, [z IN collect(DISTINCT s1) + collect(DISTINCT u1) + collect(DISTINCT v1) WHERE z IS NOT NULL] AS fam1
MATCH (o:Product)-[:CONTAINS]->(s2:ActiveIngredient)
WHERE o.status_group = 'active' AND o <> p
OPTIONAL MATCH (s2)-[:ALIAS_OF]->(u2:ActiveIngredient)
OPTIONAL MATCH (v2:ActiveIngredient)-[:ALIAS_OF]->(s2)
WITH p, fam1, o, [z IN collect(DISTINCT s2) + collect(DISTINCT u2) + collect(DISTINCT v2) WHERE z IS NOT NULL] AS fam2
MATCH (a:ActiveIngredient)-[r:INTERACTS_WITH]-(b:ActiveIngredient)
WHERE (a IN fam1 AND b IN fam2) OR (a IN fam2 AND b IN fam1)
MATCH (x:Interaction {id: r.interaction_id})
WHERE (x.route_scope = 'any'
   OR (x.route_scope = 'systemic' AND p.route IN ['oral','parenteral','rectal'] AND o.route IN ['oral','parenteral','rectal'])
   OR (p.route IN split(x.route_scope, '+') AND o.route IN split(x.route_scope, '+')))
RETURN p.name_en AS product, a.name AS ingredient, o.name_en AS conflicting_product, o.route AS route,
       b.name AS conflicting_ingredient, x.severity AS severity,
       x.clinical_effect AS effect
ORDER BY CASE severity WHEN 'Contraindicated' THEN 0 WHEN 'Major' THEN 1 WHEN 'Moderate' THEN 2 ELSE 3 END, conflicting_product
LIMIT 200;
// Q7a. Ingredients contraindicated or to avoid/caution for a condition (any condition name from conditions.csv).
// :param condition => 'Pregnancy'
// :param scope => 'patient_population'   // or 'all', or 'label_specific', or 'drug_specific'
// R220: the name is matched case-insensitively and resolved through SUBSUMES, so a canonical name (Asthma,
// Glaucoma, Peptic ulcer, Heart disease, Renal Impairment, Pediatric, ...) answers with every narrower node
// mapped onto it, and a label's own wording still answers on its own. Sources come from the row's
// ConditionRow, one CITES_SOURCE hop per cited source.
// R229l: the shipped query test runs this logic over the CSVs, SUBSUMES hop included, and asserts that G6PD
// Deficiency answers with the Migranil rows; a query taking $condition without the hop fails the run.
MATCH (canon:Condition)
WHERE toLower(canon.name) = toLower($condition)
OPTIONAL MATCH (canon)-[:SUBSUMES]->(sub:Condition)
WITH canon, [s IN collect(sub) WHERE s IS NOT NULL] AS subs
UNWIND ([canon] + subs) AS c
MATCH (i:ActiveIngredient)-[x:CONTRAINDICATED_IN|CAUTION_IN]->(c)
WHERE $scope = 'all' OR c.scope = $scope
OPTIONAL MATCH (cr:ConditionRow {row_key: x.row_key})-[:CITES_SOURCE]->(src:Source)
// F6: the condition edge carries only row_key, so the superseded flag lives on the ConditionRow it points at.
// A row with no ConditionRow node carries no flag and stays visible.
WITH i, c, x, cr, src WHERE cr IS NULL OR $include_superseded OR cr.superseded_by IS NULL
// R229m: one row per ingredient, with every matched condition node collected. A canonical name and a mapped
// duplicate node are two real rows from two labels, and both are listed, but the ingredient is returned once,
// so a count of ingredients is not inflated by the SUBSUMES hop.
WITH i, collect(DISTINCT c.name) AS conditions_matched,
     collect(DISTINCT CASE type(x) WHEN 'CONTRAINDICATED_IN' THEN 'Contraindicated' ELSE x.level END) AS levels,
     collect(DISTINCT x.route_scope) AS row_scopes, collect(DISTINCT x.origin) AS origins,
     collect(DISTINCT x.evidence_basis) AS evidence_bases, collect(DISTINCT x.reason) AS reasons,
     collect(DISTINCT src.id) AS source_ids, collect(DISTINCT src.url) AS source_urls
RETURN i.name AS ingredient, size(conditions_matched) AS statements, conditions_matched, levels,
       row_scopes, origins, evidence_bases, reasons, source_ids, source_urls
ORDER BY CASE WHEN 'Contraindicated' IN levels THEN 0 ELSE 2 END, ingredient;

// Q7b. Active products affected for a condition, route-aware
// R221: the product's ingredients expand through ALIAS_OF, so a product carrying a salt gets its base's condition rows.
// R229l: the shipped query test runs this query too and asserts Migranil (EGM-014162) is returned for
// G6PD Deficiency, through analgine -> dipyrone on the product side and the label-wording node on the condition side.
MATCH (canon:Condition)
WHERE toLower(canon.name) = toLower($condition)
OPTIONAL MATCH (canon)-[:SUBSUMES]->(sub:Condition)
WITH canon, [s IN collect(sub) WHERE s IS NOT NULL] AS subs
UNWIND ([canon] + subs) AS c
MATCH (p:Product)-[:CONTAINS]->(s0:ActiveIngredient)
WHERE p.status_group = 'active'
OPTIONAL MATCH (s0)-[:ALIAS_OF]->(u:ActiveIngredient)
OPTIONAL MATCH (v:ActiveIngredient)-[:ALIAS_OF]->(s0)
WITH p, s0, c, [z IN collect(DISTINCT u) + collect(DISTINCT v) WHERE z IS NOT NULL] AS ex
UNWIND ([s0] + ex) AS i
MATCH (i)-[x:CONTRAINDICATED_IN|CAUTION_IN]->(c)
WHERE x.route_scope = 'any'
   OR (x.route_scope = 'systemic' AND p.route IN ['oral','parenteral','rectal'])
   OR p.route IN split(x.route_scope, '+')
// R229m: one row per product and ingredient. Before this, a product matched through the canonical condition row
// and through a mapped duplicate node came back twice (dipyrone's products did, on all six mapped conditions),
// so any product count taken from this query was eleven rows high for a mapped condition. The condition nodes and
// the sources are collected rather than dropped, so both statements stay visible on one row.
OPTIONAL MATCH (cr:ConditionRow {row_key: x.row_key})-[:CITES_SOURCE]->(src:Source)
// F6: same rule as Q7a, the flag is on the ConditionRow the edge points at.
WITH p, i, c, x, cr, src WHERE cr IS NULL OR $include_superseded OR cr.superseded_by IS NULL
WITH p, i, collect(DISTINCT c.name) AS conditions_matched,
     collect(DISTINCT CASE type(x) WHEN 'CONTRAINDICATED_IN' THEN 'Contraindicated' ELSE x.level END) AS levels,
     collect(DISTINCT x.route_scope) AS row_scopes, collect(DISTINCT x.evidence_basis) AS evidence_bases,
     collect(DISTINCT src.id) AS source_ids
RETURN p.medicine_id, p.name_en, p.route, i.name AS ingredient, size(conditions_matched) AS statements,
       conditions_matched, levels, row_scopes, evidence_bases, source_ids
ORDER BY CASE WHEN 'Contraindicated' IN levels THEN 0 ELSE 2 END, p.name_en
LIMIT 500;
// Q7c. All condition restrictions for one product
// :param id => 'EGM-001207'
// R221: the product's ingredients expand through ALIAS_OF before the condition rows are read.
MATCH (p:Product {medicine_id: $id})-[:CONTAINS]->(s0:ActiveIngredient)
OPTIONAL MATCH (s0)-[:ALIAS_OF]->(u:ActiveIngredient)
OPTIONAL MATCH (v:ActiveIngredient)-[:ALIAS_OF]->(s0)
WITH s0, [z IN collect(DISTINCT u) + collect(DISTINCT v) WHERE z IS NOT NULL] AS ex
UNWIND ([s0] + ex) AS i
OPTIONAL MATCH (i)-[x:CONTRAINDICATED_IN|CAUTION_IN]->(c:Condition)
OPTIONAL MATCH (cr:ConditionRow {row_key: x.row_key})
WITH i, c, x, cr WHERE cr IS NULL OR $include_superseded OR cr.superseded_by IS NULL
RETURN i.name AS ingredient, c.name AS condition, c.scope AS condition_scope,
       CASE type(x) WHEN 'CONTRAINDICATED_IN' THEN 'Contraindicated' ELSE x.level END AS level,
       CASE WHEN coalesce(x.trimester, '') = '' THEN 'unspecified' ELSE x.trimester END AS trimester,
       x.route_scope AS row_applies_to, x.origin AS origin,
       x.reason AS reason, x.evidence_basis AS evidence_basis;
// Q7d. The condition nodes worth showing a clinician, with the narrow label-wording nodes filtered out
// :param scope => 'patient_population'
// R272: `$scope = 'all'` is a special case, the same one Q7a carries. No Condition node has scope 'all', so the
// shipped default of 'all' filtered every row away and the query returned zero at its own default, which a reader
// takes for no data. With the special case, the shipped default answers with every scope and a named scope still
// narrows it.
MATCH (c:Condition)<-[x:CONTRAINDICATED_IN|CAUTION_IN]-(i:ActiveIngredient)
WHERE $scope = 'all' OR c.scope = $scope
OPTIONAL MATCH (cr:ConditionRow {row_key: x.row_key})
WITH c, x, i, cr WHERE cr IS NULL OR $include_superseded OR cr.superseded_by IS NULL
RETURN c.category AS category, c.name AS condition, count(DISTINCT i) AS ingredients,
       sum(CASE WHEN type(x) = 'CONTRAINDICATED_IN' THEN 1 ELSE 0 END) AS contraindicated_rows
ORDER BY category, ingredients DESC;

// Q8. Two rows for one pair: the same two ingredients with different mechanisms from different labels.
// :param drug => 'digoxin'
MATCH (d0:ActiveIngredient {name: $drug})
OPTIONAL MATCH (d0)-[:ALIAS_OF]->(u:ActiveIngredient)
OPTIONAL MATCH (v:ActiveIngredient)-[:ALIAS_OF]->(d0)
WITH [z IN collect(DISTINCT d0) + collect(DISTINCT u) + collect(DISTINCT v) WHERE z IS NOT NULL] AS fam
UNWIND fam AS d
MATCH (d)<-[:INVOLVES]-(x:Interaction)
WITH x.pair_key AS pair_key, collect(DISTINCT x) AS rows
WHERE size(rows) > 1
UNWIND rows AS x
MATCH (x)-[:INVOLVES]->(m:ActiveIngredient)
OPTIONAL MATCH (x)-[:CITES_SOURCE]->(s:Source)
RETURN pair_key, x.id AS interaction_id, x.severity AS severity,
       x.type AS type, x.mechanism AS mechanism, x.route_scope AS route_scope,
       collect(DISTINCT s.id) AS sources
ORDER BY pair_key, severity;
// Q9. Route audit: which rows are restricted, and which products they therefore do and do not reach
// :param drug => 'betamethasone'
MATCH (d0:ActiveIngredient {name: $drug})
OPTIONAL MATCH (d0)-[:ALIAS_OF]->(u:ActiveIngredient)
OPTIONAL MATCH (v:ActiveIngredient)-[:ALIAS_OF]->(d0)
WITH [z IN collect(DISTINCT d0) + collect(DISTINCT u) + collect(DISTINCT v) WHERE z IS NOT NULL] AS fam
UNWIND fam AS d
MATCH (d)<-[:INVOLVES]-(x:Interaction)
RETURN x.route_scope AS row_applies_to, x.severity AS severity,
       count(*) AS rows
ORDER BY rows DESC;
MATCH (d0:ActiveIngredient {name: $drug})
OPTIONAL MATCH (d0)-[:ALIAS_OF]->(u:ActiveIngredient)
OPTIONAL MATCH (v:ActiveIngredient)-[:ALIAS_OF]->(d0)
WITH [z IN collect(DISTINCT d0) + collect(DISTINCT u) + collect(DISTINCT v) WHERE z IS NOT NULL] AS fam
UNWIND fam AS d
MATCH (d)<-[:CONTAINS]-(p:Product)
RETURN p.route AS product_route, count(DISTINCT p) AS products ORDER BY products DESC;
// Q10. The absence side, which had no consumer before R269: for a name, what the graph records that it does NOT have,
// and which source establishes that. Traverses ActiveIngredient -> Absence -> Source, so the absence layer answers a
// question instead of sitting in the database unread.
// :param absence_name => 'levetiracetam'
// R272: this block was labelled Q8 when R269 added it, and Q8 is the label the "two rows for one pair" query has
// carried since R221, so anything selecting a query by label could not tell them apart. It also shared $name with Q6,
// whose default is a brand, so it returned zero at the shipped default; it takes $absence_name now.
// Structural limit, and it is permanent: the 62 Absence nodes that carry no ABSENCE_RECORD edge can never appear
// here. They name composites (pseudoephedrine+fexofenadine, clindamycin+erythromycin) that have no single
// ActiveIngredient node, and this query starts from one. V126 counts those 62 and says so; no_documented_interaction_found.csv
// is the only place they are readable as records.
MATCH (i:ActiveIngredient)-[:ABSENCE_RECORD]->(a:Absence)-[:ABSENCE_EVIDENCE]->(s:Source)
WHERE toLower(i.name) CONTAINS toLower($absence_name)
RETURN i.name AS ingredient, a.absence_id AS absence_id, a.finding AS finding, s.id AS source_id, s.name AS source
ORDER BY ingredient, absence_id;

// ============================================================
// OPTIONAL: property existence constraints on the two family properties (R220)
// Neo4j Community 5.x rejects REQUIRE ... IS NOT NULL, so these two statements are kept commented out of the
// load: V116 holds both properties to a closed set on any edition, and the indexes in section 0 carry the query
// performance. On Enterprise, uncomment and run them once after the load.
// CREATE CONSTRAINT interaction_type_family_exists IF NOT EXISTS FOR (x:Interaction) REQUIRE x.type_family IS NOT NULL;
// CREATE CONSTRAINT interaction_evidence_family_exists IF NOT EXISTS FOR (x:Interaction) REQUIRE x.evidence_family IS NOT NULL;

// ---- Absence records (R229r)
// R274, before you read any absence as evidence: a blank register page is the register's throttle signal, not an
// absence, and the two look identical. One search per 12 seconds minimum, a blanked term retried up to three times
// before it is left owed, and a blank never recorded as a negative. The measurement and the rule are in the
// decision record of 2026-12-10
// under R274. A zero taken through a throttled session is not evidence and does not belong in this file.
// An absence is how a reader tells "checked and nothing found" from "never checked", so the records are in the
// graph and not only in a CSV. Every row carries the source of the search that establishes it; the copy in
// neo4j_import/ is generated from audit/no_documented_interaction_found.csv at build time, because LOAD CSV
// cannot read outside the import directory.
LOAD CSV WITH HEADERS FROM 'file:///no_documented_interaction_found.csv' AS r
MERGE (a:Absence {absence_id: r.absence_id})
  SET a.ingredient = r.ingredient, a.finding = r.finding, a.batch = r.batch,
      a.source_id = r.source_id, a.note = r.note,
      // F2, R440: only three findings mean "we searched and found nothing documented". The rest are statuses of
      // the register search itself (not indexed, not in the register, record without a leaflet) and a reader who
      // treats them as "no interaction exists" is reading a coverage gap as a clinical finding. The boolean is
      // derived here, from the finding, so a query can default to the 475 that mean it and widen deliberately.
      a.is_documented_absence = (r.finding IN ['no_documented_interaction_found', 'documented_absence',
                                               'absence_from_eu_us_sources'])
WITH a, r
MATCH (i:ActiveIngredient {name: r.ingredient})
MERGE (i)-[:ABSENCE_RECORD]->(a);

// The record's own evidence edge (R229u). The source_id property alone cannot be joined from, so an Absence that
// names its search could still be unreachable from that search. One edge per row, and the row carries one id.
LOAD CSV WITH HEADERS FROM 'file:///no_documented_interaction_found.csv' AS r
MATCH (a:Absence {absence_id: r.absence_id}), (s:Source {id: r.source_id})
MERGE (a)-[:ABSENCE_EVIDENCE]->(s);

// F2/R440. ABSENCE_FOR_PAIR: the absence records that name a combination, and only those.
// 61 Absence nodes name composites that have no single ActiveIngredient node, so no ingredient query can ever
// reach them. 20 of them are exactly two existing ingredient names joined by '+', all with the finding
// no_documented_interaction_found; those 20 get an edge to BOTH members (40 edges). The other 41 stay unlinked on
// purpose: they name lists or conditional groups ('zinc (other drugs)', 'melatonin (CYP3A substrates)'), and a
// query cannot tell which members a reader means. R442 sweep: two records that named a pair in prose
// ('paliperidone with lithium', 'haloperidol with warfarin') now carry the '+' form the loader reads, and
// 'carbocisteine' now carries the vocabulary spelling 'carbocysteine', so all three reach their ingredient. A pair absence is surfaced only when BOTH members are present,
// because a combination's absence says nothing about either drug alone.
LOAD CSV WITH HEADERS FROM 'file:///no_documented_interaction_found.csv' AS r
WITH r, split(r.ingredient, '+') AS parts
WHERE size(parts) = 2 AND r.finding = 'no_documented_interaction_found'
WITH r, trim(parts[0]) AS n1, trim(parts[1]) AS n2
MATCH (i1:ActiveIngredient {name: n1})
MATCH (i2:ActiveIngredient {name: n2})
MATCH (a:Absence {absence_id: r.absence_id})
MERGE (a)-[:ABSENCE_FOR_PAIR]->(i1)
MERGE (a)-[:ABSENCE_FOR_PAIR]->(i2)
SET a.is_pair_absence = true, a.pair_members = [n1, n2];

// V126. Absence nodes in the graph. This counts NODES, not records that reach an ingredient, and it used to carry the
// V124 label as well, which made one number mean two things.
// MATCH (a:Absence) RETURN count(a); // 1,095 absence nodes (R229s removed four self-contradictory records and kept five whose absence row is the evidence for their status; R229u split twelve rows that carried a semicolon list of source ids into one row each, which added 15)
// MATCH (a:Absence) WHERE NOT (a)<-[:ABSENCE_RECORD]-(:ActiveIngredient) RETURN count(a); // 61 nodes carry no ingredient edge: they name composites such as clindamycin+erythromycin, which were never single ingredient nodes. 1,034 of the 1,095 are reachable from an ingredient.

// V125. Absence nodes that cannot reach their Source in one hop (R229u). The earlier form of this check asked only
// whether source_id was blank, so twelve rows carrying 'S161;S162' passed it while no join from Absence to Source
// resolved for them - a check that measured the wrong thing. It now asks what the graph needs.
// MATCH (a:Absence) WHERE NOT (a)-[:ABSENCE_EVIDENCE]->(:Source) RETURN count(a); // 0 rows

// Not loaded, and why (R229r): ingredient_alias_map.csv is a working file whose decisions are already carried by
// ingredient_salt_synonym_map.csv, which the loader reads; loading both would give the graph two alias mechanisms
// that can disagree. near_duplicate_decisions.csv records pairs the graph deliberately does not join, so it is a
// decision log rather than graph content.

// ---- 12z (R286). Moved to the end of the file: the Absence nodes are created in section 12, so a source edge for
// them has to be drawn after they exist. Placed before the condition canonicalisation it matched nothing, which
// V126 caught on the first reload.
// Every citing node now reaches its Source through one edge type, CITES_SOURCE: interaction rows, condition rows,
// class rules and absence records. R442 finished that consolidation - interaction rows and class rules used to
// carry a second, parallel edge for the same source under another name, so the graph held each of those links
// twice. One edge type means a provenance traversal cannot under-report by following the wrong one.
LOAD CSV WITH HEADERS FROM 'file:///interactions.csv' AS r
MATCH (x:Interaction {id: r.id})
UNWIND split(r.source_ids, ';') AS sid
WITH x, trim(sid) AS sid WHERE sid <> ''
MATCH (s:Source {id: sid})
MERGE (x)-[:CITES_SOURCE]->(s);

MATCH (a:Absence)-[:ABSENCE_EVIDENCE]->(s:Source)
MERGE (a)-[:CITES_SOURCE]->(s);

// V126 MATCH (a:Absence) WHERE NOT (a)-[:ABSENCE_EVIDENCE]->(:Source) RETURN count(a);  // 0 [measured on the R442 load]
// V127 MATCH (s:Source) WHERE NOT (s)<-[:CITES_SOURCE|ABSENCE_EVIDENCE|ALIAS_OF]-() RETURN count(s);  // 43 [measured on the R442 load]

MATCH (k:ClassRule)-[:CITES_SOURCE]->(s:Source)
MERGE (k)-[:CITES_SOURCE]->(s);

// R442: a class rule's source edge is drawn by the loader itself (section 6), so the repair pass above is a no-op
// that stays for the case where a rule's source arrives later. Interaction rows are the same: section 2b draws it.

// ---- 13a (R293). Brief-schema properties. (:ActiveIngredient {name, atc_code, class}) is the shape his brief
// queries; class lived only behind MEMBER_OF, so it was null on every node. It is materialised here from the
// MEMBER_OF edges, and the DrugClass nodes and the edge stay exactly as they were.
MATCH (i:ActiveIngredient)-[:MEMBER_OF]->(c:DrugClass)
WITH i, collect(DISTINCT c.id) AS cs
SET i.class = cs[0], i.class_all = cs;

// The citation edges carry the evidence that earned them: the source, the level as the CSV states it, and the
// trimester where the row has one. Without these a query on CONTRAINDICATED_IN could not separate Avoid from
// Caution and could not reach a source at all.
MATCH (cr:ConditionRow)-[:FOR_INGREDIENT]->(i:ActiveIngredient)
MATCH (i)-[e:CONTRAINDICATED_IN|CAUTION_IN {row_key: cr.row_key}]->(:Condition)
OPTIONAL MATCH (cr)-[:CITES_SOURCE]->(s:Source)
WITH e, cr, collect(DISTINCT s.id) AS sids
SET e.source_id = sids[0], e.source_ids_all = sids, e.level = cr.level, e.severity = cr.level, e.trimester = cr.trimester,
    e.quotation = cr.quotation, e.quotation_section = cr.quotation_section,
    e.source_tier = cr.source_tier, e.tier_number = toInteger(cr.tier_number);

// ---- 13b (R293). Source tier on every Source node, so a query can tell a national regulator label from a
// secondary compilation without a lookup table. tier1 = FDA/DailyMed/openFDA, EMA, MHRA/emc/BNF, EDA, Health
// Canada, TGA, Medsafe; secondary = drugs.com, Medscape, DrugCentral, MIMS; other = anything else.
LOAD CSV WITH HEADERS FROM 'file:///sources.csv' AS r
MATCH (s:Source {id: r.id})
SET s.source_tier = r.source_tier, s.source_kind = r.source_kind, s.tier_reason = r.tier_reason, s.tier_number = toInteger(r.tier_number);

// A node with no MEMBER_OF edge has no class known; it says so rather than leaving null, because his brief's
// query reads (:ActiveIngredient {class}) and a null is indistinguishable from a modelling failure.
MATCH (i:ActiveIngredient) WHERE i.class IS NULL SET i.class = 'unclassified';

// ---- 14 (R294). The conflict register his brief asks for: when sources disagree, both are recorded. Each row is a
// :Conflict node carrying both claims, the resolution and its basis, and an ABOUT edge to the ingredient it concerns
// where the ingredient is a node. The register is populated from the rows where a source was replaced or a code was
// ruled on; it is not a claim that no other disagreement exists.
LOAD CSV WITH HEADERS FROM 'file:///conflict_register.csv' AS r
MERGE (cf:Conflict {conflict_id: r.conflict_id})
SET cf.kind = r.kind, cf.subject_type = r.subject_type, cf.subject_key = r.subject_key,
    cf.claim_a_source = r.claim_a_source, cf.claim_a_statement = r.claim_a_statement,
    cf.claim_b_source = r.claim_b_source, cf.claim_b_statement = r.claim_b_statement,
    cf.resolution = r.resolution, cf.basis = r.basis, cf.revision = r.revision,
    cf.condition = r.condition
WITH r, cf
OPTIONAL MATCH (i:ActiveIngredient {name: r.ingredient})
FOREACH (_ IN CASE WHEN i IS NULL THEN [] ELSE [1] END | MERGE (cf)-[:ABOUT]->(i));

// V129 MATCH (c:Conflict) RETURN count(c);  // 171 [measured on the R442 load]

// ---- 13d (R298). A row that still rests only on a secondary source says so on the node, with the reason, so the
// final state can report how many rows are weaker than the brief and why without joining anything.
LOAD CSV WITH HEADERS FROM 'file:///interactions.csv' AS r
MATCH (x:Interaction {id: r.id})
SET x.secondary_only = (r.secondary_only = 'true'), x.secondary_only_reason = r.secondary_only_reason,
    x.match_type = r.match_type, x.match_class = r.match_class, x.resourcing_state = r.resourcing_state,
    x.derivation = r.derivation, x.derivation_basis = r.derivation_basis, x.quotation_section = r.quotation_section,
    x.label_polarity = r.label_polarity,
    x.quotation_status = r.quotation_status, x.quotation_form = r.quotation_form, x.quotation_check = r.quotation_check, x.food_rule = r.food_rule;

// ---- 13c (R296). A row's tier is the strictest tier its evidence reaches, carried on the row itself so a reader
// does not have to traverse to a Source to find out what the row rests on.
LOAD CSV WITH HEADERS FROM 'file:///interactions.csv' AS r
MATCH (x:Interaction {id: r.id})
SET x.source_tier = r.source_tier, x.tier_number = toInteger(r.tier_number);

// ---- 19b (R440, F10). Coverage per ingredient name, derived from the rows themselves, so a caller does not have
// to infer "nothing known" from an empty result. Three values and no fourth:
//   covered        at least one interaction row names this ingredient
//   absence_only   no interaction row, but the absence layer has a record for it
//   not_covered    neither. This is a gap in the dataset, never a statement of safety.
// The denominator is every ActiveIngredient name, which is what makes the split meaningful.
MATCH (i:ActiveIngredient)
OPTIONAL MATCH (i)<-[:INVOLVES]-(x:Interaction)
WITH i, count(x) AS rows
OPTIONAL MATCH (i)-[:ABSENCE_RECORD]->(a:Absence)
WITH i, rows, count(a) AS absence_records
SET i.coverage_rows = rows,
    i.absence_records = absence_records,
    i.coverage_status = CASE WHEN rows > 0 THEN 'covered'
                             WHEN absence_records > 0 THEN 'absence_only'
                             ELSE 'not_covered' END;

// ---- 19c (R440, F10). One node that answers "how old is this, and what is it" without a reader having to guess
// from file dates. data_as_of is the day the graph was loaded, written at load time so it cannot drift from the
// data the way a sentence in a README does.
MERGE (m:Meta {id: 'build'})
SET m.build = 'R442', m.status = 'experimental research build',
    m.not_clinically_validated = true,
    m.note = 'Experimental research output. Not clinically validated. Not medical advice. A name with no row is a gap in this dataset, not a statement of safety.';

// data_as_of is the latest date_accessed in the graph, not the day of the load: a load date says when the file was
// read, and a reader asking "how old is this" is asking about the sources.
MATCH (m:Meta {id: 'build'})
MATCH (s:Source)
WITH m, max(s.date_accessed) AS latest
SET m.data_as_of = latest, m.data_as_of_basis = 'max(Source.date_accessed)';

// ---- 19d (R440, F8). Product-level honesty flags, after every edge exists.
// F8(a) 5,598 of the 9,924 non-medicine products carry fewer product-ingredient rows than the delivered file lists,
//       so any interaction count taken from them is an underestimate. The ratio is stored so a result can say so.
// F8(b) availability: cancelled, illegal_import, withdrawal, not_available_yet, hospitals_only and hospital_price
//       products are not ordinary stock, and a user-facing list must not present them as if they were.
// F8(c) a medicine whose actives are "not declared in source" has no ingredients to check, so it can never be
//       reported as having no interactions: it is cannot_check.
MATCH (p:Product)
OPTIONAL MATCH (p)-[:CONTAINS]->(i:ActiveIngredient)
WITH p, count(DISTINCT i) AS mapped, toInteger(coalesce(p.ingredients_count, '0')) AS listed
SET p.ingredients_mapped = mapped,
    p.ingredients_mapped_ratio = CASE WHEN listed > 0 THEN toFloat(mapped) / listed ELSE null END,
    p.ingredients_mapping_incomplete = (listed > 0 AND mapped < listed),
    p.availability_flag = CASE coalesce(p.availability_status_source, p.availability_status)
        WHEN 'cancelled' THEN 'cancelled'
        WHEN 'illegal_import' THEN 'illegal_import'
        WHEN 'withdrawal' THEN 'withdrawal'
        WHEN 'not_available_yet' THEN 'not_available_yet'
        WHEN 'hospitals_only' THEN 'hospitals_only'
        WHEN 'hospital_price' THEN 'hospital_price'
        ELSE 'normal' END,
    p.actives_not_declared = toLower(coalesce(p.active_ingredients, '')) CONTAINS 'not declared';

// ---- 19e (R440, F5). The alias pass again, at the end of the load.
// Section 7b runs before every ingredient node exists: it can only join names that section 3 created as interaction
// members, so a spelling variant that reaches the graph only through a product mapping was silently skipped - the
// three near-duplicate rows added in R440 (omega-3, myo inositol, avocado soybean unsaponifiables) produced no edge
// at all while the run still exited 0. Re-running the same MERGE here, after every node exists, is idempotent and
// closes that gap without touching the earlier pass.
LOAD CSV WITH HEADERS FROM 'file:///ingredient_salt_synonym_map.csv' AS r
WITH r WHERE r.review = 'ok'
MATCH (a:ActiveIngredient {name: r.alias})
MATCH (c:ActiveIngredient {name: r.canonical})
MERGE (a)-[x:ALIAS_OF]->(c)
SET x.kind = r.kind, x.resolve_rows = r.resolve_rows, x.basis = r.basis,
    x.alias_product_count = toInteger(r.alias_product_count),
    x.canonical_product_count = toInteger(r.canonical_product_count), x.review = r.review;

// ---- 20. How much is recorded against each product (R436). After every edge exists, so the count is of this load.
MATCH (p:Product)-[:CONTAINS]->(:ActiveIngredient)-[ir:INTERACTS_WITH]-(:ActiveIngredient)
WITH p, count(DISTINCT ir) AS n SET p.recorded_interactions = n;

// ---- 21 (R442). in_interaction_graph, computed from the loaded graph instead of read from ingredients.csv.
// A name is in the graph when an interaction row has it as a member, when a contraindication or caution row names
// it, when a class rule the graph carries requires one of its classes, or when the alias map joins it to a name
// that qualifies. The flag used to be typed into the CSV and had drifted from the rows: four names carried it with
// nothing behind them (climazole, climbazole, methylcobalamin, pentosan) and 38 names that do have a row did not.
// V12 reports the total and V130 checks the CSV column against the computed value on every load.
MATCH (i:ActiveIngredient)
OPTIONAL MATCH (i)<-[:INVOLVES]-(x:Interaction)
WITH i, count(x) AS member_rows
OPTIONAL MATCH (i)-[cc:CONTRAINDICATED_IN|CAUTION_IN]->(:Condition)
WITH i, member_rows, count(cc) AS condition_rows
OPTIONAL MATCH (i)-[:MEMBER_OF]->(c:DrugClass)<-[:REQUIRES_CLASS]-(:ClassRule)
WITH i, member_rows, condition_rows, count(DISTINCT c) AS rule_classes
SET i.in_interaction_graph = (member_rows > 0 OR condition_rows > 0 OR rule_classes > 0);

// A salt, ester, hydrate, vitamer or spelling variant holds no rows of its own: the alias map sends a reader to
// the canonical name that does. Both ends therefore carry the flag, and the flag has to travel across a star of
// aliases, not just one hop: sodium chloride is a member of interaction rows and points at sodium, and sodium is
// in turn the target of nine other spellings that hold no rows at all. One pass sets the canonical from the member
// and leaves the member's siblings behind, because the WHERE is evaluated before the SET applies, so the statement
// runs twice. There is no alias chain (V117 checks it), so two passes settle every star. V130 is the check that
// catches it if this ever stops being enough.
MATCH (a:ActiveIngredient)-[:ALIAS_OF]-(b:ActiveIngredient)
WHERE a.in_interaction_graph OR b.in_interaction_graph
SET a.in_interaction_graph = true, b.in_interaction_graph = true;

MATCH (a:ActiveIngredient)-[:ALIAS_OF]-(b:ActiveIngredient)
WHERE a.in_interaction_graph OR b.in_interaction_graph
SET a.in_interaction_graph = true, b.in_interaction_graph = true;

// V131 MATCH (a:ActiveIngredient)-[:ALIAS_OF]->(c:ActiveIngredient) WITH a, count(DISTINCT c) AS n WHERE n > 1 RETURN count(a);  // 0 [measured on the R442 load]

// V130 LOAD CSV WITH HEADERS FROM 'file:///ingredients.csv' AS r MATCH (i:ActiveIngredient {name: r.name}) WHERE i.in_interaction_graph <> toBoolean(r.in_interaction_graph) RETURN count(i);  // 0 [measured on the R442 load]

// ---- 12. search keys: one phonetic key per product name, both scripts (R443)
// Built in Python (scripts/make_search_keys.py) because the folding table is easier to read and to test there than
// in Cypher, and because the same function has to run on the query side. The key is the consonant skeleton: vowels
// carry the spelling, consonants carry the name. The Arabic key is the transliteration of the Arabic name into the
// same alphabet, which is what lets a Latin typing reach an Arabic-only product (banadol -> بنادول).
LOAD CSV WITH HEADERS FROM 'file:///product_search_keys.csv' AS r
CALL {
  WITH r
  MATCH (p:Product {medicine_id: r.medicine_id})
  SET p.key_en = r.key_en, p.key_ar = r.key_ar, p.key_actives = r.key_actives, p.key_tokens = r.key_tokens
} IN TRANSACTIONS OF 5000 ROWS;

CREATE INDEX product_key_en IF NOT EXISTS FOR (p:Product) ON (p.key_en);
CREATE INDEX product_key_ar IF NOT EXISTS FOR (p:Product) ON (p.key_ar);
CREATE INDEX product_key_actives IF NOT EXISTS FOR (p:Product) ON (p.key_actives);
