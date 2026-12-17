// F10/R442: up to three names close to one the graph does not hold, for a "did you mean" line.
//
// Spelling tolerance without inventing a match: a candidate shares the first three characters, or the typed name
// sits inside a longer name, and the closest by length is offered first. Nothing here is used to answer a question;
// it only helps a reader retype the name.
// :param name => 'paracetmol'
WITH toLower(trim($name)) AS q, left(toLower(trim($name)), 3) AS head
MATCH (i:ActiveIngredient)
WHERE size(q) >= 3
  AND (left(toLower(i.name), 3) = head OR toLower(i.name) CONTAINS q OR q CONTAINS toLower(i.name))
RETURN i.name AS name, size(i.name) AS name_length
ORDER BY abs(size(i.name) - size(q)), name
LIMIT 3;
