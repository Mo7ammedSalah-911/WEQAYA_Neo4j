// What the graph holds, by row type and severity. One row per combination; nothing is filtered out.
MATCH (n) WHERE n:ConditionRow OR n:Interaction
RETURN CASE WHEN n:Interaction THEN 'interaction' ELSE 'condition_row' END AS row_type,
       coalesce(n.severity, n.level) AS severity_or_level,
       count(*) AS rows
ORDER BY row_type, rows DESC;
