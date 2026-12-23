# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s19(d):
    s, top = d.content('02 · Метрики', 'Накопители: State — здоровье, Inventory — серийники', 'State даёт 9 сводных item и LLD по дискам, Inventory — 12 item на диск с моделью, S/N, P/N и прошивкой. На стенде 4 диска: 3 HDD + 1 NVMe.')
    rows = [
        ['Диск', 'Шина', 'Объём', 'Ресурс', 't°, °C', 'Занято', 'Источник'],
        ['MB1000GCWCV', 'SATA', '931,5 ГБ', '100 %', '39', '43,7 %', 'ata-wmi'],
        ['ST4000VX000-1F4168', 'SATA', '3726,0 ГБ', '75 %', '40', '85,4 %', 'ata-wmi'],
        ['TOSHIBA DT01ACA200', 'SATA', '1863,0 ГБ', '100 %', '40', '79,6 %', 'ata-wmi'],
        ['KINGSTON SA2000M8250G', 'NVMe', '232,9 ГБ', '74 %', '35', '79,3 %', 'lhm-nvme'],
    ]
    add_table(s, 0.62, 1.78, 7.35, [2.12, 0.62, 0.9, 0.86, 0.62, 0.78, 1.02], rows, font_size=8.0, header_size=8.0, row_h=0.40, header_h=0.32, first_col_bold=True, colors={(r, 3): '0F766E' for r in range(1, 5)}, aligns=[PP_ALIGN.LEFT, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.CENTER, PP_ALIGN.CENTER])
    add_accent_card(s, 0.62, 4.02, 7.35, 1.28, accent=C['teal'], bar='left', fill='F8FAFC', line=C['border'])
    add_text(s, 0.84, 4.12, 6.9, 0.24, 'State: 9 сводных item и LLD по каждому диску', size=10.5, color=C['navy'], bold=True)
    add_bullets(s, 0.84, 4.42, 6.95, 0.78, [
        'Сводка: disks_total=4, hdd_count=3, ssd_count=1, capacity_total=6753 ГБ, health_min=74 %, health_status=good, temperature_max=40 °C, load_max=2 %, smart_failed=0.',
        'storage_map хранит health.percent, health.status, health.reasons, smart.source; диски: 61 LLD-item (40+15+6) и 43 LLD-триггера.',
    ], size=8.0, space_after=2, line_spacing=0.98, bullet_color=C['teal'])
    add_accent_card(s, 0.62, 5.42, 7.35, 1.26, accent=C['blue'], bar='left', fill='F8FAFC', line=C['border'])
    add_text(s, 0.84, 5.52, 6.9, 0.24, 'Inventory: 12 LLD-item на диск', size=10.5, color=C['navy'], bold=True)
    add_bullets(s, 0.84, 5.82, 6.95, 0.78, [
        'model, manufacturer, part_number, serial, firmware, capacity, media_type, bus_type, interface, health_status, smart_status, power_on_hours.',
        'Триггеры замены: change() по part_number, serial и firmware; на стенде 4 диска × 3 = 12 Inventory LLD-триггеров.',
    ], size=8.0, space_after=2, line_spacing=0.98, bullet_color=C['blue'])
    kpis = [
        ('4', 'диска: 3 HDD + 1 NVMe', C['teal']),
        ('6753 ГБ', 'суммарная ёмкость', C['blue']),
        ('74 %', 'минимальный ресурс', C['amber']),
        ('0', 'дисков с ошибкой SMART', C['green']),
    ]
    for i, (v, lab, col) in enumerate(kpis):
        x = 8.35 + (i % 2) * 2.15
        y = 1.78 + (i // 2) * 1.24
        add_kpi(s, x, y, 2.06, 1.14, v, lab, color=col, value_size=18, label_size=8.0)
    add_accent_card(s, 8.35, 4.30, 4.36, 2.38, accent=C['violet'], bar='top', fill='F8FAFC', line=C['border'])
    add_text(s, 8.53, 4.44, 3.9, 0.24, 'Где что хранится', size=10.2, color=C['navy'], bold=True)
    add_bullets(s, 8.53, 4.76, 3.98, 1.76, [
        'State: здоровье, температуры, загрузка, тома, SMART-статусы, счётчики — для частых порогов.',
        'Inventory: серийники, артикулы, прошивки, ёмкость, шина и интерфейс — для замены комплектующих.',
        'В State 4 диска: 3 SATA HDD + 1 NVMe SSD; smartctl 7.5 в поставке, но не запускался: нативное покрытие ata-wmi и lhm-nvme.',
    ], size=7.9, space_after=3, line_spacing=0.98, bullet_color=C['violet'])
    d.notes(s, 'Блок накопителей разделён между двумя документами. В State девять сводных item: количество дисков, HDD и SSD, суммарная ёмкость, минимальный ресурс, худший статус, максимальные температура и загрузка, число дисков с ошибкой SMART. На стенде три SATA HDD и один NVMe SSD. ST4000VX000 имеет ресурс 75 процентов из-за 158 сообщённых некорректируемых ошибок, четырёх таймаутов команд и двух ошибок UDMA CRC. Kingston NVMe имеет ресурс 74 процента из-за percentage_used 26. В Inventory по каждому диску двенадцать полей: модель, производитель, артикул, серийный номер, прошивка, ёмкость, тип носителя, шина, интерфейс, статус здоровья, статус SMART и наработка. Триггеры замены используют change по артикулу, серийному номеру и прошивке. В 1.0.3 smartctl 7.5 входит в поставку и запускается только при неполном нативном покрытии; на стендах все диски покрыты ata-wmi и lhm-nvme, поэтому в логе debug-строка smartctl skipped.')