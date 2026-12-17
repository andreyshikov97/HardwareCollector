# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s19(d):
    s, top = d.content("02 · Метрики", "LLD: один снимок превращается в десятки items",
                       "8 правил low-level discovery читают готовые карты снимка и создают items и триггеры "
                       "под каждый диск, GPU, модуль RAM и вентилятор.")
    flow = [
        ("JSON-карта", "`storage_map` · `gpu_map`\n`modules_map` · `fan_map`", "Снимок", C["blue"]),
        ("LLD-правило", "`hwmetrics.discovery.*`\nJSONPath к нужной карте", "Обнаружение", C["teal"]),
        ("Фильтры и макросы", "regex по `{#DISK_BUS}`, `{#FAN_TYPE}`\nбезопасные ID: `disk3`, `gpu0`", "Отбор", C["violet"]),
        ("46 + 21 прототипов", "items и триггеры создаются\nпод каждую найденную сущность", "Реализация", C["amber"]),
    ]
    xs = [0.62, 3.55, 6.50, 9.54]
    ws = [2.63, 2.65, 2.74, 3.17]
    for i, ((title, sub, tag, col), x, w) in enumerate(zip(flow, xs, ws)):
        add_accent_card(s, x, 1.78, w, 1.54, accent=col, bar="top")
        add_text(s, x + 0.14, 1.92, w - 0.28, 0.18, tag.upper(), size=7.0, color=col, bold=True)
        add_text(s, x + 0.14, 2.12, w - 0.28, 0.28, title, size=12, color=C["navy"], bold=True)
        add_text(s, x + 0.14, 2.46, w - 0.24, 0.78, sub, size=8.1, color=C["muted"], line_spacing=1.05)
        if i < 3:
            arrow_right(s, x + w + 0.045, 2.42, 0.20, 0.23, color=C["faint"])

    add_code(s, 0.62, 3.56, 6.55, 1.80, [
        ("storage_map: { disk3: { model: \"KINGSTON SA2000M8250G\",", "E2E8F0"),
        ("                           bus_type: \"NVMe\", health: { percent: 74 } } }", "E2E8F0"),
        ("→ {#DISK_ID}=disk3   {#DISK_BUS}=NVMe   {#DISK_MODEL}=KINGSTON...", "7DD3FC"),
        ("→ hwmetrics.disk.health[disk3]        = 74", "86EFAC"),
        ("→ hwmetrics.disk.smart_status[disk3]  = PASSED", "86EFAC"),
        ("→ триггер «Диск [KINGSTON...]: низкий ресурс»: 74 < 70 → OK", "FDE68A"),
    ], size=8.7, title="ПРИМЕР: ДИСК → МАКРОСЫ LLD → КЛЮЧИ ITEM", padding=0.14)

    add_accent_card(s, 0.62, 5.50, 6.55, 1.38, accent=C["blue"], bar="left", fill="F8FAFC", line=C["border"])
    add_text(s, 0.84, 5.60, 6.1, 0.24, "Почему через карты и безопасные ID", size=10.8, color=C["navy"], bold=True)
    add_bullets(s, 0.84, 5.90, 6.15, 0.92, [
        "Имена с пробелами и кириллицей не попадают в ключи: используются `disk3`, `gpu0`, `controller0_dimma2`, `cpu_fan`.",
        "Неподходящие сущности отсекаются фильтрами: пустые слоты RAM не создают items, SATA-правило не сработает для NVMe.",
        "Появился новый диск или модуль — Zabbix сам создаст items и триггеры при следующем запуске LLD.",
    ], size=8.0, space_after=2, line_spacing=0.97, bullet_color=C["blue"])

    rows = [
        ["Правило LLD", "Items", "Триггеры"],
        ["Обнаружение дисков", "10", "6"],
        ["SATA-диски (SMART)", "5", "5"],
        ["NVMe-диски (SMART)", "6", "4"],
        ["Обнаружение GPU", "14", "3"],
        ["Обнаружение модулей RAM", "7", "1"],
        ["Обнаружение вентиляторов", "2", "0"],
        ["Обнаружение вентилятора CPU", "1", "1"],
        ["Обнаружение помпы", "1", "1"],
    ]
    add_table(s, 7.45, 3.56, 5.26, [3.16, 1.00, 1.10], rows, font_size=8.5, header_size=8.5,
              row_h=0.32, header_h=0.32, aligns=[PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.CENTER],
              colors={(r, 0): "0F172A" for r in range(1, 9)}, first_col_bold=True,
              fills={(r, c): "F1F5F9" for r in (0, 1, 2) for c in range(3)})
    add_card(s, 7.45, 6.42, 5.26, 0.46, fill=C["lightblue"], line="BFDBFE", radius=0.14)
    add_text(s, 7.60, 6.50, 4.98, 0.3,
             "Итого на стенде: **105 LLD-items** и **50 LLD-триггеров** → 176 items и 69 триггеров.",
             size=8.1, color=C["blue_dark"], align=PP_ALIGN.CENTER)
    d.notes(s, "Low-level discovery в HwCollector устроен просто и надёжно. Коллектор заранее формирует карты: storage_map, "
               "gpu_map, modules_map, fan_map. Ключ карты — безопасный идентификатор вроде disk3 или gpu0, поэтому пробелы "
               "и кириллица в названиях моделей не ломают ключи Zabbix. LLD-правило забирает карту, применяет фильтр, например "
               "только SATA или только NVMe, и создаёт items и триггеры по прототипам. Всего восемь правил, 46 прототипов items "
               "и 21 прототип триггеров. На стенде они развернулись в 105 items и 50 триггеров — вместе с 71 шаблонным item и "
               "19 общими триггерами получается 176 items и 69 триггеров.")
