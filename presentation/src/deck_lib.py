# -*- coding: utf-8 -*-
"""Helper toolkit for the HwCollector presentation (python-pptx)."""
import os
import re
from pptx import Presentation
from pptx.util import Inches, Pt, Emu
from pptx.dml.color import RGBColor
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR, MSO_AUTO_SIZE
from pptx.enum.shapes import MSO_SHAPE, MSO_CONNECTOR
from pptx.oxml.ns import qn
from pptx.oxml import parse_xml

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, "assets")
NS = "http://schemas.openxmlformats.org/drawingml/2006/main"

FONT = "Segoe UI"
MONO = "Consolas"

C = {
    "navy": "0B1F3A",
    "navy2": "12304F",
    "navy3": "1B3A5C",
    "blue": "2563EB",
    "blue_dark": "1D4ED8",
    "sky": "0EA5E9",
    "teal": "0D9488",
    "cyan": "06B6D4",
    "green": "16A34A",
    "amber": "D97706",
    "orange": "EA580C",
    "red": "DC2626",
    "violet": "7C3AED",
    "pink": "DB2777",
    "text": "1E293B",
    "muted": "64748B",
    "faint": "94A3B8",
    "border": "E2E8F0",
    "light": "F1F5F9",
    "lightblue": "EAF2FF",
    "lightteal": "E6FFFA",
    "lightamber": "FEF3C7",
    "lightred": "FEE2E2",
    "lightgreen": "DCFCE7",
    "lightviolet": "EDE9FE",
    "white": "FFFFFF",
    "bg": "FFFFFF",
    "slate": "475569",
    "slate2": "334155",
    "row": "F8FAFC",
}

SLIDE_W = 13.333
SLIDE_H = 7.5
MARGIN = 0.62
CONTENT_W = SLIDE_W - 2 * MARGIN


def rgb(hexstr):
    return RGBColor.from_string(hexstr.lstrip("#"))


def _set_run(run, size=None, color=None, bold=None, italic=None, font=None, spacing=None):
    f = run.font
    if size is not None:
        f.size = Pt(size)
    if color is not None:
        f.color.rgb = rgb(color)
    if bold is not None:
        f.bold = bold
    if italic is not None:
        f.italic = italic
    if font is not None:
        f.name = font
    if spacing is not None:
        run._r.get_or_add_rPr().set("spc", str(int(spacing * 100)))


_TOKEN = re.compile(r"(\*\*|`)")


def fill_paragraph(p, text, size=13, color=None, bold=False, font=FONT,
                   code_color=None, align=None, line_spacing=None,
                   space_after=None, space_before=None, italic=False):
    color = color or C["text"]
    code_color = code_color or "0F766E"
    if align is not None:
        p.alignment = align
    if line_spacing is not None:
        p.line_spacing = line_spacing
    if space_after is not None:
        p.space_after = Pt(space_after)
    if space_before is not None:
        p.space_before = Pt(space_before)
    parts = _TOKEN.split(text)
    is_bold = False
    is_code = False
    for part in parts:
        if part == "**":
            is_bold = not is_bold
            continue
        if part == "`":
            is_code = not is_code
            continue
        if part == "":
            continue
        r = p.add_run()
        r.text = part
        _set_run(
            r,
            size=size - (0.6 if is_code else 0),
            color=(code_color if is_code else color),
            bold=(True if (is_bold or bold) else None),
            italic=(True if italic else None),
            font=(MONO if is_code else font),
        )
    return p


