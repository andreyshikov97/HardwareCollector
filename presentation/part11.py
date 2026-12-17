# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s22(d):
    s, top = d.content("02 · Метрики", "SMART: четыре источника и приоритет выбора",
                       "Коллектор сам выбирает доступный источник и фиксирует фактический в `smart.source` — "
                       "сборка не зависит от установленного smartctl.")
    sources = [
        ("1", "smartctl", "SMARTCTL", "Если установлен и `EnableSmartCtl=true`: JSON-вывод smartmontools. "
         "В поставку не входит, опционален. `source = smartctl`", C["violet"]),
        ("2", "ATA WMI", "SATA", "Нативный `MSStorageDriver_ATAPISmartData`: атрибуты SATA-дисков без сторонних утилит. "
         "`source = ata-wmi`", C["teal"]),
        ("3", "LHM NVMe", "NVMe", "LibreHardwareMonitor: `percentage_used`, `available_spare`, media errors, температура, "
         "часы, запись/чтение. `source = lhm-nvme`", C["blue"]),
        ("4", "Reliability", "РЕЗЕРВ", "`Get-StorageReliabilityCounter`: Wear, PowerOnHours, температура. "
         "Часто неполон для NVMe. `source = reliability`", C["amber"]),
    ]
    for i, (num, title, tag, text, col) in enumerate(sources):
        x = 0.62 + i * 3.10
        add_accent_card(s, x, 1.78, 2.82, 1.76, accent=col, bar="top")
        num_circle(s, x + 0.14, 1.94, 0.30, num, fill=col, size=8.8)
        add_text(s, x + 0.52, 1.92, 1.65, 0.28, title, size=12.0, color=C["navy"], bold=True)
        add_chip(s, x + 2.02, 1.96, 0.66, 0.22, tag, fill=C["light"], color=col, size=6.4)
        add_text(s, x + 0.14, 2.34, 2.54, 1.08, text, size=8.0, color=C["slate"], line_spacing=1.03)
        if i < 3:
            arrow_right(s, x + 2.845, 2.48, 0.22, 0.20, color=C["faint"])

    # SATA table
    add_text(s, 0.62, 3.66, 6.0, 0.24, "SATA-АТРИБУТЫ SMART: 9 СЧЁТЧИКОВ", size=8.2, color=C["faint"], bold=True)
    rows = [
        ["ID", "Атрибут", "Смысл"],
        ["5", "Reallocated_Sector_Ct", "переназначенные сектора"],
        ["197", "Current_Pending_Sector", "кандидаты на переназначение"],
        ["198", "Offline_Uncorrectable", "офлайн-некорректируемые"],
        ["187", "Reported_Uncorrect", "сообщённые некорректируемые ошибки"],
        ["196", "Reallocated_Event_Count", "события переназначения"],
        ["188", "Command_Timeout", "таймауты команд: 3 × 16 бит"],
        ["10", "Spin_Retry_Count", "повторы раскрутки"],
        ["184", "End-to-End_Error", "сквозные ошибки"],
        ["199", "UDMA_CRC_Error_Count", "ошибки интерфейса / кабеля"],
    ]
    add_table(s, 0.62, 3.92, 6.10, [0.62, 2.12, 3.36], rows, font_size=8.0, header_size=8.0,
              row_h=0.250, header_h=0.27, colors={(r, 0): "0D9488" for r in range(1, 10)},
              aligns=[PP_ALIGN.CENTER, PP_ALIGN.LEFT, PP_ALIGN.LEFT],
              fills={(r, 0): "E6FFFA" for r in range(1, 10)})

    # right code
    add_code(s, 6.98, 3.70, 5.73, 1.52, [
        ("\"smart\": {", "94A3B8"),
        ("  \"source\": \"ata-wmi\",  \"status\": \"PASSED\",", "E2E8F0"),
        ("  \"reallocated\": 0, \"pending\": 0, \"uncorrectable\": 0,", "E2E8F0"),
        ("  \"reported_uncorrect\": 158, \"command_timeouts\": 4,", "E2E8F0"),
        ("  \"udma_crc_errors\": 2", "E2E8F0"),
        ("}", "94A3B8"),
    ], size=8.2, title="ST4000VX000-1F4168 · ФРАГМЕНТ storage_map.disk1", padding=0.12)

    add_card(s, 6.98, 5.34, 5.73, 1.54, fill=C["light"], line=C["border"], radius=0.08)
    add_text(s, 7.16, 5.44, 5.3, 0.24, "Нормализация и особенности", size=10.5, color=C["navy"], bold=True)
    add_bullets(s, 7.16, 5.74, 5.38, 1.08, [
        "Атрибут 188 декодируется как три 16-битных счётчика: `(raw & 0xFFFF) + ((raw >> 16) & 0xFFFF) + ((raw >> 32) & 0xFFFF)`.",
        "Отсутствующий счётчик SMART коллектор отдаёт как `0`, а в прототипе остаётся `CUSTOM_VALUE=0` — items не становятся unsupported.",
        "На стенде `smartctl` нет: HDD читаются через `ata-wmi`, NVMe — через `lhm-nvme`.",
    ], size=7.9, space_after=2.5, line_spacing=0.98, bullet_color=C["teal"])

    add_text(s, 0.62, 6.55, 6.10, 0.26,
             "Поле `smart.source` позволяет на дашборде видеть, каким источником собраны данные каждого диска.",
             size=8.0, color=C["muted"])
    d.notes(s, "Источников SMART четыре. Первый — smartctl, если он установлен и включён; в поставку HwCollector он не входит. "
               "Второй — нативный ATA SMART через WMI, он работает для SATA. Третий — LHM для NVMe: даёт процент износа, "
               "доступный резерв, ошибки носителя. Четвёртый — резервный Get-StorageReliabilityCounter. В снимке у каждого диска "
               "есть поле smart.source, по которому видно, какой источник сработал. На стенде smartctl отсутствует, поэтому HDD "
               "читаются через ata-wmi, а NVMe — через lhm-nvme. Отдельно обратите внимание на атрибут 188: он кодирует три "
               "16-битных счётчика, и его нельзя читать как одно большое число. Для SATA собираются девять ключевых атрибутов.")
