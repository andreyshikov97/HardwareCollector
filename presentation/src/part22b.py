# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s35(d):
    s, top = d.content("03 · Профили", "Профили State: 1m, 5m, 15m — и Inventory 12h",
                       "В 1.0.3 интервалы независимы: StateIntervalMinutes и InventoryIntervalHours; "
                       "макросы State и Inventory должны совпадать с параметрами службы.")
    profiles = [
        ("Детальный", "1", "1m", "5m", "180", "Критические серверы, стенды, небольшие парки", C["blue"]),
        ("Стандартный для парка", "5", "5m", "15m", "960", "Рабочие станции и серверы парка", C["teal"]),
        ("Экономный", "15", "15m", "45m", "1800", "Большие парки, второстепенные ПК", C["amber"]),
    ]
    for i, (name, mins, collect, nodata, age, when, col) in enumerate(profiles):
        x = 0.62 + i * 4.08
        add_accent_card(s, x, 1.78, 3.93, 2.34, accent=col, bar="top")
        add_text(s, x + 0.16, 1.92, 2.8, 0.26, name, size=11.6, color=C["navy"], bold=True)
        add_chip(s, x + 3.02, 1.94, 0.76, 0.26, collect, fill=C["light"], color=col, size=8.2)
        add_text(s, x + 0.16, 2.20, 3.6, 0.34, when, size=8.1, color=C["muted"], line_spacing=0.98)
        lines = [("StateIntervalMinutes", f"{mins}"),
                 ("InventoryIntervalHours", "12"),
                 ("{$HW.STATE.INTERVAL}", collect),
                 ("{$HW.INVENTORY.INTERVAL}", "12h"),
                 ("{$HW.STATE.NODATA.PERIOD}", nodata),
                 ("{$HW.STATE.DATA.AGE.MAX}", f"{age} с")]
        for j, (lab, val) in enumerate(lines):
            y = 2.60 + j * 0.245
            add_text(s, x + 0.16, y, 2.26, 0.2, lab, size=7.5, color=C["faint"] if j > 3 else col,
                     bold=j <= 3)
            add_text(s, x + 2.38, y - 0.01, 1.38, 0.22, val, size=8.2, color=C["navy"], bold=True,
                     align=PP_ALIGN.RIGHT, font=MONO if j != 5 else FONT)
    add_card(s, 0.62, 4.26, 12.09, 0.74, fill=C["lightblue"], line="BFDBFE", radius=0.08)
    add_text(s, 0.82, 4.34, 3.0, 0.20, "ФОРМУЛА ПРОФИЛЯ STATE", size=7.4, color=C["blue"], bold=True)
    add_text(s, 0.82, 4.56, 7.2, 0.32, "StateIntervalMinutes = T · STATE.NODATA.PERIOD ≈ 3–5×T · STATE.DATA.AGE.MAX ≈ 2–3×T",
             size=12.2, color=C["blue_dark"], bold=True, font=MONO)
    add_text(s, 8.20, 4.32, 4.30, 0.56,
             "Inventory всегда 12h: `{$HW.INVENTORY.INTERVAL}=12h`, `{$HW.INVENTORY.NODATA.PERIOD}=26h`, `{$HW.INVENTORY.DATA.AGE.MAX}=129600`\n"
             "StartupDelaySeconds=3",
             size=8.0, color=C["blue_dark"], line_spacing=1.04, align=PP_ALIGN.RIGHT)
    cards = [
        ("Задача = макрос", C["blue"],
         "`-StateIntervalMinutes` и `{$HW.STATE.INTERVAL}` должны совпадать. Если служба собирает State раз в 5 минут, "
         "а master опрашивается каждую минуту, Zabbix пять раз получит один и тот же кэш."),
        ("Inventory отдельно", C["teal"],
         "Inventory не участвует в State-таймере: `InventoryIntervalHours=12` и `{$HW.INVENTORY.INTERVAL}=12h`. "
         "Смена State-интервала не должна менять inventory-сбор."),
        ("DATA.AGE.MAX", C["violet"],
         "Максимальный возраст снимка — два-три интервала с запасом: 180 / 960 / 1800 с для State и 129600 с для Inventory. "
         "Меньшее значение даст ложные WARNING при кратком сбое."),
        ("Как менять", C["amber"],
         "Повторный запуск setup exe с `-StateIntervalMinutes N -InventoryIntervalHours M` и переопределение макросов на хосте. "
         "Без параметров установщик возвращает 15 мин / 12 ч."),
    ]
    for i, (title, col, text) in enumerate(cards):
        x = 0.62 + i * 3.053
        add_accent_card(s, x, 5.18, 2.93, 1.68, accent=col, bar="top", fill="F8FAFC", line=C["border"])
        add_text(s, x + 0.14, 5.32, 2.65, 0.22, title, size=9.8, color=C["navy"], bold=True)
        add_text(s, x + 0.14, 5.60, 2.66, 1.18, text, size=7.7, color=C["slate"], line_spacing=1.02)
    d.notes(s, "Для разных задач есть три профиля State-интервала. Детальный — одна минута, для критичных серверов и стендов. "
               "Стандартный для парка — пять минут. Экономный — пятнадцать минут, это значение по умолчанию в 1.0.3. "
               "Inventory во всех профилях пишется раз в двенадцать часов и живёт отдельно. Для каждого профиля согласованы "
               "параметры: StateIntervalMinutes и InventoryIntervalHours в службе, макросы STATE.INTERVAL, INVENTORY.INTERVAL, "
               "NODATA.PERIOD и DATA.AGE.MAX в шаблоне. Если при обновлении не передать интервалы, установщик вернёт "
               "пятнадцать минут и двенадцать часов.")