def style_bullet(p, char="•", color=None, marL=0.22, indent=-0.22):
    color = color or C["blue"]
    pPr = p._p.get_or_add_pPr()
    pPr.set("marL", str(int(Inches(marL))))
    pPr.set("indent", str(int(Inches(indent))))
    for tag in ("a:buClr", "a:buFont", "a:buChar", "a:buNone", "a:buSzPct"):
        for el in pPr.findall(qn(tag)):
            pPr.remove(el)
    buClr = parse_xml(f'<a:buClr xmlns:a="{NS}"><a:srgbClr val="{color}"/></a:buClr>')
    buSz = parse_xml(f'<a:buSzPct xmlns:a="{NS}" val="100000"/>')
    buFont = parse_xml(f'<a:buFont xmlns:a="{NS}" typeface="Arial"/>')
    buChar = parse_xml(f'<a:buChar xmlns:a="{NS}" char="{char}"/>')
    pPr.insert_element_before(buClr, "a:buSzPct", "a:buSzPts", "a:buFont", "a:buNone",
                              "a:buAutoNum", "a:buChar", "a:buBlip", "a:tabLst", "a:defRPr", "a:extLst")
    pPr.insert_element_before(buSz, "a:buSzPts", "a:buFont", "a:buNone",
                              "a:buAutoNum", "a:buChar", "a:buBlip", "a:tabLst", "a:defRPr", "a:extLst")
    pPr.insert_element_before(buFont, "a:buNone", "a:buAutoNum", "a:buChar", "a:buBlip",
                              "a:tabLst", "a:defRPr", "a:extLst")
    pPr.insert_element_before(buChar, "a:buBlip", "a:tabLst", "a:defRPr", "a:extLst")


def no_bullet(p):
    pPr = p._p.get_or_add_pPr()
    for tag in ("a:buChar", "a:buAutoNum", "a:buNone"):
        for el in pPr.findall(qn(tag)):
            pPr.remove(el)
    pPr.insert_element_before(parse_xml(f'<a:buNone xmlns:a="{NS}"/>'),
                              "a:tabLst", "a:defRPr", "a:extLst")


def textbox(slide, x, y, w, h, margin=0.0, anchor=MSO_ANCHOR.TOP):
    tb = slide.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(h))
    tf = tb.text_frame
    tf.word_wrap = True
    tf.auto_size = MSO_AUTO_SIZE.NONE
    tf.margin_left = Inches(margin)
    tf.margin_right = Inches(margin)
    tf.margin_top = Inches(margin)
    tf.margin_bottom = Inches(margin)
    tf.vertical_anchor = anchor
    return tb, tf


def add_text(slide, x, y, w, h, text, size=13, color=None, bold=False,
             align=PP_ALIGN.LEFT, anchor=MSO_ANCHOR.TOP, font=FONT,
             line_spacing=None, space_after=0, code_color=None, margin=0.0,
             italic=False):
    tb, tf = textbox(slide, x, y, w, h, margin=margin, anchor=anchor)
    lines = text.split("\n") if isinstance(text, str) else list(text)
    for i, line in enumerate(lines):
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        no_bullet(p)
        fill_paragraph(p, line, size=size, color=color, bold=bold, font=font,
                       code_color=code_color, align=align, line_spacing=line_spacing,
                       space_after=space_after, italic=italic)
    return tb


def add_bullets(slide, x, y, w, h, items, size=13, color=None, bullet_color=None,
                space_after=6, line_spacing=0.98, anchor=MSO_ANCHOR.TOP, margin=0.0,
                code_color=None):
    color = color or C["text"]
    bullet_color = bullet_color or C["blue"]
    tb, tf = textbox(slide, x, y, w, h, margin=margin, anchor=anchor)
    for i, item in enumerate(items):
        level = 0
        char = None
        if isinstance(item, dict):
            text = item["text"]
            level = item.get("level", 0)
            char = item.get("bullet")
            c = item.get("color", color)
            sz = item.get("size", size)
            sa = item.get("space_after", space_after)
            bcol = item.get("bullet_color", bullet_color)
        elif isinstance(item, (tuple, list)):
            level = item[0]
            text = item[1]
            c = color
            sz = size
            sa = space_after
            bcol = bullet_color
        else:
            text = item
            c = color
            sz = size
            sa = space_after
            bcol = bullet_color
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        if char is None:
            if level == 0:
                style_bullet(p, "•", bcol, marL=0.22, indent=-0.22)
            elif level == 1:
                style_bullet(p, "–", C["faint"], marL=0.52, indent=-0.2)
            else:
                no_bullet(p)
                pPr = p._p.get_or_add_pPr()
                pPr.set("marL", str(int(Inches(0.52))))
        else:
            if char == "":
                no_bullet(p)
            else:
                style_bullet(p, char, bcol, marL=0.22, indent=-0.22)
        fill_paragraph(p, text, size=sz, color=c, line_spacing=line_spacing,
                       space_after=sa, code_color=code_color)
    return tb


