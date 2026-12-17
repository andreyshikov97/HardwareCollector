# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR
from part17 import _trigger_table, SEV


def s30(d):
    s, top = d.content("03 · Триггеры", "19 общих триггеров · часть 2: диски, питание, охлаждение, сводка",
                       "Часть 2 — 10 триггеров. Для ресурса, SMART, CMOS и сводки используется `last()`, "
                       "для температур и оборотов — `min()` на окне.")
    rows = [
        ["Триггер", "Severity", "Условие"],
        ["HwCollector: низкий ресурс диска", "WARNING", "last(...storage.health_min) < {$HW.DISK.HEALTH.WARN}"],
        ["HwCollector: критический ресурс диска", "HIGH", "last(...storage.health_min) < {$HW.DISK.HEALTH.CRIT}"],
        ["HwCollector: высокая температура диска", "WARNING", "min(...storage.temperature_max,5m) > {$HW.DISK.TEMP.WARN}"],
        ["HwCollector: критическая температура диска", "AVERAGE", "min(...storage.temperature_max,5m) > {$HW.DISK.TEMP.CRIT}"],
        ["HwCollector: зафиксирована ошибка SMART", "DISASTER", "last(...storage.smart_failed) > {$HW.SMART.FAIL.MAX}"],
        ["HwCollector: низкое напряжение батарейки CMOS", "WARNING", "last(...voltage.cmos) < {$HW.CMOS.MIN}"],
        ["HwCollector: вентилятор CPU не вращается", "HIGH", "min(...cooling.cpu_fan_rpm,5m) < {$HW.FAN.MIN.RPM}"],
        ["HwCollector: помпа СЖО не работает", "HIGH", "last(...cooling.liquid_present) = 1 and min(...cooling.pump_rpm,3m) < {$HW.FAN.MIN.RPM}"],
        ["HwCollector: состояние оборудования не в норме", "WARNING", "last(...summary.health) <> \"ok\""],
        ["HwCollector: обнаружены критические проблемы оборудования", "WARNING", "last(...summary.issues_critical) > 0"],
    ]
    _trigger_table(s, 0.62, 1.78, rows, row_h=0.395)

    add_card(s, 9.56, 1.78, 3.15, 4.25, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 9.74, 1.90, 2.8, 0.24, "Группы и покрытие", size=10.5, color=C["navy"], bold=True)
    groups = [("Доступность", 2, C["red"]), ("CPU, RAM, GPU, плата", 7, C["blue"]),
              ("Диски (сводные)", 5, C["teal"]), ("Питание и охлаждение", 3, C["amber"]),
              ("Сводка оборудования", 2, C["violet"])]
    for i, (name, cnt, col) in enumerate(groups):
        y = 2.22 + i * 0.39
        add_rect(s, 9.74, y + 0.04, 0.08, 0.22, fill=col, radius=0.5)
        add_text(s, 9.90, y, 2.25, 0.22, name, size=8.2, color=C["slate"])
        add_text(s, 12.18, y, 0.34, 0.22, str(cnt), size=9.5, color=col, bold=True, align=PP_ALIGN.RIGHT)
    add_rect(s, 9.74, 4.22, 2.80, 0.012, fill=C["border"])
    add_text(s, 9.74, 4.32, 2.8, 0.5,
             "**69** триггеров на стенде = 19 общих + 50 LLD.\n"
             "50 LLD: 43 диска, 3 GPU, 2 RAM, 1 CPU fan, 1 помпа.",
             size=8.0, color=C["slate"], line_spacing=1.04)
    add_text(s, 9.74, 4.98, 2.8, 0.2, "ПОРОГИ РЕСУРСА", size=7.2, color=C["faint"], bold=True)
    add_chip(s, 9.74, 5.22, 1.30, 0.27, "< 70 % · WARNING", fill="FEF3C7", color="B45309", size=7.0)
    add_chip(s, 11.12, 5.22, 1.34, 0.27, "< 40 % · HIGH", fill="FFEDD5", color="C2410C", size=7.0)
    add_text(s, 9.74, 5.56, 2.82, 0.4,
             "Дублирование по уровням: ресурс, температура, SMART.", size=7.6, color=C["muted"], line_spacing=1.0)

    add_card(s, 0.62, 6.18, 7.18, 0.64, fill=C["lightblue"], line="BFDBFE", radius=0.1)
    add_text(s, 0.80, 6.25, 6.86, 0.50,
             "**Окна:** `last()` — текущее состояние (ресурс, SMART, CMOS, health); `min(...,5m)` — температуры и обороты; "
             "для помпы окно 3m. Запись снимка раз в 5–15 минут эти окна не ломает.", size=7.9, color=C["blue_dark"],
             line_spacing=1.0)
    add_card(s, 7.98, 6.18, 4.73, 0.64, fill="F8FAFC", line=C["border"], radius=0.1)
    add_text(s, 8.14, 6.25, 4.44, 0.50,
             "**Новый триггер:** `New-Trigger` в `tests\\build_template.ps1` с русским именем и макросом → "
             "`build_template.ps1` → `build_exe.ps1`.", size=7.9, color=C["slate"], line_spacing=1.0)
    d.notes(s, "Вторая часть — десять триггеров. Пять относятся к сводным дисковым метрикам: низкий и критический ресурс, высокая "
               "и критическая температура, ошибка SMART. Обратите внимание на разделение: ресурс проверяется по last, потому что "
               "это медленно меняющаяся величина, а температура — по min за пять минут. Дальше CMOS, CPU-вентилятор, помпа СЖО, "
               "общий статус здоровья и критические проблемы. Триггер на помпу требует одновременно liquid_present равный единице "
               "и обороты помпы ниже 200 за три минуты. Для добавления своего триггера используется функция New-Trigger в скрипте "
               "сборки шаблона; после этого шаблон пересобирается, а затем пересобирается дистрибутив.")
