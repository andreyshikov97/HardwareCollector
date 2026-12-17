# -*- coding: utf-8 -*-
"""Assemble the HwCollector 1.0.1 presentation from part modules."""
import glob
import importlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from deck_lib import Deck  # noqa: E402

OUT = os.path.join(HERE, "HwCollector-1.0.1.pptx")


def collect_slides():
    funcs = {}
    for path in sorted(glob.glob(os.path.join(HERE, "part*.py"))):
        name = os.path.splitext(os.path.basename(path))[0]
        mod = importlib.import_module(name)
        for attr in dir(mod):
            if attr.startswith("s") and len(attr) == 3 and attr[1:].isdigit():
                funcs[attr] = getattr(mod, attr)
    return [funcs[k] for k in sorted(funcs)]


def main():
    slides = collect_slides()
    d = Deck()
    d.total_pages = len(slides)
    for i, fn in enumerate(slides, 1):
        fn(d)
    d.prs.save(OUT)
    print(f"Saved {OUT}: {len(slides)} slides, {os.path.getsize(OUT)} bytes")


if __name__ == "__main__":
    main()