def set_alpha(shape, pct):
    """Set solid fill transparency: pct = opacity percent (0..100)."""
    spPr = shape.fill._xPr
    solid = spPr.find(qn("a:solidFill"))
    if solid is None:
        return
    clr = solid.find(qn("a:srgbClr"))
    if clr is None:
        return
    for el in clr.findall(qn("a:alpha")):
        clr.remove(el)
    clr.append(parse_xml(f'<a:alpha xmlns:a="{NS}" val="{int(pct * 1000)}"/>'))


def set_line_alpha(shape, pct):
    ln = shape.line._get_or_add_ln()
    solid = ln.find(qn("a:solidFill"))
    if solid is None:
        return
    clr = solid.find(qn("a:srgbClr"))
    if clr is None:
        return
    for el in clr.findall(qn("a:alpha")):
        clr.remove(el)
    clr.append(parse_xml(f'<a:alpha xmlns:a="{NS}" val="{int(pct * 1000)}"/>'))


def add_rect(slide, x, y, w, h, fill=None, line=None, line_w=0.75, radius=None,
             shape_type=MSO_SHAPE.RECTANGLE):
    if radius is not None:
        shape = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, Inches(x), Inches(y), Inches(w), Inches(h))
        try:
            shape.adjustments[0] = radius
        except Exception:
            pass
    else:
        shape = slide.shapes.add_shape(shape_type, Inches(x), Inches(y), Inches(w), Inches(h))
    if fill:
        shape.fill.solid()
        shape.fill.fore_color.rgb = rgb(fill)
    else:
        shape.fill.background()
    if line:
        shape.line.color.rgb = rgb(line)
        shape.line.width = Pt(line_w)
    else:
        shape.line.fill.background()
    shape.shadow.inherit = False
    return shape


def add_card(slide, x, y, w, h, fill=None, line=None, radius=0.08, line_w=0.75):
    return add_rect(slide, x, y, w, h, fill=fill or C["white"], line=line or C["border"],
                    line_w=line_w, radius=radius)


def add_accent_card(slide, x, y, w, h, accent=None, fill=None, line=None, bar="top",
                    radius=0.08):
    accent = accent or C["blue"]
    card = add_card(slide, x, y, w, h, fill=fill, line=line, radius=radius)
    if bar == "top":
        add_rect(slide, x + 0.02, y, w - 0.04, 0.07, fill=accent, radius=0.5)
    elif bar == "left":
        add_rect(slide, x, y + 0.02, 0.075, h - 0.04, fill=accent, radius=0.5)
    return card


def box(slide, x, y, w, h, title=None, sub=None, fill=None, line=None, title_color=None,
        sub_color=None, title_size=12, sub_size=9.5, align=PP_ALIGN.CENTER, radius=0.1,
        accent=None, accent_pos="left", line_w=0.75, title_bold=True, margin=0.1,
        anchor=MSO_ANCHOR.MIDDLE):
    fill = fill or C["white"]
    line = line or C["border"]
    title_color = title_color or C["navy"]
    sub_color = sub_color or C["muted"]
    shape = add_card(slide, x, y, w, h, fill=fill, line=line, radius=radius, line_w=line_w)
    if accent:
        if accent_pos == "left":
            add_rect(slide, x + 0.0, y + 0.03, 0.07, h - 0.06, fill=accent, radius=0.5)
        elif accent_pos == "top":
            add_rect(slide, x + 0.02, y, w - 0.04, 0.07, fill=accent, radius=0.5)
    if title or sub:
        tb, tf = textbox(slide, x + margin, y + 0.04, w - 2 * margin, h - 0.08,
                         anchor=anchor)
        first = True
        if title:
            p = tf.paragraphs[0]
            no_bullet(p)
            fill_paragraph(p, title, size=title_size, color=title_color, bold=title_bold,
                           align=align, line_spacing=0.95)
            first = False
        if sub:
            p = tf.paragraphs[0] if first else tf.add_paragraph()
            no_bullet(p)
            fill_paragraph(p, sub, size=sub_size, color=sub_color, align=align,
                           line_spacing=0.95, space_before=1.5)
    return shape


