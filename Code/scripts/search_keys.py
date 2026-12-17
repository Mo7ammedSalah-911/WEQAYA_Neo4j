#!/usr/bin/env python3
"""Phonetic and transliteration keys for WEQAYA product search.

One algorithm, applied to Latin text and to Arabic text transliterated to Latin, so a Latin
typing and an Arabic name meet on the same key. The key keeps the consonant skeleton only:
vowels carry little of a drug name and everything of a spelling, and dropping them is what
makes banadol, panadol and بنادول collide.
"""
import re
import unicodedata

AR_FOLD = {'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ٱ': 'ا', 'ة': 'ه', 'ى': 'ي', 'ؤ': 'و', 'ئ': 'ي'}
AR_TASHKEEL = '\u064b\u064c\u064d\u064e\u064f\u0650\u0651\u0652\u0653\u0654\u0655\u0670\u0640'

# Arabic letter -> Latin skeleton letter (many-to-one on purpose)
AR2LAT = {
    'ا': 'A', 'ب': 'B', 'ت': 'T', 'ث': 'S', 'ج': 'G', 'ح': 'H', 'خ': 'K', 'د': 'D',
    'ذ': 'Z', 'ر': 'R', 'ز': 'Z', 'س': 'S', 'ش': 'S', 'ص': 'S', 'ض': 'D', 'ط': 'T',
    'ظ': 'Z', 'ع': 'A', 'غ': 'G', 'ف': 'F', 'ق': 'K', 'ك': 'K', 'ل': 'L', 'م': 'M',
    'ن': 'N', 'ه': 'H', 'و': 'W', 'ي': 'Y', 'ء': '', 'ﻻ': 'L',
}

LAT_FOLD = [
    ('ph', 'F'), ('th', 'T'), ('sh', 'S'), ('ch', 'K'), ('kh', 'K'), ('gh', 'G'),
    ('ck', 'K'), ('qu', 'K'), ('x', 'KS'), ('c', 'S'), ('q', 'K'), ('p', 'B'),
    ('v', 'F'), ('j', 'G'), ('y', 'Y'), ('w', 'W'), ('z', 'Z'), ('e', 'E'), ('i', 'I'),
    ('o', 'O'), ('u', 'U'), ('a', 'A'),
]
VOWELS = set('AEIOU')


def arabic_to_latin(text):
    out = []
    for ch in text:
        if ch in AR_TASHKEEL:
            continue
        ch = AR_FOLD.get(ch, ch)
        if ch in AR2LAT:
            out.append(AR2LAT[ch])
        elif ch.isascii():
            out.append(ch.upper())
    return ''.join(out)


def fold_latin(text):
    t = unicodedata.normalize('NFKD', text)
    t = ''.join(c for c in t if not unicodedata.combining(c))
    t = t.upper()
    for a, b in LAT_FOLD:
        t = t.replace(a.upper(), b)
    return t


def key_of(text):
    """Consonant skeleton of one name, in the same alphabet for Arabic and Latin input."""
    if text is None:
        return ''
    text = text.strip()
    if not text:
        return ''
    # a leading Arabic definite article is grammar, not part of the name: الباراسيتامول and باراسيتامول are one drug
    stripped = text
    if stripped.startswith('ال') and len(stripped) > 3:
        stripped = stripped[2:]
    elif stripped.lower().startswith('al') and len(stripped) > 4 and not stripped[2:3].isupper():
        stripped = stripped[2:]
    latin = arabic_to_latin(stripped)
    folded = fold_latin(latin)
    skeleton = ''.join(c for i, c in enumerate(folded)
                       if c.isalpha() and c not in VOWELS and not (i > 0 and c in 'WY'))
    # collapse repeats: "BNDL" from "banadol" and "bannadol" alike
    out = []
    for c in skeleton:
        if not out or out[-1] != c:
            out.append(c)
    return ''.join(out)


if __name__ == '__main__':
    samples = ['paracetamol', 'paracetmol', 'panadol', 'panadl', 'بنادول', 'باراسيتامول',
               'banadol', 'augmentin', 'أوجمنتين', 'فيتامين', 'vitamin', 'amoxicillin', 'أموكسيسيلين']
    for s in samples:
        print(f'{s:16s} -> {key_of(s)}')
