# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s25(d):
    s = d.divider("03", "Мониторинг в Zabbix",
                  "Шаблон HwCollector Hardware Metrics: master-item, dependent items, preprocessing, макросы, триггеры и профили интервалов",
                  ["Состав шаблона", "Master + preprocessing", "22 макроса", "19 триггеров", "LLD-триггеры", "Профили интервалов"])
    d.notes(s, "Третий раздел — как устроен мониторинг на стороне Zabbix. Посмотрим состав шаблона, master-item и preprocessing, "
               "все 22 макроса, 19 общих триггеров, 21 прототип LLD-триггеров и профили интервалов для разных размеров парка.")


def s26(d):
    s, top = d.content("03 · Шаблон Zabbix", "Шаблон HwCollector Hardware Metrics",
                       "Один шаблон для Zabbix 8.0: master-item забирает JSON, dependent items и LLD превращают его "
                       "в 71 шаблонный item, а пороги и интервалы вынесены в макросы.")
    # left KPI grid 2x3
    kpis = [
        ("71", "item в шаблоне", "1 master + 70 dependent", C["blue"]),
        ("19", "общих триггеров", "2 DISASTER · 5 HIGH · 1 AVERAGE · 11 WARNING", C["red"]),
        ("8", "LLD-правил", "46 прототипов item · 21 прототип триггеров", C["teal"]),
        ("22", "макроса {$HW.*}", "пороги и интервалы, наследуются хостом", C["violet"]),
        ("105", "LLD-item на стенде", "176 items всего = 71 + 105", C["sky"]),
        ("50", "LLD-триггеров на стенде", "69 всего = 19 + 50, PROBLEM = 0", C["amber"]),
    ]
    for i, (v, lab, sub, col) in enumerate(kpis):
        x = 0.62 + (i % 2) * 3.08
        y = 1.78 + (i // 2) * 1.72
        add_card(s, x, y, 2.95, 1.58, fill=C["white"], line=C["border"], radius=0.09)
        add_rect(s, x, y + 0.03, 0.075, 1.50, fill=col, radius=0.5)
        add_text(s, x + 0.18, y + 0.12, 0.98, 0.44, v, size=25, color=col, bold=True, line_spacing=0.9)
        add_text(s, x + 1.16, y + 0.14, 1.68, 0.42, lab, size=9.6, color=C["navy"], bold=True, line_spacing=0.95)
        add_text(s, x + 0.18, y + 0.72, 2.64, 0.72, sub, size=8.2, color=C["muted"], line_spacing=1.02)

    # right topology
    add_card(s, 6.92, 1.78, 5.79, 5.02, fill="F8FAFC", line=C["border"], radius=0.06)
    add_text(s, 7.10, 1.88, 4.8, 0.24, "Схема шаблона", size=11.0, color=C["navy"], bold=True)
    add_chip(s, 11.40, 1.88, 1.14, 0.25, "Zabbix 8.0", fill=C["lightblue"], color=C["blue"], size=7.6)
    box(s, 7.10, 2.24, 5.43, 0.66, "Master-item · hwmetrics.get",
        "Zabbix agent (passive) · Text · history=0 · `{$HW.COLLECT.INTERVAL}` = 1m",
        fill=C["white"], accent=C["blue"], align=PP_ALIGN.LEFT, title_size=10.4, sub_size=7.9,
        margin=0.14)
    arrow_down(s, 9.68, 2.94, 0.24, 0.20, color=C["faint"])
    box(s, 7.10, 3.20, 2.62, 0.80, "70 dependent items",
        "JSONPath + preprocessing; агрегаты и инвентарь", fill=C["white"], accent=C["teal"],
        align=PP_ALIGN.LEFT, title_size=9.5, sub_size=7.5, margin=0.12)
    box(s, 9.88, 3.20, 2.65, 0.80, "8 LLD-правил",
        "46 прототипов item → 105 items на стенде", fill=C["white"], accent=C["violet"],
        align=PP_ALIGN.LEFT, title_size=9.5, sub_size=7.5, margin=0.12)
    arrow_down(s, 8.28, 4.04, 0.20, 0.16, color=C["faint"])
    arrow_down(s, 11.08, 4.04, 0.20, 0.16, color=C["faint"])
    box(s, 7.10, 4.26, 2.62, 0.62, "19 общих триггеров", "условия на dependent items", fill=C["white"],
        accent=C["red"], align=PP_ALIGN.LEFT, title_size=9.3, sub_size=7.4, margin=0.12)
    box(s, 9.88, 4.26, 2.65, 0.62, "21 прототип триггеров", "→ 50 LLD-триггеров", fill=C["white"],
        accent=C["amber"], align=PP_ALIGN.LEFT, title_size=9.3, sub_size=7.4, margin=0.12)
    add_card(s, 7.10, 5.08, 5.43, 0.78, fill=C["lightblue"], line="BFDBFE", radius=0.08)
    add_text(s, 7.24, 5.15, 5.18, 0.66,
             "**22 макроса** `{$HW.*}` задают интервалы, окна и пороги; **теги `component`** (8 значений) позволяют "
             "строить дашборды и действия по компонентам без перечисления ключей.",
             size=8.0, color=C["blue_dark"], line_spacing=1.02)
    add_text(s, 7.10, 6.02, 5.43, 0.66,
             "Техническое имя: `HwCollector Hardware Metrics` · группа `Templates/Hardware` · все отображаемые имена, "
             "описания и opdata — на русском; ключи `hwmetrics.*`, JSONPath и макросы — латиницей.",
             size=7.9, color=C["muted"], line_spacing=1.02)

    d.notes(s, "Шаблон называется HwCollector Hardware Metrics, лежит в группе Templates/Hardware и собран под Zabbix 8.0. "
               "В нем 71 item: один master и 70 dependent. Девятнадцать общих триггеров, восемь LLD-правил, 46 прототипов "
               "items, 21 прототип триггеров и 22 макроса. Справа показана логика: master получает JSON, dependent items "
               "разбирают его через JSONPath, LLD-правила создают items и триггеры под конкретное железо. На стенде после "
               "обнаружения получилось 176 items и 69 триггеров, все без ошибок. Отдельно подчеркну: отображаемые имена "
               "русские, а технические ключи и макросы остались латинскими для совместимости.")
