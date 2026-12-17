# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s32(d):
    s, top = d.content("03 · Профили", "Профили интервалов: 1m, 5m, 15m",
                       "Установщик задаёт расписание задачи и срок жизни кэша, а макросы шаблона — интервал опроса и контроль "
                       "устаревания. Три параметра должны быть согласованы.")
    profiles = [
        ("Детальный", "1", "1m", "5m", "180", "300", "Критические серверы, стенды, небольшие парки", C["blue"]),
        ("Стандартный для парка", "5", "5m", "15m", "960", "600", "Рабочие станции и серверы парка", C["teal"]),
        ("Экономный", "15", "15m", "45m", "2760", "1800", "Большие парки, второстепенные ПК", C["amber"]),
    ]
    for i, (name, mins, collect, nodata, age, cache, when, col) in enumerate(profiles):
        x = 0.62 + i * 4.08
        add_accent_card(s, x, 1.78, 3.93, 2.22, accent=col, bar="top")
        add_text(s, x + 0.16, 1.92, 2.7, 0.26, name, size=11.6, color=C["navy"], bold=True)
        add_chip(s, x + 3.02, 1.94, 0.76, 0.26, collect, fill=C["light"], color=col, size=8.2)
        add_text(s, x + 0.16, 2.20, 3.6, 0.34, when, size=8.1, color=C["muted"], line_spacing=0.98)
        lines = [("Установка", f"-IntervalMinutes {mins}"), ("{$HW.COLLECT.INTERVAL}", collect),
                 ("{$HW.NODATA.PERIOD}", nodata), ("{$HW.DATA.AGE.MAX}", f"{age} с"),
                 ("CollectorMaxAgeSec", f"{cache} с")]
        for j, (lab, val) in enumerate(lines):
            y = 2.60 + j * 0.255
            add_text(s, x + 0.16, y, 2.08, 0.2, lab, size=7.7, color=C["faint"] if j == 0 else col,
                     bold=j > 0)
            add_text(s, x + 2.16, y - 0.01, 1.60, 0.22, val, size=8.4, color=C["navy"], bold=True,
                     align=PP_ALIGN.RIGHT, font=MONO if j == 0 else FONT)

    add_card(s, 0.62, 4.14, 12.09, 0.82, fill=C["lightblue"], line="BFDBFE", radius=0.08)
    add_text(s, 0.82, 4.22, 2.4, 0.20, "ФОРМУЛА УСТАНОВЩИКА", size=7.4, color=C["blue"], bold=True)
    add_text(s, 0.82, 4.44, 7.0, 0.32, "CollectorMaxAgeSec = max(300, IntervalMinutes × 120)",
             size=13.0, color=C["blue_dark"], bold=True, font=MONO)
    add_text(s, 7.90, 4.26, 4.60, 0.56,
             "1m → 300 с   ·   5m → 600 с   ·   15m → 1800 с\n"
             "Запас в два интервала: свежесть кэша, затем — контроль по `collected_at`",
             size=8.2, color=C["blue_dark"], line_spacing=1.05, align=PP_ALIGN.RIGHT)

    cards = [
        ("Задача = макрос", C["blue"],
         "`-IntervalMinutes` и `{$HW.COLLECT.INTERVAL}` должны совпадать. Если задача собирает раз в 5 минут, а master опрашивается каждую минуту, Zabbix пять раз получит один и тот же кэш."),
        ("NODATA.PERIOD", C["teal"],
         "Период отсутствия данных — 3–5 интервалов сбора: 1m → 5m, 5m → 15m, 15m → 45m. Меньшее значение даст ложные DISASTER при кратком сбое сети или агента."),
        ("DATA.AGE.MAX", C["violet"],
         "Максимальный возраст снимка — три интервала с запасом: 180 / 960 / 2760 с. Если оставить 180 с при интервале 5m, триггер «снимок метрик устарел» будет срабатывать постоянно."),
        ("Как менять интервал", C["amber"],
         "Повторный запуск setup exe с `-IntervalMinutes N` плюс переопределение макросов на хосте/в копии шаблона. Без параметра установщик сбрасывает интервал на 1m и `CollectorMaxAgeSec=300`."),
    ]
    for i, (title, col, text) in enumerate(cards):
        x = 0.62 + i * 3.053
        add_accent_card(s, x, 5.14, 2.93, 1.68, accent=col, bar="top", fill="F8FAFC", line=C["border"])
        add_text(s, x + 0.14, 5.28, 2.65, 0.22, title, size=9.8, color=C["navy"], bold=True)
        add_text(s, x + 0.14, 5.56, 2.66, 1.18, text, size=7.7, color=C["slate"], line_spacing=1.02)
    d.notes(s, "Для разных задач есть три профиля интервалов. Детальный — одна минута, для критичных серверов и стендов. "
               "Стандартный для парка — пять минут, оптимальный компромисс для рабочих станций. Экономный — пятнадцать минут для "
               "больших парков. Для каждого профиля согласованы пять параметров: установщик задаёт интервал задачи и срок жизни "
               "кэша, а макросы шаблона — интервал опроса, период отсутствия данных и максимальный возраст снимка. Формула "
               "CollectorMaxAgeSec — максимум из 300 секунд и удвоенного интервала в минутах, умноженного на 120. И главное правило: "
               "если при обновлении не передать IntervalMinutes, установщик сбросит интервал на одну минуту.")
