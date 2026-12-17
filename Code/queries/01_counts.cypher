// What the database contains. Expected values are in MANIFEST.counts.
MATCH (n) RETURN count(n) AS nodes;
MATCH (x:Interaction) RETURN count(x) AS interaction_rows;
MATCH (cr:ConditionRow) RETURN count(cr) AS condition_rows;
MATCH (s:Source) RETURN count(s) AS sources;