def add_chip(slide, x, y, w, h, text, fill=None, color=None, size=8.5, bold=True,
             radius=0.5, line=None, align=PP_ALIGN.CENTER):
    fill = fill or C["lightblue"]
    color = color or C["blue"]
    shape = add_rect(slide, x, y, w, h, fill=fill, line=line, radius=radius)
    tb, tf = textbox(slide, x + 0.03, y, w - 0.06, h, anchor=MSO_ANCHOR.MIDDLE)
    p = tf.paragraphs[0]
    no_bullet(p)
    fill_paragraph(p, text, size=size, color=color, bold=bold, align=align)
    return shape


def add_kpi(slide, x, y, w, h, value, label, color=None, fill=None, sub=None,
            value_size=28, label_size=9.5, bar=True):
    color = color or C["blue"]
    fill = fill or C["white"]
    add_card(slide, x, y, w, h, fill=fill, line=C["border"], radius=0.09)
    if bar:
        add_rect(slide, x + 0.02, y, w - 0.04, 0.065, fill=color, radius=0.5)
    add_text(slide, x + 0.12, y + 0.12, w - 0.24, 0.5, value, size=value_size, color=color,
             bold=True, line_spacing=0.9)
    add_text(slide, x + 0.12, y + 0.12 + value_size / 72.0 + 0.06, w - 0.24,
             h - (value_size / 72.0) - 0.16, label, size=label_size, color=C["muted"],
             line_spacing=0.95)
    if sub:
        add_text(slide, x + 0.12, y + h - 0.32, w - 0.24, 0.24, sub, size=8, color=C["faint"])


def arrow_right(slide, x, y, w, h, color=None):
    color = color or C["blue"]
    s = slide.shapes.add_shape(MSO_SHAPE.RIGHT_ARROW, Inches(x), Inches(y), Inches(w), Inches(h))
    s.fill.solid()
    s.fill.fore_color.rgb = rgb(color)
    s.line.fill.background()
    s.shadow.inherit = False
    return s


def arrow_down(slide, x, y, w, h, color=None):
    color = color or C["blue"]
    s = slide.shapes.add_shape(MSO_SHAPE.DOWN_ARROW, Inches(x), Inches(y), Inches(w), Inches(h))
    s.fill.solid()
    s.fill.fore_color.rgb = rgb(color)
    s.line.fill.background()
    s.shadow.inherit = False
    return s


def chevron(slide, x, y, w, h, text, fill=None, color=None, size=11, bold=True):
    fill = fill or C["blue"]
    color = color or C["white"]
    s = slide.shapes.add_shape(MSO_SHAPE.CHEVRON, Inches(x), Inches(y), Inches(w), Inches(h))
    s.fill.solid()
    s.fill.fore_color.rgb = rgb(fill)
    s.line.fill.background()
    s.shadow.inherit = False
    tf = s.text_frame
    tf.word_wrap = True
    tf.margin_left = Inches(0.12)
    tf.margin_right = Inches(0.04)
    tf.margin_top = Inches(0.02)
    tf.margin_bottom = Inches(0.02)
    tf.vertical_anchor = MSO_ANCHOR.MIDDLE
    p = tf.paragraphs[0]
    fill_paragraph(p, text, size=size, color=color, bold=bold, align=PP_ALIGN.CENTER,
                   line_spacing=0.92)
    return s


