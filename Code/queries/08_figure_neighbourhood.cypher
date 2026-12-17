// 08 - the neighbourhood used for the graph figure in the project document and the SRS.
// Captured from Neo4j Browser 4.4.28 against the graph this folder loads: 13 nodes, 12 relationships.
// LIMIT is explicit so the picture matches what the query returns. Browser clips long captions inside a bubble;
// that is Browser's own rendering, not an edit.
MATCH (i:ActiveIngredient {name:'warfarin'})-[r:INTERACTS_WITH]-(o:ActiveIngredient)
WHERE size(o.name) <= 12
RETURN i, r, o
LIMIT 12;
