# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def _kv(s, x, y, w, label, value, lsize=7.8, vsize=9.2, lh=0.18, vh=0.32, color=None):
    add_text(s, x, y, w, lh, label, size=lsize, color=C["faint"], bold=True)
    add_text(s, x, y + lh, w, vh, value, size=vsize, color=color or C["navy"], line_spacing=0.95)


def s16(d):
    s, top = d.content("02 · Метрики", "Система, плата, CPU и память",
                       "35 из 71 item — инвентаризация и сенсоры платформы. На стенде: MSI MEG Z690 ACE, "
                       "Intel Core i7-12700KF и 32 ГБ DDR5-6000.")
    # left: system + board
    add_accent_card(s, 0.62, 1.78, 4.10, 5.10, accent=C["sky"], bar="top")
    add_text(s, 0.80, 1.94, 2.9, 0.28, "Система и плата", size=13.5, color=C["navy"], bold=True)
    add_chip(s, 3.52, 1.94, 1.02, 0.28, "6 + 8 item", fill=C["lightblue"], color=C["blue"], size=8)
    _kv(s, 0.80, 2.36, 3.74, "ОПЕРАЦИОННАЯ СИСТЕМА", "Windows 11 Pro · 10.0.26300 · x64")
    _kv(s, 0.80, 2.92, 3.74, "КОМПЬЮТЕР", "MS-7D27 · Micro-Star International (MSI)")
    _kv(s, 0.80, 3.48, 3.74, "UUID", "FE8AA800-E68A-6014-A6C6-D8BBC1D080AE", vsize=8.5)
    add_rect(s, 0.80, 4.02, 3.74, 0.012, fill=C["border"])
    _kv(s, 0.80, 4.12, 3.74, "МАТЕРИНСКАЯ ПЛАТА", "MEG Z690 ACE (MS-7D27) · артикул MS-7D27")
    _kv(s, 0.80, 4.68, 3.74, "ЧИПСЕТ · BIOS", "Intel Z690 · AMI 1.K0 от 11.04.2025")
    _kv(s, 0.80, 5.24, 3.74, "СЕРИЙНЫЙ НОМЕР ПЛАТЫ", "M116211086")
    add_card(s, 0.80, 5.90, 3.74, 0.78, fill=C["light"], line=C["border"], radius=0.08)
    add_text(s, 0.92, 5.98, 3.52, 0.62,
             "`system.*` — 6 item, `board.*` — 8 item. Серийники и UUID приходят из SMBIOS; "
             "если поля нет — в снимке `null`, в Zabbix — пустая строка.", size=8.0,
             color=C["slate"], line_spacing=1.0)

    # middle: CPU
    add_accent_card(s, 4.88, 1.78, 3.92, 5.10, accent=C["blue"], bar="top")
    add_text(s, 5.06, 1.94, 2.8, 0.28, "Процессор", size=13.5, color=C["navy"], bold=True)
    add_chip(s, 7.62, 1.94, 1.00, 0.28, "13 item", fill=C["lightblue"], color=C["blue"], size=8)
    add_text(s, 5.06, 2.32, 3.56, 0.34, "Core i7-12700KF", size=17, color=C["navy"], bold=True)
    add_text(s, 5.06, 2.68, 3.56, 0.24, "12 ядер · 20 потоков · сокет U3E1 · 4813 МГц",
             size=8.6, color=C["muted"])
    vals = [("38 °C", "CPU Package", C["blue"]), ("30,76 Вт", "пакетная мощность", C["teal"]),
            ("1,313 В", "напряжение ядра", C["violet"]), ("4813 МГц", "текущая частота", C["sky"])]
    for i, (v, lab, col) in enumerate(vals):
        x = 5.06 + (i % 2) * 1.82
        y = 3.06 + (i // 2) * 0.92
        add_card(s, x, y, 1.72, 0.82, fill="F8FAFC", line=C["border"], radius=0.08)
        add_text(s, x + 0.10, y + 0.09, 1.52, 0.3, v, size=15, color=col, bold=True)
        add_text(s, x + 0.10, y + 0.45, 1.52, 0.22, lab, size=7.6, color=C["muted"])
    # load bar
    add_text(s, 5.06, 4.98, 1.4, 0.22, "Загрузка CPU", size=8.4, color=C["slate"], bold=True)
    add_text(s, 7.28, 4.96, 1.34, 0.24, "6,91 %", size=11, color=C["blue"], bold=True, align=PP_ALIGN.RIGHT)
    add_rect(s, 5.06, 5.26, 3.56, 0.12, fill="E2E8F0", radius=0.5)
    add_rect(s, 5.06, 5.26, 3.56 * 0.0691, 0.12, fill=C["blue"], radius=0.5)
    add_text(s, 5.06, 5.52, 3.56, 0.22, "ИНВЕНТАРИЗАЦИЯ", size=7.8, color=C["faint"], bold=True)
    add_text(s, 5.06, 5.74, 3.56, 0.42,
             "`name` · `part_number` · `serial` · `socket` · `cores` · `threads`", size=8.1,
             color=C["slate"], line_spacing=1.0)
    add_text(s, 5.06, 6.14, 3.56, 0.22, "СЕНСОРЫ", size=7.8, color=C["faint"], bold=True)
    add_text(s, 5.06, 6.36, 3.56, 0.42,
             "`load` · `temperature` · `temperature.max` · `power` · `voltage` · `clock`", size=8.1,
             color=C["slate"], line_spacing=1.0)

    # right: RAM
    add_accent_card(s, 8.96, 1.78, 3.75, 5.10, accent=C["violet"], bar="top")
    add_text(s, 9.14, 1.94, 2.6, 0.28, "Память", size=13.5, color=C["navy"], bold=True)
    add_chip(s, 11.54, 1.94, 1.00, 0.28, "8 item", fill=C["lightviolet"], color=C["violet"], size=8)
    add_text(s, 9.14, 2.32, 3.4, 0.4, "31,8 ГБ", size=23, color=C["violet"], bold=True, line_spacing=0.9)
    add_text(s, 9.14, 2.72, 3.4, 0.24, "DDR5-6000 · 2 модуля из 4 слотов · 1,35 В", size=8.6, color=C["muted"])
    stats = [("54,78 %", "занято · 17,42 ГБ", C["violet"]), ("38,25 °C", "максимум по DIMM", C["pink"]),
             ("14,38 ГБ", "свободно", C["teal"])]
    for i, (v, lab, col) in enumerate(stats):
        x = 9.14 + i * 1.16
        add_text(s, x, 3.08, 1.12, 0.28, v, size=12.5, color=col, bold=True)
        add_text(s, x, 3.37, 1.12, 0.32, lab, size=7.3, color=C["muted"], line_spacing=0.95)
    add_text(s, 9.14, 3.80, 3.4, 0.22, "СЛОТЫ ПАМЯТИ", size=7.8, color=C["faint"], bold=True)
    for i in range(4):
        y = 4.04 + i * 0.43
        filled = i in (0, 1)
        add_card(s, 9.14, y, 3.40, 0.36, fill=C["lightviolet"] if filled else C["white"],
                 line="C4B5FD" if filled else C["border"], radius=0.12)
        add_text(s, 9.24, y + 0.09, 1.15, 0.18, f"DIMM {'AB'[i]} · 16 ГБ" if filled else f"Слот {i + 1} · пусто",
                 size=8.0, color=C["violet"] if filled else C["faint"], bold=filled)
        if filled:
            add_text(s, 10.42, y + 0.09, 2.02, 0.18, "DDR5-6000 · A-DATA", size=7.5, color=C["slate"])
    add_text(s, 9.14, 5.84, 3.40, 0.22, "СВОДНЫЕ И LLD-МОДУЛИ", size=7.8, color=C["faint"], bold=True)
    add_text(s, 9.14, 6.06, 3.40, 0.67,
             "`total` · `used_pct` · `type` · `speed` · `slots_total/used/free` · `temperature`\n"
             "Пустые слоты видны в `slots_*`, но LLD создаёт items только по установленным модулям.",
             size=8.0, color=C["slate"], line_spacing=1.02)
    d.notes(s, "На этом слайде — 35 item, отвечающих за платформу: 6 системных, 8 по материнской плате, 13 по CPU и 8 по памяти. "
               "Обратите внимание: инвентаризация приходит из SMBIOS, поэтому на стенде мы видим точные модели, артикул платы, "
               "BIOS и серийный номер. Часть полей CPU — part_number и serial — может отсутствовать, это нормально. "
               "Сенсоры дают 38 градусов, 30,8 ватта, 1,313 вольта и частоту 4813 МГц. По памяти: 31,8 ГБ DDR5-6000, "
               "занято 2 из 4 слотов, 54,78% занято. Пустые слоты не создают LLD-items, но учитываются в slots_total.")


def s17(d):
    s, top = d.content("02 · Метрики", "Накопители: SMART, температуры и загрузка",
                       "9 сводных item по storage плюс детализация по каждому диску через LLD: ресурс, температура, "
                       "загрузка, тома и счётчики SMART.")
    rows = [
        ["Диск", "Шина", "Объём", "Ресурс", "t°", "Занято", "Источник"],
        ["MB1000GCWCV", "SATA", "931,5 ГБ", "100 % · good", "40 °C", "43,69 %", "ata-wmi"],
        ["ST4000VX000-1F4168", "SATA", "3726,0 ГБ", "75 % · good", "40 °C", "85,42 %", "ata-wmi"],
        ["TOSHIBA DT01ACA200", "SATA", "1863,0 ГБ", "100 % · good", "38 °C", "79,58 %", "ata-wmi"],
        ["KINGSTON SA2000M8250G", "NVMe", "232,9 ГБ", "74 % · good", "35 °C", "77,81 %", "lhm-nvme"],
    ]
    add_table(s, 0.62, 1.78, 7.72, [2.25, 0.62, 0.92, 1.22, 0.62, 0.82, 1.10], rows,
              font_size=8.7, header_size=8.5, row_h=0.42, header_h=0.34, first_col_bold=True,
              colors={(1, 3): "15803D", (2, 3): "B45309", (3, 3): "15803D", (4, 3): "1D4ED8",
                      (2, 5): "B45309", (4, 5): "1D4ED8"},
              fills={(2, 3): "FFFBEB", (4, 3): "EAF2FF"})

    # 9 summary items
    add_card(s, 0.62, 4.02, 7.72, 1.18, fill=C["white"], line=C["border"], radius=0.08)
    add_text(s, 0.80, 4.10, 4.5, 0.22, "9 СВОДНЫХ ITEM ПО НАКОПИТЕЛЯМ", size=8.0, color=C["faint"], bold=True)
    items = ["disks_total = 4", "hdd_count = 3", "ssd_count = 1", "capacity_total = 6753 ГБ",
             "health_min = 74 %", "health_status = good", "temperature_max = 40 °C", "load_max = 2 %",
             "smart_failed = 0"]
    x = 0.80
    for i, it in enumerate(items):
        if i == 5:
            x = 0.80
        w = 0.076 * len(it) + 0.26
        add_chip(s, x, 4.38 if i < 5 else 4.74, w, 0.29, it, fill=C["lightteal"] if i < 5 else C["light"],
                 color=C["teal"] if i < 5 else C["slate"], size=7.6)
        x += w + 0.08

    # bottom detail card
    add_accent_card(s, 0.62, 5.36, 7.72, 1.52, accent=C["blue"], bar="left", fill="F8FAFC", line=C["border"])
    add_text(s, 0.84, 5.46, 6.4, 0.26, "Детализация по каждому диску — через LLD", size=11, color=C["navy"], bold=True)
    add_bullets(s, 0.84, 5.78, 7.30, 1.02, [
        "**10 базовых** item: `health`, `health_status`, `smart_status`, `temperature`, `load`, `used_pct`, `read_bps`, `write_bps`, `power_on_hours`, `capacity`.",
        "**+5 SATA** (`reallocated`, `pending`, `uncorrectable`, `reported_uncorrect`, `crc_errors`) и **+6 NVMe** (`percentage_used`, `available_spare`, `media_errors`, `critical_warning`, `data_written`, `data_read`).",
        "На стенде: **61 LLD-item** (40 + 15 + 6) и **43 LLD-триггера**; `used_pct` — доля занятия тома, сопоставленного физическому диску.",
    ], size=8.0, space_after=2.5, line_spacing=0.97, bullet_color=C["blue"])

    # right KPIs
    kpis = [("4", "диска: 3 HDD + 1 NVMe SSD", C["teal"]),
            ("6753 ГБ", "суммарная ёмкость накопителей", C["blue"]),
            ("74 %", "минимальный остаточный ресурс", C["amber"]),
            ("0", "дисков с ошибкой SMART FAILED", C["green"])]
    for i, (v, lab, col) in enumerate(kpis):
        x = 8.52 + (i % 2) * 2.14
        y = 1.78 + (i // 2) * 1.23
        add_kpi(s, x, y, 2.05, 1.13, v, lab, color=col, value_size=20, label_size=8.1)

    add_accent_card(s, 8.52, 4.32, 4.19, 2.56, accent=C["amber"], bar="top")
    add_text(s, 8.70, 4.46, 3.8, 0.26, "Счётчики SMART на стенде", size=11, color=C["navy"], bold=True)
    add_text(s, 8.70, 4.78, 3.84, 0.20, "ST4000VX000 · HDD · 75 %", size=8.2, color=C["amber"], bold=True)
    add_text(s, 8.70, 4.98, 3.84, 0.50,
             "reallocated 0 · pending 0 · uncorrectable 0\n"
             "reported_uncorrect **158** (−20) · timeouts **4** (−4) · CRC **2** (−1,4)",
             size=8.2, color=C["slate"], line_spacing=1.03)
    add_rect(s, 8.70, 5.54, 3.84, 0.012, fill=C["border"])
    add_text(s, 8.70, 5.62, 3.84, 0.20, "KINGSTON SA2000M8250G · NVMe · 74 %", size=8.2, color=C["blue"], bold=True)
    add_text(s, 8.70, 5.82, 3.84, 0.50,
             "percentage_used **26 %** · available_spare **100 %**\n"
             "media_errors **0** · critical_warning **0** · лог SMART PASSED",
             size=8.2, color=C["slate"], line_spacing=1.03)
    add_rect(s, 8.70, 6.35, 3.84, 0.012, fill=C["border"])
    add_text(s, 8.70, 6.43, 3.84, 0.36,
             "`summary.disk_health_min_pct = 74`, `disk_status_worst = good`, `smart_failed = 0`",
             size=7.8, color=C["blue_dark"], line_spacing=1.0)
    d.notes(s, "Блок накопителей — один из самых важных. В шаблоне 9 сводных item: количество дисков, HDD и SSD, суммарная ёмкость, "
               "минимальный ресурс, худший статус, максимальные температура и загрузка, число дисков с ошибкой SMART. "
               "Справа — реальные данные стенда: три SATA HDD и один NVMe SSD. Обратите внимание на ST4000VX000: ресурс 75% из-за "
               "158 сообщённых некорректируемых ошибок, четырёх таймаутов команд и двух ошибок UDMA CRC. У Kingston NVMe ресурс 74% "
               "потому что percentage_used равен 26%. Детализация по каждому диску приходит через три LLD-правила: базовые item, "
               "SATA SMART и NVMe SMART. На стенде это 61 item и 43 триггера.")
