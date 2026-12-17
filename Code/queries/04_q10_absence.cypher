// Q10 from the archive's query library: what the graph records that it does NOT have for a name.
:param absence_name => 'levetiracetam';
// F2, R440: only the 475 records whose finding means "searched, nothing documented" answer the question "is there
// no interaction". The other 621 are statuses of the register search (not indexed, not in the register, record
// without a leaflet) and reading them as a clinical absence is reading a coverage gap as a finding. Default: the
// 475. Set include_coverage_statuses => true to see the rest, each labelled with its own finding.
:param include_coverage_statuses => false;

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
  AND (a.is_documented_absence = true OR $include_coverage_statuses)
RETURN i.name AS ingredient, a.absence_id AS absence_id, a.finding AS finding,
       a.is_documented_absence AS is_documented_absence, s.id AS source_id, s.name AS source
ORDER BY ingredient, absence_id;
