#!/usr/bin/env python3
"""Write data/neo4j_import/product_search_keys.csv: one phonetic key per product name, both scripts.

The key is the consonant skeleton (search_keys.key_of). The Arabic key is built from the Arabic
name through the transliteration table, so it sits in the same alphabet as the English key and a
Latin typing can reach an Arabic-only product.
"""
import csv, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from search_keys import key_of

def tokens(text):
    """Distinct consonant keys of the words in a name, space separated, so a short query key can match one word."""
    if not text:
        return ''
    parts = [key_of(w) for w in str(text).replace('|', ' ').replace('/', ' ').split()]
    seen, out = set(), []
    for k in parts:
        if len(k) >= 3 and k not in seen:
            seen.add(k)
            out.append(k)
    return ' '.join(out)

DATA = '/tmp/r442/Code/data/neo4j_import'
src = os.path.join(DATA, 'products_full.csv')
out = os.path.join(DATA, 'product_search_keys.csv')

rows = 0
with open(src, newline='', encoding='utf-8') as fh, open(out, 'w', newline='', encoding='utf-8') as oh:
    rd = csv.DictReader(fh)
    w = csv.writer(oh)
    w.writerow(['medicine_id', 'key_en', 'key_ar', 'key_actives', 'key_tokens'])
    for r in rd:
        en = ' '.join(x for x in (r.get('product_name_en', ''), r.get('name_en', '')) if x)
        ar = ' '.join(x for x in (r.get('product_name_ar', ''), r.get('name_ar', '')) if x)
        toks = ' '.join(x for x in (tokens(en), tokens(ar), tokens(r.get('active_ingredients', ''))) if x)
        w.writerow([r['medicine_id'], key_of(en), key_of(ar), key_of(r.get('active_ingredients', '')), toks])
        rows += 1
print('wrote', out, rows, 'rows')
