# -*- coding: utf-8 -*-
"""Render PDF pages to PNG previews via PyMuPDF (no watermarks)."""
import os
import sys
import fitz

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(os.path.dirname(HERE), "HwCollector-1.1.0.pdf")
OUT = os.path.join(HERE, "preview")
os.makedirs(OUT, exist_ok=True)

only = None
if len(sys.argv) > 1:
    only = set()
    for part in sys.argv[1].split(","):
        if "-" in part:
            a, b = part.split("-")
            only.update(range(int(a), int(b) + 1))
        else:
            only.add(int(part))

doc = fitz.open(SRC)
n = len(doc)
for i, page in enumerate(doc):
    if only and (i + 1) not in only:
        continue
    pix = page.get_pixmap(dpi=110)
    pix.save(os.path.join(OUT, f"slide_{i + 1:02d}.png"))
print("rendered", n if not only else len(only), "slides to", OUT)
