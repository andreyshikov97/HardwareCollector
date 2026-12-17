# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def _prop(s, x, y, w, label, value, col=None, mono=False, lw=1.45, size=8.5):
    add_text(s, x, y, lw, 0.22, label, size=8.0, color=C["faint"])
    add_text(s, x + lw, y, w - lw, 0.22, value, size=size, color=col or C["navy"], bold=True,
             font=MONO if mono else FONT)


def s27(d):
    s, top = d.content("03 · Шаблон Zabbix", "Master-item и preprocessing",
                       "Master `hwmetrics.get` один раз забирает JSON, а 70 dependent items извлекают значения через JSONPath. "
                       "Preprocessing делает разбор устойчивым к `null` и отсутствующим счётчикам.")
    add_accent_card(s, 0.62, 1.78, 5.70, 2.56, accent=C["blue"], bar="top")
    add_text(s, 0.80, 1.90, 3.6, 0.24, "Master-item", size=11.0, color=C["navy"], bold=True)
    add_chip(s, 4.84, 1.92, 1.28, 0.25, "history 0 / 0", fill=C["lightred"], color="B91C1C", size=7.6)
    _prop(s, 0.80, 2.22, 5.3, "Имя", "HwCollector: исходный JSON")
    _prop(s, 0.80, 2.50, 5.3, "Ключ", "hwmetrics.get", col=C["blue_dark"], mono=True)
    _prop(s, 0.80, 2.78, 5.3, "Тип", "Zabbix agent (passive) · значение Text")
    _prop(s, 0.80, 3.06, 5.3, "Интервал", "{$HW.COLLECT.INTERVAL} · по умолчанию 1m")
    _prop(s, 0.80, 3.34, 5.42, "UserParameter", "\"C:\\ProgramData\\HWCollector\\hwcollector.exe\" -Mode GetCached",
          mono=True, size=7.3)
    add_card(s, 0.80, 3.68, 5.32, 0.50, fill=C["lightamber"], line="FDE68A", radius=0.1)
    add_text(s, 0.92, 3.75, 5.08, 0.38,
             "При `history=0` у master нет истории: `item.get.lastclock` может быть 0, а `nodata(hwmetrics.get,...)` "
             "неприменим. Контроль — по `hwmetrics.collected_at` (history 7d).", size=7.6, color="78350F", line_spacing=1.0)

    add_accent_card(s, 6.50, 1.78, 6.21, 2.56, accent=C["teal"], bar="top")
    add_text(s, 6.68, 1.90, 4.8, 0.24, "Цепочка преобразований", size=11.0, color=C["navy"], bold=True)
    chain = [("JSON", "от агента"), ("JSONPATH", "значение поля"), ("ERROR\nHANDLER", "0 или discard"),
             ("TRANSFORM", "bool / null"), ("ITEM", "история 1d–7d")]
    for i, (t, sub) in enumerate(chain):
        x = 6.68 + i * 1.16
        add_card(s, x, 2.24, 1.06, 0.72, fill=C["white"], line=C["border"], radius=0.1)
        add_text(s, x + 0.04, 2.32, 0.98, 0.30, t, size=7.6, color=C["teal"], bold=True, align=PP_ALIGN.CENTER,
                 line_spacing=0.9)
        add_text(s, x + 0.04, 2.64, 0.98, 0.22, sub, size=6.4, color=C["muted"], align=PP_ALIGN.CENTER)
        if i < 4:
            arrow_right(s, x + 1.075, 2.51, 0.075, 0.16, color=C["faint"])
    add_code(s, 6.68, 3.08, 5.85, 0.68, [
        ("$.summary.disk_health_min_pct → hwmetrics.storage.health_min", "E2E8F0"),
        ("$.cooling.liquid_cooling_present → BOOL_TO_DECIMAL → 0/1", "7DD3FC"),
    ], size=7.7, fill="0B1F3A", line="1E3A5F", padding=0.10)
    add_text(s, 6.68, 3.84, 5.85, 0.40,
             "Один passive-запрос к агенту за интервал; dependent items и LLD не создают сетевых обращений. "
             "`Timeout=30 с` нужен только на случай синхронной сборки без кэша.",
             size=7.8, color=C["muted"], line_spacing=1.0)

    add_text(s, 0.62, 4.41, 6.0, 0.22, "PREPROCESSING: 6 ШАГОВ", size=8.0, color=C["faint"], bold=True)
    rows = [
        ["Шаг", "Где применяется", "Назначение"],
        ["JSONPATH", "все 70 dependent items", "извлечь значение по пути из JSON-снимка"],
        ["error_handler=DISCARD_VALUE", "большинство items", "пропустить отсутствующий путь, не ломая item"],
        ["error_handler=CUSTOM_VALUE, params=0", "счётчики SMART, media errors", "отсутствующий счётчик считать нулём"],
        ["BOOL_TO_DECIMAL", "hwmetrics.cooling.liquid_present", "true / false → 1 / 0 для триггера и графика"],
        ["STR_REPLACE: null → пусто", "все CHAR / TEXT items", "убрать литерал null из инвентарных полей"],
        ["DISCARD_UNCHANGED_HEARTBEAT (1d)", "инвентарь и статусы", "редкие изменения не теряются, меньше записей в БД"],
    ]
    add_table(s, 0.62, 4.63, 12.09, [3.15, 3.35, 5.59], rows, font_size=8.2, header_size=8.2,
              row_h=0.255, header_h=0.28, first_col_bold=True,
              colors={**{(r, 0): "0F766E" for r in range(1, 7)}, **{(r, 1): "475569" for r in range(1, 7)}})
    add_card(s, 0.62, 6.54, 12.09, 0.34, fill=C["lightblue"], line="BFDBFE", radius=0.18)
    add_text(s, 0.80, 6.60, 11.7, 0.23,
             "Итог: master может не иметь истории, но `collected_at` и dependent items всегда дают Zabbix пригодные для триггеров значения.",
             size=8.2, color=C["blue_dark"], align=PP_ALIGN.CENTER)
    d.notes(s, "Master-item называется «HwCollector: исходный JSON», ключ hwmetrics.get, тип Zabbix agent passive, значение Text, "
               "интервал из макроса, по умолчанию одна минута. History и trends равны нулю — сырой JSON в базе не хранится. "
               "Из-за этого у master может быть нулевой lastclock, и nodata на него вешать нельзя. Поэтому появился dependent item "
               "collected_at с историей семь дней, и уже по нему работают триггеры доступности и устаревания. Дальше dependent items "
               "проходят preprocessing: JSONPath, обработчик ошибок, для счётчиков SMART — CUSTOM_VALUE 0, для логического флага СЖО — "
               "BOOL_TO_DECIMAL, для текста — замена null на пустую строку, а для инвентаря — DISCARD_UNCHANGED_HEARTBEAT на сутки.")
