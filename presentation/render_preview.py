# -*- coding: utf-8 -*-
"""Render pptx slides to PNG via Aspose.Slides (preview only)."""
import os
import sys
import aspose.slides as slides

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "HwCollector-1.0.1.pptx")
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

with slides.Presentation(SRC) as pres:
    n = len(pres.slides)
    for i in range(n):
        if only and (i + 1) not in only:
            continue
        s = pres.slides[i]
        bmp = s.get_image(1.25, 1.25)
        name = os.path.join(OUT, f"slide_{i+1:02d}.png")
        bmp.save(name, slides.ImageFormat.PNG)
    print("rendered", n if not only else len(only), "slides to", OUT)
