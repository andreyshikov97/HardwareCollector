# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s17(d):
    s, top = d.content("02 · Метрики", "Каталог State: 77 item по компонентам",
                       "76 dependent item и один master. 41 item хранит историю и тренды 7 дней, 12 — только историю, "
                       "23 текстовых и статусных — 1 день; master не пишется в БД.")
    add_image(s, os.path.join(ASSETS, "chart_items_donut.png"), 0.52, 1.70, w=7.35)
    add_card(s, 0.62, 6.02, 7.30, 0.62, fill=C["lightblue"], line="BFDBFE", radius=0.08)
    add_text(s, 0.80, 6.13, 6.95, 0.4,
             "77 = 1 master + 76 dependent; на стенде после LLD — 314 items (125 шаблонных + 189 обнаруженных).",
             size=9.4, color=C["blue_dark"], line_spacing=1.0)

    add_card(s, 8.15, 1.76, 4.56, 1.62, fill=C["white"], line=C["border"], radius=0.08)
    add_text(s, 8.32, 1.86, 4.2, 0.26, "Крупнейшие блоки", size=11.5, color=C["navy"], bold=True)
    top_blocks = [("CPU", "12", C["blue"]), ("Плата", "9", C["sky"]),
                  ("Накопители", "9", C["teal"]), ("Память", "8", C["violet"]),
                  ("Охлаждение", "9", C["cyan"]), ("Система", "6", C["slate"]),
                  ("Напряжения", "6", C["amber"]), ("Платформа", "4", C["blue_dark"])]
    for i, (name, cnt, col) in enumerate(top_blocks):
        x = 8.32 + (i % 2) * 2.17
        y = 2.16 + (i // 2) * 0.30
        add_chip(s, x, y, 2.05, 0.27, f"{name} — {cnt}", fill=C["light"], color=col, size=8.2)

    add_card(s, 8.15, 3.50, 4.56, 1.48, fill=C["white"], line=C["border"], radius=0.08)
    add_text(s, 8.32, 3.60, 4.2, 0.26, "История / тренды", size=11.5, color=C["navy"], bold=True)
    add_bullets(s, 8.32, 3.92, 4.22, 1.0, [
        "**7d / 7d** — 41 метрика и сенсоров",
        "**7d / 0** — 12 счётчиков (ядра, слоты, диски, chassis_code)",
        "**1d / 0** — 23 текстовых и статусов",
        "**0 / 0** — master `hwmetrics.state.get`",
    ], size=8.8, space_after=2.5, line_spacing=0.95)

    add_card(s, 8.15, 5.10, 4.56, 1.54, fill=C["white"], line=C["border"], radius=0.08)
    add_text(s, 8.32, 5.20, 4.2, 0.26, "Теги component", size=11.5, color=C["navy"], bold=True)
    tags = [("collector", 1.02, 8.32, 5.52), ("system", 0.90, 9.42, 5.52), ("motherboard", 1.32, 10.40, 5.52),
            ("cpu", 0.64, 8.32, 5.88), ("memory", 0.94, 9.01, 5.88), ("gpu", 0.64, 10.00, 5.88),
            ("storage", 0.90, 10.69, 5.88), ("cooling", 0.90, 11.64, 5.88)]
    for t, w, x, y in tags:
        add_chip(s, x, y, w, 0.31, t, fill=C["lightblue"], color=C["blue_dark"], size=8.0)
    add_text(s, 8.32, 6.28, 4.22, 0.32, "Теги позволяют строить дашборды и действия по компонентам, не перечисляя ключи.",
             size=8.0, color=C["muted"], line_spacing=1.0)
    d.notes(s, "В State-шаблоне 77 item: один master и 76 dependent. Больше всего items у CPU — 12, затем плата, "
               "накопители и охлаждение — по 9, память — 8, система и напряжения — по 6, платформенный профиль — 4. "
               "История настроена экономно: 41 метрика и сенсоров хранят историю и тренды семь дней, 12 счётчиков — только историю, "
               "23 текстовых и статусных — один день, master не пишется в базу. Теги component позволяют строить дашборды "
               "по компонентам без перечисления ключей.")
