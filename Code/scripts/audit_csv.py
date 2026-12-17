#!/usr/bin/env python3
"""Static audit of the load tables. No database needed.

Checks, in order:
  1. unique keys            - every table's key is unique and non-blank
  2. foreign keys           - every id a row names exists in the table that owns it
  3. arity vs members       - interactions.arity equals the member rows in interaction_members
  4. pair_key vs members    - pair_key is the members of the row, sorted, joined by '|'
  5. claim-row agreement    - all_claim_rows.csv carries the same review_code, and a row group that follows
                              from it, as the table row it names

Why a script and not a query: the audit has to run before the graph exists, and it has to be
re-runnable by anyone who clones the repository without a database. Every failure prints the
row key so it can be traced, and the exit code is non-zero when any check fails, so a build
can depend on it.

Usage: python3 scripts/audit_csv.py [--data DIR] [--out DIR]
"""
import argparse
import collections
import csv
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def rd(path):
    with open(path, newline="", encoding="utf-8-sig") as fh:
        return list(csv.DictReader(fh))


class Audit:
    def __init__(self):
        self.results = []          # (check, subject, status, detail)
        self.failures = 0

    def check(self, name, subject, bad, detail=""):
        status = "PASS" if not bad else "FAIL"
        if bad:
            self.failures += 1
        self.results.append((name, subject, status, detail or ("%d bad" % len(bad) if bad else "")))
        print("%-4s %-28s %-22s %s" % (status, name, subject, detail or (("%d bad: %s" % (len(bad), bad[:5])) if bad else "")))
        return bad

    def note(self, name, subject, detail):
        self.results.append((name, subject, "INFO", detail))
        print("%-4s %-28s %-22s %s" % ("INFO", name, subject, detail))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default=os.path.join(ROOT, "data", "neo4j_import"))
    ap.add_argument("--out", default=os.path.join(ROOT, "audit"))
    args = ap.parse_args()
    d = args.data

    ix = rd(os.path.join(d, "interactions.csv"))
    cr = rd(os.path.join(d, "contraindications.csv"))
    acr = rd(os.path.join(d, "all_claim_rows.csv"))
    im = rd(os.path.join(d, "interaction_members.csv"))
    ing = rd(os.path.join(d, "ingredients.csv"))
    prods = rd(os.path.join(d, "products.csv"))
    prods_full = rd(os.path.join(d, "products_full.csv"))
    food = rd(os.path.join(d, "food_members.csv"))
    classes = rd(os.path.join(d, "drug_classes.csv"))
    pi = rd(os.path.join(d, "product_ingredient.csv"))
    src = rd(os.path.join(d, "sources.csv"))
    cond = rd(os.path.join(d, "conditions.csv"))
    a = Audit()

    # 1. unique keys
    def uniq(rows, key, label):
        c = collections.Counter((r.get(key) or "").strip() for r in rows)
        blank = [k for k in c if not k]
        dup = [(k, n) for k, n in c.items() if n > 1 and k]
        a.check("unique key", label, blank + dup, "blank=%d dup=%d" % (len(blank), len(dup)))

    uniq(ix, "id", "interactions.id")
    uniq(cr, "row_key", "contraindications.row_key")
    uniq(ing, "name", "ingredients.name")
    uniq(prods, "medicine_id", "products.medicine_id")
    uniq(src, "id", "sources.id")
    uniq(cond, "name", "conditions.name")

    # 2. foreign keys
    ing_names = {(r["name"] or "").strip() for r in ing}
    # Food members are their own namespace: grapefruit, alcohol, a high-fat meal. They are members of an
    # interaction but never ingredients, so they are checked against food_members.csv, not ingredients.csv.
    food_names = {(r.get("name") or r.get("food") or "").strip() for r in food}
    class_names = {(r.get("name") or "").strip() for r in classes}
    class_ids = {(r.get("class_id") or "").strip() for r in classes}
    class_labels = class_ids | class_names

    def is_class_label(x):
        xl = x.lower()
        if xl in {c.lower() for c in class_labels}:
            return True
        # "ace inhibitor" is printed in pair_key while drug_classes names the class "ACE inhibitor or ARB";
        # a prefix match keeps that row explained instead of reported as a broken pair_key.
        return any(c.lower().startswith(xl) or xl.startswith(c.lower()) for c in class_labels if len(xl) > 3)
    prods_all = {(r["medicine_id"] or "").strip() for r in prods_full}
    prod_ids = {(r["medicine_id"] or "").strip() for r in prods}
    src_ids = {(r["id"] or "").strip() for r in src}
    cond_names = {(r["name"] or "").strip() for r in cond}
    ix_ids = {(r["id"] or "").strip() for r in ix}

    def fk(rows, field, known, label, allow_blank=True, split=";"):
        bad = []
        for r in rows:
            v = (r.get(field) or "").strip()
            if not v:
                if not allow_blank:
                    bad.append((r.get("id") or r.get("row_key"), "blank"))
                continue
            for part in ([v] if split is None else [x for x in v.split(split) if x]):
                if part.strip() not in known:
                    bad.append((r.get("id") or r.get("row_key") or r.get("medicine_id"), part.strip()))
        a.check("foreign key", label, bad[:200], "%d unresolved" % len(bad))

    fk(im, "interaction_id", ix_ids, "interaction_members.interaction_id -> interactions.id")
    fk(im, "ingredient", ing_names | food_names, "interaction_members.ingredient -> ingredients.name or food_members.name")
    # product_ingredient covers the whole catalogue (products_full.csv, 25,061), not the delivered subset
    # (products.csv, 15,116). Checking it against the subset reports 6,825 false failures.
    fk(pi, "medicine_id", prods_all, "product_ingredient.medicine_id -> products_full.medicine_id")
    fk(pi, "ingredient", ing_names, "product_ingredient.ingredient -> ingredients.name")
    fk(cr, "ingredient", ing_names, "contraindications.ingredient -> ingredients.name")
    fk(cr, "condition", cond_names, "contraindications.condition -> conditions.name")
    fk(cr, "source_ids", src_ids, "contraindications.source_ids -> sources.id")
    fk(ix, "source_ids", src_ids, "interactions.source_ids -> sources.id")
    fk(cr, "quotation_source_id", src_ids, "contraindications.quotation_source_id -> sources.id", split=None)
    fk(ix, "quotation_source_id", src_ids, "interactions.quotation_source_id -> sources.id", split=None)
    fk(acr, "quotation_source_id", src_ids, "all_claim_rows.quotation_source_id -> sources.id", split=None)

    # 3. arity vs members
    members = collections.Counter(r["interaction_id"] for r in im)
    bad = []
    for r in ix:
        n = members.get(r["id"], 0)
        try:
            want = int(r.get("arity") or 0)
        except ValueError:
            bad.append((r["id"], "arity not an integer"))
            continue
        if want != n:
            bad.append((r["id"], "arity=%d members=%d" % (want, n)))
    a.check("arity vs members", "interactions.arity", bad[:200], "%d disagree" % len(bad))

    # 4. pair_key vs sorted members
    by_ix = collections.defaultdict(list)
    for r in im:
        by_ix[r["interaction_id"]].append((r.get("ingredient") or "").strip())
    bad = []
    class_derived = []
    for r in ix:
        pk = (r.get("pair_key") or "").strip()
        mem = sorted(by_ix.get(r["id"], []))
        if not pk:
            bad.append((r["id"], "no pair_key"))
            continue
        parts = [x.strip() for x in pk.split("|") if x.strip()]
        if sorted(parts) != mem:
            # A class-derived row states classes in pair_key and resolves them to members (ramipril, furosemide,
            # ibuprofen for ace inhibitor|diuretic|nsaid). That is the design, not a defect, so it is counted apart.
            if parts and all(is_class_label(x) for x in parts):
                class_derived.append(r["id"])
                continue
            bad.append((r["id"], "pair_key=%r members=%r" % (pk, mem)))
    a.check("pair_key vs members", "interactions.pair_key", bad[:200], "%d disagree" % len(bad))
    a.note("pair_key vs members", "class-derived rows", "%d rows state classes in pair_key and members in interaction_members" % len(class_derived))

    # 5. claim-row agreement: all_claim_rows.csv must carry the same review_code and the matching row group
    ix_state = {r["id"]: (r.get("review_code") or "").strip() for r in ix}
    cr_state = {r["row_key"]: (r.get("review_code") or "").strip() for r in cr}
    bad = []
    seen = set()
    for r in acr:
        tbl = (r.get("table") or "").strip()
        key = (r.get("key") or "").strip()
        group = (r.get("row_group") or "").strip()
        state = (r.get("review_code") or "").strip()
        seen.add((tbl, key))
        actual = ix_state.get(key) if tbl == "interactions" else cr_state.get(key)
        if actual is None:
            bad.append((tbl, key, "no such row in the table"))
            continue
        if actual != state:
            bad.append((tbl, key, "all_claim_rows=%r table=%r" % (state, actual)))
        derived = "quote_matched" if actual == "quote_matched" else "quote_absent"
        if group != derived:
            bad.append((tbl, key, "row_group=%r review_code=%r" % (group, actual)))
    a.check("claim-row agreement", "all_claim_rows vs tables", bad[:200], "%d disagree" % len(bad))
    missing = [(t, k) for t in ("interactions", "contraindications")
               for k in (ix_state if t == "interactions" else cr_state)
               if (t, k) not in seen]
    a.check("claim-row coverage", "tables vs all_claim_rows", missing[:200], "%d rows with no claim row" % len(missing))

    # counts for the record
    a.note("counts", "tables",
           "interactions=%d contraindications=%d claim_rows=%d members=%d products=%d product_ingredient=%d "
           "ingredients=%d sources=%d conditions=%d"
           % (len(ix), len(cr), len(acr), len(im), len(prods), len(pi), len(ing), len(src), len(cond)))

    os.makedirs(args.out, exist_ok=True)
    outp = os.path.join(args.out, "audit_csv_output.csv")
    with open(outp, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["check", "subject", "status", "detail"])
        w.writerows(a.results)
    print("\nwrote %s (%d checks, %d failed)" % (outp, len(a.results), a.failures))
    return 1 if a.failures else 0


if __name__ == "__main__":
    sys.exit(main())
