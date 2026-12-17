# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR

SEV = {"DISASTER": ("B91C1C", "FEE2E2"), "HIGH": ("C2410C", "FFEDD5"),
       "AVERAGE": ("B45309", "FEF3C7"), "WARNING": ("A16207", "FEF9C3")}


def _trigger_table(s, x, y, rows, w=8.75, row_h=0.42, font=7.8):
    colors, fills = {}, {}
    for r, row in enumerate(rows[1:], 1):
        sev = row[1]
        colors[(r, 1)] = SEV[sev][0]
        fills[(r, 1)] = SEV[sev][1]
        colors[(r, 0)] = "0F172A"
        colors[(r, 2)] = "334155"
    return add_table(s, x, y, w, [3.32, 0.96, 4.47], rows, font_size=font, header_size=8.0,
                     row_h=row_h, header_h=0.32, colors=colors, fills=fills,
                     aligns=[PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.LEFT], cell_margin=0.055,
                     line_spacing=0.94)


def s29(d):
    s, top = d.content("03 · Триггеры", "19 общих триггеров · часть 1: доступность, нагрузки, температуры",
                       "Все условия используют макросы `{$HW.*}`; `...` в выражениях — префикс `hwmetrics.`. "
                       "Часть 1 — 9 триггеров.")
    rows = [
        ["Триггер", "Severity", "Условие"],
        ["HwCollector: нет данных об оборудовании", "DISASTER", "nodata(hwmetrics.collected_at, {$HW.NODATA.PERIOD}) = 1"],
        ["HwCollector: снимок метрик устарел", "WARNING", "now() − last(...collected_at) > {$HW.DATA.AGE.MAX}"],
        ["HwCollector: высокая загрузка CPU", "WARNING", "avg(...cpu.load,5m) > {$HW.CPU.LOAD.MAX}"],
        ["HwCollector: критическая температура CPU", "HIGH", "min(...cpu.temperature,5m) > {$HW.CPU.TEMP.MAX}"],
        ["HwCollector: высокая загрузка RAM", "WARNING", "avg(...memory.used_pct,5m) > {$HW.RAM.USED.MAX}"],
        ["HwCollector: высокая температура GPU", "WARNING", "min(...gpu.temperature,5m) > {$HW.GPU.TEMP.MAX}"],
        ["HwCollector: критическая температура горячей точки GPU", "HIGH", "min(...gpu.hotspot,5m) > {$HW.GPU.HOTSPOT.MAX}"],
        ["HwCollector: высокая температура VRM", "WARNING", "min(...temperature.vrm,5m) > {$HW.VRM.TEMP.MAX}"],
        ["HwCollector: высокая температура чипсета", "WARNING", "min(...temperature.chipset,5m) > {$HW.CHIPSET.TEMP.MAX}"],
    ]
    _trigger_table(s, 0.62, 1.78, rows)

    add_card(s, 9.56, 1.78, 3.15, 4.10, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 9.74, 1.90, 2.8, 0.24, "19 общих триггеров", size=10.5, color=C["navy"], bold=True)
    add_text(s, 9.74, 2.18, 2.8, 0.20, "ПО ПРИОРИТЕТАМ", size=7.2, color=C["faint"], bold=True)
    dist = [("DISASTER", 2, "B91C1C"), ("HIGH", 5, "C2410C"), ("AVERAGE", 1, "B45309"), ("WARNING", 11, "A16207")]
    for i, (sev, cnt, col) in enumerate(dist):
        y = 2.44 + i * 0.40
        add_text(s, 9.74, y, 1.05, 0.22, sev, size=8.0, color=col, bold=True)
        add_rect(s, 10.84, y + 0.04, 1.50, 0.13, fill="E2E8F0", radius=0.5)
        add_rect(s, 10.84, y + 0.04, max(0.10, 1.50 * cnt / 11.0), 0.13, fill=col, radius=0.5)
        add_text(s, 12.36, y, 0.25, 0.22, str(cnt), size=8.8, color=C["navy"], bold=True, align=PP_ALIGN.RIGHT)
    add_rect(s, 9.74, 4.10, 2.80, 0.012, fill=C["border"])
    add_text(s, 9.74, 4.18, 2.8, 0.20, "ПРИНЦИПЫ", size=7.2, color=C["faint"], bold=True)
    add_bullets(s, 9.74, 4.42, 2.82, 1.36, [
        "Все пороги — в макросах `{$HW.*}`",
        "`avg(...,5m)` — загрузки; `min(...,5m)` — температуры и обороты",
        "`nodata` и возраст — по `collected_at`, а не по master",
    ], size=7.7, space_after=3, line_spacing=0.97, bullet_color=C["blue"])

    add_card(s, 0.62, 6.02, 12.09, 0.70, fill=C["lightblue"], line="BFDBFE", radius=0.1)
    add_text(s, 0.82, 6.10, 11.7, 0.54,
             "Проверено через API Zabbix 8.0: `trigger.get` с `expandExpression=true` подставляет значения по умолчанию — "
             "`nodata(...,5m)=1` и `now()-last(...)>180`. На стенде: 69 триггеров HwCollector (19 + 50), PROBLEM = 0, state ≠ 0 = 0, errors = 0.",
             size=8.4, color=C["blue_dark"], line_spacing=1.02)
    d.notes(s, "Общих триггеров девятнадцать, для удобства я разделил их на две части. В первой девять: два триггера доступности, "
               "три по нагрузке и температуре процессора и памяти, два по GPU, два по VRM и чипсету. Обратите внимание на первый "
               "триггер: нет данных об оборудовании — DISASTER, он использует nodata по collected_at с макросом пять минут, потому "
               "что у master нет истории. Второй триггер — снимок устарел — сравнивает текущее время с последним collected_at и "
               "порогом 180 секунд. Для температур используется min за пять минут, чтобы не ловить одиночные выбросы, для загрузки — "
               "avg за пять минут. Справа распределение по приоритетам: два DISASTER, пять HIGH, один AVERAGE и одиннадцать WARNING. "
               "Мы проверяли выражения через API с expandExpression=true — макросы подставляются корректно.")
