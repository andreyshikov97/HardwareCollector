# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s29(d):
    s = d.divider("03", "Мониторинг в Zabbix",
                  "Два шаблона, два master-item, preprocessing, 25 макросов и 40 общих + 69 LLD-триггеров",
                  ["Два шаблона", "Master items", "Preprocessing", "Макросы", "Триггеры", "Профили интервалов"])
    d.notes(s, "Третий раздел — как данные попадают в Zabbix. Посмотрим оба шаблона, master-item и preprocessing, "
               "макросы, триггеры и профили интервалов.")


def s30(d):
    s, top = d.content("03 · Шаблоны", "Два шаблона Zabbix 7.0 / 7.4 / 8.0: State и Inventory",
                       "Один источник для трёх веток Zabbix: в сборке YAML 8.0 плюс синхронизированные копии 7.4 и 7.0. "
                       "В каждом шаблоне свой master-item и dependent items через JSONPath.")
    add_accent_card(s, 0.62, 1.78, 5.90, 2.92, accent=C["blue"], bar="top")
    add_text(s, 0.80, 1.90, 5.2, 0.28, "HwCollector Hardware State", size=11.6, color=C["navy"], bold=True)
    add_chip(s, 5.22, 1.92, 1.12, 0.26, "77 item", fill=C["lightblue"], color=C["blue"], size=7.6)
    add_bullets(s, 0.80, 2.22, 5.56, 2.30, [
        "1 master `hwmetrics.state.get` (Text, history = 0) + 76 dependent item",
        "20 обычных триггеров, 8 LLD-правил, 41 прототип item, 21 прототип триггеров",
        "22 макроса: интервал 15m, пороги температур, загрузок, дисков, SMART, вентиляторов",
        "История: 41 item — 7d/7d, 12 — 7d/0, 23 — 1d/0; master в БД не пишется",
    ], size=8.0, space_after=3.5, line_spacing=0.98, bullet_color=C["blue"])

    add_accent_card(s, 6.80, 1.78, 5.90, 2.92, accent=C["teal"], bar="top")
    add_text(s, 6.98, 1.90, 5.2, 0.28, "HwCollector Hardware Inventory", size=11.6, color=C["navy"], bold=True)
    add_chip(s, 11.42, 1.92, 1.10, 0.26, "48 item", fill=C["lightteal"], color=C["teal"], size=7.6)
    add_bullets(s, 6.98, 2.22, 5.56, 2.30, [
        "1 master `hwmetrics.inventory.get` (Text, history = 0) + 47 dependent item",
        "20 обычных триггеров, 3 LLD-правила, 36 прототипов item, 8 прототипов триггеров",
        "Inventory-макросы: 12h · 26h · 129600",
        "История 1d и trends 0; DISCARD_UNCHANGED_HEARTBEAT для неизменных полей",
    ], size=8.0, space_after=3.5, line_spacing=0.98, bullet_color=C["teal"])

    facts = [("125", "item в двух шаблонах"), ("40", "обычных триггеров"),
             ("11", "LLD-правил"), ("77", "прототипов item"), ("29", "прототипов триггеров"),
             ("25", "макросов")]
    for i, (v, lab) in enumerate(facts):
        x = 0.62 + i * 2.02
        add_card(s, x, 4.88, 1.92, 0.86, fill=C["white"], line=C["border"], radius=0.08)
        add_text(s, x + 0.14, 4.98, 1.64, 0.34, v, size=19, color=C["navy"], bold=True)
        add_text(s, x + 0.14, 5.36, 1.64, 0.30, lab, size=7.3, color=C["muted"], line_spacing=0.95)
    add_card(s, 0.62, 5.90, 12.09, 0.94, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 0.80, 5.98, 11.7, 0.78,
             "UUID шаблонов: State `8ed0127e8c234617896211295f0da253`, Inventory `78863074df1e4c0bb5bc3f521b907fd0`. "
             "Стабильные UUID позволяют обновлять шаблоны через configuration.import in-place, не теряя привязку хостов.",
             size=8.4, color=C["slate"], line_spacing=1.02)
    d.notes(s, "В версии 1.1 два шаблона собираются из одного источника и поставляются в трёх ветках — 8.0, 7.4 и 7.0; "
               "импорт in-place проверен на стендах 7.4 и 8.0. В State 77 item: один master и 76 dependent, 20 обычных триггеров, "
               "восемь LLD-правил и 22 макроса. В Inventory 48 item: один master и 47 dependent, 20 обычных триггеров, "
               "три LLD-правила и три макроса. В сумме 125 item, 40 обычных триггеров, 11 LLD-правил, 77 прототипов "
               "item, 29 прототипов триггеров и 25 макросов. Оба шаблона имеют стабильные UUID и обновляются in-place.")