def num_circle(slide, x, y, d, num, fill=None, color=None, size=12):
    fill = fill or C["blue"]
    color = color or C["white"]
    s = slide.shapes.add_shape(MSO_SHAPE.OVAL, Inches(x), Inches(y), Inches(d), Inches(d))
    s.fill.solid()
    s.fill.fore_color.rgb = rgb(fill)
    s.line.fill.background()
    s.shadow.inherit = False
    tf = s.text_frame
    tf.margin_left = 0
    tf.margin_right = 0
    tf.margin_top = 0
    tf.margin_bottom = 0
    tf.vertical_anchor = MSO_ANCHOR.MIDDLE
    p = tf.paragraphs[0]
    fill_paragraph(p, str(num), size=size, color=color, bold=True, align=PP_ALIGN.CENTER,
                   line_spacing=0.9)
    return s


def add_line(slide, x1, y1, x2, y2, color=None, width=1.25):
    color = color or C["border"]
    conn = slide.shapes.add_connector(MSO_CONNECTOR.STRAIGHT, Inches(x1), Inches(y1),
                                      Inches(x2), Inches(y2))
    conn.line.color.rgb = rgb(color)
    conn.line.width = Pt(width)
    return conn


def add_code(slide, x, y, w, h, lines, size=9.5, title=None, fill=None, line=None,
             text_color=None, line_spacing=0.98, padding=0.14):
    fill = fill or C["navy"]
    line = line or C["navy3"]
    text_color = text_color or "E2E8F0"
    add_card(slide, x, y, w, h, fill=fill, line=line, radius=0.07)
    top = y + padding
    if title:
        add_text(slide, x + padding, y + 0.07, w - 2 * padding, 0.22, title, size=8,
                 color="94A3B8", bold=True, font=FONT)
        top = y + 0.32
    tb, tf = textbox(slide, x + padding, top, w - 2 * padding, h - (top - y) - 0.08,
                     anchor=MSO_ANCHOR.TOP)
    if isinstance(lines, str):
        lines = lines.split("\n")
    for i, line_item in enumerate(lines):
        if isinstance(line_item, tuple):
            txt, col = line_item
        else:
            txt, col = line_item, text_color
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        no_bullet(p)
        r = p.add_run()
        r.text = txt if txt else " "
        _set_run(r, size=size, color=col, font=MONO, bold=None)
        p.line_spacing = line_spacing
        p.space_after = Pt(0)


def _set_cell_border(cell, side, color=None, width=0.75):
    tcPr = cell._tc.get_or_add_tcPr()
    tag = "a:ln" + side
    for el in tcPr.findall(qn(tag)):
        tcPr.remove(el)
    if color is None:
        xml = f'<{tag} xmlns:a="{NS}" w="0"><a:noFill/></{tag}>'
    else:
        xml = (f'<{tag} xmlns:a="{NS}" w="{int(width * 12700)}" cap="flat" cmpd="sng" algn="ctr">'
               f'<a:solidFill><a:srgbClr val="{color}"/></a:solidFill>'
               f'<a:prstDash val="solid"/></{tag}>')
    el = parse_xml(xml)
    order = ["a:lnL", "a:lnR", "a:lnT", "a:lnB", "a:lnTlToBr", "a:lnBlToTr", "a:cell3D",
             "a:noFill", "a:solidFill", "a:gradFill", "a:blipFill", "a:pattFill", "a:grpFill",
             "a:headers", "a:extLst"]
    idx = order.index(tag)
    successors = [qn(t) for t in order[idx + 1:]]
    inserted = False
    for child in list(tcPr):
        if child.tag in successors:
            child.addprevious(el)
            inserted = True
            break
    if not inserted:
        tcPr.append(el)


