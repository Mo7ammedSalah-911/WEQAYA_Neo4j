// Every claim row in the graph, with the source it cites and the sentence it rests on. Nothing is filtered out and
// nothing is summarised: this is the whole graph, one line per row.
MATCH (n) WHERE n:ConditionRow OR n:Interaction
OPTIONAL MATCH (s:Source) WHERE s.id = n.quotation_source_id
RETURN coalesce(n.row_key, n.id) AS row_key,
       CASE WHEN n:Interaction THEN 'interaction' ELSE 'condition_row' END AS row_type,
       coalesce(n.level, n.severity) AS level_or_severity,
       coalesce(n.quotation_source_id, '') AS source_id,
       coalesce(s.name, '') AS source_name,
       coalesce(s.url, '') AS source_url,
       coalesce(n.quotation_section, '') AS section,
       coalesce(n.quotation, '') AS quotation
ORDER BY row_type, row_key;
