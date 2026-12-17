#!/usr/bin/env python3
"""Fail when a delivered PDF carries a page with almost nothing on it.

Why: the 13 release checks passed while the SRS cover had two title lines printed on top of each other and the
design document shipped two pages that held only a header and a footer. A text check reads characters, so a page
that a reader would call empty looked fine to every other check. This one counts what a reader would see.

A page is reported when it holds fewer than MIN_CHARS non-space characters. The cover of the SRS holds about 900,
the thinnest content page about 390, and a page with nothing but the header and footer about 45, so the threshold
sits well clear of both.

Needs a PDF text extractor: `pdftotext` (poppler) if it is on PATH, otherwise pypdf/PyPDF2. When neither exists the
check says so and exits 2, which the release runner reports as not executed rather than as a pass.
"""
import glob
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))          # the folder that holds Documents/
DOCS = os.path.join(ROOT, 'Documents')
MIN_CHARS = 200


def pages_with_pdftotext(path):
    out = subprocess.run(['pdftotext', path, '-'], capture_output=True, text=True, check=True).stdout
    pages = out.split('\f')
    # pdftotext ends the stream with a form feed, which would read as one more, empty page
    while pages and not pages[-1].strip():
        pages.pop()
    return pages


def pages_with_pypdf(path):
    try:
        from pypdf import PdfReader
    except ImportError:
        from PyPDF2 import PdfReader
    return [p.extract_text() or '' for p in PdfReader(path).pages]


def main():
    pdfs = sorted(glob.glob(os.path.join(DOCS, 'WEQAYA_*.pdf')))
    if not pdfs:
        print('no WEQAYA_*.pdf under Documents/, nothing to check')
        return 2
    if shutil.which('pdftotext'):
        reader = pages_with_pdftotext
    else:
        try:
            import pypdf  # noqa: F401
        except ImportError:
            try:
                import PyPDF2  # noqa: F401
            except ImportError:
                print('no PDF text extractor: install poppler-utils or pypdf')
                return 2
        reader = pages_with_pypdf

    bad = 0
    for path in pdfs:
        pages = reader(path)
        thin = []
        for i, text in enumerate(pages, 1):
            n = len(''.join(text.split()))
            if n < MIN_CHARS:
                thin.append((i, n))
        name = os.path.basename(path)
        if thin:
            bad += len(thin)
            print('%-58s %3d pages  THIN: %s' % (name, len(pages),
                  ', '.join('page %d (%d chars)' % t for t in thin)))
        else:
            print('%-58s %3d pages  every page carries at least %d characters' % (name, len(pages), MIN_CHARS))
    if bad:
        print('FAIL: %d page(s) below %d characters: a reader would see an empty page' % (bad, MIN_CHARS))
        return 1
    print('PASS: no page in the delivered PDFs is empty')
    return 0


if __name__ == '__main__':
    sys.exit(main())