def add_table(slide, x, y, w, col_widths, rows, header=True, header_fill=None,
              header_color=None, font_size=9.5, header_size=9.5, row_h=0.32,
              header_h=0.36, zebra=True, colors=None, aligns=None, bold_cols=(),
              row_heights=None, first_col_bold=False, cell_margin=0.06, radius=None,
              border_color=None, body_color=None, header_align=None, valign=MSO_ANCHOR.MIDDLE,
              line_spacing=0.95, fills=None):
    """rows includes header row when header=True. col_widths in inches."""
    colors = colors or {}
    fills = fills or {}
    aligns = aligns or []
    border_color = border_color or C["border"]
    header_fill = header_fill or C["navy"]
    header_color = header_color or C["white"]
    body_color = body_color or C["text"]
    nrows = len(rows)
    ncols = len(rows[0])
    total_h = sum(row_heights) if row_heights else (header_h if header else 0) + row_h * (nrows - (1 if header else 0))
    gf = slide.shapes.add_table(nrows, ncols, Inches(x), Inches(y), Inches(w), Inches(total_h))
    tbl = gf.table
    # plain style
    tblPr = tbl._tbl.tblPr
    for el in tblPr.findall(qn("a:tableStyleId")):
        tblPr.remove(el)
    tblPr.append(parse_xml(
        f'<a:tableStyleId xmlns:a="{NS}">{{2D5ABB26-0587-4C30-8999-92F81FD0307C}}</a:tableStyleId>'))
    tbl.first_row = False
    tbl.horz_banding = False
    for i, cw in enumerate(col_widths):
        tbl.columns[i].width = Inches(cw)
    for r in range(nrows):
        if row_heights:
            tbl.rows[r].height = Inches(row_heights[r])
        else:
            tbl.rows[r].height = Inches(header_h if (header and r == 0) else row_h)
        for c in range(ncols):
            cell = tbl.cell(r, c)
            is_head = header and r == 0
            cell.margin_left = Inches(cell_margin)
            cell.margin_right = Inches(cell_margin * 0.7)
            cell.margin_top = Inches(0.025)
            cell.margin_bottom = Inches(0.025)
            cell.vertical_anchor = valign
            # fill
            if (r, c) in fills:
                fcol = fills[(r, c)]
            elif is_head:
                fcol = header_fill
            elif (r, c) in colors and fills.get((r, c), "").startswith("!"):
                fcol = C["white"]
            elif zebra and (r - (1 if header else 0)) % 2 == 1:
                fcol = C["row"]
            else:
                fcol = C["white"]
            cell.fill.solid()
            cell.fill.fore_color.rgb = rgb(fcol)
            # borders
            _set_cell_border(cell, "L", None)
            _set_cell_border(cell, "R", None)
            _set_cell_border(cell, "T", None)
            if is_head:
                _set_cell_border(cell, "B", None)
            else:
                _set_cell_border(cell, "B", border_color, 0.75)
            # text
            tf = cell.text_frame
            tf.word_wrap = True
            txt = "" if rows[r][c] is None else str(rows[r][c])
            p = tf.paragraphs[0]
            no_bullet(p)
            if is_head:
                al = header_align if header_align is not None else (aligns[c] if c < len(aligns) else PP_ALIGN.LEFT)
                fill_paragraph(p, txt, size=header_size, color=header_color, bold=True,
                               align=al, line_spacing=line_spacing)
            else:
                al = aligns[c] if c < len(aligns) else PP_ALIGN.LEFT
                col = colors.get((r, c), body_color)
                if col.startswith("!"):
                    col = body_color
                b = (c in bold_cols) or (first_col_bold and c == 0)
                fill_paragraph(p, txt, size=font_size, color=col, bold=(True if b else None),
                               align=al, line_spacing=line_spacing)
    return tbl


def add_image(slide, path, x, y, w=None, h=None):
    if w is not None and h is None:
        return slide.shapes.add_picture(path, Inches(x), Inches(y), width=Inches(w))
    if h is not None and w is None:
        return slide.shapes.add_picture(path, Inches(x), Inches(y), height=Inches(h))
    return slide.shapes.add_picture(path, Inches(x), Inches(y), Inches(w), Inches(h))


