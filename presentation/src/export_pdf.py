# -*- coding: utf-8 -*-
"""Export the HwCollector 1.1.0 presentation to PDF via Microsoft PowerPoint."""
import os
import win32com.client as win32

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "HwCollector-1.1.0.pptx")
OUT = os.path.join(os.path.dirname(HERE), "HwCollector-1.1.0.pdf")

if os.path.exists(OUT):
    os.remove(OUT)

app = win32.Dispatch("PowerPoint.Application")
pres = None
try:
    pres = app.Presentations.Open(SRC, ReadOnly=True, Untitled=False, WithWindow=False)
    pres.SaveAs(OUT, 32)  # ppSaveAsPDF
finally:
    if pres is not None:
        try:
            pres.Close()
        except Exception:
            pass
    try:
        app.Quit()
    except Exception:
        pass

print("saved", OUT, os.path.getsize(OUT))
