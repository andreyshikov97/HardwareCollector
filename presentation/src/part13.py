# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s23(d):
    s, top = d.content('02 · Метрики', 'SMART: четыре источника и приоритет выбора',
                       'Коллектор сам выбирает доступный источник и фиксирует фактический в smart.source — сборка не зависит от установленного smartctl.')
    sources = [
        ('1', 'smartctl', 'SMARTCTL', 'Входит в поставку с 1.0.3, запускается только при неполном покрытии нативными источниками. source=smartctl', C['violet']),
        ('2', 'ATA WMI', 'SATA', 'Нативный MSStorageDriver_ATAPISmartData: атрибуты SATA-дисков без сторонних утилит. source=ata-wmi', C['teal']),
        ('3', 'LHM NVMe', 'NVMe', 'LibreHardwareMonitor: percentage_used, available_spare, media_errors, температура, часы, запись и чтение. source=lhm-nvme', C['blue']),
        ('4', 'Reliability', 'РЕЗЕРВ', 'Get-StorageReliabilityCounter: Wear, PowerOnHours, температура. Часто неполон для NVMe. source=reliability', C['amber']),
    ]
    for i, (num, title, tag, text, col) in enumerate(sources):
        x = 0.62 + i * 3.053
        add_accent_card(s, x, 1.78, 2.93, 1.50, accent=col, bar='top', fill=C['white'], line=C['border'])
        num_circle(s, x + 0.14, 1.94, 0.30, num, fill=col, size=8.8)
        add_text(s, x + 0.52, 1.92, 1.78, 0.28, title, size=11.2, color=C['navy'], bold=True)
        add_chip(s, x + 2.15, 1.96, 0.66, 0.22, tag, fill=C['light'], color=col, size=6.4)
        add_text(s, x + 0.14, 2.34, 2.65, 0.86, text, size=7.8, color=C['slate'], line_spacing=1.02)
    rows = [
        ['ID', 'Атрибут SMART', 'Смысл и нормализация'],
        ['5', 'Reallocated_Sector_Ct', 'переназначенные сектора'],
        ['197', 'Current_Pending_Sector', 'кандидаты на переназначение'],
        ['198', 'Offline_Uncorrectable', 'офлайн-некорректируемые'],
        ['187', 'Reported_Uncorrect', 'сообщённые некорректируемые ошибки'],
        ['196', 'Reallocated_Event_Count', 'события переназначения'],
        ['188', 'Command_Timeout', 'таймауты команд: три 16-битных счётчика'],
        ['10', 'Spin_Retry_Count', 'повторы раскрутки'],
        ['184', 'End-to-End_Error', 'сквозные ошибки'],
        ['199', 'UDMA_CRC_Error_Count', 'ошибки интерфейса и кабеля'],
    ]
    add_table(s, 0.62, 3.52, 12.09, [0.62, 3.10, 8.37], rows,
              font_size=7.7, header_size=7.8, row_h=0.255, header_h=0.28,
              first_col_bold=True, cell_margin=0.045,
              aligns=[PP_ALIGN.CENTER, PP_ALIGN.LEFT, PP_ALIGN.LEFT],
              colors={**{(r, 0): '0D9488' for r in range(1, 10)}, **{(r, 1): '1D4ED8' for r in range(1, 10)}},
              fills={(r, 0): 'E6FFFA' for r in range(1, 10)})
    add_card(s, 0.62, 6.18, 12.09, 0.56, fill=C['lightblue'], line='BFDBFE', radius=0.14)
    add_text(s, 0.82, 6.25, 11.7, 0.42,
             'На стенде smartctl 7.5 в поставке, но не запускался: 3 SATA HDD читаются через ata-wmi, 1 NVMe — через lhm-nvme. Поле smart.source показывает фактический источник.',
             size=8.5, color=C['blue_dark'], line_spacing=1.0)
    d.notes(s, 'Источников SMART четыре. Первый — smartctl 7.5: входит в поставку с 1.0.3 и запускается только при неполном нативном покрытии (SmartCtlOnlyIfNeeded=true). '
               'Второй — нативный ATA SMART через WMI, он работает для SATA. Третий — LHM для NVMe: даёт процент износа, доступный резерв, ошибки носителя. '
               'Четвёртый — резервный Get-StorageReliabilityCounter. В снимке у каждого диска есть поле smart.source, по которому видно, какой источник сработал. '
               'На стендах smartctl не запускался, поэтому HDD читаются через ata-wmi, а NVMe — через lhm-nvme. Отдельно обратите внимание на атрибут 188: '
               'он кодирует три 16-битных счётчика, и его нельзя читать как одно большое число. Для SATA собираются девять ключевых атрибутов.')