class Deck:
    def __init__(self):
        self.prs = Presentation()
        self.prs.slide_width = Inches(SLIDE_W)
        self.prs.slide_height = Inches(SLIDE_H)
        self.blank = self.prs.slide_layouts[6]
        self.page = 0
        self.total_pages = 46

    def _new(self, bg=None):
        s = self.prs.slides.add_slide(self.blank)
        s.background.fill.solid()
        s.background.fill.fore_color.rgb = rgb(bg or C["bg"])
        self.page += 1
        return s

    def footer(self, slide, dark=False):
        col = "94A3B8" if not dark else "64748B"
        add_text(slide, MARGIN, 7.18, 6.0, 0.2, "HwCollector 1.1.0  ·  Andrey Shikov", size=8,
                 color=col)
        add_text(slide, 10.7, 7.18, 2.01, 0.2, f"{self.page:02d} / {self.total_pages}", size=8,
                 color=col, align=PP_ALIGN.RIGHT)

    def content(self, section, title, lead=None, title_size=26, bg=None):
        s = self._new(bg=bg)
        # eyebrow chip
        wchip = max(1.0, 0.092 * len(section) + 0.34)
        add_chip(s, MARGIN, 0.30, wchip, 0.27, section.upper(), fill=C["lightblue"],
                 color=C["blue"], size=8)
        add_text(s, 9.3, 0.33, 3.41, 0.22, "HwCollector 1.1.0  ·  Zabbix 7.0 / 7.4 / 8.0", size=8,
                 color=C["faint"], align=PP_ALIGN.RIGHT)
        add_text(s, MARGIN - 0.02, 0.62, CONTENT_W + 0.04, 0.6, title, size=title_size,
                 color=C["navy"], bold=True, line_spacing=0.95)
        if lead:
            add_text(s, MARGIN, 1.20, CONTENT_W, 0.42, lead, size=11.5, color=C["muted"],
                     line_spacing=0.98)
        add_rect(s, MARGIN, 7.08, CONTENT_W, 0.012, fill=C["border"])
        self.footer(s)
        top = 1.72 if lead else 1.34
        return s, top

    def notes(self, slide, text):
        slide.notes_slide.notes_text_frame.text = text

    def divider(self, num, title, subtitle, topics):
        s = self._new(bg=C["navy"])
        # decorative shapes
        circ = s.shapes.add_shape(MSO_SHAPE.OVAL, Inches(10.2), Inches(-1.4), Inches(5.2), Inches(5.2))
        circ.fill.solid(); circ.fill.fore_color.rgb = rgb(C["blue"]); circ.line.fill.background()
        circ.shadow.inherit = False; set_alpha(circ, 16)
        circ2 = s.shapes.add_shape(MSO_SHAPE.OVAL, Inches(11.6), Inches(4.4), Inches(3.2), Inches(3.2))
        circ2.fill.solid(); circ2.fill.fore_color.rgb = rgb(C["teal"]); circ2.line.fill.background()
        circ2.shadow.inherit = False; set_alpha(circ2, 20)
        ring = s.shapes.add_shape(MSO_SHAPE.OVAL, Inches(8.7), Inches(3.0), Inches(2.2), Inches(2.2))
        ring.fill.background(); ring.line.color.rgb = rgb("60A5FA"); ring.line.width = Pt(1.5)
        ring.shadow.inherit = False; set_line_alpha(ring, 35)
        add_text(s, MARGIN, 1.65, 4.0, 1.2, num, size=84, color="3B82F6", bold=True, line_spacing=0.9)
        add_rect(s, MARGIN, 3.25, 0.9, 0.06, fill="38BDF8")
        add_text(s, MARGIN, 3.55, 10.5, 1.0, title, size=40, color="FFFFFF", bold=True, line_spacing=0.95)
        add_text(s, MARGIN, 4.62, 9.6, 0.7, subtitle, size=15, color="CBD5E1", line_spacing=1.0)
        x = MARGIN
        y = 5.75
        for t in topics:
            w = 0.095 * len(t) + 0.42
            if x + w > 12.5:
                break
            add_chip(s, x, y, w, 0.38, t, fill="142B4D", color="BFDBFE", size=10)
            x += w + 0.15
        self.footer(s, dark=True)
        return s
