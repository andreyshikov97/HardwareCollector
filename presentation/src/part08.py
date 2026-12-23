# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s18(d):
    s, top = d.content("02 · Метрики", "Платформа: система, плата, CPU и память",
                       "35 item в State и 32 в Inventory по этим блокам. На стенде: MSI MEG Z690 ACE, "
                       "Intel Core i7-12700KF и 32 ГБ DDR5-6000.")
    add_accent_card(s, 0.62, 1.78, 4.10, 5.10, accent=C["sky"], bar="top")
    add_text(s, 0.80, 1.94, 2.9, 0.28, "Система и плата", size=13.5, color=C["navy"], bold=True)
    add_chip(s, 3.52, 1.94, 1.02, 0.28, "6 + 9 item", fill=C["lightblue"], color=C["blue"], size=8)
    add_text(s, 0.80, 2.36, 3.74, 0.18, "ОПЕРАЦИОННАЯ СИСТЕМА", size=7.8, color=C["faint"], bold=True)
    add_text(s, 0.80, 2.54, 3.74, 0.32, "Windows 11 Pro · 10.0.26300 · x64", size=9.2, color=C["navy"])
    add_text(s, 0.80, 2.98, 3.74, 0.18, "КОМПЬЮТЕР", size=7.8, color=C["faint"], bold=True)
    add_text(s, 0.80, 3.16, 3.74, 0.32, "MS-7D27 · Micro-Star International (MSI)", size=9.2, color=C["navy"])
    add_text(s, 0.80, 3.60, 3.74, 0.18, "МАТЕРИНСКАЯ ПЛАТА · BIOS", size=7.8, color=C["faint"], bold=True)
    add_text(s, 0.80, 3.78, 3.74, 0.52, "MEG Z690 ACE (MS-7D27) · Intel Z690\nAMI 1.K0 от 11.04.2025", size=8.6,
             color=C["navy"], line_spacing=1.02)
    add_text(s, 0.80, 4.42, 3.74, 0.18, "СЕРИЙНЫЙ НОМЕР ПЛАТЫ (INVENTORY)", size=7.8, color=C["faint"], bold=True)
    add_text(s, 0.80, 4.60, 3.74, 0.26, "M116211086 · UUID FE8AA800-…-D8BBC1D080AE", size=8.4, color=C["teal"])
    add_card(s, 0.80, 5.00, 3.74, 1.76, fill=C["light"], line=C["border"], radius=0.08)
    add_text(s, 0.92, 5.08, 3.52, 1.60,
             "State: `system.*` 6 item, `board.*` 9 item — без S/N, UUID и артикула.\n\n"
             "Inventory: `system.serial`, `system.uuid`, `board.part_number`, `board.serial` — "
             "по ним срабатывают триггеры замены.\n\n"
             "Отсутствующее поле — `null` в JSON и пустая строка в Zabbix.",
             size=7.9, color=C["slate"], line_spacing=1.02)

    add_accent_card(s, 4.88, 1.78, 3.92, 5.10, accent=C["blue"], bar="top")
    add_text(s, 5.06, 1.94, 2.8, 0.28, "Процессор", size=13.5, color=C["navy"], bold=True)
    add_chip(s, 7.62, 1.94, 1.00, 0.28, "12 + 10", fill=C["lightblue"], color=C["blue"], size=8)
    add_text(s, 5.06, 2.32, 3.56, 0.34, "Core i7-12700KF", size=17, color=C["navy"], bold=True)
    add_text(s, 5.06, 2.68, 3.56, 0.24, "12 ядер · 20 потоков · сокет U3E1 · 4813 МГц",
             size=8.6, color=C["muted"])
    vals = [("42 °C", "CPU Package", C["blue"]), ("25,7 Вт", "пакетная мощность", C["teal"]),
            ("1,317 В", "напряжение ядра", C["violet"]), ("4813 МГц", "текущая частота", C["sky"])]
    for i, (v, lab, col) in enumerate(vals):
        x = 5.06 + (i % 2) * 1.82
        y = 3.06 + (i // 2) * 0.92
        add_card(s, x, y, 1.72, 0.82, fill="F8FAFC", line=C["border"], radius=0.08)
        add_text(s, x + 0.10, y + 0.09, 1.52, 0.3, v, size=15, color=col, bold=True)
        add_text(s, x + 0.10, y + 0.45, 1.52, 0.22, lab, size=7.6, color=C["muted"])
    add_text(s, 5.06, 4.98, 1.4, 0.22, "Загрузка CPU", size=8.4, color=C["slate"], bold=True)
    add_text(s, 7.28, 4.96, 1.34, 0.24, "7,85 %", size=11, color=C["blue"], bold=True, align=PP_ALIGN.RIGHT)
    add_rect(s, 5.06, 5.26, 3.56, 0.12, fill="E2E8F0", radius=0.5)
    add_rect(s, 5.06, 5.26, 3.56 * 0.0785, 0.12, fill=C["blue"], radius=0.5)
    add_text(s, 5.06, 5.52, 3.56, 0.22, "INVENTORY", size=7.8, color=C["faint"], bold=True)
    add_text(s, 5.06, 5.74, 3.56, 0.62,
             "`processor_id` BFEBFBFF00090672 · `base_clock_mhz` 3600 · `max_clock_mhz` null · "
             "`part_number` и `serial_number` null", size=8.0, color=C["slate"], line_spacing=1.02)
    add_text(s, 5.06, 6.42, 3.56, 0.22, "СЕНСОРЫ STATE", size=7.8, color=C["faint"], bold=True)
    add_text(s, 5.06, 6.60, 3.56, 0.22, "`load` · `temperature` · `temperature.max` · `power` · `voltage` · `clock`",
             size=7.6, color=C["slate"])

    add_accent_card(s, 8.96, 1.78, 3.75, 5.10, accent=C["violet"], bar="top")
    add_text(s, 9.14, 1.94, 2.6, 0.28, "Память", size=13.5, color=C["navy"], bold=True)
    add_chip(s, 11.54, 1.94, 1.00, 0.28, "8 + 7", fill=C["lightviolet"], color=C["violet"], size=8)
    add_text(s, 9.14, 2.32, 3.4, 0.4, "31,8 ГБ", size=23, color=C["violet"], bold=True, line_spacing=0.9)
    add_text(s, 9.14, 2.72, 3.4, 0.24, "DDR5-6000 · 2 модуля из 4 слотов · 1,35 В", size=8.6, color=C["muted"])
    stats = [("47,59 %", "занято · 15,13 ГБ", C["violet"]), ("39,75 °C", "максимум по DIMM", C["pink"]),
             ("16,66 ГБ", "свободно", C["teal"])]
    for i, (v, lab, col) in enumerate(stats):
        x = 9.14 + i * 1.16
        add_text(s, x, 3.08, 1.12, 0.28, v, size=12.5, color=col, bold=True)
        add_text(s, x, 3.37, 1.12, 0.32, lab, size=7.3, color=C["muted"], line_spacing=0.95)
    add_text(s, 9.14, 3.80, 3.4, 0.22, "СЛОТЫ ПАМЯТИ", size=7.8, color=C["faint"], bold=True)
    for i in range(4):
        y = 4.04 + i * 0.43
        filled = i in (1, 3)
        add_card(s, 9.14, y, 3.40, 0.36, fill=C["lightviolet"] if filled else C["white"],
                 line="C4B5FD" if filled else C["border"], radius=0.12)
        add_text(s, 9.24, y + 0.09, 1.15, 0.18, "DIMMA2 · 16 ГБ" if i == 1 else ("DIMMB2 · 16 ГБ" if i == 3 else f"Слот {i + 1} · пусто"),
                 size=8.0, color=C["violet"] if filled else C["faint"], bold=filled)
        if filled:
            add_text(s, 10.42, y + 0.09, 2.02, 0.18, "DDR5-6000 · A-DATA", size=7.5, color=C["slate"])
    add_text(s, 9.14, 5.84, 3.40, 0.22, "INVENTORY ПО МОДУЛЯМ", size=7.8, color=C["faint"], bold=True)
    add_text(s, 9.14, 6.06, 3.40, 0.67,
             "`manufacturer` A-DATA · `part_number` AX5U6000C3616G-DTLAB · `serial` 00195528 / 00195530\n"
             "Пустые слоты в `memory.slots[]`, LLD создаёт items только по установленным модулям.",
             size=7.8, color=C["slate"], line_spacing=1.02)
    d.notes(s, "По платформе в State 35 item, в Inventory 32. Обратите внимание на разделение: в State есть ОС, модель, "
               "плата, BIOS и сенсоры CPU, но нет серийников и артикулов. В Inventory наоборот — серийный номер платы, "
               "UUID системы, CPUID, артикулы и серийники модулей памяти. На стенде CPU даёт 42 градуса, 25,7 ватта, "
               "1,317 вольта и 4813 мегагерца. По памяти 31,8 гигабайта DDR5-6000, занято два слота из четырёх, "
               "47,59 процента занято. Пустые слоты видны в JSON, но LLD-items по ним не создаются.")

