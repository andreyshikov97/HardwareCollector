# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s37(d):
    s, top = d.content("03 · Приёмка", "Приёмка шаблонов: 125 item, 77 прототипов, 0 unsupported",
                       "Чек-лист проверки обоих шаблонов через API и агент: количества, preprocessing, свежесть и триггеры.")
    kpis = [("125", "item в двух шаблонах", "77 State + 48 Inventory", C["blue"]),
            ("40", "обычных триггеров", "20 State + 20 Inventory", C["red"]),
            ("11", "LLD-правил", "8 State + 3 Inventory", C["violet"]),
            ("77", "прототипов item", "41 State + 36 Inventory", C["teal"]),
            ("29", "прототипов триггеров", "21 State + 8 Inventory", C["amber"]),
            ("25", "макросов", "22 State + 3 Inventory", C["green"])]
    for i, (v, lab, sub, col) in enumerate(kpis):
        x = 0.62 + i * 2.02
        add_card(s, x, 1.74, 1.92, 0.98, fill=C["white"], line=C["border"], radius=0.08)
        add_rect(s, x + 0.02, 1.74, 1.88, 0.06, fill=col, radius=0.5)
        add_text(s, x + 0.12, 1.84, 1.68, 0.34, v, size=19, color=col, bold=True, line_spacing=0.9)
        add_text(s, x + 0.12, 2.20, 1.68, 0.20, lab, size=7.5, color=C["navy"], bold=True)
        add_text(s, x + 0.12, 2.40, 1.68, 0.30, sub, size=6.8, color=C["muted"], line_spacing=0.95)
    rows = [
        ["Что проверяем", "State", "Inventory", "На стенде"],
        ["item всего", "77 (1 master + 76)", "48 (1 master + 47)", "314 (125 + 189 discovered)"],
        ["обычные триггеры", "20", "20", "40"],
        ["LLD-правила", "8", "3", "11 без ошибок"],
        ["прототипы item", "41", "36", "77"],
        ["прототипы триггеров", "21", "8", "29 → 69 LLD-триггеров"],
        ["макросы", "22", "3", "25"],
        ["история / тренды", "7d/7d · 7d/0 · 1d/0", "30d/0", "0 unsupported"],
    ]
    add_table(s, 0.62, 2.94, 7.55, [1.75, 1.95, 1.85, 2.00], rows, font_size=7.8, header_size=7.9,
              row_h=0.41, header_h=0.32, first_col_bold=True, cell_margin=0.05,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.LEFT, PP_ALIGN.LEFT, PP_ALIGN.LEFT],
              colors={**{(r, 0): "0F172A" for r in range(1, 9)}, **{(r, 3): "0D9488" for r in range(1, 9)}},
              fills={(8, c): "E6FFFA" for c in range(4)})
    add_accent_card(s, 8.38, 2.94, 4.33, 2.24, accent=C["blue"], bar="top")
    add_text(s, 8.56, 3.06, 3.9, 0.24, "Проверка через API", size=10.4, color=C["navy"], bold=True)
    add_bullets(s, 8.56, 3.38, 3.96, 1.66, [
        "`item.get` по hostids шаблонов: 77 и 48 item.",
        "`trigger.get`: 20 и 20 обычных триггеров.",
        "`itemprototype.get`: 41 и 36; `triggerprototype.get`: 21 и 8.",
        "`configuration.export` даёт YAML, совпадающий с deploy.",
    ], size=7.8, space_after=2.5, line_spacing=0.98, bullet_color=C["blue"])
    add_code(s, 0.62, 5.36, 7.55, 1.50, [
        ("item.get        hostids templates → 125 items", "7DD3FC"),
        ("trigger.get     → 40 ordinary triggers", "7DD3FC"),
        ("llDrule.get     → 11 rules · 0 errors", "86EFAC"),
        ("zabbix_agent2 -c zabbix_agent2.conf -t hwmetrics.state.get      → schema 2 · mode State", "E2E8F0"),
        ("zabbix_agent2 -c zabbix_agent2.conf -t hwmetrics.inventory.get  → schema 2 · mode Inventory", "E2E8F0"),
        ("на стенде: 314 items · 0 unsupported · 109 triggers · 0 PROBLEM", "86EFAC"),
    ], size=8.0, title="ЧТО ПРОВЕРИТЬ ПОСЛЕ ИМПОРТА", padding=0.12)
    add_card(s, 8.38, 5.36, 4.33, 1.50, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 8.56, 5.46, 3.9, 0.24, "Критерий готовности", size=10.0, color=C["navy"], bold=True)
    add_bullets(s, 8.56, 5.74, 3.98, 1.02, [
        "0 unsupported на стенде и на ≥3 платформах.",
        "Все dependent items получают значения.",
        "Нет ошибок preprocessing и вычисления триггеров.",
        "YAML из API совпадает с `deploy` по SHA256.",
    ], size=7.6, space_after=2.0, line_spacing=0.98, bullet_color=C["teal"])
    d.notes(s, "Приёмка шаблонов — это не только импорт. Мы сверяем количество item, триггеров, LLD-правил, прототипов и макросов "
               "в обоих шаблонах. В State семьдесят семь item и двадцать обычных триггеров, в Inventory сорок восемь и двадцать. "
               "Вместе сто двадцать пять item, сорок обычных триггеров, одиннадцать LLD-правил, семьдесят семь прототипов item, "
               "двадцать девять прототипов триггеров и двадцать пять макросов. На стенде триста четырнадцать item, ни одного "
               "unsupported, сто девять триггеров HwCollector и ни одной проблемы. Через API проверяем item.get, trigger.get, "
               "itemprototype.get и triggerprototype.get, а через агент — оба ключа. Экспортированный YAML должен совпадать "
               "с каталогом deploy.")
