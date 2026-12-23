# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s31(d):
    s, top = d.content("03 · Preprocessing", "Preprocessing: JSONPath, null и булевы значения",
                       "Dependent items разбирают JSON через JSONPath; отсутствующие значения коллектор отдаёт как null, "
                       "а preprocessing приводит их к типу item.")
    rows = [
        ["Шаг", "State", "Inventory", "Назначение"],
        ["JSONPATH", "76", "47", "достать поле из master JSON"],
        ["STR_REPLACE null → ''", "76", "47", "Text: пустая строка вместо null"],
        ["BOOL_TO_DECIMAL", "3", "0", "cpu_fan_present, pump_present, liquid_present"],
        ["DISCARD_UNCHANGED_HEARTBEAT (1d)", "23", "2", "не писать неизменные значения"],
        ["Итого dependent", "76", "47", "вместе с master 125 item"],
    ]
    add_table(s, 0.62, 1.78, 6.75, [2.10, 0.90, 0.95, 2.80], rows, font_size=8.2, header_size=8.4,
              row_h=0.46, header_h=0.32, first_col_bold=True, cell_margin=0.05,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.LEFT],
              colors={**{(r, 0): "0F172A" for r in range(1, 6)},
                      **{(r, 1): "1D4ED8" for r in range(1, 6)},
                      **{(r, 2): "0D9488" for r in range(1, 6)}},
              fills={(5, c): "EAF2FF" for c in range(4)})

    add_accent_card(s, 7.62, 1.78, 5.09, 2.90, accent=C["amber"], bar="top")
    add_text(s, 7.80, 1.90, 4.70, 0.26, "Почему нужны все четыре шага", size=10.6, color=C["navy"], bold=True)
    add_bullets(s, 7.80, 2.22, 4.74, 2.32, [
        "Text items: `STR_REPLACE 'null' → ''` — в Zabbix приходит пустая строка, а не текст null.",
        "FLOAT/UNSIGNED: `STR_REPLACE 'null' → '0'` и `CUSTOM_VALUE = 0`, иначе preprocessing падает на null.",
        "`BOOL_TO_DECIMAL` нужен для `cooling.cpu_fan_present`, `cooling.pump_present` и `cooling.liquid_present` (и `fan.running` в LLD-прототипе).",
        "`DISCARD_UNCHANGED_HEARTBEAT (1d)` не даёт писать неизменные статусы и инвентарь каждый опрос.",
    ], size=8.0, space_after=3.5, line_spacing=0.99, bullet_color=C["amber"])

    add_code(s, 0.62, 5.10, 6.75, 1.66, [
        ("JSONPATH      $.storage.health_min_pct", "E2E8F0"),
        ("STR_REPLACE   'null' → ''", "E2E8F0"),
        ("BOOL_TO_DECIMAL", "7DD3FC"),
        ("CUSTOM_VALUE  0", "7DD3FC"),
        ("DISCARD_UNCHANGED_HEARTBEAT  1d", "E2E8F0"),
    ], size=8.2, title="ПРИМЕР ЦЕПОЧКИ PREPROCESSING", padding=0.12)

    add_card(s, 7.62, 4.92, 5.09, 1.84, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 7.80, 5.02, 4.7, 0.24, "Проверка на стенде", size=10.2, color=C["navy"], bold=True)
    add_bullets(s, 7.80, 5.32, 4.74, 1.34, [
        "314 hwmetrics items на хосте: 125 шаблонных + 189 обнаруженных.",
        "0 unsupported: все 312 non-master items получают значения.",
        "`hwmetrics.inv.cpu.max_clock = 0` — null превращён в 0 без ошибки.",
        "`hwmetrics.fan.running[cpu_fan] = 1` — булев флаг корректно стал числом.",
    ], size=8.0, space_after=2.5, line_spacing=0.98, bullet_color=C["teal"])
    d.notes(s, "Preprocessing в двух шаблонах устроен одинаково: JSONPath достаёт поле, STR_REPLACE превращает null "
               "в пустую строку для текста или в ноль для чисел, BOOL_TO_DECIMAL переводит булевы флаги охлаждения в числа, "
               "а DISCARD_UNCHANGED_HEARTBEAT уменьшает число записей в истории. На стенде не осталось ни одного "
               "unsupported item: 314 items, 0 ошибок.")
