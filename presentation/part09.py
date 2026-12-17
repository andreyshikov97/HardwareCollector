# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s20(d):
    s, top = d.content("02 · Метрики", "LLD-диски: 3 правила, 61 item и 43 триггера на стенде",
                       "Базовое обнаружение плюс отдельные SMART-правила для SATA и NVMe с фильтрами по `{#DISK_BUS}`.")
    rules = [
        ("Обнаружение дисков", "hwmetrics.discovery.disks", "без фильтра", "10 item · 6 триггеров",
         "health · health_status · smart_status · temperature · load · used_pct · read_bps · write_bps · "
         "power_on_hours · capacity", "На стенде: 4 диска → 40 items, 24 триггера", C["teal"]),
        ("SATA-диски (SMART)", "hwmetrics.discovery.disks.sata", "{#DISK_BUS} MATCHES_REGEX SATA",
         "5 item · 5 триггеров", "reallocated · pending · uncorrectable · reported_uncorrect · crc_errors",
         "На стенде: 3 SATA → 15 items, 15 триггеров", C["amber"]),
        ("NVMe-диски (SMART)", "hwmetrics.discovery.disks.nvme", "{#DISK_BUS} MATCHES_REGEX NVMe",
         "6 item · 4 триггера", "percentage_used · available_spare · media_errors · critical_warning · data_written · data_read",
         "На стенде: 1 NVMe → 6 items, 4 триггера", C["blue"]),
    ]
    for i, (title, key, flt, cnt, protos, stand, col) in enumerate(rules):
        x = 0.62 + i * 4.10
        add_accent_card(s, x, 1.78, 3.93, 2.12, accent=col, bar="top")
        add_text(s, x + 0.16, 1.92, 3.6, 0.26, title, size=11.5, color=C["navy"], bold=True)
        add_text(s, x + 0.16, 2.20, 3.6, 0.20, key, size=8.1, color=col, bold=True, font=MONO)
        add_chip(s, x + 0.16, 2.44, 3.0, 0.24, flt, fill=C["light"], color=C["slate"], size=7.2, bold=False)
        add_text(s, x + 0.16, 2.74, 2.2, 0.22, cnt, size=9.0, color=col, bold=True)
        add_text(s, x + 0.16, 3.00, 3.60, 0.50, protos, size=7.8, color=C["slate"], line_spacing=1.0)
        add_text(s, x + 0.16, 3.55, 3.60, 0.24, stand, size=7.8, color=C["muted"], bold=True)

    # macros
    add_card(s, 0.62, 4.02, 6.00, 1.32, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 0.80, 4.10, 4.0, 0.22, "МАКРОСЫ LLD ДИСКОВ", size=7.8, color=C["faint"], bold=True)
    macros = ["{#DISK_ID}", "{#DISK_INDEX}", "{#DISK_MODEL}", "{#DISK_SERIAL}",
              "{#DISK_MEDIA}", "{#DISK_BUS}", "{#DISK_CAPACITY}", "{#DISK_VOLUME}"]
    for i, m in enumerate(macros):
        x = 0.80 + (i % 4) * 1.42
        y = 4.36 + (i // 4) * 0.34
        add_chip(s, x, y, 1.34, 0.28, m, fill="EAF2FF", color=C["blue_dark"], size=7.7)
    add_text(s, 0.80, 5.07, 5.7, 0.22,
             "Ключи: `hwmetrics.disk.<метрика>[{#DISK_ID}]` · пути: `$.storage.storage_map.{#DISK_ID}.*`",
             size=7.2, color=C["muted"])

    # stand stats
    add_card(s, 6.74, 4.02, 5.97, 1.32, fill=C["lightblue"], line="BFDBFE", radius=0.08)
    stats = [("61", "LLD-item на стенде", "40 базовых + 15 SATA + 6 NVMe"),
             ("43", "LLD-триггера", "24 базовых + 15 SATA + 4 NVMe"),
             ("3 + 1", "SATA + NVMe", "4 физических диска")]
    for i, (v, lab, sub) in enumerate(stats):
        x = 6.92 + i * 1.95
        add_text(s, x, 4.12, 1.85, 0.4, v, size=21, color=C["blue"], bold=True, line_spacing=0.9)
        add_text(s, x, 4.54, 1.85, 0.22, lab, size=8.6, color=C["navy"], bold=True)
        add_text(s, x, 4.78, 1.85, 0.4, sub, size=7.2, color=C["muted"], line_spacing=0.95)

    # trigger prototypes
    add_card(s, 0.62, 5.46, 12.09, 1.42, fill=C["white"], line=C["border"], radius=0.08)
    add_text(s, 0.80, 5.54, 5.0, 0.22, "ПРОТОТИПЫ ТРИГГЕРОВ: 6 + 5 + 4", size=7.8, color=C["faint"], bold=True)
    groups = [
        ("Обнаружение дисков", C["teal"], [
            "низкий ресурс · WARNING", "критический ресурс · HIGH", "ошибка SMART · DISASTER",
            "высокая температура · WARNING", "критическая температура · AVERAGE", "том почти заполнен · WARNING"]),
        ("SATA-диски (SMART)", C["amber"], [
            "рост переназначенных секторов · HIGH", "обнаружены нестабильные сектора · HIGH",
            "обнаружены некорректируемые сектора · HIGH", "рост сообщённых некорректируемых ошибок · AVERAGE",
            "рост ошибок UDMA CRC · WARNING"]),
        ("NVMe-диски (SMART)", C["blue"], [
            "высокий износ NVMe · WARNING", "низкий доступный резерв NVMe · AVERAGE",
            "обнаружены ошибки носителя NVMe · HIGH", "NVMe критическое предупреждение · HIGH"]),
    ]
    for gi, (gtitle, col, items) in enumerate(groups):
        x = 0.80 + gi * 3.98
        add_text(s, x, 5.80, 3.80, 0.22, gtitle, size=8.8, color=col, bold=True)
        add_bullets(s, x, 6.04, 3.82, 0.78, items, size=7.6, space_after=0.5, line_spacing=0.95,
                    bullet_color=col)
    d.notes(s, "Диски обнаружены тремя правилами. Первое, базовое, создаёт по 10 items на каждый физический диск: ресурс, "
               "статус, температуру, загрузку, занятость тома, скорость чтения и записи, часы работы и ёмкость. Второе правило "
               "работает только для SATA по фильтру bus_type и добавляет пять счётчиков SMART. Третье — только для NVMe и "
               "добавляет шесть полей, включая износ, доступный резерв и ошибки носителя. На стенде три SATA-диска и один NVMe, "
               "поэтому получилось 40 + 15 + 6 = 61 item и 24 + 15 + 4 = 43 триггера. Все пороги вынесены в макросы, а имена "
               "триггеров на русском.")
