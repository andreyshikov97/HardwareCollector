# -*- coding: utf-8 -*-
import os
from pptx import Presentation

HERE = os.path.dirname(os.path.abspath(__file__))
PPTX = os.path.join(HERE, 'HwCollector-1.0.3.pptx')
EMU = 914400
p = Presentation(PPTX)
sw, sh = p.slide_width / EMU, p.slide_height / EMU
n = len(p.slides)
print('size %.2f x %.2f, slides %d' % (sw, sh, n))
missing_footer, no_notes, oob = [], [], []
for idx, s in enumerate(p.slides, 1):
    texts = []
    for shape in s.shapes:
        if getattr(shape, 'has_text_frame', False):
            t = shape.text_frame.text.strip()
            if t:
                texts.append(t)
    joined = ' | '.join(texts)
    if ('/ %d' % n) not in joined:
        missing_footer.append(idx)
    notes = s.notes_slide.notes_text_frame.text.strip() if s.has_notes_slide else ''
    if not notes:
        no_notes.append(idx)
    for shape in s.shapes:
        if not getattr(shape, 'has_text_frame', False):
            continue
        t = shape.text_frame.text.strip()
        if not t:
            continue
        try:
            l = shape.left / EMU
            tp = shape.top / EMU
            w = shape.width / EMU
            h = shape.height / EMU
        except Exception:
            continue
        if l < -0.02 or tp < -0.02 or l + w > sw + 0.02 or tp + h > sh + 0.02:
            oob.append((idx, round(l, 2), round(tp, 2), round(l + w, 2), round(tp + h, 2), t.replace(chr(10), ' ')[:60]))
print('missing_footer:', missing_footer)
print('no_notes:', no_notes)
print('text_oob:', len(oob))
for x in oob[:50]:
    print('  ', x)
